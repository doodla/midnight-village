#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Every import between the tools resolves: `uv run tool/tool_imports.py [root]`.

A tool imports from another (`from script import DECK`) and runs only when its recipe
does, so a name moved out of the other one is seen by nobody until that run dies.
This reads every Python file under tool/ and .claude/hooks/ without running it: the
search path is the file's own folder plus each `sys.path.insert`/`append` it makes at
its top, worked out as the file does; an import of a file found there must find the
module and each name it takes from it. A module not found there is a library's.
A tool loaded by its path (`by_path.load`, or a file's own `tool("name")` around it) is
held the same way: each name read off it must be there.
"""

import ast
import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCANNED = ("tool", ".claude/hooks")


def _value(node, env):
    try:
        code = compile(ast.Expression(node), "<path>", "eval")
        return eval(code, {"__builtins__": {}}, env)  # noqa: S307
    except NameError, AttributeError, TypeError, IndexError, KeyError, ValueError:
        return None


def search_path(path: Path, tree: ast.Module) -> tuple[list[Path], dict]:
    """The folders the file imports from, and the paths it names at its top."""
    env = {"Path": Path, "__file__": str(path), "os": os, "str": str}
    dirs = [path.parent]
    for node in tree.body:
        if isinstance(node, ast.Assign) and len(node.targets) == 1:
            target = node.targets[0]
            if isinstance(target, ast.Name):
                got = _value(node.value, env)
                if isinstance(got, (Path, str)):
                    env[target.id] = got
        call = node.value if isinstance(node, ast.Expr) else None
        if (
            isinstance(call, ast.Call)
            and isinstance(call.func, ast.Attribute)
            and call.func.attr in ("insert", "append")
            and ast.unparse(call.func.value) == "sys.path"
            and call.args
        ):
            got = _value(call.args[-1], env)
            if isinstance(got, (Path, str)):
                dirs.append(Path(got))
    return dirs, env


def find(module: str, dirs: list[Path]) -> Path | None:
    parts = module.split(".")
    for base in dirs:
        here = base.joinpath(*parts)
        if here.with_suffix(".py").is_file():
            return here.with_suffix(".py")
        if (here / "__init__.py").is_file():
            return here / "__init__.py"
    return None


SCOPES = (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)


def _top(body):
    for node in body:
        yield node
        if isinstance(node, SCOPES):
            continue
        for field in ("body", "orelse", "finalbody", "handlers"):
            yield from _top(getattr(node, field, []))


def defined(path: Path) -> set[str] | None:
    """The names a module defines at its top; None when it cannot be told (`import *`)."""
    names = set()
    for node in _top(ast.parse(path.read_text()).body):
        if isinstance(node, SCOPES):
            names.add(node.name)
        elif isinstance(
            node, (ast.Assign, ast.AnnAssign, ast.AugAssign, ast.For, ast.With)
        ):
            for t in ast.walk(node):
                if isinstance(t, ast.Name) and isinstance(t.ctx, ast.Store):
                    names.add(t.id)
        elif isinstance(node, (ast.Import, ast.ImportFrom)):
            for a in node.names:
                if a.name == "*":
                    return None
                names.add(a.asname or a.name.split(".")[0])
        elif isinstance(node, ast.ExceptHandler) and node.name:
            names.add(node.name)
    return None if "__getattr__" in names else names


def _load_call(tree) -> ast.Call | None:
    for node in ast.walk(tree):
        if (
            isinstance(node, ast.Call)
            and ast.unparse(node.func) == "by_path.load"
            and node.args
        ):
            return node
    return None


def _assigned(scope) -> list[tuple[str, ast.expr | None]]:
    """Each name this scope binds, with its value where one is written beside it."""
    out: list[tuple[str, ast.expr | None]] = []
    if not isinstance(scope, ast.Module):
        out += [(a.arg, None) for a in ast.walk(scope.args) if isinstance(a, ast.arg)]
    nodes = list(scope.body)
    while nodes:
        node = nodes.pop()
        if isinstance(node, SCOPES):
            out.append((node.name, None))
            continue
        if isinstance(node, ast.Assign) and len(node.targets) == 1:
            to, value = node.targets[0], node.value
            pairs = [(to, value)]
            if isinstance(to, ast.Tuple) and isinstance(value, ast.Tuple):
                pairs = list(zip(to.elts, value.elts, strict=False))
            for name, worth in pairs:
                if isinstance(name, ast.Name):
                    out.append((name.id, worth))
                else:
                    nodes.append(name)
            nodes.append(value)
            continue
        if isinstance(node, ast.Name) and isinstance(node.ctx, ast.Store):
            out.append((node.id, None))
        nodes.extend(ast.iter_child_nodes(node))
    return out


def loaded_problems(path: Path, root: Path, tree: ast.Module, env: dict) -> list[str]:
    """Names read off a tool loaded by its path that the tool does not have."""
    helpers = {
        node.name: (node.args.args[0].arg, call)
        for node in tree.body
        if isinstance(node, ast.FunctionDef)
        and len(node.args.args) == 1
        and (call := _load_call(node))
    }

    def script(value) -> Path | None:
        if not isinstance(value, ast.Call) or not value.args:
            return None
        got = None
        if ast.unparse(value.func) == "by_path.load":
            got = _value(value.args[0], env)
        elif isinstance(value.func, ast.Name) and value.func.id in helpers:
            parameter, call = helpers[value.func.id]
            if isinstance(value.args[0], ast.Constant):
                got = _value(call.args[0], env | {parameter: value.args[0].value})
        return got if isinstance(got, Path) and got.is_file() else None

    out = []

    def read(scope, outer: dict[str, Path]) -> None:
        bound: dict[str, set[Path | None]] = {}
        for name, value in _assigned(scope):
            bound.setdefault(name, set()).add(script(value))
        # a name bound to anything else as well is not told apart: left alone
        here = {n: p for n, p in outer.items() if n not in bound}
        for name, scripts in bound.items():
            if len(scripts) == 1 and (only := next(iter(scripts))):
                here[name] = only
        inside, nodes, reads = [], list(scope.body), []
        while nodes:
            node = nodes.pop()
            if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
                inside.append(node)
                nodes.extend(node.decorator_list)
                continue
            if isinstance(node, ast.Attribute):
                of = node.value
                found = here.get(of.id) if isinstance(of, ast.Name) else script(of)
                if found:
                    reads.append((node, found))
            nodes.extend(ast.iter_child_nodes(node))
        given = {(n.attr, p) for n, p in reads if isinstance(n.ctx, ast.Store)}
        for node, found in reads:
            names = defined(found)
            if (
                names is None
                or node.attr in names
                or node.attr.startswith("__")
                or (node.attr, found) in given
            ):
                continue
            other = found.relative_to(root) if root in found.parents else found
            out.append(
                f"{path.relative_to(root)}:{node.end_lineno}: `{node.attr}` of {other}:"
                f" it has no {node.attr}. Fix: read it from where it lives now"
                f" (git log -S {node.attr} -- {other})"
            )
        for node in inside:
            read(node, here)

    read(tree, {})
    return sorted(out)


def problems(path: Path, root: Path) -> list[str]:
    try:
        tree = ast.parse(path.read_text())
    except SyntaxError as e:
        return [
            f"{path.relative_to(root)}:{e.lineno}: does not parse: {e.msg}. Fix: the syntax"
        ]
    dirs, env = search_path(path, tree)
    out = loaded_problems(path, root, tree, env)
    for node in ast.walk(tree):
        if not isinstance(node, ast.ImportFrom) or node.level or not node.module:
            continue
        found = find(node.module, dirs)
        if found is None or found == path:
            continue
        names = defined(found)
        if names is None:
            continue
        for alias in node.names:
            if alias.name in names or find(f"{node.module}.{alias.name}", dirs):
                continue
            out.append(
                f"{path.relative_to(root)}:{node.lineno}: `from {node.module} import "
                f"{alias.name}`: {found.relative_to(root)} has no {alias.name}."
                f" Fix: import it from where it lives now (git log -S {alias.name} -- {found.relative_to(root)})"
            )
    return out


def main(argv: list[str]) -> int:
    root = Path(argv[1]).resolve() if len(argv) > 1 else ROOT
    found = []
    for scanned in SCANNED:
        for path in sorted((root / scanned).rglob("*.py")):
            found += problems(path, root)
    for line in found:
        print(line)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
