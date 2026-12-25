"""Merging (tool/release.py): up to four approved changes joined, checked once, then
merged in the same order so that main ends as exactly the tree that was checked. What may
not be in a group is refused by the tool, merging refuses whatever moved since, and nobody
cuts off the checks of the merge before.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import os
import sys
import time
import unittest
from datetime import UTC, datetime
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import joined_try
import live_proof
import release
from release_repo import FILES, NAME, ReleaseRepo, promote_live


class Groups(ReleaseRepo):
    def setUp(self):
        super().setUp()
        for name, value in (
            ("github", self.github),
            ("sleep", lambda s: None),
            # an hour after everything a test makes: main's checks had time to begin
            ("clock", lambda: time.time() + 3600),
        ):
            self.addCleanup(setattr, release, name, getattr(release, name))
            setattr(release, name, value)
        self.said: list[str] = []
        self.tried: list[str] = []
        breaks = mock.patch.object(joined_try, "what_breaks", self.quick_checks)
        breaks.start()
        self.addCleanup(breaks.stop)
        self.broken = ""

    def quick_checks(
        self, repo: Path, main: str, merged: str, within: float | None = None
    ) -> str:
        """The gate's place: test_joined_try.py has the real calls."""
        self.assertNotIn(main, ("main", release.MAIN), "a name that can move meanwhile")
        base = release.git("rev-parse", main).stdout.strip()
        itself = release.git("merge-base", base, merged).stdout.strip()
        self.assertEqual(base, itself, "not what the join stands on")
        self.assertNotEqual(release.tree(base), release.tree(merged))
        self.tried.append(merged)
        return self.broken

    def branches(self) -> dict[str, str]:
        lines = self.sh("ls-remote", "origin", "refs/heads/release/*").splitlines()
        return {ref.removeprefix("refs/heads/"): c for c, ref in map(str.split, lines)}

    def refuses(self, says: str, *numbers: str, step=release.start) -> None:
        main = self.main()
        with self.assertRaises((release.Refused, live_proof.Doubt)) as raised:
            step(list(numbers), say=self.said.append)
        self.assertIn(says, str(raised.exception))
        self.assertEqual(self.main(), main, "a refusal merged something")

    def two(self) -> str:
        """#1 and #2 joined and green; the branch."""
        base = self.main()
        self.pull(1, {"backend/apps/a.py": "2\n"}, on=base)
        self.pull(2, {"frontend/lib/a.dart": "2\n"}, on=base)
        release.start(["1", "2"], say=self.said.append)
        ((branch, tip),) = self.branches().items()
        self.github.check(tip, "push", branch)
        return branch

    def test_a_group_is_checked_once_merged_in_order_and_proved(self):
        branch = self.two()
        tip = self.branches()[branch]
        release.finish(["1", "2"], say=self.said.append)
        main = self.main()
        self.sh("fetch", "-q", "origin")
        self.assertEqual(release.tree(main), release.tree(tip))
        subjects = self.sh("log", "--format=%s", f"{self.first}..{main}").splitlines()
        self.assertEqual(subjects, ["feat: change 2 (#2)", "feat: change 1 (#1)"])
        proof = live_proof.Proof(promote_live.git, self.github, NAME, self.required)
        how = proof.prove(main, self.first, self.first, self.first)
        self.assertIn(branch, how)

    def test_a_group_that_breaks_when_joined_names_who_before_github_answers(self):
        self.broken = "BLOCKED: too long\napps/a.py:601: too long, 601 lines"
        with self.assertRaises(release.Refused) as raised:
            self.two()
        said = str(raised.exception)
        self.assertIn("#1 changed backend/apps/a.py", said)
        self.assertNotIn("#2", said)
        self.assertIn("601 lines", said)
        # GitHub judges it all the same: its run was begun first
        self.assertEqual(self.tried, list(self.branches().values()))
        self.assertEqual(self.main(), self.first)

    def test_quick_checks_that_do_not_finish_hold_no_group(self):
        for no in (joined_try.NotJudged("no answer"), OSError("no answer: disk full")):
            with self.subTest(no):
                late = mock.Mock(side_effect=no)
                with mock.patch.object(joined_try, "what_breaks", late):
                    release.try_joined([], [self.first], self.said.append)
                self.assertEqual(late.call_args.args[-1], joined_try.GROUP_LIMIT)
                self.assertIn("no answer", self.said.pop())

    def test_five_or_the_same_twice_is_no_group(self):
        self.refuses("one to 4", "1", "2", "3", "4", "5")
        self.refuses("one to 4", "1", "1")

    def test_one_change_checked_with_all_of_main_merges_at_once(self):
        self.pull(1, {"backend/apps/a.py": "2\n"})
        release.start(["1"], say=self.said.append)
        self.assertEqual(self.branches(), {}, "joined what needs no joining")
        release.finish(["1"], say=self.said.append)
        self.assertNotEqual(self.main(), self.first)
        self.assertNotIn("own checks pass", " ".join(self.said))

    def test_one_change_that_lacks_part_of_main_can_be_joined_or_go_the_normal_way(
        self,
    ):
        old = self.main()
        self.squash(self.pull(8, {"docs/x.md": "1\n"}))
        self.pull(1, {"backend/apps/a.py": "2\n"}, on=old)
        release.start(["1"], say=self.said.append)
        ((branch, tip),) = self.branches().items()
        self.refuses("has no run", "1", step=release.finish)
        runs = self.github.check(tip, "push", branch)
        runs[0]["conclusion"] = "failure"
        self.refuses("ended failure", "1", step=release.finish)
        self.sh("push", "-q", "origin", "--delete", branch)
        release.finish(["1"], say=self.said.append)
        self.assertIn("once main's own checks pass", " ".join(self.said))
        self.assertEqual(self.github.pulls[1]["state"], "closed")

    def test_what_goes_alone_merges_alone_and_only_when_green(self):
        self.pull(1, {"tool/x.toml": "1\n"}, checked=False)
        self.refuses("has no run", "1", step=release.finish)
        self.github.check(self.github.pulls[0]["head"]["sha"], "pull_request", "b1")
        self.refuses("just release --merge 1", "1")
        release.finish(["1"], say=self.said.append)
        self.assertIn("once main's own checks pass", " ".join(self.said))
        self.assertEqual(self.github.pulls[0]["state"], "closed")

    def test_one_change_older_than_main_is_tried_with_it_before_it_merges(self):
        old = self.main()
        self.squash(self.pull(8, {"docs/x.md": "1\n"}))
        self.pull(1, {"tool/x.py": "1\n"}, on=old)
        self.broken = "reachOf isn't defined"
        self.refuses("reachOf isn't defined", "1", step=release.finish)
        self.broken = ""
        release.finish(["1"], say=self.said.append)
        self.assertEqual(self.github.pulls[1]["state"], "closed")
        self.assertEqual(len(self.tried), 2)

    def test_while_main_is_red_its_mend_does_not_wait_for_the_quick_checks(self):
        old = self.main()
        self.squash(self.pull(8, {"docs/x.md": "1\n"}))
        self.pull(1, {"tool/x.py": "1\n"}, on=old)
        self.github.check(self.main(), "push", "main", conclusion="failure")
        self.broken = "the other fault"
        release.finish(["1"], say=self.said.append)
        self.assertIn("without the quick checks", " ".join(self.said))
        self.assertEqual((self.github.pulls[1]["state"], self.tried), ("closed", []))

    def test_a_github_that_does_not_answer_is_no_red_main(self):
        old = self.main()
        self.squash(self.pull(8, {"docs/x.md": "1\n"}))
        self.pull(1, {"tool/x.py": "1\n"}, on=old)
        self.broken = "its own fault"
        silent = mock.Mock(side_effect=live_proof.Doubt("GitHub refused: 502"))
        with mock.patch.object(live_proof.Proof, "main_is_not_red", silent):
            self.refuses("its own fault", "1", step=release.finish)

    def test_checks_that_ran_out_of_time_blame_nobody(self):
        old = self.main()
        self.squash(self.pull(8, {"docs/x.md": "1\n"}))
        self.pull(1, {"tool/x.py": "1\n"}, on=old)
        late = mock.Mock(side_effect=joined_try.NotJudged("TOO SLOW"))
        with mock.patch.object(joined_try, "what_breaks", late):
            self.refuses(
                "did not finish, so #1 was not merged", "1", step=release.finish
            )

    def test_a_main_that_moved_just_before_the_quick_checks_is_seen(self):
        old = self.main()
        self.squash(self.pull(8, {"docs/x.md": "1\n"}))
        self.pull(1, {"tool/x.py": "1\n"}, on=old)
        other, checked = self.pull(9, {"docs/y.md": "1\n"}), release.is_checked

        def then_moves(*args):
            answer = checked(*args)
            self.squash(other)
            self.sh("fetch", "-q", "origin", at=self.seen)
            return answer

        with (
            mock.patch.object(release, "is_checked", then_moves),
            self.assertRaises(release.Refused) as raised,
        ):
            release.finish(["1"], say=self.said.append)
        self.assertIn("main moved", str(raised.exception))
        self.assertEqual(self.github.pulls[1]["state"], "open")

    def test_what_was_checked_with_all_of_main_is_not_tried_again(self):
        self.pull(1, {"tool/x.py": "1\n"})
        release.finish(["1"], say=self.said.append)
        self.assertEqual(self.tried, [])

    def test_a_way_back_does_not_wait_for_the_quick_checks(self):
        old = self.main()
        self.squash(self.pull(8, {"docs/x.md": "1\n"}))
        pull = self.pull(1, {"tool/x.py": "1\n"}, on=old)
        self.broken = "anything"
        with mock.patch.object(release, "is_way_back", lambda proved, pulls: True):
            release.finish(["1"], say=self.said.append)
        self.assertEqual((pull["state"], self.tried), ("closed", []))

    def test_a_main_that_moves_during_the_quick_checks_starts_them_again(self):
        old = self.main()
        self.squash(self.pull(8, {"docs/x.md": "1\n"}))
        self.pull(1, {"tool/x.py": "1\n"}, on=old)
        other = self.pull(9, {"docs/y.md": "1\n"})

        def slow(repo, main, merged):
            self.squash(other)
            return ""

        with (
            mock.patch.object(joined_try, "what_breaks", slow),
            self.assertRaises(release.Refused) as raised,
        ):
            release.finish(["1"], say=self.said.append)
        self.assertIn("main moved during", str(raised.exception))
        self.assertEqual(self.github.pulls[1]["state"], "open")

    def test_joining_again_works_whenever_it_was_told_to(self):
        """A refusal's own advice, followed at once, with main where it was."""
        self.two()
        self.github.pulls.pop(1)
        self.pull(2, {"frontend/lib/a.dart": "3\n"}, on=self.first)
        self.refuses("Join them again", "1", "2", step=release.finish)
        release.start(["1", "2"], say=self.said.append)
        ((branch, tip),) = self.branches().items()
        self.refuses("has no run", "1", "2", step=release.finish)
        self.github.check(tip, "push", branch)
        release.finish(["1", "2"], say=self.said.append)
        self.assertEqual(
            self.sh("ls-remote", "origin", f"refs/heads/{branch}")[:40], tip
        )

    def test_joining_the_same_again_is_no_second_try(self):
        self.two()
        before = self.branches()
        with mock.patch.dict(
            os.environ, {"GIT_COMMITTER_DATE": "2030-01-01T00:00:00Z"}
        ):
            release.start(["1", "2"], say=self.said.append)
        self.assertEqual(self.branches(), before)
        self.assertIn("Already joined", " ".join(self.said))

    def test_a_group_that_needed_a_second_attempt_merges_the_normal_way(self):
        self.two()
        self.github.runs[-2]["run_attempt"] = 2
        release.finish(["1", "2"], say=self.said.append)
        self.assertIn("once main's own checks pass", " ".join(self.said))
        self.assertEqual(self.github.pulls[1]["state"], "closed")

    def test_a_failed_description_is_refused(self):
        pull = self.pull(1, {"backend/apps/a.py": "2\n"})
        late = self.github.check(pull["head"]["sha"], "pull_request", "b1")[2]
        late["conclusion"] = "failure"
        self.refuses("pr-description.yml ended failure", "1", step=release.finish)

    def test_the_newest_run_of_each_workflow_decides_as_on_github(self):
        """A description mended by an edit; a pull request closed and opened again."""
        pull = self.pull(1, {"backend/apps/a.py": "2\n"}, checked=False)
        head = pull["head"]["sha"]
        for run, ended in zip(
            self.github.check(head, "pull_request", "b1"),
            ("cancelled", "cancelled", "failure"),
            strict=True,
        ):
            run["conclusion"] = ended
        self.refuses("ended cancelled", "1", step=release.finish)
        self.github.check(head, "pull_request", "b1")
        release.finish(["1"], say=self.said.append)
        self.assertEqual(pull["state"], "closed")

    def test_a_head_that_cannot_be_fetched_is_refused_by_name(self):
        pull = self.pull(1, {"backend/apps/a.py": "2\n"})
        pull["head"]["sha"] = "f" * 40
        self.refuses("its head ffffffffff cannot be fetched", "1")

    def test_a_change_is_judged_by_its_own_workflows_not_by_what_is_checked_out(self):
        moved = ".github/workflows/judge.yml"
        text = (self.root / FILES[2]).read_text()
        self.pull(1, {FILES[2]: None, moved: text})
        self.refuses("judge.yml has no run", "1", step=release.finish)

    def test_a_git_that_fails_is_a_refusal_in_gits_words(self):
        self.sh("remote", "set-url", "origin", "/nowhere", at=self.seen)
        said = io.StringIO()
        with contextlib.redirect_stderr(said):
            self.assertEqual(release.main(["1", "2"]), 1)
        self.assertIn("REFUSED: git fetch failed", said.getvalue())
        self.assertIn("/nowhere", said.getvalue())

    # ---- turns ----

    def test_a_pull_request_from_main_is_nobodys_turn(self):
        self.pull(1, {"backend/apps/a.py": "2\n"})
        run = self.running(3, "flutter-tests.yml")
        run["event"] = "pull_request"
        release.finish(["1"], say=self.said.append)
        self.assertEqual(self.github.pulls[0]["state"], "closed")

    def running(self, minutes: float, workflow: str) -> dict:
        """One of main's own runs, begun that long ago and not done."""
        runs = self.github.check(self.first, "push", "main")
        runs.append(self.github.live_check(self.first))
        (run,) = [r for r in runs if r["path"].endswith(workflow)]
        run.update(status="in_progress", conclusion=None)
        now = release.seconds(run["run_started_at"]) + minutes * 60
        release.clock = lambda: now
        return run

    def test_nobody_cuts_off_what_main_is_still_checking(self):
        self.pull(1, {"backend/apps/a.py": "2\n"})
        for workflow in ("backend-tests.yml", "flutter-tests.yml"):
            for status in ("in_progress", "pending", "queued"):
                with self.subTest(workflow, status=status):
                    run = self.running(3, workflow)
                    run["status"] = status
                    self.refuses("is first", "1", step=release.finish)
                    run.update(status="completed", conclusion="success")
        run = self.running(3, "flutter-tests.yml")
        with self.assertRaises(release.Refused) as raised:
            release.finish(["1"], say=self.said.append)
        self.assertIn(f"the merge at {self.first[:10]}", str(raised.exception))
        self.assertIn("about 7 min left", str(raised.exception))
        run.update(status="completed", conclusion="failure")
        release.finish(["1"], say=self.said.append)  # one that may mend a red main

    def test_nobody_cuts_off_a_release_before_its_run_has_ended(self):
        """Not once the branches moved: Vercel still builds, and a due try would be lost."""
        self.pull(1, {"backend/apps/a.py": "2\n"})
        run = self.running(3, "deployed-check.yml")
        done = {"name": "Move the live branches", "status": "completed"}
        self.github.jobs[run["id"]][0]["steps"] = [done]
        self.refuses("deployed-check.yml of", "1", step=release.finish)
        run.update(status="completed", conclusion="success")
        release.finish(["1"], say=self.said.append)
        self.assertEqual(self.github.pulls[0]["state"], "closed")

    def test_a_release_that_failed_or_hung_holds_nobody(self):
        """A hung run is ended by GitHub, at the job's own limit (test_workflows.py)."""
        for number, ended in enumerate(("failure", "timed_out", "cancelled"), 1):
            with self.subTest(ended):
                pull = self.pull(number, {f"docs/{number}.md": "1\n"})
                run = self.running(3, "deployed-check.yml")
                self.refuses("deployed-check.yml of", str(number), step=release.finish)
                run.update(status="completed", conclusion=ended)
                release.finish([str(number)], say=self.said.append)
                self.assertEqual(pull["state"], "closed")
                self.github.check(self.main(), "push", "main")
                self.github.live_check(self.main())

    def test_a_run_that_has_just_begun_or_is_about_to_is_waited_for(self):
        self.pull(1, {"backend/apps/a.py": "2\n"})
        run = self.running(0.7, "flutter-tests.yml")
        self.refuses("is first", "1", step=release.finish)
        run.update(status="completed", conclusion="success")
        self.squash(self.pull(2, {"docs/x.md": "1\n"}))
        merged = int(self.sh("show", "-s", "--format=%ct", "origin/main"))
        release.clock = lambda: merged + 44
        self.refuses("about to begin", "1", step=release.finish)
        for run in self.github.check(self.main(), "pull_request", "main"):
            run["status"] = "completed"  # a pull request's runs are not main's own
        self.refuses("about to begin", "1", step=release.finish)
        # GitHub began none of them: main must stay mendable
        release.clock = lambda: merged + 121
        release.finish(["1"], say=self.said.append)
        self.assertEqual(self.github.pulls[0]["state"], "closed")

    def test_one_change_may_always_be_merged_by_itself(self):
        both = {"tool/x.toml": "1\n", "frontend/lib/a.dart": "3\n"}
        alone = [both] + [
            {name: "1\n"}
            for name in (
                "backend/uv.lock",
                "backend/pyproject.toml",
                "frontend/justfile",
                "frontend/vercel.json",
                "frontend/tool/look.sh",
                "tool/heavy.py",
                "ruff.toml",
                ".github/workflows/x.yml",
                "backend/apps/core/migrations/0099_x.py",
            )
        ]
        self.pull(99, {"docs/z.md": "1\n"})
        for number, files in enumerate(alone, 1):
            with self.subTest(files):
                pull = self.pull(number, files)
                self.refuses("goes alone", str(number), "99")
                release.finish([str(number)], say=self.said.append)
                self.assertEqual(pull["state"], "closed")

    def test_a_way_back_passes_only_after_a_failed_live_check(self):
        pull = self.pull(1, {"backend/apps/a.py": "2\n"})

        def named(branch: str) -> None:
            for run in self.github.runs:
                if run["head_branch"] == pull["head"]["ref"]:
                    run["head_branch"] = branch
            pull["head"]["ref"] = branch

        self.running(3, "flutter-tests.yml")
        named("revert-1")
        self.refuses("is first", "1", step=release.finish)
        self.github.live_check(self.first, "failure")
        named("b1")
        self.refuses("is first", "1", step=release.finish)
        named("revert-1")
        release.finish(["1"], say=self.said.append)
        self.assertEqual(pull["state"], "closed")

    def test_a_migration_or_what_checks_the_game_is_never_in_a_group(self):
        self.pull(1, {"docs/a.md": "2\n"})
        self.pull(2, {"backend/apps/core/migrations/0099_x.py": "1\n"})
        self.pull(3, {"tool/heavy.py": "1\n"})
        self.pull(4, {".github/workflows/x.yml": "1\n"})
        self.pull(5, {"backend/tests/tiers.py": "1\n"})
        both = {"backend/apps/core/migrations/0099_y.py": "1\n"}
        self.pull(6, {"backend/tests/conftest.py": "1\n", **both})
        self.refuses("has a migration", "1", "6")
        self.refuses("has a migration", "1", "2")
        for number in ("3", "4", "5"):
            self.refuses("goes alone", number, "1")
        self.assertEqual(self.branches(), {})

    def test_a_tool_never_rides_with_what_players_get(self):
        self.pull(1, {"backend/apps/a.py": "2\n"})
        self.pull(2, {"tool/x.toml": "1\n"})
        self.pull(3, {"docs/a.md": "1\n"})
        self.refuses("never both in one group", "1", "2")
        self.refuses("never both in one group", "2", "3", "1")
        self.assertEqual(self.branches(), {})

    def test_a_tool_that_nothing_runs_rides_with_what_players_get(self):
        """Filming the game beside the game: live on the joined checks."""
        base = self.main()
        film = {"tool/film/look.py": "1\n", "frontend/lib/a.dart": "3\n"}
        film |= {"frontend/pubspec.lock": "1\n", "backend/tests/conftest.py": "1\n"}
        self.pull(1, film, on=base)
        self.pull(2, {"backend/apps/a.py": "2\n"}, on=base)
        self.pull(
            3, {".claude/guardrails/tests/test_play_verdict.py": "import y\n"}, on=base
        )
        release.start(["1", "2", "3"], say=self.said.append)
        ((branch, tip),) = self.branches().items()
        self.github.check(tip, "push", branch)
        release.finish(["1", "2", "3"], say=self.said.append)
        self.assertNotIn("once main's own checks pass", "\n".join(self.said))
        self.checkout()
        release.proof().prove(self.main(), self.first, self.first, self.first)

    def tools(self) -> str:
        """Three changes that send players nothing, joined and green; the branch."""
        base = self.main()
        self.pull(1, {"tool/x.toml": "1\n"}, on=base)
        self.pull(2, {".claude/guardrails/tests/test_y.py": "import y\n"}, on=base)
        self.pull(3, {"docs/a.md": "1\n"}, on=base)
        release.start(["1", "2", "3"], say=self.said.append)
        ((branch, tip),) = self.branches().items()
        self.github.check(tip, "push", branch)
        return branch

    def test_tools_go_together_and_wait_for_mains_own_checks(self):
        branch = self.tools()
        tip = self.branches()[branch]
        release.finish(["1", "2", "3"], say=self.said.append)
        self.assertIn("once main's own checks pass", "\n".join(self.said))
        self.checkout()
        self.assertEqual(release.tree(self.main()), release.tree(tip))
        with self.assertRaises(live_proof.Doubt) as raised:
            release.proof().prove(self.main(), self.first, self.first, self.first)
        self.assertIn("it changes what checks or releases it", str(raised.exception))

    def red(self, branch: str, log: str) -> None:
        """The joined checks ended red, and the red job's log says `log`."""
        for run in self.github.runs:
            if run["head_branch"] == branch and "backend" in run["path"]:
                run["conclusion"] = "failure"
                job = self.github.jobs[run["id"]][0]
                job.update(conclusion="failure", id=7)
        said = mock.patch.object(release, "log_of", lambda job: log if job == 7 else "")
        said.start()
        self.addCleanup(said.stop)

    def test_a_red_group_merges_nothing_and_names_who_steps_out(self):
        log = "FAILED .claude/guardrails/tests/test_y.py:\n"
        self.red(self.tools(), log)
        self.refuses("#2 steps out", "1", "2", "3", step=release.finish)
        self.refuses("just release 1 3", "1", "2", "3", step=release.finish)
        self.assertEqual({p["state"] for p in self.github.pulls}, {"open"})
        release.start(["1", "3"], say=self.said.append)  # the rest is joined again

    def test_a_red_group_that_names_nobody_lets_its_later_half_step_out(self):
        self.red(self.tools(), "Process completed with exit code 1.\n")
        self.refuses("#3 steps out", "1", "2", "3", step=release.finish)
        self.refuses("just release 1 2", "1", "2", "3", step=release.finish)

    def test_a_run_that_was_cut_off_blames_nobody(self):
        branch = self.tools()
        for run in self.github.runs:
            if run["head_branch"] == branch:
                run["conclusion"] = "cancelled"
        self.refuses("a job was cut off", "1", "2", "3", step=release.finish)

    def test_who_steps_out_is_said_when_every_check_has_ended(self):
        branch = self.tools()
        self.red(branch, "FAILED .claude/guardrails/tests/test_y.py:\n")
        other = next(
            r
            for r in self.github.runs
            if r["head_branch"] == branch and "flutter" in r["path"]
        )
        other.update(status="in_progress", conclusion=None)
        self.refuses("still run", "1", "2", "3", step=release.finish)

    def test_one_tool_that_stays_is_told_the_command_that_works(self):
        base = self.main()
        self.pull(1, {"tool/x.toml": "1\n"}, on=base)
        self.pull(2, {".claude/guardrails/tests/test_y.py": "import y\n"}, on=base)
        release.start(["1", "2"], say=self.said.append)
        ((branch, tip),) = self.branches().items()
        self.github.check(tip, "push", branch)
        self.red(branch, "FAILED .claude/guardrails/tests/test_y.py:\n")
        self.refuses("just release --merge 1", "1", "2", step=release.finish)
        release.finish(["1"], say=self.said.append)

    def test_what_is_not_ready_or_not_green_is_never_in_a_group(self):
        self.pull(1, {"backend/apps/a.py": "2\n"})
        other = self.pull(2, {"backend/apps/b.py": "2\n"}, checked=False)
        self.refuses("has no run", "1", "2")
        runs = self.github.check(other["head"]["sha"], "pull_request", "b2")
        runs[1]["conclusion"] = "failure"
        self.refuses("ended failure", "1", "2")
        runs[1]["conclusion"] = "success"
        for field, value in (
            ("draft", True),
            ("state", "closed"),
            ("base", {"ref": "spec/x"}),
        ):
            with self.subTest(field):
                kept, other[field] = other[field], value
                self.refuses("not an open, ready", "1", "2")
                other[field] = kept

    def test_two_that_clash_are_refused_by_name(self):
        base = self.main()
        self.pull(1, {"backend/apps/a.py": "2\n"}, on=base)
        self.pull(2, {"backend/apps/a.py": "3\n"}, on=base)
        self.refuses("#2 does not merge cleanly", "1", "2")

    def test_merging_refuses_until_the_joined_branch_is_green(self):
        self.two()
        run = self.github.runs[-2]
        run.update(status="in_progress", conclusion=None)
        self.refuses("still running", "1", "2", step=release.finish)
        run.update(status="completed", conclusion="failure")
        self.refuses("ended failure", "1", "2", step=release.finish)

    def test_merging_refuses_what_moved_since_it_was_checked(self):
        self.two()
        self.refuses("Join them again", "2", "1", step=release.finish)
        pull = self.github.pulls[1]
        kept = dict(pull["head"])
        self.pull(
            2,
            {"frontend/lib/a.dart": "2\n", "frontend/lib/b.dart": "1\n"},
            on=self.first,
        )
        self.github.pulls.pop(1)
        self.refuses("changed after it was joined", "1", "2", step=release.finish)
        self.github.pulls[-1]["head"] = kept
        self.squash(self.pull(3, {"docs/x.md": "1\n"}))
        self.refuses("main moved", "1", "2", step=release.finish)

    def test_merging_refuses_on_a_red_main_or_one_that_has_not_caught_up(self):
        self.two()
        checks = [r for r in self.github.runs if r["head_sha"] == self.first]
        checks[1]["conclusion"] = "failure"
        self.refuses("main is red", "1", "2", step=release.finish)
        checks[1]["conclusion"] = "cancelled"
        self.github.check("0" * 40, "push", "main")  # green, on something not live
        self.refuses("not finished checking", "1", "2", step=release.finish)

    def test_a_full_round_that_is_due_refuses_no_group_and_a_red_main_does(self):
        """Waiting would never clear it: only a merge makes main check in full again."""
        self.two()
        self.day = datetime(2026, 1, 2, 0, 1, tzinfo=UTC)
        checks = [r for r in self.github.runs if r["head_sha"] == self.first]
        with mock.patch.dict(checks[1], conclusion="failure"):
            self.refuses("main is red", "1", "2", step=release.finish)
        release.finish(["1", "2"], say=self.said.append)
        self.assertNotEqual(self.main(), self.first)

    def test_a_merge_that_slips_in_between_stops_the_rest(self):
        self.two()
        other = self.pull(3, {"docs/x.md": "1\n"})
        squash = self.squash

        def slips(pull):
            if pull["number"] == 1:
                squash(other)
            return squash(pull)

        self.squash = slips
        with self.assertRaises(release.Refused) as raised:
            release.finish(["1", "2"], say=self.said.append)
        self.assertIn("not merged: #2", str(raised.exception))
        self.assertEqual(self.github.pulls[1]["state"], "open")


if __name__ == "__main__":
    unittest.main()
