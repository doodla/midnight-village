"""Whether the live game is tried after a release (tool/live_due.py): after ten changes, while
it is broken, by hand, and whenever that cannot be told. A try that was not due is no try.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import os
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import live_due
import live_proof
from release_repo import NAME, ReleaseRepo, promote_live


class Due(ReleaseRepo):
    def changes(self, count: int) -> str:
        """`count` more changes on main."""
        self.sh("switch", "-q", "--detach", "origin/main")
        for n in range(count):
            self.sh("commit", "-q", "--allow-empty", "-m", f"change {n} (#{n})")
        self.sh("push", "-q", "origin", "HEAD:main")
        return self.main()

    def ask(self, by_hand: bool = False) -> tuple[bool, str, str]:
        self.checkout()
        made = live_proof.Proof(promote_live.git, self.github, NAME, self.required)
        with mock.patch.object(promote_live, "proof", lambda: made):
            return live_due.decide(self.main(), by_hand)

    def test_it_is_due_at_the_tenth_change_and_not_before(self):
        self.changes(9)
        is_due, why, _ = self.ask()
        self.assertFalse(is_due, why)
        self.changes(1)
        self.assertTrue(self.ask()[0])

    def test_a_release_whose_try_was_not_due_or_was_cut_off_does_not_start_the_count_again(
        self,
    ):
        self.github.live_check(self.changes(6), tried="skipped")
        self.github.live_check(self.changes(3), "cancelled")
        self.assertFalse(self.ask()[0])
        self.changes(1)
        self.assertTrue(self.ask()[0])

    def test_after_a_failure_every_release_is_tried_until_one_passes(self):
        self.github.live_check(self.changes(1), "failure", tried="failure")
        self.assertTrue(self.ask()[0])
        self.github.live_check(self.changes(1), "failure", tried="skipped")  # not moved
        self.assertTrue(self.ask()[0])
        self.github.live_check(self.changes(1))
        self.assertFalse(self.ask()[0])

    def test_a_try_that_stepped_aside_is_due_again_for_the_newest(self):
        self.github.live_check(self.changes(10), tried="skipped")
        self.assertTrue(self.ask()[0])
        self.github.live_check(self.changes(1), "failure", tried="failure")
        self.github.live_check(self.changes(1), tried="skipped")
        self.assertTrue(self.ask()[0])

    def test_a_failed_try_run_again_is_due_until_one_passes_however_it_ends(self):
        run = self.github.live_check(self.changes(1), "failure", tried="failure")
        for status, conclusion in (
            ("queued", None),
            ("in_progress", None),
            ("completed", "cancelled"),
            ("completed", "success"),  # it stepped aside for a newer release
        ):
            with self.subTest(status, ended=conclusion):
                run.update(run_attempt=2, status=status, conclusion=conclusion)
                self.github.jobs[run["id"]][1]["conclusion"] = "skipped"
                self.assertTrue(self.ask()[0])
        self.github.jobs[run["id"]][1]["conclusion"] = "success"
        self.assertFalse(self.ask()[0])

    def test_by_hand_and_in_doubt_it_is_tried(self):
        self.assertTrue(self.ask(by_hand=True)[0])
        for run in list(self.github.runs):
            if run["path"].endswith("deployed-check.yml"):
                self.github.jobs[run["id"]] = []
                self.assertTrue(self.ask()[0])
                self.github.runs.remove(run)
        self.assertTrue(self.ask()[0])

    def test_a_try_that_main_does_not_hold_is_no_ground_to_wait(self):
        aside = self.pull(8, {"docs/x.md": "1\n"})["head"]["sha"]
        self.github.live_check(aside)
        self.assertTrue(self.ask()[0])

    def test_the_last_try_that_passed_is_the_one_the_release_note_counts_from(self):
        self.github.live_check(self.changes(1), tried="skipped")
        self.github.live_check(self.changes(1), "failure", tried="failure")
        self.checkout()
        made = live_proof.Proof(promote_live.git, self.github, NAME, self.required)
        with mock.patch.object(promote_live, "proof", lambda: made):
            self.assertEqual(promote_live.last_proven(), self.first)

    def test_the_suspects_are_every_change_since_the_last_try_that_passed(self):
        self.github.live_check(self.changes(2), "failure", tried="failure")
        self.github.live_check(self.changes(1), tried="skipped")
        among = self.ask()[2]
        self.assertEqual(among.count("change "), 3)
        self.assertNotIn("the start", among)

    def test_it_says_not_due_and_tells_the_next_job(self):
        self.changes(1)
        self.checkout()
        made = live_proof.Proof(promote_live.git, self.github, NAME, self.required)
        out, summary = self.root / "out", self.root / "summary"
        told = {
            "GITHUB_OUTPUT": str(out),
            "GITHUB_STEP_SUMMARY": str(summary),
            "GITHUB_EVENT_NAME": "push",
        }
        with (
            mock.patch.object(promote_live, "proof", lambda: made),
            mock.patch.dict(os.environ, told),
        ):
            self.assertEqual(live_due.main(), 0)
            self.assertIn("due=false\n", out.read_text())
            self.assertIn("NOT DUE", summary.read_text())
            self.assertIn("change 0", summary.read_text())
            os.environ["BUILD_UNSURE"] = "true"
            self.assertEqual(live_due.main(), 0)
            self.assertTrue(out.read_text().split("due=")[-1].startswith("true"))
            self.assertIn("did not say", summary.read_text())
            os.environ["BUILD_UNSURE"] = "false"
            os.environ["GITHUB_EVENT_NAME"] = "workflow_dispatch"
            self.assertEqual(live_due.main(), 0)
        self.assertIn("due=true\n", out.read_text())


if __name__ == "__main__":
    unittest.main()
