"""The release job with the proof beside it (tool/promote_live.py, tool/live_proof.py): a
proved merge does not wait, everything else waits as before, a failed check on main still
refuses, and the release says what it carries and how to undo it. Also the build a new
migration is tried against (tool/previous_build_check.sh): the one that really serves.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import itertools
import os
import shutil
import subprocess
import sys
import unittest
from collections.abc import Callable
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
from release_repo import (
    FILES,
    NAME,
    REPO,
    ReleaseRepo,
    live_builds,
    promote_live,
    release_turn,
)


class Release(ReleaseRepo):
    def setUp(self):
        super().setUp()
        self.dead = False
        self.paths: list[str] = []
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
        self.paths.append(path.split("?")[0])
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

    def overtaken_by(self, commit: str) -> dict:
        """This release's own run, and a newer one that waits in line behind it."""
        mine = self.github.live_check(self.first, None, tried=None)
        mine["status"] = "in_progress"
        os.environ["GITHUB_RUN_ID"] = str(mine["id"])  # setUp puts the environment back
        newer = self.github.live_check(commit, None, tried=None)
        newer["status"] = "pending"
        return newer

    def test_an_overtaken_release_moves_nothing_is_no_failure_and_says_who_goes_on(
        self,
    ):
        for proved in (True, False):  # ready to go, or waiting for main's checks
            with self.subTest(proved=proved):
                self.setUp()
                old = self.merged()
                newer = self.overtaken_by(old)
                self.output.write_text("")
                code, said = self.release(*([] if proved else ["--no-short-way"]))
                self.assertEqual((code, self.now), (0, 0.0), said)
                self.assertIn(newer["html_url"], said)
                self.assertEqual(self.output.read_text(), "overtaken=true\n")
                self.assertEqual(promote_live.remote_head("live-server"), self.first)

    def test_a_release_by_hand_without_waits_yields_only_to_a_newer_one_that_ended(
        self,
    ):
        """The gate is broken then, so it waits for nobody; but one that ended may have
        undone what this one carries."""
        merge = self.merged()
        newer = self.overtaken_by(merge)
        newer.update(status="completed", conclusion="success")
        code, said = self.release("--skip-waits")
        self.assertEqual((code, "OVERTAKEN" in said), (0, True), said)
        self.assertEqual(promote_live.remote_head("live-server"), self.first)
        newer.update(status="pending", conclusion=None)
        code, said = self.release("--skip-waits")
        self.assertEqual((code, "OVERTAKEN" in said), (0, False), said)
        self.assertEqual(promote_live.remote_head("live-server"), merge)

    def test_a_release_overtaken_while_it_waits_ends_within_one_look(self):
        old = self.merged()
        newer = self.overtaken_by(old)
        self.github.runs.remove(newer)
        self.at[100] = lambda: self.github.runs.append(newer)
        code, said = self.release("--no-short-way")
        self.assertEqual(code, 0, said)
        self.assertIn("OVERTAKEN", said)
        self.assertTrue(100 <= self.now <= 100 + promote_live.POLL, self.now)

    def test_a_release_that_moved_one_branch_moves_the_other_however_new_the_next_is(
        self,
    ):
        merge = self.merged({"backend/apps/a.py": "2\n", "frontend/lib/a.dart": "2\n"})
        newer = self.overtaken_by(merge)
        self.github.runs.remove(newer)
        real, moved = promote_live.push, []

        def push(plan, head, *rest):
            moved.append(plan.side)
            if newer not in self.github.runs:
                self.github.runs.append(newer)
            return real(plan, head, *rest)

        with mock.patch.object(promote_live, "push", push):
            code, said = self.release()
        self.assertEqual((code, moved), (0, ["server", "app"]), said)
        self.assertEqual(promote_live.remote_head("live-app"), merge)
        self.assertNotIn("overtaken", self.output.read_text())

    def test_a_newer_run_overtakes_while_it_waits_and_once_it_could_have_moved(self):
        merge = self.merged()
        newer = self.overtaken_by(merge)
        for status in ("pending", "queued", "in_progress", "waiting"):
            with self.subTest(status), mock.patch.dict(newer, status=status):
                said = promote_live.overtaken()
                self.assertIn(newer["html_url"], said)
                self.assertIn("not ended yet", said)
        for ended in ("success", "failure", "timed_out"):  # the order is not promised
            with mock.patch.dict(newer, status="completed", conclusion=ended):
                said = promote_live.overtaken()
                self.assertIn(newer["html_url"], said)
                self.assertIn(f"ended: {ended}", said)
                self.assertIn("run that one again", said)
        nothing = ("cancelled", "startup_failure", "action_required", "stale", None)
        for change in (
            *({"status": "completed", "conclusion": ended} for ended in nothing),
            {"id": 0},
            {"head_branch": "somewhere-else"},
            {"path": ".github/workflows/main-red.yml"},
        ):
            with self.subTest(change), mock.patch.dict(newer, change):
                self.assertEqual(promote_live.overtaken(), "")
        for odd in ((502, None), (200, {}), (200, {"workflow_runs": [{}]})):
            with self.subTest(odd):
                self.answers = {"deployed-check.yml/runs": odd}
                self.assertEqual(promote_live.overtaken(), "")
        self.answers = {}
        del os.environ["GITHUB_RUN_ID"]
        self.assertEqual(promote_live.overtaken(), "")

    def runs_of(self, *commits: str) -> list[dict]:
        """One waiting release for each, numbered in this order."""
        runs = [self.github.live_check(c, None, tried=None) for c in commits]
        for run in runs:
            run["status"] = "pending"
        return runs

    def yields_to(self, run: dict) -> list[str]:
        """The link of the run that `run` steps aside for, if any."""
        os.environ["GITHUB_RUN_ID"] = str(run["id"])
        self.checkout(run["head_sha"])
        said = promote_live.overtaken()
        return [r["html_url"] for r in self.github.runs if f"{r['html_url']} " in said]

    def test_it_steps_aside_only_for_a_run_that_holds_its_commit(self):
        """GitHub may number an older merge's run later: that one does not carry this."""
        older = self.merged()
        newest = self.squash(self.pull(2, {"backend/apps/b.py": "2\n"}))
        mine, late = self.runs_of(newest, older)
        self.assertEqual((self.yields_to(mine), self.yields_to(late)), ([], []))
        os.environ["GITHUB_RUN_ID"] = str(mine["id"])
        code, said = self.release()
        self.assertEqual((code, "OVERTAKEN" in said), (0, False), said)
        self.assertEqual(promote_live.remote_head("live-server"), newest)

    def test_it_steps_aside_for_the_newest_and_no_two_wait_for_each_other(self):
        one = self.merged()
        two = self.squash(self.pull(2, {"backend/apps/b.py": "2\n"}))
        three = self.squash(self.pull(3, {"backend/apps/c.py": "2\n"}))
        for order in itertools.permutations((one, two, two, three)):
            self.github.runs = [r for r in self.github.runs if "run_number" not in r]
            runs = self.runs_of(*order)
            on = []
            for place, run in enumerate(runs):
                holds = [
                    later["html_url"]
                    for later in runs[place + 1 :]
                    if (one, two, three).index(later["head_sha"])
                    >= (one, two, three).index(run["head_sha"])
                ]
                self.assertEqual(self.yields_to(run), holds[-1:], order)
                on += [] if holds else [run["head_sha"]]
            self.assertIn(three, on, "nobody releases the newest merge")

    def test_a_run_whose_commit_cannot_be_seen_overtakes_nobody(self):
        merge = self.merged()
        mine, newer = self.runs_of(merge, merge)
        self.assertEqual(self.yields_to(mine), [newer["html_url"]])
        for commit in ("f" * 40, "", None):
            newer["head_sha"] = commit
            self.assertEqual(self.yields_to(mine), [], commit)

    def test_the_first_job_sees_it_from_a_checkout_of_one_commit(self):
        """actions/checkout takes no history there; what is newer is fetched."""
        older = self.merged()
        mid = self.squash(self.pull(2, {"backend/apps/b.py": "2\n"}))
        shallow = Path(self.tmp.name) / "shallow"
        url = self.remote.as_uri()
        self.sh("clone", "-q", "--depth", "1", url, str(shallow), at=self.remote)
        newest = self.squash(self.pull(3, {"backend/apps/c.py": "2\n"}))
        self.enterContext(mock.patch.object(promote_live, "ROOT", shallow))
        for commit, yields in ((older, False), (mid, True), (newest, True)):
            with self.subTest(commit):
                mine, _ = self.runs_of(mid, commit)
                os.environ["GITHUB_RUN_ID"] = str(mine["id"])
                self.assertEqual(bool(promote_live.overtaken()), yields)
                self.github.runs = self.github.runs[:-2]

    def test_a_revert_after_a_cut_between_the_branches_completes_the_move(self):
        both = {"backend/apps/a.py": "2\n", "frontend/lib/a.dart": "2\n"}
        merge = self.merged(both)
        self.github.check(merge, "push", "main")
        self.go_live(merge, "server")  # cut off here: the app's branch did not move
        self.github.live_check(merge, "cancelled", tried="skipped")
        flow = {".github/workflows/deployed-check.yml": "old\n"}
        revert = self.squash(self.pull(2, flow))
        self.github.check(revert, "push", "main")
        code, said = self.release()
        self.assertEqual(code, 0, said)
        heads = [promote_live.remote_head(f"live-{side}") for side in ("server", "app")]
        self.assertEqual(heads, [merge, revert])

    def test_an_older_run_that_starts_after_the_newest_ended_moves_nothing(self):
        """The newest took the older one's change back, so no branch had to move: by the
        commits alone the older one would now put the fault live."""
        fault = self.merged()
        newer = self.overtaken_by(fault)
        before = self.sh("show", f"{self.first}:backend/apps/a.py")
        self.squash(self.pull(2, {"backend/apps/a.py": before + "\n"}))
        newer.update(status="completed", conclusion="success")
        self.checkout(fault)
        code, said = self.release(fresh=False)
        self.assertEqual((code, self.now), (0, 0.0), said)
        self.assertIn("OVERTAKEN: nothing moved here. The newest", said)
        self.assertEqual(promote_live.remote_head("live-server"), self.first)

    def test_the_newest_tells_of_a_build_that_failed_for_an_overtaken_release(self):
        """Also when it moves no branch, or only the other one and is refused for it."""
        failed, built = (
            {
                "id": 1,
                "context": live_builds.WRITTEN_BY[side],
                "creator": {"login": live_builds.VERCEL},
                "state": state,
            }
            for side, state in (("server", "failure"), ("app", "success"))
        )
        for ships, ends in (("docs/a.md", 0), ("frontend/lib/a.dart", 1)):
            with self.subTest(ships):
                self.setUp()
                left = self.merged()
                self.go_live(
                    left, "server"
                )  # moved, then overtaken: nobody read its build
                self.github.check(left, "push", "main")
                self.github.live_check(left, tried="skipped")
                self.squash(self.pull(2, {ships: "2\n"}))
                self.answers = {
                    f"commits/{left}/statuses": (200, [failed]),
                    f"commits/{self.first}/statuses": (200, [built]),
                }
                self.dead = True  # the server goes on serving what it served before
                code, said = self.release("--health-wait", "60")
                told = dict(
                    line.split("=", 1)
                    for line in self.output.read_text().splitlines()
                    if line.startswith(("server=", "app="))
                )
                out = io.StringIO()
                with contextlib.redirect_stdout(out):
                    red = live_builds.main([told["server"], told["app"]])
                self.assertEqual((code, red), (ends, 1), said)
                self.assertEqual("server is not serving" in said, bool(ends), said)
                self.assertIn("FAIL server", out.getvalue())

    def test_a_refused_release_still_says_what_to_read_the_builds_of(self):
        """It may be the newest: a build an overtaken release left unread is then its to tell."""
        left = self.merged()
        self.go_live(left, "server")
        self.squash(self.pull(2, {"frontend/lib/a.dart": "2\n"}))
        code, said = self.release("--no-short-way")
        self.assertEqual(code, 1, said)
        self.assertIn(f"server={left}\napp={self.first}\n", self.output.read_text())

    def test_what_a_refused_newer_run_left_goes_live_with_the_next_release(self):
        older = self.merged()
        newer = self.overtaken_by(older)
        self.squash(self.pull(2, {"backend/apps/b.py": "2\n"}))
        newer.update(status="completed", conclusion="failure")
        self.checkout(older)
        code, said = self.release(fresh=False)
        self.assertEqual(code, 0, said)
        self.assertIn("ended: failure", said)
        last = self.squash(self.pull(3, {"backend/apps/c.py": "3\n"}))
        os.environ["GITHUB_RUN_ID"] = "99999"
        code, said = self.release("--skip-waits")
        self.assertEqual(code, 0, said)
        self.assertEqual(promote_live.remote_head("live-server"), last)
        for number in (1, 2, 3):
            self.assertIn(f"(#{number})", said)

    def test_an_overtaken_release_by_hand_says_to_start_it_again_by_hand(self):
        """The newest inherits a try that was due, not one that a person asked for."""
        self.overtaken_by(self.merged())
        for event, told in (("workflow_dispatch", True), ("push", False)):
            with mock.patch.dict(os.environ, GITHUB_EVENT_NAME=event):
                _, said = self.release()
            self.assertEqual("start it again by hand" in said, told, said)

    def test_the_first_job_says_nothing_moved_only_when_that_is_so(self):
        """With skip_waits the release goes on past a newer one that waits."""
        newer = self.overtaken_by(self.merged())
        for status, ended, aside in (
            ("pending", None, "false"),
            ("completed", "success", "true"),
        ):
            newer.update(status=status, conclusion=ended)
            self.output.write_text("")
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                self.assertEqual(release_turn.main(["--skip-waits"]), 0)
            self.assertEqual(self.output.read_text(), f"overtaken={aside}\n")
            self.assertEqual("OVERTAKEN" in out.getvalue(), aside == "true")

    def test_the_first_job_says_whether_this_release_is_passed_over(self):
        newer = self.overtaken_by(self.merged())
        for here, said in ((True, "true"), (False, "false")):
            if not here:
                self.github.runs.remove(newer)
            self.output.write_text("")
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(release_turn.main([]), 0)
            self.assertEqual(self.output.read_text(), f"overtaken={said}\n")

    def test_the_newest_release_carries_what_the_overtaken_ones_left(self):
        old = self.merged()
        self.overtaken_by(old)
        self.release()
        newest = self.squash(self.pull(2, {"docs/a.md": "2\n"}))  # ships nothing itself
        os.environ["GITHUB_RUN_ID"] = "99999"
        code, said = self.release()
        self.assertEqual(code, 0, said)
        self.assertEqual(promote_live.remote_head("live-server"), newest)
        # what the step after it reads the builds of: both, moved now or before
        self.assertIn(f"server={newest}\napp={self.first}\n", self.output.read_text())

    def test_the_newest_carries_what_a_skipped_round_and_an_overtaken_release_left(
        self,
    ):
        older = self.merged()
        self.github.skipped_round(older)
        newer = self.overtaken_by(older)
        code, said = self.release()
        self.assertEqual((code, "OVERTAKEN" in said), (0, True), said)
        aside = next(r for r in self.github.runs if r["id"] == newer["id"] - 1)
        aside.update(status="completed", conclusion="success")
        self.github.jobs[aside["id"]][1]["conclusion"] = "skipped"
        newest = self.squash(self.pull(2, {"frontend/lib/a.dart": "2\n"}))
        self.github.skipped_round(newest)
        newer.update(head_sha=newest, status="in_progress")
        os.environ["GITHUB_RUN_ID"] = str(newer["id"])
        code, said = self.release()
        self.assertEqual((code, self.now), (0, 0.0), said)
        for side in ("live-server", "live-app"):
            self.assertEqual(promote_live.remote_head(side), newest)
        for number in (1, 2):
            self.assertIn(f"(#{number})", said)

    def test_a_skipped_round_it_cannot_trust_is_refused_with_the_doubt_itself(self):
        """Main can be red under a skipped round: it must not say that it is not."""
        older = self.merged()
        self.github.check(older, "push", "main")[1].update(conclusion="failure")
        newer = self.squash(self.pull(2, {"backend/apps/b.py": "2\n"}))
        self.github.skipped_round(newer)
        code, said = self.release()
        refusal = said.split("REFUSED: ")[1]
        self.assertEqual(code, 1, said)
        self.assertIn(
            f"main is red ({FILES[1]} ended failure on {older[:10]})", refusal
        )
        self.assertNotIn("not red", refusal)
        self.assertIn('the newest "Deployed Check"', refusal)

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
        for run in old:  # GitHub answers about 1,000 requests an hour
            self.assertEqual(self.paths.count(f"actions/runs/{run['id']}/jobs"), 1)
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
        self.assertNotIn("carries", self.output.read_text())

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
