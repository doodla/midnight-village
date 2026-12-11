"""The replay cases are well formed (tool/replay.py); the set itself is run by `just replay`.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import sys
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
import by_path  # noqa: E402

cases = by_path.load(REPO / "tool" / "replay_cases.py")
replay = by_path.load(REPO / "tool" / "replay.py")


class ReplayCases(unittest.TestCase):
    def test_ids_are_unique_and_kinds_known(self):
        ids = [c.id for c in cases.CASES]
        self.assertEqual(len(ids), len(set(ids)))
        for c in cases.CASES:
            self.assertIn(c.kind, {"bug", "guard", "machinery", "blocked", "spiral"})

    def test_a_case_is_run_or_asks_a_question_never_neither(self):
        for c in cases.CASES:
            self.assertTrue(c.runs or c.question, c.id)

    def test_a_bug_has_a_fix_and_a_run_with_text_to_find(self):
        for c in cases.CASES:
            if c.kind == "bug":
                self.assertTrue(c.fix and c.runs and c.runs[0].expect, c.id)

    def test_a_caught_case_is_found_by_the_run_that_prints_its_text(self):
        run = cases.Run("x", [], ".", "boom")
        self.assertEqual(replay.judge(run, True, "boom here"), "fired")
        self.assertEqual(replay.judge(run, True, "other"), "broken")
        self.assertEqual(replay.judge(run, False, "boom"), "passed")

    def test_ablation_lists_what_only_the_skipped_check_catches(self):
        result = {
            "id": "c",
            "skipped": ["a"],
            "caught_by": [],
            "status": "missed",
            "secs": 0,
            "tail": "",
        }
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(replay.report([result], {"a"}, 0), 0)
        self.assertIn("only they catch c", out.getvalue())


if __name__ == "__main__":
    unittest.main()
