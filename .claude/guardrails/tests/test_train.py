"""Who shares a group and who steps out of a red one (tool/train.py), from words alone.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool"))
import train

FLUTTER = """+2194 -1: Some tests failed.

WHAT FAILED (1):
  test/features/lobby/lobby_start_test.dart:302
    told twice: the lobby read, landing first, seats it
"""
GUARDRAILS = """FAILED .claude/guardrails/tests/test_phone_build.py:
FAIL: test_the_marks (test_phone_build.AsLive.test_the_marks)
"""


class WhoStepsOut(unittest.TestCase):
    def out(self, files: dict, red: list[str], text: str = "") -> tuple[list[str], str]:
        return train.steps_out(list(files), files, red, lambda test: text)

    def test_the_red_tests_are_read_from_a_jobs_log(self):
        self.assertEqual(
            train.red_files(FLUTTER), ["test/features/lobby/lobby_start_test.dart"]
        )
        self.assertEqual(
            train.red_files(GUARDRAILS),
            [".claude/guardrails/tests/test_phone_build.py"],
        )
        timed = "2026-12-24T15:17:34.89Z FAILED .claude/guardrails/tests/test_a.py:"
        self.assertEqual(
            train.red_files(timed + "\n" + "the database stops\n" * 400),
            [".claude/guardrails/tests/test_a.py"],
        )
        self.assertEqual(train.red_files("test_x.py passed\nall fine\n"), [])

    def test_the_one_who_wrote_the_red_test(self):
        files = {
            "1": ["tool/a.py"],
            "2": ["frontend/test/x/b_test.dart"],
            "3": ["c.md"],
        }
        self.assertEqual(self.out(files, ["test/x/b_test.dart"])[0], ["2"])

    def test_the_one_who_changed_what_the_red_test_names(self):
        files = {"1": ["tool/a.py"], "2": ["tool/bench.py"], "3": ["c.md"]}
        self.assertEqual(self.out(files, ["test_b.py"], "import bench\n")[0], ["2"])

    def test_two_who_touch_it_or_none_halve_the_group(self):
        files = {str(n): [f"tool/w{n}.py"] for n in range(1, 5)}
        for text in ("w1 w2", "nothing"):
            with self.subTest(text):
                self.assertEqual(self.out(files, ["test_b.py"], text)[0], ["3", "4"])
        three = {n: files[n] for n in ("1", "2", "3")}
        self.assertEqual(self.out(three, [])[0], ["3"])
        self.assertEqual(self.out({n: files[n] for n in "12"}, [])[0], ["2"])

    def test_somebody_always_stays_and_somebody_always_leaves(self):
        for size in (2, 3, 4):
            files = {str(n): ["x.md"] for n in range(size)}
            out, _ = self.out(files, [])
            self.assertTrue(0 < len(out) < size)


if __name__ == "__main__":
    unittest.main()
