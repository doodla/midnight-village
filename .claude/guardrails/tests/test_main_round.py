"""Main skips its checks of a merge only on a clear yes (tool/main_round.py), the same answer
the release gets: each doubt has a deliberate break here and must end in a full round.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import json
import os
import sys
import unittest
from datetime import UTC, datetime
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import live_proof
import main_red
import main_round
from release_repo import NAME, ReleaseRepo, promote_live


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
                with mock.patch.object(live_proof, "PROTECTED", live_proof.MIGRATION):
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
            job = self.github.jobs[run["id"]].pop()
            self.closed(merge, job["name"])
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
        self.closed(self.one(1, {"tool/x.py": "1\n"}), "tool/x.py")
        self.closed(self.one(2), "tool/x.py")  # still, until a full round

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

    def wait(self, commit: str, *answers: bool | None) -> int:
        """How often it asked before it let the release go."""
        rows = [
            {
                "id": run["id"],
                "name": job["name"],
                "status": run["status"],
                "conclusion": job["conclusion"],
                "app": {"slug": promote_live.ACTIONS_APP},
            }
            for run in self.github.runs
            if run["head_sha"] == commit
            for job in self.github.jobs[run["id"]]
        ]
        left, clock = list(answers), iter(range(0, 9000, 30))
        with (
            mock.patch.object(promote_live, "check_runs", lambda _: rows),
            mock.patch.object(promote_live, "sleep", lambda _: None),
            mock.patch.object(promote_live, "clock", lambda: next(clock)),
        ):
            ask = (lambda: left.pop(0)) if answers else None
            promote_live.wait_for_checks(commit, 300, lambda _: None, ask)
        return len(answers) - len(left)

    def test_a_skipped_check_is_never_a_pass(self):
        merge = self.one()
        self.github.skipped_round(merge)
        for answers in ((), (False,), (None, False)):
            with self.subTest(answers), self.assertRaises(promote_live.Refused) as no:
                self.wait(merge, *answers)
            self.assertIn("(skipped)", str(no.exception))
            self.assertIn("run all jobs", str(no.exception))
        self.assertEqual(self.wait(merge, None, True), 2)
        self.github.check(merge, "push", "main", run_attempt=2)  # run again, in full
        self.assertEqual(self.wait(merge), 0)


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

    def test_nothing_of_it_for_files_never_checked_or_another_workflow(self):
        merge = self.one()
        self.assertNotIn("passed", self.first_line(merge, "PR Description"))
        self.ran("b1")[0]["run_attempt"] = 2
        self.assertNotIn("passed", self.first_line(merge))


if __name__ == "__main__":
    unittest.main()
