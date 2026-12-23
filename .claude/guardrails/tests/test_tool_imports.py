"""tool/tool_imports.py: an import between the tools that no longer resolves fails in seconds.

`just tap-hold` died on `from script import DECK` for weeks after the deck moved to
tables.py: it ran only when a change reached a hold, and nothing else ran its imports.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
import by_path  # noqa: E402


def load():
    return by_path.load(REPO / "tool" / "tool_imports.py")


def tree(files: dict[str, str]) -> Path:
    root = Path(tempfile.mkdtemp())
    for name, text in files.items():
        (root / name).parent.mkdir(parents=True, exist_ok=True)
        (root / name).write_text(text)
    return root


SIBLING = "import sys\nfrom pathlib import Path\nsys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'frames'))\n"

BY_PATH = """import by_path
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
def tool(name):
    module = by_path.load(ROOT / "tool" / f"{name}.py")
    return module
"""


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

    def loaded(self, body: str) -> list[str]:
        root = tree(
            {
                "tool/plan.py": "import re\ndef steps(): ...\n",
                "tool/user.py": BY_PATH + body,
            }
        )
        return load().problems(root / "tool/user.py", root)

    def test_a_name_a_loaded_tool_no_longer_has_is_named_with_its_line(self):
        for what, body in {
            "kept in a name": "def main():\n    plan = tool('plan')\n    plan.gone()\n",
            "two at once": "def main():\n    a, plan = 1, tool('plan')\n    plan.gone()\n",
            "read at once": "def main():\n    return (\n        tool('plan').gone)\n",
            "in a function inside": "def main():\n    plan = tool('plan')\n    def f():\n"
            "        return plan.gone\n",
            "loaded without a helper": "plan = by_path.load(ROOT / 'tool' / 'plan.py')\n"
            "def main():\n    plan.gone()\n",
        }.items():
            with self.subTest(what):
                found = self.loaded(body)
                self.assertEqual(len(found), 1, found)
                self.assertRegex(
                    found[0], r"^tool/user\.py:\d+: `gone` of tool/plan\.py"
                )
                self.assertIn("Fix:", found[0])

    def test_what_a_loaded_tool_has_or_is_given_passes(self):
        for what, body in {
            "its own names": "def main():\n    plan = tool('plan')\n    plan.steps(plan.re)\n",
            "every module's": "def main():\n    return tool('plan').__doc__\n",
            "one set here": "def main():\n    plan = tool('plan')\n    plan.x = 1\n    plan.x\n",
            "the name means something else": "def main():\n    plan = tool('plan')\n"
            "    plan = 'a b'\n    plan.split()\n",
            "in another function": "def a():\n    plan = tool('plan')\n"
            "def b(plan):\n    plan.gone()\n",
            "a tool named as it runs": "def main(name):\n    tool(name).gone\n",
        }.items():
            with self.subTest(what):
                self.assertEqual(self.loaded(body), [])


if __name__ == "__main__":
    unittest.main()
