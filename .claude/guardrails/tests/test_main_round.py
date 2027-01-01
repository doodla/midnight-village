"""Main skips its checks of a merge only on a clear yes (tool/main_round.py), the same answer
the release gets: each doubt has a deliberate break here and must end in a full round.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import http.client
import io
import json
import os
import sys
import unittest
from collections.abc import Callable
from datetime import UTC, datetime
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import live_proof
import main_red
import main_round
from github_checks import ACTIONS_APP
from release_repo import NAME, ReleaseRepo, promote_live

FILE_OF = {
    "Backend Tests": "backend-tests.yml",
    "Flutter Tests": "flutter-tests.yml",
    "PR Description": "pr-description.yml",
    "Deployed Check": "deployed-check.yml",
}
GREEN = {
    "id": 1,
    "html_url": "https://github.test/1",
    "conclusion": "success",
    "status": "completed",
    "event": "push",
    "run_attempt": 1,
    "head_branch": "main",
}


class ARound(ReleaseRepo):
    def setUp(self):
        super().setUp()
        self.out, self.summary = (Path(self.tmp.name, n) for n in ("out", "summary"))
        env = {
            "GITHUB_REPOSITORY": NAME,
            "GITHUB_OUTPUT": str(self.out),
            "GITHUB_STEP_SUMMARY": str(self.summary),
        }
        self.enterContext(mock.patch.dict(os.environ, env))
        self.enterContext(
            mock.patch.object(
                promote_live, "ask_github", lambda path: (200, self.github(path))
            )
        )
        self.enterContext(mock.patch.object(promote_live, "FLOOR", self.first))

    def ask(self, commit: str) -> tuple[bool, str]:
        """(skipped, why), as the first job hands it on and says it."""
        self.checkout(commit)
        for file in (self.out, self.summary):
            file.write_text("")
        with contextlib.redirect_stdout(io.StringIO()):
            main_round.main({**os.environ, "GITHUB_SHA": commit})
        said, why = self.out.read_text(), self.summary.read_text()
        self.assertIn(said, ("proved=true\n", "proved=false\n"))
        self.assertTrue(why.startswith(("The full", "Proved")[said == "proved=true\n"]))
        return said == "proved=true\n", why

    def release_says(self, commit: str) -> bool | None:
        self.checkout(commit)
        plans = {side: promote_live.plan(side, commit) for side in promote_live.SIDES}
        return promote_live.short_way(commit, plans, say=lambda _: None)

    def skipped(self, commit: str) -> str:
        yes, why = self.ask(commit)
        self.assertTrue(yes, why)
        return why

    def full(self, commit: str, says: str) -> None:
        yes, why = self.ask(commit)
        self.assertFalse(yes, why)
        self.assertIn(says, why)

    def closed(self, commit: str, says: str) -> None:
        """The round is full because the short way live is closed."""
        self.full(commit, says)
        self.assertIsNot(self.release_says(commit), True)

    def one(self, number=1, files=None) -> str:
        files = files or {"backend/apps/a.py": f"{number + 1}\n"}
        return self.squash(self.pull(number, files))

    def live(self, number: int) -> str:
        """A merge whose round was skipped, and that went live."""
        merge = self.one(number)
        self.skipped(merge)
        self.github.skipped_round(merge)
        self.go_live(merge)
        return merge

    def ran(self, branch: str) -> list[dict]:
        return [r for r in self.github.runs if r["head_branch"] == branch]


class ExactlyTheseFiles(ARound):
    def test_the_round_is_skipped_and_names_the_runs_that_proved_it(self):
        why = self.skipped(self.one())
        for run in self.ran("b1"):
            self.assertIn(run["html_url"], why)

    def test_a_joined_branch_proves_it_too(self):
        old = self.main()
        self.live(1)
        merge = self.squash(self.pull(2, {"frontend/lib/b.dart": "1\n"}, on=old))
        self.full(merge, "without all of main")
        self.sh("push", "-q", "origin", f"{merge}:refs/heads/release/1-2")
        self.github.check(merge, "push", "release/1-2")
        self.assertIn("release/1-2", self.skipped(merge))

    def test_the_whole_tree_counts_whatever_the_file(self):
        """No list of files that matter: a workflow, a note, a file nobody has heard of."""
        for name in (".github/workflows/flutter-tests.yml", "docs/a.md", "x/y.zzz"):
            with self.subTest(name):
                self.setUp()
                pull = self.pull(1, {"backend/apps/a.py": "2\n"})
                self.sh("switch", "-q", "--detach", "origin/main")
                there = self.root / name
                more = there.read_text() if there.exists() else ""
                self.write({"backend/apps/a.py": "2\n", name: f"{more}# one byte\n"})
                merge = self.commit("feat: change 1 (#1)")
                self.sh("push", "-q", "origin", "HEAD:main")
                pull.update(state="closed", merged_at="now", merge_commit_sha=merge)
                with mock.patch.object(live_proof, "protects", lambda name: False):
                    self.closed(merge, "not the merged tree")

    def test_a_head_like_main_whose_checked_merge_was_not(self):
        """GitHub checks a pull request merged with main at that moment. This one's head has
        main's files after the merge, but its checks ran beside a file since taken out."""
        old = self.main()
        self.one(1, {"backend/apps/b.py": "1\n"})
        pull = self.pull(2, {"backend/apps/a.py": "2\n"}, on=old)
        self.one(3, {"backend/apps/b.py": None})
        merge = self.squash(pull)
        head = pull["head"]["sha"]
        self.assertEqual(
            *(self.sh("rev-parse", f"{c}^{{tree}}") for c in (head, merge))
        )
        self.closed(merge, "without all of main")


class AMissingOrDoubtfulCheck(ARound):
    def test_missing_skipped_failed_or_cut_off(self):
        merge = self.one()
        for run in self.ran("b1"):
            job = self.github.jobs[run["id"]].pop(0)
            others = self.github.jobs[run["id"]]
            self.closed(merge, job["name"] if others else "GitHub lists no job")
            for ended in ("failure", "skipped", "neutral", "cancelled", None):
                self.github.jobs[run["id"]].append({**job, "conclusion": ended})
                self.closed(merge, job["name"])
                self.github.jobs[run["id"]].pop()
            self.github.jobs[run["id"]].append(job)
        self.skipped(merge)

    def test_a_second_attempt_another_commit_or_somebody_elses_run(self):
        merge = self.one()
        run = self.ran("b1")[1]
        for change, says in (
            ({"run_attempt": 2}, "second attempt"),
            ({"conclusion": "cancelled"}, "ended cancelled"),
            ({"head_sha": self.first}, "has no run"),
            ({"head_repository": {"full_name": "x/fork"}}, "has no run"),
        ):
            with self.subTest(change), mock.patch.dict(run, change):
                self.closed(merge, says)
        self.skipped(merge)

    def test_an_answer_that_cannot_be_read(self):
        merge = self.one()
        for answer in (None, 3, [{}], [{"title": None}], [{"title": "x"}] * 100):
            self.github.issues = answer
            self.full(merge, "GitHub")


class TheShortWayIsClosed(ARound):
    """One question, one answer: what the release would wait for is really checked."""

    def test_what_checks_or_builds_the_game_changed(self):
        self.closed(self.one(1, {"tool/x.toml": "1\n"}), "tool/x.toml")
        self.closed(self.one(2), "tool/x.toml")  # still, until a full round

    def test_a_migration(self):
        merge = self.one(1, {"backend/apps/onuw/migrations/0002_x.py": "1\n"})
        self.closed(merge, "migration")

    def test_the_live_try_failed_or_is_too_long_ago(self):
        merge = self.one()
        (tried,) = (r for r in self.github.runs if r["name"] == "deployed-check.yml")
        with mock.patch.dict(tried, conclusion="failure"):
            self.closed(merge, "has not passed its live check")
        self.live(2)
        with mock.patch.object(live_proof, "AT_MOST", 1):
            self.closed(self.one(3), "has not passed its live check")
        self.skipped(self.main())

    def test_what_is_live_is_not_checked_yet(self):
        merge = self.one()
        self.go_live(merge)
        self.closed(self.one(2), "main has not finished checking what is live")

    def test_a_newer_merge_is_there(self):
        merge = self.one()
        self.one(2)
        self.closed(merge, "a newer merge")


class AfterASkippedRound(ARound):
    def test_the_next_is_skipped_while_the_proof_of_what_is_live_holds(self):
        self.live(1)
        merge = self.one(2)
        self.skipped(merge)
        self.assertIs(self.release_says(merge), True)
        with mock.patch.dict(self.ran("b1")[0], conclusion="failure"):
            self.closed(merge, "main has not finished checking what is live")

    def test_a_round_skipped_in_part_waits_for_the_rest(self):
        merge = self.one(1)
        runs = self.github.skipped_round(merge)
        self.go_live(merge)
        newer = self.one(2)
        for change, answer in (
            ({"status": "in_progress", "conclusion": None}, None),
            ({"conclusion": "failure"}, False),
        ):
            with mock.patch.dict(runs[1], change):
                self.full(newer, "")
                self.assertIs(self.release_says(newer), answer)
        self.skipped(newer)

    def test_the_release_was_quicker_than_the_question(self):
        merge = self.one()
        for sides in (("server",), ("server", "app")):
            self.go_live(merge, *sides)
            self.skipped(merge)
        for run in self.github.runs:
            if run["head_sha"] == self.first:
                run["conclusion"] = "cancelled"
        self.full(merge, "")


class ASkippedRoundIsNoPass(ARound):
    def test_it_is_told_by_the_jobs_that_check_whatever_the_first_one_says(self):
        first, real = f"Backend {live_proof.FIRST_JOB}", "Backend Checks"
        for ended, others, told in (
            ("success", ["skipped", "skipped"], True),
            ("success", ["skipped", "success"], False),
            ("success", ["skipped", "failure"], False),
            ("success", ["skipped", None], False),
            ("failure", ["success", "success"], False),
            ("skipped", ["success", "success"], False),
            ("skipped", ["skipped", "skipped"], True),
            ("failure", ["skipped", "skipped"], True),  # it said yes, and then broke
        ):
            with self.subTest(ended, others=others):
                jobs: list[dict] = [{"name": first, "conclusion": ended}]
                jobs += [{"name": real, "conclusion": other} for other in others]
                self.assertIs(live_proof.skipped(jobs), told)
        for jobs in ([], [{"name": first, "conclusion": "success"}]):
            with self.assertRaises(live_proof.Doubt):
                live_proof.skipped(jobs)

    def proof(self) -> live_proof.Proof:
        return live_proof.Proof(promote_live.git, self.github, NAME, self.required)

    def test_a_red_round_is_not_closed_by_a_skipped_one_whose_first_job_broke(self):
        """GitHub calls that run a success too: the first job's own trouble is let pass."""
        for number, name in enumerate(main_red.ROUNDS):
            with self.subTest(name):
                self.setUp()
                self.github.check(self.one(1), "push", "main")[number].update(
                    conclusion="failure"
                )
                newer = self.one(2)
                skip = self.github.skipped_round(newer)[number]
                self.github.jobs[skip["id"]][0]["conclusion"] = "failure"
                issue = ["open"]
                self.watch(issue, skip, name)
                self.assertEqual(issue, ["open"])
                self.checkout()
                with self.assertRaisesRegex(live_proof.Doubt, "main is red"):
                    self.proof().main_is_not_red(newer)

    def test_a_round_github_lists_no_job_of_is_a_doubt_and_not_remembered(self):
        merge = self.one()
        skip = self.github.skipped_round(merge)[1]
        kept, self.github.jobs[skip["id"]] = self.github.jobs[skip["id"]], []
        issue, proof = ["open"], self.proof()
        self.checkout()
        self.watch(issue, skip, "Flutter Tests")
        self.assertEqual(issue, ["open"])
        with self.assertRaises(live_proof.Doubt):
            proof.main_is_not_red(merge)
        self.github.jobs[skip["id"]] = kept
        proof.main_is_not_red(merge)
        self.watch(issue, skip, "Flutter Tests")
        self.assertEqual(issue, [])

    def test_only_what_an_ended_attempt_said_is_remembered(self):
        merge = self.one()
        run = self.github.check(merge, "push", "main")[1]
        proof, right = self.proof(), self.github.jobs[run["id"]]
        now = [{**right[0], "conclusion": None}]
        for change, jobs in (
            ({"status": "in_progress"}, right),  # more of them may come
            ({"status": "completed"}, now),
            ({"run_attempt": 1}, right),
            ({"run_attempt": 2}, now),
        ):
            run.update(change)
            self.github.jobs[run["id"]] = jobs
            self.assertEqual(proof.jobs_of(run), jobs, change)

    def nothing_listed(self, workflow: str):
        """GitHub answers with an empty list for this one workflow."""
        return mock.patch.dict(FILE_OF, {workflow: "none"})

    def test_an_empty_list_of_runs_closes_no_issue(self):
        rounds = self.github.check(self.one(), "push", "main")
        for number, name in enumerate(main_red.ROUNDS):
            issue = ["open"]
            with self.subTest(name), self.nothing_listed(name):
                self.watch(issue, rounds[1 - number], main_red.ROUNDS[1 - number])
                self.assertEqual(issue, ["open"])
            self.watch(issue, rounds[number], name)
            self.assertEqual(issue, [], "its next run asks again")

    def test_a_cancelled_release_is_told_when_github_lists_none(self):
        cut = self.github.live_check(self.one(), "cancelled", tried="skipped")
        issue: list[str] = []
        with self.nothing_listed(main_red.LIVE):
            self.watch(issue, cut, main_red.LIVE)
        self.assertEqual(issue, ["open"])

    def test_a_cancelled_release_is_closed_by_itself_run_again_or_the_next_merge(self):
        """As the issue says: a new run by hand is no answer, it may have skipped its waits."""
        for event in ("push", "workflow_dispatch"):
            for way in ("again", "merge"):
                with self.subTest(event, way=way):
                    self.setUp()
                    merge = self.one(1)
                    self.github.check(merge, "push", "main")
                    cut = self.github.live_check(merge, "cancelled", tried="skipped")
                    cut.update(event=event)
                    issue: list[str] = []
                    self.watch(issue, cut, main_red.LIVE)
                    fresh = self.github.live_check(merge)
                    fresh.update(event="workflow_dispatch")
                    self.watch(issue, fresh, main_red.LIVE)
                    self.assertEqual(issue, ["open"])
                    if way == "again":
                        cut.update(conclusion="success", run_attempt=2)
                    else:
                        cut = self.github.live_check(self.one(2), tried="skipped")
                    self.watch(issue, cut, main_red.LIVE)
                    self.assertEqual(issue, [])

    def test_a_green_round_under_24_skipped_ones_still_closes_the_issue(self):
        """As many as main skips before a round runs in full."""
        merge = self.one()
        for _ in range(live_proof.ROUND_DUE_AFTER - 1):
            skip = self.github.skipped_round(merge)[1]
        issue = ["open"]
        self.watch(issue, skip, "Flutter Tests")
        self.assertEqual(issue, [])

    def test_beside_a_release_that_stepped_aside_the_newest_of_each_decides(self):
        """Both end green and prove nothing: the issue neither closes on them nor stays."""
        older = self.one(1)
        red = self.github.check(older, "push", "main")[1]
        red.update(conclusion="failure")
        issue: list[str] = []
        self.watch(issue, red, "Flutter Tests")
        refused = self.github.live_check(older, "failure", tried="skipped")
        self.watch(issue, refused, main_red.LIVE)
        middle, newest = self.one(2), self.one(3)
        rounds = self.github.skipped_round(middle)
        aside = self.github.live_check(middle, tried="skipped")
        rounds += self.github.skipped_round(newest)
        last = self.github.live_check(newest, None, tried=None)
        last.update(status="pending")
        for run in (*rounds, aside):
            self.watch(issue, run, "Flutter Tests" if run in rounds else main_red.LIVE)
            self.assertEqual(issue, ["open"], run["name"])
        last.update(status="completed", conclusion="success")
        self.watch(issue, last, main_red.LIVE)
        self.assertEqual(issue, ["open"], "the red round is the newest that ran")
        last.update(status="in_progress", conclusion=None, run_attempt=2)
        full = self.github.check(newest, "push", "main")[1]
        self.watch(issue, full, "Flutter Tests")
        self.assertEqual(issue, ["open"], "the newest release has not ended")
        last.update(status="completed", conclusion="cancelled")
        self.watch(issue, last, main_red.LIVE)
        self.watch(issue, aside, main_red.LIVE)
        self.assertEqual(issue, ["open"], "nobody released what it carried")
        last.update(conclusion="success", run_attempt=3)
        self.watch(issue, last, main_red.LIVE)
        self.assertEqual(issue, [])

    def test_only_main_skips_a_round_a_pull_request_that_did_proves_nothing(self):
        merge = self.one()
        for run in self.ran("b1")[:2]:
            kept = self.github.jobs[run["id"]]
            self.github.skip(run)
            self.closed(merge, "skipped")
            self.github.jobs[run["id"]] = kept
        self.skipped(merge)

    def test_what_checks_the_game_is_compared_since_the_oldest_full_round(self):
        """Not since what is live, a round of one workflow, or a run by hand."""
        changed = self.one(1, {"tool/x.toml": "1\n"})
        self.github.skipped_round(changed)
        self.go_live(changed)
        merge = self.one(2)
        self.closed(merge, "tool/x.toml")
        kept = list(self.github.runs)
        for name, change in (
            ("backend-tests.yml", {}),
            ("flutter-tests.yml", {}),
            ("", {"event": "workflow_dispatch"}),
            ("", {"head_repository": {"full_name": "x/copy"}}),
        ):
            with self.subTest(name, change=change):
                real = self.github.check(changed, "push", "main")
                for run in real:
                    run.update(change)
                self.github.runs[:] = kept + [r for r in real if name in r["name"]]
                self.closed(merge, "tool/x.toml")
                self.github.runs[:] = kept
        self.github.check(changed, "push", "main")
        self.skipped(merge)

    def test_main_is_red_by_the_newest_round_that_ran(self):
        """One merge's Flutter round still ran when the next was proved and skipped; then it
        ended red, and after it the passes of the next one arrive."""
        older = self.one(1)
        red = self.github.check(older, "push", "main")[1]
        red.update(status="in_progress", conclusion=None)
        newer = self.one(2)
        _, skip, _ = self.github.skipped_round(newer)
        live = self.github.live_check(newer)
        red.update(status="completed", conclusion="failure")
        issue: list[str] = []
        for run, name in ((red, "Flutter Tests"), (live, main_red.LIVE)):
            self.watch(issue, run, name)
            self.assertEqual(issue, ["open"], name)
        self.watch(issue, skip, "Flutter Tests")
        self.assertEqual(issue, ["open"])
        proof = live_proof.Proof(promote_live.git, self.github, NAME, self.required)
        self.checkout()
        with self.assertRaisesRegex(live_proof.Doubt, "main is red"):
            proof.main_is_not_red(newer)
        full = self.github.check(newer, "push", "main")[1]
        proof = live_proof.Proof(promote_live.git, self.github, NAME, self.required)
        proof.main_is_not_red(newer)
        self.watch(issue, full, "Flutter Tests")
        self.assertEqual(issue, [])

    def test_a_page_of_skipped_rounds_closes_no_issue(self):
        merge = self.one()
        runs = [r for r in self.github.runs if r["name"] == "flutter-tests.yml"]
        for run in runs:
            self.github.runs.remove(run)
        skip = self.github.skipped_round(merge)[1]
        issue = ["open"]
        self.watch(issue, skip, "Flutter Tests")
        self.assertEqual(issue, ["open"])

    def watch(self, issue: list[str], run: dict, workflow: str) -> None:
        """What the watcher does with `issue` when `run` ends."""

        def gh(*args: str) -> str:
            match args[:2]:
                case ("issue", "list"):
                    return json.dumps(
                        [{"number": 7, "title": main_red.TITLE}] * len(issue)
                    )
                case ("issue", "create"):
                    issue.append("open")
                case ("issue", "close"):
                    issue.clear()
                case ("run", "list"):
                    file = FILE_OF.get(args[args.index("--workflow") + 1])
                    rows = [r for r in self.github.runs if r["name"] == file]
                    if not rows and file != "none":  # one these tests are not about
                        rows = [GREEN]
                    return json.dumps(
                        [
                            {
                                "databaseId": r["id"],
                                "url": r["html_url"],
                                "conclusion": r["conclusion"] or "",
                                "status": r["status"],
                                "event": r["event"],
                                "attempt": r["run_attempt"],
                            }
                            for r in reversed(rows)
                            if r["head_branch"] == "main"
                        ][: int(args[args.index("--limit") + 1])]
                    )
                case ("run", "view"):
                    return json.dumps({"jobs": self.github.jobs[int(args[2])]})
            return ""

        told = {
            "RUN_CONCLUSION": run["conclusion"],
            "RUN_WORKFLOW": workflow,
            "RUN_URL": run["html_url"],
            "RUN_SHA": run["head_sha"],
        }
        self.checkout(run["head_sha"])
        with (
            mock.patch.object(main_red, "gh", gh),
            mock.patch.dict(os.environ, told),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            main_red.main()


class AFullRoundNowAndThen(ARound):
    def test_after_25_changes(self):
        self.assertEqual(live_proof.ROUND_DUE_AFTER, 25)
        self.assertLess(live_proof.ROUND_DUE_AFTER, live_proof.LOOK_BACK)
        with mock.patch.object(live_proof, "ROUND_DUE_AFTER", 3):  # 25 here take 7 s
            for number in (1, 2):
                self.live(number)
            merge = self.one(3)
            self.closed(merge, "no full round")
            self.github.check(merge, "push", "main")  # it ran: the count starts again
            self.skipped(self.one(4))

    def test_after_a_day(self):
        merge = self.one()
        self.day = datetime(2026, 1, 1, 23, 59, tzinfo=UTC)
        self.skipped(merge)
        self.day = datetime(2026, 1, 2, 0, 1, tzinfo=UTC)
        self.closed(merge, "over a day old")

    def test_while_main_is_red(self):
        merge = self.one()
        self.github.issues = [{"title": "something else"}]
        self.skipped(merge)
        self.github.issues = [{"title": f"{main_red.TITLE}: Deployed Check"}]
        self.full(merge, 'the issue "main is red" is open')

    def test_a_red_round_under_a_skipped_one_is_not_forgotten(self):
        self.github.check(self.one(1), "push", "main", conclusion="failure")
        newer = self.one(2)
        self.github.skipped_round(newer)
        self.go_live(newer)
        merge = self.one(3)
        self.closed(merge, "main is red")


class TheReleaseWaitsForRealChecks(ARound):
    """Only when the two answers differ: the round was skipped, then the short way closed."""

    def wait(
        self,
        commit: str,
        *answers: bool | None,
        after: dict[int, Callable[[], object]] | None = None,
    ) -> int:
        """How often it asked before it let the release go; `after`: {second: what happens}."""
        left, now = list(answers), [0]

        def rows(_: str) -> list[dict]:
            return [
                {
                    "id": run["id"],
                    "name": job["name"],
                    "status": run["status"],
                    "conclusion": job["conclusion"],
                    "app": {"slug": ACTIONS_APP},
                }
                for run in self.github.runs
                if run["head_sha"] == commit
                for job in self.github.jobs[run["id"]]
            ]

        def sleep(seconds: int) -> None:
            now[0] += seconds
            (after or {}).get(now[0], lambda: None)()

        with (
            mock.patch.object(promote_live, "check_runs", rows),
            mock.patch.object(promote_live, "sleep", sleep),
            mock.patch.object(promote_live, "clock", lambda: now[0]),
        ):
            ask = (lambda: left.pop(0)) if answers else None
            promote_live.wait_for_checks(commit, 300, lambda _: None, ask)
        return len(answers) - len(left)

    def test_a_skipped_check_is_never_a_pass(self):
        merge = self.one()
        self.github.skipped_round(merge)
        for answers in ((), (False,) * 4, (None, *(False,) * 4)):
            with self.subTest(answers), self.assertRaises(promote_live.Refused) as no:
                self.wait(merge, *answers)
            for word in (
                "could not be confirmed now: ",
                '"Backend Tests"',
                '"Flutter Tests"',
                '"Re-run all jobs"',
                '"Deployed Check"',
            ):
                self.assertIn(word, str(no.exception))
        self.assertEqual(self.wait(merge, None, True), 2)
        self.github.check(merge, "push", "main", run_attempt=2)  # run again, in full
        self.assertEqual(self.wait(merge), 0)

    def test_a_lost_answer_or_three_refuse_no_release(self):
        merge = self.one()
        round_ = self.github.skipped_round(merge)
        self.assertEqual(self.wait(merge, False, True), 2)
        self.assertEqual(self.wait(merge, False, False, False, True), 4)
        # the doubt came first, and only then main's round was seen skipped
        for run in round_:
            run["status"] = "in_progress"
        done: dict[int, Callable[[], object]] = {
            60: lambda: [run.update(status="completed") for run in round_]
        }
        self.assertEqual(self.wait(merge, False, True, after=done), 2)

    def test_a_failed_check_among_skipped_ones_is_a_red_main(self):
        merge = self.one()
        round_ = self.github.skipped_round(merge)[1]
        self.github.jobs[round_["id"]] = [
            {"name": name, "conclusion": "skipped"} for name in self.required
        ]
        self.github.jobs[round_["id"]][0]["conclusion"] = "failure"
        with self.assertRaisesRegex(promote_live.Refused, "main is red"):
            self.wait(merge)

    def test_a_check_that_really_failed_is_not_asked_about_again(self):
        merge = self.one()
        self.github.check(merge, "push", "main", conclusion="failure")
        for run in self.ran("main"):
            if run["head_sha"] == merge:
                self.github.jobs[run["id"]][0]["conclusion"] = "failure"
        with self.assertRaisesRegex(promote_live.Refused, "main is red"):
            self.wait(merge, False, True)


class RedOnFilesThatHadPassed(ARound):
    def first_line(self, commit: str, workflow="Flutter Tests", number=0) -> str:
        said: list[tuple] = []
        found = [{"number": number, "title": main_red.TITLE}] if number else []
        told = {
            "RUN_CONCLUSION": "failure",
            "RUN_WORKFLOW": workflow,
            "RUN_URL": "https://red",
            "RUN_SHA": commit,
        }
        self.checkout(commit)
        with (
            mock.patch.object(
                main_red, "gh", lambda *a: said.append(a) or json.dumps(found)
            ),
            mock.patch.dict(os.environ, told),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            main_red.main()
        self.assertIn("comment" if number else "create", said[-1])
        return said[-1][said[-1].index("--body") + 1].splitlines()[0]

    def test_the_first_line_says_where_they_passed_and_where_they_failed(self):
        merge = self.one()
        for number in (0, 7):  # a new issue, or a line to the open one
            line = self.first_line(merge, number=number)
            self.assertRegex(line, r"passed in .*, failed here: https://red")
            for run in self.ran("b1"):
                self.assertIn(run["html_url"], line)

    def test_nothing_that_goes_wrong_there_keeps_the_issue_from_opening(self):
        merge = self.one()
        for trouble in (http.client.IncompleteRead(b""), RecursionError(), OSError()):
            with (
                self.subTest(trouble),
                mock.patch.object(promote_live, "ask_github", side_effect=trouble),
            ):
                self.assertIn("failed on main", self.first_line(merge))

    def test_nothing_of_it_for_files_never_checked_or_another_workflow(self):
        merge = self.one()
        self.assertNotIn("passed", self.first_line(merge, "PR Description"))
        self.ran("b1")[0]["run_attempt"] = 2
        self.assertNotIn("passed", self.first_line(merge))


if __name__ == "__main__":
    unittest.main()
