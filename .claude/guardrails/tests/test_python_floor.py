"""The code runs on Python 3.14 (backend/.python-version, every tool script's
requires-python), except what the machine's own `python3` runs: the Claude hooks
.claude/settings.json starts, and every file they import. That Python is whatever the
machine has, so those files keep 3.12's syntax: ruff.toml holds them at py312 by
`per-file-target-version`, and this test keeps that list whole.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import ast
import json
import re
import tomllib
import unittest
from fnmatch import fnmatch
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
# Where a hook's `import name` is found (the hooks put these on sys.path).
IMPORT_ROOTS = (".claude/hooks", ".claude/hooks/lib", ".claude/guardrails", "tool")


def hook_entries() -> set[str]:
    """The .py files .claude/settings.json runs with python3."""
    settings = json.loads((REPO / ".claude" / "settings.json").read_text())
    found = set()

    def walk(node):
        if isinstance(node, dict):
            for value in node.values():
                walk(value)
        elif isinstance(node, list):
            for value in node:
                walk(value)
        elif isinstance(node, str) and "python3" in node:
            found.update(re.findall(r"(\.claude/[\w/.-]+\.py)", node))

    walk(settings)
    return found


def imported_by(entries: set[str]) -> set[str]:
    """`entries` and every repository file they import, followed to the end."""
    seen, todo = set(), list(entries)
    while todo:
        path = todo.pop()
        if path in seen:
            continue
        seen.add(path)
        for node in ast.walk(ast.parse((REPO / path).read_text())):
            if isinstance(node, ast.Import):
                names = [a.name for a in node.names]
            elif isinstance(node, ast.ImportFrom) and node.module and node.level == 0:
                names = [node.module]
            else:
                continue
            for name in names:
                for root in IMPORT_ROOTS:
                    candidate = f"{root}/{name.split('.')[0]}.py"
                    if (REPO / candidate).is_file():
                        todo.append(candidate)
                        break
    return seen


class PythonFloor(unittest.TestCase):
    def setUp(self):
        self.ruff = tomllib.loads((REPO / "ruff.toml").read_text())

    def test_the_project_targets_3_14(self):
        self.assertEqual(self.ruff["target-version"], "py314")
        self.assertEqual(
            (REPO / "backend" / ".python-version").read_text().strip(), "3.14"
        )

    def test_what_the_hooks_run_keeps_3_12_syntax(self):
        entries = hook_entries()
        self.assertIn(".claude/hooks/git_guard.py", entries)
        held = [
            glob
            for glob, version in self.ruff["per-file-target-version"].items()
            if version == "py312"
        ]
        loose = sorted(
            f"{path}: the hooks load it with the machine's python3, but ruff lets it use"
            " 3.14 syntax. Fix: add it to per-file-target-version in ruff.toml as py312."
            for path in imported_by(entries)
            if not any(fnmatch(path, glob) for glob in held)
        )
        self.assertEqual(loose, [], "\n".join(loose))


if __name__ == "__main__":
    unittest.main()
