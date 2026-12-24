"""Whoever asks whether main is well after a round was skipped (tool/main_round.py): the proof
of a release, the release job and `just release`. A skipped check is never read as a pass.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import sys
import unittest
from datetime import UTC, datetime
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
from release_repo import NAME, ReleaseRepo, live_proof, promote_live


class AReleaseAfterSkippedRounds(ReleaseRepo):
    def prove(self, commit: str, live: str) -> str:
        self.checkout(commit)
        proof = live_proof.Proof(promote_live.git, self.github, NAME, self.required)
        return proof.prove(commit, live, live, self.first)

    def doubt(self, commit: str, live: str, says: str) -> None:
        with self.assertRaises(live_proof.Doubt) as raised:
            self.prove(commit, live)
        self.assertIn(says, str(raised.exception))

    def one(self, number: int, files=None) -> str:
        files = files or {"backend/apps/a.py": f"{number + 1}\n"}
        return self.squash(self.pull(number, files))

    def live(self, number: int, files=None) -> str:
        """A merge whose round was skipped, and that went live."""
        merge = self.one(number, files)
        self.github.skipped_round(merge)
        self.go_live(merge)
        return merge

    def test_it_goes_the_short_way_while_the_proof_of_what_is_live_holds(self):
        live = self.live(1)
        merge = self.one(2)
        self.assertIn("#2's own checks", self.prove(merge, live))
        ran = next(
            r
            for r in self.github.runs
            if r["event"] == "pull_request" and r["head_branch"] == "b1"
        )
        ran["conclusion"] = "failure"
        self.doubt(merge, live, "main has not finished checking what is live")

    def test_a_red_full_round_under_a_skipped_one_still_closes_it(self):
        red = self.one(1)
        self.github.check(red, "push", "main", conclusion="failure")
        live = self.live(2)
        self.doubt(self.one(3), live, "main is red")

    def test_a_red_round_run_again_and_cut_off_still_closes_it(self):
        again = {"conclusion": "cancelled", "run_attempt": 2}
        runs = self.github.check(self.one(1), "push", "main", **again)
        live, merge = self.live(2), self.one(3)
        self.doubt(merge, live, "main is red")
        for run in runs:
            run["run_attempt"] = 1  # a newer merge cut it off: it says nothing
        self.prove(merge, live)

    @mock.patch.object(live_proof, "ROUND_DUE_AFTER", 3)  # 25 merges here take 7 s
    def test_it_closes_so_many_changes_after_the_last_full_round(self):
        live = [self.live(number) for number in (1, 2)][-1]
        self.doubt(self.one(3), live, "last 3 changes")

    def test_it_closes_a_day_after_the_last_full_round(self):
        live = self.live(1)
        merge = self.one(2)
        self.day = datetime(2026, 1, 2, 1, 59, tzinfo=UTC)
        self.prove(merge, live)
        self.day = datetime(2026, 1, 2, 2, 1, tzinfo=UTC)
        self.doubt(merge, live, "hours old")

    def test_a_tool_changed_since_the_last_full_round_not_only_since_what_is_live(self):
        live = self.live(1, {"tool/x.py": "1\n"})
        self.doubt(self.one(2), live, "what checks or releases it (tool/x.py)")


if __name__ == "__main__":
    unittest.main()
