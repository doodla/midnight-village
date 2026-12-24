"""tool/by_path.py: a script loaded from its file, fresh each time, or a clear error.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))

from by_path import load  # noqa: E402


class ByPath(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def script(self, name: str, text: str) -> Path:
        path = self.dir / name
        path.write_text(text)
        return path

    def test_each_load_is_a_fresh_module_named_after_its_file(self):
        path = self.script("counter.py", "COUNT = 1\n")
        first = load(path)
        first.COUNT = 5
        second = load(path)
        self.assertEqual(first.__name__, "counter")
        self.assertEqual(second.COUNT, 1)
        self.assertNotIn("counter", sys.modules)

    def test_a_name_can_be_given_and_kept_in_sys_modules_for_dataclasses(self):
        path = self.script(
            "roles.py",
            "from dataclasses import dataclass\n\n@dataclass\nclass Role:\n    name: str\n",
        )
        module = load(path, "by_path_roles", keep=True)
        self.addCleanup(sys.modules.pop, "by_path_roles", None)
        self.assertIs(sys.modules["by_path_roles"], module)
        self.assertEqual(module.Role("seer").name, "seer")

    def test_a_file_without_the_py_suffix_still_loads(self):
        path = self.script("bare", "VALUE = 'yes'\n")
        self.assertEqual(load(path, "bare").VALUE, "yes")

    def test_a_missing_file_says_which(self):
        with self.assertRaises(FileNotFoundError) as caught:
            load(self.dir / "gone.py")
        self.assertIn("gone.py", str(caught.exception))


if __name__ == "__main__":
    unittest.main()
