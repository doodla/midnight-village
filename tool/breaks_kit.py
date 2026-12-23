"""What a deliberate break is, and how one is put into a copy of the tree (tool/prove_guards.py).

A break is a small, realistic mistake and the tests that must fail on it. Its edits are
anchored: each names the function or class it lands in (a Python file) or a marker line
(any other file), and the text it replaces must be there exactly once. When the code moves so that an edit no longer lands, applying it fails
loudly ("break no longer applies: update it"): a break never passes by missing.
"""

from __future__ import annotations

import ast
from dataclasses import dataclass


class NoLongerApplies(Exception):
    """The edit's anchor or text is gone or doubled: the break must be updated."""


@dataclass(frozen=True)
class Edit:
    """Replace `old` by `new` inside `within`; `old=None` adds `new` at its end.

    `within` is a function or class of a Python file (dotted for a method:
    "Consumer.receive_json"), or a line of text in any other file (the region runs
    from it to the end of the file). None: the whole file.
    """

    path: str
    old: str | None
    new: str
    within: str | None = None


@dataclass(frozen=True)
class Break:
    name: str
    why: str
    edits: tuple[Edit, ...]
    # repo-relative test files, `path::test` for one test (backend: pytest's node id;
    # guardrails: `path::Class.test`; frontend: `path::plain name`)
    tests: tuple[str, ...]
    # words the failing test must say, so another failure is no catch (guardrail tests
    # have none: unittest's own summary names the file that failed)
    expect: str = ""
    # re-record contract_samples/ with the mistake in before the tests run, as a
    # builder following "after a payload change run `just samples`" would
    resample: bool = False

    def runner(self) -> str:
        first = self.tests[0]
        if first.startswith("backend/"):
            return "backend"
        return "flutter" if first.startswith("frontend/") else "guardrails"

    def killers(self) -> tuple[str, ...]:
        return tuple(dict.fromkeys(t.split("::")[0] for t in self.tests))


def _python_region(text: str, within: str, path: str) -> tuple[int, int]:
    tree = ast.parse(text)
    parts = within.split(".")
    found: list[ast.FunctionDef | ast.AsyncFunctionDef | ast.ClassDef] = []

    def walk(nodes, depth: int) -> None:
        for node in nodes:
            if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
                if node.name == parts[depth]:
                    if depth == len(parts) - 1:
                        found.append(node)
                    else:
                        walk(node.body, depth + 1)
            elif depth == 0 and isinstance(node, (ast.If, ast.Try, ast.With)):
                walk(ast.iter_child_nodes(node), depth)

    walk(tree.body, 0)
    if len(found) != 1:
        raise NoLongerApplies(
            f"{path}: {len(found)} definitions named {within!r}, not one"
        )
    node = found[0]
    lines = text.splitlines(keepends=True)
    start = sum(len(line) for line in lines[: node.lineno - 1])
    end = sum(len(line) for line in lines[: node.end_lineno])
    return start, end


def region(text: str, edit: Edit) -> tuple[int, int]:
    if edit.within is None:
        return 0, len(text)
    if edit.path.endswith(".py"):
        return _python_region(text, edit.within, edit.path)
    count = text.count(edit.within)
    if count != 1:
        raise NoLongerApplies(
            f"{edit.path}: the marker {edit.within!r} is there {count} times"
        )
    return text.index(edit.within), len(text)


def apply_edit(text: str, edit: Edit) -> str:
    start, end = region(text, edit)
    part = text[start:end]
    if edit.old is None:
        tail = "" if part.endswith("\n") or not part else "\n"
        changed = part + tail + edit.new
    else:
        count = part.count(edit.old)
        if count != 1:
            where = f"within {edit.within!r}" if edit.within else "in the file"
            raise NoLongerApplies(
                f"{edit.path}: the text to replace is there {count} times {where}, not once:"
                f" {edit.old[:70]!r}"
            )
        changed = part.replace(edit.old, edit.new, 1)
    result = text[:start] + changed + text[end:]
    if edit.path.endswith(".py"):
        try:
            ast.parse(result)
        except SyntaxError as error:
            raise NoLongerApplies(
                f"{edit.path}: the mutated file does not parse ({error})"
            ) from error
    return result
