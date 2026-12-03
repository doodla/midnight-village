#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
"""Every import between the tools resolves: `uv run tool/tool_imports.py [root]`.

A tool imports from another (`from script import DECK`) and runs only when its recipe
does, so a name moved out of the other one is seen by nobody until that run dies.
This reads every Python file under tool/ and .claude/hooks/ without running it: the
search path is the file's own folder plus each `sys.path.insert`/`append` it makes at
its top, worked out as the file does; an import of a file found there must find the
module and each name it takes from it. A module not found there is a library's.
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
    except (NameError, AttributeError, TypeError, IndexError, KeyError, ValueError):
        return None


def search_path(path: Path, tree: ast.Module) -> list[Path]:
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
    return dirs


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


def problems(path: Path, root: Path) -> list[str]:
    try:
        tree = ast.parse(path.read_text())
    except SyntaxError as e:
        return [
            f"{path.relative_to(root)}:{e.lineno}: does not parse: {e.msg}. Fix: the syntax"
        ]
    dirs = search_path(path, tree)
    out = []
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
