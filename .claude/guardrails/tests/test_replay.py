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
import breaks_kit  # noqa: E402
import breaks_rules  # noqa: E402
import by_path  # noqa: E402
import prove_guards  # noqa: E402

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


class WhatEachBugCaseClaims(unittest.TestCase):
    def test_only_the_two_bugs_that_fired_on_github_say_so(self):
        fired = {c.id for c in cases.CASES if c.kind == "bug" and "CI red" in c.seen}
        self.assertEqual(fired, {"b02_end_board_ties", "b03_worker_renewal"})

    def test_the_doppelganger_case_names_the_test_that_fails_on_an_assertion(self):
        (case,) = [c for c in cases.CASES if c.id == "b07_doppelganger"]
        self.assertEqual(
            case.runs[0].expect,
            "test_the_same_seats_copy_the_same_seat_whatever_the_player_ids",
        )


class WhyAProveGuardsRunFailed(unittest.TestCase):
    """prove-guards prints FAIL for a break that survived and also for one whose run was
    broken or no longer applies; only the first is a catch."""

    def case_run(self, case_id: str):
        (case,) = [c for c in cases.CASES if c.id == case_id]
        (run,) = [r for r in case.runs if "prove_guards" in r.cmd[0]]
        return run

    def fail_line(self, problem: str | None) -> str:
        return f"prove-guards: FAIL {problem}\n"

    def problem(self, m: breaks_kit.Break, **result) -> str:
        found = prove_guards.verdict(m, result)
        assert found is not None
        return found

    def a_break(self, name: str) -> breaks_kit.Break:
        return breaks_kit.Break(
            name=name,
            promise="p",
            why="w",
            edits=(),
            tests=("backend/tests/t.py",),
            expect="e",
        )

    def test_a_break_that_survived_is_a_catch_of_the_skipped_guard(self):
        run = self.case_run("g01_guard_skipped")
        m = self.a_break(run.cmd[1])
        line = self.fail_line(self.problem(m, status="survived"))
        self.assertEqual(replay.judge(run, 1, line), "fired")

    def test_a_break_whose_run_was_broken_or_moved_is_not_a_catch(self):
        run = self.case_run("g01_guard_skipped")
        m = self.a_break(run.cmd[1])
        for status in ("broken", "no longer applies"):
            problem = self.problem(m, status=status, why="boom")
            self.assertIn(m.name, problem)
            self.assertEqual(
                replay.judge(run, 1, self.fail_line(problem)), "broken", status
            )

    def test_the_description_run_is_a_catch_only_for_the_missing_line(self):
        run = self.case_run("g03_break_dropped")
        before = {"names": ["B1", "B2"], "debt": [], "survives": []}
        now = {"names": ["B1"], "debt": [], "survives": []}
        (missing,) = breaks_rules.shrink_problems(now, before, "")
        self.assertEqual(replay.judge(run, 1, self.fail_line(missing)), "fired")
        (unread,) = breaks_rules.shrink_problems(now, {"error": "boom"}, "")
        self.assertEqual(replay.judge(run, 1, self.fail_line(unread)), "broken")


if __name__ == "__main__":
    unittest.main()
