"""Whether "Deployed Check" looks at the live game (tool/live_look.py): not after a merge that
sent players nothing, and always when what is live has not passed a look yet.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import os
import sys
import unittest
from http.client import IncompleteRead
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool"))
import live_look
from release_repo import NAME, ReleaseRepo, promote_live


class WhenItLooks(ReleaseRepo):
    """A real repo with real live branches; GitHub's answers are made up."""

    def setUp(self):
        super().setUp()
        self.hour, self.answer = 0, None
        self.github.runs.clear()
        self.output = Path(self.tmp.name) / "output"
        env = {
            "GITHUB_REPOSITORY": NAME,
            "GITHUB_OUTPUT": str(self.output),
            "GITHUB_EVENT_NAME": "push",
            "GITHUB_RUN_ATTEMPT": "1",
        }
        for patcher in (
            mock.patch.dict(os.environ, env),
            mock.patch.object(
                promote_live,
                "ask_github",
                lambda path: self.answer or (200, self.github(path)),
            ),
        ):
            patcher.start()
            self.addCleanup(patcher.stop)

    def looked(self, commit: str, conclusion: str = "success", **over) -> dict:
        run = self.github.live_check(commit, conclusion)
        self.hour += 1
        run.update(updated_at=f"2026-02-01T{self.hour:02}:00:00Z", **over)
        return run

    def merge(self, number: int, files: dict) -> str:
        return self.squash(self.pull(number, files))

    def look(self, at: str | None = None) -> tuple[str, str]:
        """What the step answers for the live branches as they stand, and what it says, in
        the run of the merge `at` (the newest)."""
        self.checkout(*([at] if at else []))
        self.output.write_text("")
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = live_look.main(
                [
                    "--server",
                    promote_live.remote_head("live-server"),
                    "--app",
                    promote_live.remote_head("live-app"),
                ]
            )
        self.assertEqual(code, 0)
        return self.output.read_text().strip(), out.getvalue()

    def test_a_merge_that_sent_players_nothing_makes_no_request(self):
        self.looked(self.first)
        self.merge(1, {"tool/x.py": "1\n"})
        answer, said = self.look()
        self.assertEqual(answer, "look=no")
        self.assertEqual(len(said.strip().splitlines()), 1)
        self.assertIn("sent nothing to players", said)

    def test_several_such_merges_in_a_row_make_none_either(self):
        self.looked(self.first)
        for number in (1, 2, 3):
            merge = self.merge(number, {"tool/x.py": f"{number}\n"})
            self.assertEqual(self.look()[0], "look=no")
            self.looked(merge)  # that run ended green without a look

    def test_a_release_is_looked_at_whichever_side_moved(self):
        self.looked(self.first)
        merge = self.merge(1, {"backend/apps/a.py": "2\n"})
        for side in ("server", "app"):
            with self.subTest(side):
                for branch in ("server", "app"):
                    at = merge if branch == side else self.first
                    ref = self.remote / "refs" / "heads" / f"live-{branch}"
                    ref.write_text(at + "\n")
                self.assertEqual(self.look()[0], "look=yes")

    def test_a_release_whose_look_was_cut_off_is_looked_at_by_the_next_merge(self):
        self.looked(self.first)
        sent = self.merge(1, {"backend/apps/a.py": "2\n"})
        self.go_live(sent, "server")
        self.looked(sent, "cancelled")
        self.merge(2, {"tool/x.py": "1\n"})
        self.assertEqual(self.look()[0], "look=yes")

    def test_a_failure_whose_repeat_was_cut_off_is_not_forgotten(self):
        self.merge(1, {"tool/x.py": "1\n"})
        self.looked(self.first)
        for event, attempt in (("workflow_dispatch", 1), ("push", 2)):
            with self.subTest(event):
                failed = self.looked(self.first, "failure", event=event)
                self.assertEqual(self.look()[0], "look=yes")
                failed.update(conclusion="cancelled", run_attempt=attempt)
                self.assertEqual(self.look()[0], "look=yes")
                self.looked(self.first)

    def test_an_older_merge_s_run_that_comes_late_looks_at_what_it_sent_out(self):
        self.looked(self.first)
        late = self.merge(1, {"backend/apps/a.py": "2\n"})
        back = self.merge(2, {"backend/apps/a.py": "1\n"})
        self.looked(back)  # moved nothing: what is live was the same again
        self.assertEqual(self.look()[0], "look=no")
        self.go_live(late, "server")
        self.assertEqual(self.look(late)[0], "look=yes")

    def test_after_a_failed_look_every_merge_looks_until_one_passes(self):
        self.merge(1, {"tool/x.py": "1\n"})
        for conclusion in ("failure", "timed_out", "startup_failure", None):
            with self.subTest(conclusion):
                self.looked(self.first)
                bad = self.looked(self.first, "failure")
                bad["conclusion"] = conclusion
                self.assertEqual(self.look()[0], "look=yes")
        self.looked(self.first)
        self.assertEqual(self.look()[0], "look=no")

    def test_an_older_run_repeated_later_that_failed_counts(self):
        self.merge(1, {"tool/x.py": "1\n"})
        old = self.looked(self.first)
        self.looked(self.first)
        old.update(conclusion="failure", updated_at="2026-03-01T00:00:00Z")
        self.assertEqual(self.look()[0], "look=yes")

    def test_a_pass_by_hand_is_not_gone_by_and_a_failure_by_hand_is(self):
        self.merge(1, {"tool/x.py": "1\n"})
        self.looked(self.first, event="workflow_dispatch")
        self.assertEqual(self.look()[0], "look=yes")
        self.looked(self.first)
        self.assertEqual(self.look()[0], "look=no")
        self.looked(self.first, "failure", event="workflow_dispatch")
        self.assertEqual(self.look()[0], "look=yes")

    def test_a_run_a_person_started_or_repeated_always_looks(self):
        self.merge(1, {"tool/x.py": "1\n"})
        self.looked(self.first)
        for name, value in (
            ("GITHUB_EVENT_NAME", "workflow_dispatch"),
            ("GITHUB_RUN_ATTEMPT", "2"),
            ("GITHUB_RUN_ATTEMPT", ""),
        ):
            with self.subTest(name, value=value):
                with mock.patch.dict(os.environ, {name: value}):
                    self.assertEqual(self.look()[0], "look=yes")

    def test_whatever_github_answers_wrongly_means_looking(self):
        self.merge(1, {"tool/x.py": "1\n"})
        self.looked(self.first)
        ended = {"status": "completed", "conclusion": "success", "event": "push"}
        for answer in (
            (500, None),
            (403, {}),
            (200, []),
            (200, {}),
            (200, None),
            (200, "x"),
            (200, {"workflow_runs": []}),
            (200, {"workflow_runs": [{}]}),
            (200, {"workflow_runs": [{**ended, "id": 1}]}),
            (200, {"workflow_runs": [{**ended, "id": 1, "updated_at": "2026"}]}),
            (
                200,
                {
                    "workflow_runs": [
                        {
                            **ended,
                            "id": 1,
                            "updated_at": "2026",
                            "head_sha": "f" * 40,
                        }
                    ]
                },
            ),
        ):
            with self.subTest(answer=answer):
                self.answer = answer
                self.assertEqual(self.look()[0], "look=yes")

    def test_an_answer_cut_off_half_way_means_looking(self):
        self.merge(1, {"tool/x.py": "1\n"})
        for broken in (IncompleteRead(b""), ConnectionResetError()):
            with (
                self.subTest(repr(broken)),
                mock.patch.object(promote_live, "ask_github", side_effect=broken),
            ):
                self.assertEqual(self.look()[0], "look=yes")

    def test_a_live_branch_it_was_not_told_of_means_looking(self):
        self.looked(self.first)
        self.checkout()
        for argv in ([], ["--server", self.first], ["--server", self.first, "--app"]):
            with self.subTest(argv), contextlib.redirect_stdout(io.StringIO()):
                self.output.write_text("")
                live_look.main(argv)
                self.assertEqual(self.output.read_text().strip(), "look=yes")


if __name__ == "__main__":
    unittest.main()
