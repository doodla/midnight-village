# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""tool/tool_imports.py: an import between the tools that no longer resolves fails in seconds.

`just tap-hold` died on `from script import DECK` for weeks after the deck moved to
tables.py: it ran only when a change reached a hold, and nothing else ran its imports.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import importlib.util
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]


def load():
    spec = importlib.util.spec_from_file_location(
        "tool_imports", REPO / "tool" / "tool_imports.py"
    )
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def tree(files: dict[str, str]) -> Path:
    root = Path(tempfile.mkdtemp())
    for name, text in files.items():
        (root / name).parent.mkdir(parents=True, exist_ok=True)
        (root / name).write_text(text)
    return root


SIBLING = "import sys\nfrom pathlib import Path\nsys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'frames'))\n"


class ToolImports(unittest.TestCase):
    def test_every_import_between_the_tools_resolves_today(self):
        self.assertEqual(load().main(["tool_imports", str(REPO)]), 0)

    def test_a_name_moved_out_of_a_sibling_folder_is_named_with_its_line(self):
        root = tree(
            {
                "tool/frames/script.py": "LENGTHS = {}\n",
                "tool/frames/tables.py": "TABLES = {}\n",
                "tool/hold/check.py": SIBLING
                + "from script import DECK\nfrom tables import TABLES\n",
            }
        )
        found = load().problems(root / "tool/hold/check.py", root)
        self.assertEqual(len(found), 1)
        self.assertTrue(
            found[0].startswith("tool/hold/check.py:4: `from script import DECK`")
        )
        self.assertIn("Fix:", found[0])

    def test_names_defined_under_a_branch_a_submodule_and_a_library_are_not_flagged(
        self,
    ):
        root = tree(
            {
                "tool/kit.py": "try:\n    import json\n    FAST = 1\nexcept ImportError:\n    FAST = 0\n",
                "tool/pkg/__init__.py": "",
                "tool/pkg/part.py": "X = 1\n",
                "tool/user.py": "from kit import FAST, json\nfrom pkg import part\nfrom playwright.async_api import async_playwright\n",
            }
        )
        self.assertEqual(load().problems(root / "tool/user.py", root), [])

    def test_a_folder_the_file_never_puts_on_its_path_is_not_searched(self):
        root = tree(
            {
                "tool/frames/script.py": "A = 1\n",
                "tool/hold/check.py": "from script import B\n",
            }
        )
        self.assertEqual(load().problems(root / "tool/hold/check.py", root), [])


if __name__ == "__main__":
    unittest.main()
