"""The release job with the proof beside it (tool/promote_live.py, tool/live_proof.py): a
proved merge does not wait, everything else waits as before, a failed check on main still
refuses, and the release says what it carries and how to undo it. Also the build a new
migration is tried against (tool/previous_build_check.sh): the one that really serves.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import os
import shutil
import subprocess
import sys
import unittest
from collections.abc import Callable
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
from release_repo import FILES, NAME, REPO, ReleaseRepo, promote_live


class Release(ReleaseRepo):
    def setUp(self):
        super().setUp()
        self.dead = False
        self.now, self.answers = 0.0, {}  # answers: {part of a path: (status, body)}
        self.refused, self.refused_part = 200, "nothing"
        self.at: dict[
            float, Callable[[], object]
        ] = {}  # what happens once that many seconds passed
        for name, value in (
            ("fetch_json", self.http),
            ("clock", lambda: self.now),
            ("sleep", self.advance),
            ("FLOOR", self.first),
        ):
            self.addCleanup(setattr, promote_live, name, getattr(promote_live, name))
            setattr(promote_live, name, value)
        self.output = Path(self.tmp.name) / "output"
        env = {
            "GITHUB_REPOSITORY": NAME,
            "GH_TOKEN": "t",
            "GITHUB_OUTPUT": str(self.output),
        }
        patcher = mock.patch.dict(os.environ, env)
        patcher.start()
        self.addCleanup(patcher.stop)

    def advance(self, seconds):
        self.now += seconds
        for when in [w for w in self.at if w <= self.now]:
            self.at.pop(when)()

    def http(self, url, headers):
        if url.endswith("/api/health/") and self.dead:
            return 0, None
        if url.endswith("/api/health/"):
            return 200, {"commit": promote_live.remote_head("live-server")}
        path = url.split(f"/repos/{NAME}/", 1)[1]
        for part, answer in self.answers.items():
            if part in path:
                return answer
        if "/check-runs" in path:
            commit = path.split("/")[1]
            rows = [
                {
                    "id": run["id"],
                    "name": job["name"],
                    "status": run["status"],
                    "conclusion": job["conclusion"],
                    "app": {"slug": "github-actions"},
                    "check_suite": {"id": run["check_suite_id"]},
                }
                for run in self.github.runs
                if run["head_sha"] == commit and run["path"] in FILES
                for job in self.github.jobs[run["id"]]
            ]
            return 200, {"check_runs": rows}
        body = self.github(path)
        return (self.refused if self.refused_part in path else 200), body

    def release(self, *argv: str, fresh: bool = True) -> tuple[int, str]:
        if fresh:
            self.checkout()
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            code = promote_live.main(
                ["--api", "https://server.test", "--checks-wait", "300", *argv]
            )
        return code, out.getvalue()

    def merged(self, files=None) -> str:
        return self.squash(self.pull(1, files or {"backend/apps/a.py": "2\n"}))

    def test_a_proved_merge_goes_live_without_waiting(self):
        merge = self.merged()
        code, said = self.release()
        self.assertEqual((code, self.now), (0, 0.0), said)
        self.assertEqual(promote_live.remote_head("live-server"), merge)
        self.assertEqual(promote_live.remote_head("live-app"), self.first)
        self.assertIn("the short way", said)

    def test_the_same_merge_waits_when_told_to(self):
        self.merged()
        code, said = self.release("--no-short-way")
        self.assertEqual(code, 1)
        self.assertIn("still not done", said)
        self.assertEqual(promote_live.remote_head("live-server"), self.first)

    def test_a_check_that_already_failed_on_main_refuses_whatever_is_proved(self):
        merge = self.merged()
        runs = self.github.check(merge, "push", "main", status="in_progress")
        self.github.jobs[runs[0]["id"]][0]["conclusion"] = "failure"
        runs[0]["status"] = "completed"
        code, said = self.release()
        self.assertEqual(code, 1)
        self.assertIn("main is red", said)
        self.assertEqual(promote_live.remote_head("live-server"), self.first)

    def test_the_slow_way_takes_a_skipped_round_by_its_proof_never_by_its_colour(self):
        merge = self.merged()
        self.github.skipped_round(merge)
        ran = next(r for r in self.github.runs if r["head_branch"] == "b1")
        ran["run_attempt"] = 2
        code, said = self.release("--no-short-way")
        self.assertEqual(code, 1)
        self.assertIn("second attempt", said)
        self.assertEqual(promote_live.remote_head("live-server"), self.first)
        ran["run_attempt"] = 1
        code, said = self.release("--no-short-way")
        self.assertEqual(code, 0, said)
        self.assertEqual(promote_live.remote_head("live-server"), merge)

    def test_one_round_skipped_and_the_other_still_going_is_waited_for(self):
        merge = self.merged()
        going = self.github.skipped_round(merge)[1]
        going.update(status="in_progress", conclusion=None)
        self.at[90] = lambda: going.update(status="completed", conclusion="success")
        code, said = self.release("--no-short-way")
        self.assertEqual(code, 0, said)
        self.assertTrue(90 <= self.now < 300, self.now)

    def test_a_live_branch_that_moved_since_the_checkout_is_seen_where_it_is_now(self):
        merge = self.merged()
        self.checkout()
        self.sh("switch", "-q", "--detach", self.first)
        self.write({"backend/apps/a.py": "by hand\n"})
        stray = self.commit("by hand")
        self.go_live(stray, "server")
        code, said = self.release(fresh=False)
        self.assertEqual(code, 1, said)
        self.assertIn(f"live-server holds {stray[:10]}, which is not in the", said)
        (self.remote / "refs/heads/live-server").write_text("f" * 40 + "\n")
        code, said = self.release(fresh=False)
        self.assertEqual(code, 1, said)
        self.assertIn("ffffffffff, which this checkout cannot see", said)
        self.assertNotEqual(promote_live.remote_head("live-app"), merge)

    def test_checks_a_newer_merge_cancelled_are_not_a_red_main(self):
        """GitHub ends the gate job of a cancelled run as a failure."""
        old = self.merged()
        runs = self.github.check(old, "push", "main", status="completed")
        self.github.jobs[runs[0]["id"]][0]["conclusion"] = "failure"
        self.squash(self.pull(2, {"backend/apps/b.py": "2\n"}))
        self.checkout(old)
        said = []
        with self.assertRaises(promote_live.Refused) as refused:
            promote_live.wait_for_checks(old, 60, say=said.append)
        self.assertIn("still not done", str(refused.exception))
        self.assertEqual(promote_live.remote_head("live-server"), self.first)

    def test_it_asks_again_when_main_was_still_checking_what_is_live(self):
        mine = [r for r in self.github.runs if r["path"] in FILES]
        mine[0].update(status="in_progress", conclusion=None)
        old = self.github.check(self.first, "push", "main")  # keeps main's newest green
        for run in old:
            run["head_sha"] = "0" * 40
        self.at[100] = lambda: mine[0].update(status="completed", conclusion="success")
        merge = self.merged()
        code, said = self.release()
        self.assertEqual(code, 0, said)
        self.assertIn("not open yet", said)
        self.assertTrue(100 <= self.now < 300, self.now)
        self.assertEqual(promote_live.remote_head("live-server"), merge)

    def test_whatever_github_answers_wrongly_means_waiting(self):
        self.merged()
        ended = {"status": "completed", "conclusion": "success"}  # and nothing else
        for part in (
            "deployed-check.yml/runs",
            "backend-tests.yml/runs",
            "actions/runs?",
            "/jobs",
            "/pulls?",
            "pulls?state",
            "/events",
        ):
            for answer in (
                (500, None),
                (403, {}),
                (200, []),
                (200, {}),
                (200, [{}]),
                (200, None),
                (200, "x"),
                (200, {"workflow_runs": [{}]}),
                (200, {"workflow_runs": [ended]}),
            ):
                if part in ("/events",) and answer[1] == []:
                    continue  # no events is a real answer
                with self.subTest(part, answer=answer):
                    self.answers = {part: answer}
                    self.now = 0.0
                    code, said = self.release()
                    self.assertEqual(code, 1, said)
                    self.assertEqual(
                        promote_live.remote_head("live-server"), self.first
                    )

    def test_a_refusal_is_a_refusal_whatever_it_says(self):
        self.merged()
        for part in (
            "deployed-check.yml/runs",
            "/pulls?",
            "pulls?state",
            "/jobs",
            "/events",
        ):
            with self.subTest(part):
                self.refused, self.refused_part, self.now = 403, part, 0.0
                code, said = self.release()
                self.assertEqual(code, 1, said)
                self.assertIn("GitHub answered 403", said)

    def test_each_live_branch_is_asked_about_as_itself(self):
        name = "backend/apps/core/migrations/0099_x.py"
        moved = self.squash(self.pull(5, {name: "1\n"}))
        self.go_live(moved, "app")
        self.github.check(moved, "push", "main")
        self.github.live_check(moved)
        self.merged()
        code, said = self.release()  # the server still waits for that migration
        self.assertEqual(code, 1)
        self.assertIn("carries a migration", said)
        self.go_live(moved, "server")
        later = self.squash(self.pull(6, {"frontend/lib/a.dart": "3\n"}))
        self.go_live(later, "app")
        self.github.live_check(later)
        self.squash(self.pull(7, {"backend/apps/a.py": "7\n"}))
        self.now = 0.0
        code, said = self.release()  # main never finished checking what the app serves
        self.assertEqual(code, 1)
        self.assertIn("main has not finished checking what is live", said)

    def test_it_names_what_went_live_before_it_unproven(self):
        bad = self.squash(self.pull(1, {"backend/apps/a.py": "broken\n"}))
        self.go_live(bad, "server")
        self.github.live_check(bad, "cancelled")
        self.squash(self.pull(2, {"backend/apps/b.py": "2\n"}))
        _, said = self.release("--skip-waits")
        self.assertIn("carries 1 change(s)", said)
        self.assertRegex(said, r"(?s)look at these too:\n  \w+ feat: change 1 \(#1\)")
        self.assertIn("just revert-release 2`", said)

    def test_a_release_that_stops_half_way_has_said_what_it_carried(self):
        self.squash(
            self.pull(1, {"backend/apps/a.py": "2\n", "frontend/lib/a.dart": "2\n"})
        )
        self.dead = True
        code, said = self.release("--health-wait", "60")
        self.assertEqual(code, 1, said)
        self.assertNotEqual(promote_live.remote_head("live-server"), self.first)
        self.assertIn("just revert-release 1", self.output.read_text())

    def test_a_push_that_is_refused_says_nothing_went_live(self):
        self.merged()
        hook = self.remote / "hooks" / "pre-receive"
        hook.parent.mkdir(exist_ok=True)
        hook.write_text("#!/bin/sh\nexit 1\n")
        hook.chmod(0o755)
        code, said = self.release()
        self.assertEqual(code, 1, said)
        self.assertEqual(promote_live.remote_head("live-server"), self.first)
        self.assertNotIn("This release carries", said)
        self.assertFalse(self.output.exists())

    def test_it_says_what_it_carries_and_how_to_undo_it(self):
        self.squash(self.pull(1, {"docs/a.md": "1\n"}))
        self.squash(self.pull(2, {"backend/apps/a.py": "2\n"}))
        self.squash(self.pull(3, {"frontend/lib/a.dart": "2\n"}))
        code, said = self.release("--no-short-way", "--skip-waits")
        self.assertEqual(code, 0, said)
        written = self.output.read_text()
        for text in (said, written):
            self.assertIn("carries 2 change(s)", text)
            self.assertIn("feat: change 2 (#2)", text)
            self.assertNotIn("change 1", text)
            self.assertIn("just revert-release 2 3", text)
        self.assertRegex(written, r"(?s)carries<<(END_\w+)\n.*\n\1\n")


class TheBuildAMigrationIsTriedAgainst(ReleaseRepo):
    """previous_build_check.sh stops at "nothing to do" or lists what it would try."""

    def setUp(self):
        super().setUp()
        for name in ("previous_build_check.sh", "change_base.py"):
            (self.root / "tool").mkdir(exist_ok=True)
            shutil.copy2(REPO / "tool" / name, self.root / "tool" / name)
        self.sh("switch", "-q", "--detach", "origin/main")
        self.base = self.commit("the tools")
        self.sh("push", "-q", "origin", "HEAD:main")
        self.sh("fetch", "-q", "origin")

    def check(self) -> str:
        done = subprocess.run(
            [str(self.root / "tool/previous_build_check.sh")],
            cwd=self.root,
            capture_output=True,
            text=True,
            env={**os.environ, "GITHUB_BASE_REF": "", "PATH": os.environ["PATH"]},
        )
        return done.stdout + done.stderr

    def test_it_is_what_serves_when_that_is_behind_main(self):
        with mock.patch.dict(
            os.environ, {"GIT_COMMITTER_DATE": "2030-01-01T00:00:00Z"}
        ):
            self.squash(self.pull(1, {"backend/apps/core/migrations/0098_a.py": "1\n"}))
            self.pull(2, {"backend/apps/a.py": "2\n"})
        said = self.check()
        self.assertIn("0098_a.py", said, "a migration that has not gone live is missed")
        with mock.patch.dict(
            os.environ, {"GIT_COMMITTER_DATE": "2030-01-01T00:00:00Z"}
        ):
            self.go_live(self.main())
        self.assertIn("nothing to do", self.check())


if __name__ == "__main__":
    unittest.main()
