"""The replay cases are well formed (tool/replay.py); the set itself is run by `just replay`.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import sys
import tempfile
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

    def test_a_check_id_has_no_whitespace(self):
        for c in cases.CASES:
            for run in c.runs:
                self.assertNotRegex(run.check, r"\s", c.id)

    def test_red_is_caught_only_where_the_runner_names_the_test(self):
        run = cases.Run("x", [], ".", "test_a", "FAILED")
        red = "FAILED tests/t.py::test_a - boom"
        self.assertEqual(replay.judge(run, 1, red), "fired")
        self.assertEqual(replay.judge(run, 1, "ERROR connecting\ntest_a ran"), "broken")
        self.assertEqual(replay.judge(run, 1, "FAILED tests/t.py::test_b"), "broken")
        self.assertEqual(replay.judge(run, 0, red), "passed")

    def test_a_timeout_is_broken_never_caught(self):
        run = cases.Run("x", [], ".", "test_a", "FAILED")
        out = f"{replay.TIMED_OUT} 900 s\nFAILED t.py::test_a"
        self.assertEqual(replay.judge(run, replay.TIMEOUT_CODE, out), "broken")

    def test_a_case_is_lost_only_if_the_removed_check_caught_it(self):
        caught = {
            "id": "c",
            "status": "caught",
            "caught_by": ["a"],
            "secs": 0,
            "tail": "",
        }
        missed = {"id": "m", "status": "missed", "caught_by": [], "secs": 0, "tail": ""}
        both = {
            "id": "d",
            "status": "caught",
            "caught_by": ["a", "b"],
            "secs": 0,
            "tail": "",
        }
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(replay.report([caught, missed, both], {"a"}, 0), 0)
        text = out.getvalue()
        self.assertIn("only they catch c", text)
        self.assertNotIn("only they catch m", text)
        self.assertNotIn("only they catch d", text)

    def test_a_run_red_on_the_clean_tree_makes_the_case_broken(self):
        run = cases.Run("x", ["false"], ".", "t")
        case = cases.Case("c", "bug", 1, "t", fix="abc", runs=[run])
        with tempfile.TemporaryDirectory() as tmp:
            result = replay.replay(case, Path(tmp), {})
        self.assertEqual(result["status"], "broken")
        self.assertIn("fails on the clean tree", result["tail"])


if __name__ == "__main__":
    unittest.main()
