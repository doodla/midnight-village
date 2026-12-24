"""Main's round after a merge is skipped only on a clear yes (tool/main_round.py): each doubt
has a deliberate break here, and every one must end with the full round running.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import datetime
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import live_proof
import main_round
from release_repo import FILES, NAME, ReleaseRepo, promote_live

HEAVY = FILES[:2]


class ARound(ReleaseRepo):
    def setUp(self):
        super().setUp()
        self.issues: object = []  # what GitHub answers, odd answers too

    def api(self, path: str) -> object:
        if path.startswith("issues?"):
            return self.issues
        for run in self.github.runs:
            run["html_url"] = f"https://github.com/{NAME}/actions/runs/{run['id']}"
        return self.github(path)

    def proof(self, commit: str) -> live_proof.Proof:
        self.checkout(commit)
        return live_proof.Proof(promote_live.git, self.api, NAME, self.required)

    def ask(self, commit: str) -> list[str]:
        """The link each heavy workflow's first job prints."""
        proof = self.proof(commit)
        return [
            main_round.may_skip(proof, path.rsplit("/", 1)[1], commit)[1]
            for path in HEAVY
        ]

    def runs_in_full(self, commit: str, says: str) -> None:
        proof = self.proof(commit)
        for path in HEAVY:
            with self.subTest(path), self.assertRaises(live_proof.Doubt) as raised:
                main_round.may_skip(proof, path.rsplit("/", 1)[1], commit)
            self.assertIn(says, str(raised.exception))

    def one(self, files=None, number=1) -> tuple[dict, str]:
        pull = self.pull(number, files or {"backend/apps/a.py": f"{number + 1}\n"})
        return pull, self.squash(pull)

    def of(self, commit: str) -> list[dict]:
        return [r for r in self.github.runs if r["head_sha"] == commit]


class TheRoundIsSkipped(ARound):
    def test_for_files_every_check_passed_on_and_it_names_the_run(self):
        pull, merge = self.one()
        ran = {r["path"]: r["id"] for r in self.of(pull["head"]["sha"])}
        self.assertEqual(
            self.ask(merge),
            [f"https://github.com/{NAME}/actions/runs/{ran[p]}" for p in HEAVY],
        )

    def test_for_a_joined_branch_with_exactly_these_files(self):
        old = self.main()
        _, first = self.one({"backend/apps/a.py": "2\n"}, 1)
        self.github.skipped_round(first)
        merge = self.squash(self.pull(2, {"frontend/lib/b.dart": "1\n"}, on=old))
        self.runs_in_full(merge, "without all of main")
        self.sh("push", "-q", "origin", f"{merge}^{{commit}}:refs/heads/release/1-2")
        self.github.check(merge, "push", "release/1-2")
        self.assertEqual(len(self.ask(merge)), 2)

    def test_old_joined_branches_that_are_here_already_are_not_fetched_again(self):
        old = self.main()
        self.one({"frontend/lib/b.dart": "1\n"}, 1)
        merge = self.squash(self.pull(2, {"backend/apps/a.py": "2\n"}, on=old))
        for name in ("release/1", "release/2"):
            self.sh("push", "-q", "origin", f"{old}:refs/heads/{name}")
        proof, asked = self.proof(merge), []
        git = proof.git
        proof.git = lambda *args, **more: asked.append(args) or git(*args, **more)
        with self.assertRaises(live_proof.Doubt):
            proof.by_a_joined_branch(merge)
        self.assertFalse([args for args in asked if args[0] == "fetch"])

    def test_after_other_skipped_rounds_back_to_the_last_one_that_ran(self):
        for number in range(1, 4):
            _, merge = self.one(number=number)
            self.ask(merge)
            self.github.skipped_round(merge)


class AnyDoubtRunsItInFull(ARound):
    def test_one_changed_byte(self):
        pull = self.pull(1, {"backend/apps/a.py": "2\n"})
        self.sh("switch", "-q", "--detach", "origin/main")
        self.write({"backend/apps/a.py": "2\n\n"})
        merge = self.commit("feat: change 1 (#1)")
        self.sh("push", "-q", "origin", "HEAD:main")
        pull.update(state="closed", merged_at="now", merge_commit_sha=merge)
        self.runs_in_full(merge, "not the merged tree")

    def test_a_missing_or_unsuccessful_required_check(self):
        pull, merge = self.one()
        for run in self.of(pull["head"]["sha"]):
            job = self.github.jobs[run["id"]].pop()
            self.runs_in_full(merge, job["name"])
            for ended in ("failure", "skipped", "neutral", "cancelled", None):
                self.github.jobs[run["id"]].append({**job, "conclusion": ended})
                self.runs_in_full(merge, job["name"])
                self.github.jobs[run["id"]].pop()
            self.github.jobs[run["id"]].append(job)
        self.ask(merge)

    def test_checks_of_another_commit_a_cut_off_run_or_a_second_attempt(self):
        pull, merge = self.one()
        for change, says in (
            ({"head_sha": self.first}, "has no run"),
            ({"conclusion": "cancelled"}, "ended cancelled"),
            ({"conclusion": "failure"}, "ended failure"),
            ({"run_attempt": 2}, "second attempt"),
            ({"head_repository": {"full_name": "x/fork"}}, "has no run"),
        ):
            run = self.of(pull["head"]["sha"])[1]
            kept = dict(run)
            run.update(change)
            self.runs_in_full(merge, says)
            run.update(kept)
        self.ask(merge)

    def test_a_skipped_round_offered_as_proof(self):
        """Not on the pull request's head, not on a joined branch, not as main's full round."""
        pull, merge = self.one()
        runs = self.of(pull["head"]["sha"])
        self.github.runs = [r for r in self.github.runs if r not in runs]
        self.github.skipped_round(pull["head"]["sha"], "pull_request", "b1")
        self.runs_in_full(merge, "Backend Checks on")
        self.sh("push", "-q", "origin", f"{merge}:refs/heads/release/1")
        self.github.skipped_round(merge, "push", "release/1")
        self.runs_in_full(merge, "['skipped']; Backend Checks on")

    def test_no_full_round_was_ever_seen(self):
        for run in self.of(self.first):
            for job in self.github.jobs[run["id"]]:
                job["conclusion"] = "skipped"
        _, merge = self.one()
        self.runs_in_full(merge, "no full round")

    def test_the_newest_full_round_failed_or_needed_a_second_attempt(self):
        _, merge = self.one()
        for change, says in (
            ({"conclusion": "failure"}, "is red"),
            ({"conclusion": "timed_out"}, "is red"),
            ({"run_attempt": 2}, "second attempt"),
        ):
            for event in ("push", "schedule"):
                runs = self.github.check(self.first, event, "main", **change)
                self.runs_in_full(merge, says)
                for run in runs:
                    self.github.runs.remove(run)
        self.ask(merge)

    def test_a_round_cut_off_since_the_last_full_one(self):
        """By a newer merge, or by its own time: GitHub calls both cancelled."""
        _, one = self.one(number=1)
        runs = self.github.check(one, "push", "main", conclusion="cancelled")
        _, two = self.one(number=2)
        self.runs_in_full(two, "did not end well")
        for ended in (
            {"status": "in_progress", "conclusion": None},
            {"event": "schedule"},
        ):
            for run in runs:
                run.update(ended)
            self.runs_in_full(two, "did not end well")
        for run in runs:  # somebody else's main is not ours
            run["head_repository"] = {"full_name": "x/fork"}
        self.ask(two)
        self.github.check(two, "push", "main", status="in_progress", conclusion=None)
        self.ask(two)  # the round that asks is itself still going

    def test_a_red_round_run_again_and_cut_off_is_still_red(self):
        _, one = self.one(number=1)
        _, two = self.one(number=2)
        for again in (
            {"conclusion": "cancelled", "run_attempt": 2},
            {"conclusion": None, "status": "in_progress", "run_attempt": 2},
        ):
            runs = self.github.check(one, "push", "main", **again)
            self.runs_in_full(two, "is red")
            for run in runs:
                self.github.runs.remove(run)
        self.ask(two)

    def test_a_red_daily_round_counts_after_skipped_ones(self):
        _, one = self.one(number=1)
        self.github.skipped_round(one)
        for run in self.github.check(one, "schedule", "main"):
            run["conclusion"] = "failure"
        _, two = self.one(number=2)
        self.runs_in_full(two, "is red")

    def test_a_run_by_hand_or_of_somebody_elses_main_is_no_full_round(self):
        for run in self.of(self.first):
            for change in (
                {"event": "workflow_dispatch"},
                {"event": "pull_request"},
                {"head_repository": {"full_name": "x/fork"}},
            ):
                kept = dict(run)
                run.update(change)
                if run["path"] in HEAVY:
                    proof = self.proof(self.first)
                    with self.assertRaises(live_proof.Doubt):
                        proof.last_full(run["path"], self.first)
                run.update(kept)

    @mock.patch.object(live_proof, "ROUND_DUE_AFTER", 3)  # 25 merges here take 7 s
    def test_so_many_changes_since_the_last_full_round(self):
        for number in (1, 2):
            _, merge = self.one(number=number)
            self.ask(merge)
            self.github.skipped_round(merge)
        _, merge = self.one(number=3)
        self.runs_in_full(merge, "last 3 changes")
        self.github.check(merge, "push", "main")  # it ran: the count starts again
        self.ask(self.one(number=4)[1])

    def test_a_day_since_the_last_full_round(self):
        _, merge = self.one()
        self.day = datetime.datetime(2026, 1, 2, 1, 59, tzinfo=datetime.UTC)
        self.ask(merge)
        self.day = datetime.datetime(2026, 1, 2, 2, 1, tzinfo=datetime.UTC)
        self.runs_in_full(merge, "hours old")
        self.github.check(
            self.first, "schedule", "main", run_started_at="2026-01-02T01:00:00Z"
        )
        self.ask(merge)

    def test_what_checks_or_builds_changed_even_some_merges_ago(self):
        for name in (
            ".github/workflows/new.yml",
            "frontend/pubspec.lock",
        ):
            with self.subTest(name):
                self.setUp()
                _, one = self.one({name: "1\n"}, 1)
                self.runs_in_full(one, name)
                self.github.skipped_round(one)  # had it been skipped all the same
                _, two = self.one(number=2)
                self.runs_in_full(two, name)
                self.github.check(two, "push", "main")
                self.ask(self.one(number=3)[1])

    def test_a_migration(self):
        _, merge = self.one({"backend/apps/onuw/migrations/0002_x.py": "1\n"})
        self.runs_in_full(merge, "migration")

    def test_the_switch_is_off_until_a_person_closes_the_issue(self):
        _, merge = self.one()
        self.issues = [{"title": "something else"}]
        self.ask(merge)
        self.issues = [
            {"title": "something else"},
            {"title": f"{main_round.SWITCH}: Flutter Tests"},
        ]
        self.github.check(self.first, "push", "main")  # a green round does not close it
        self.runs_in_full(merge, "until somebody looks")

    def test_issues_that_cannot_be_read(self):
        _, merge = self.one()
        for answer in ({"message": "no"}, None, [{"title": "x"}] * 100):
            self.issues = answer
            with self.assertRaises(live_proof.Doubt):
                self.ask(merge)


class WhoeverReadsMainsColour(ARound):
    """`main_passed` is the one question for a merge whose round may have been skipped."""

    def says(self, commit: str) -> str:
        return self.proof(commit).main_passed(commit)

    def test_a_round_that_ran_and_one_that_was_proved_have_passed(self):
        self.assertIn("main's own", self.says(self.first))
        _, merge = self.one()
        self.github.skipped_round(merge)
        self.assertIn("#1's own checks", self.says(merge))

    def test_a_skipped_round_without_a_proof_has_not(self):
        pull, merge = self.one()
        self.github.skipped_round(merge)
        self.of(pull["head"]["sha"])[0]["run_attempt"] = 2
        with self.assertRaises(live_proof.Doubt):
            self.says(merge)

    def test_a_round_that_failed_was_cut_off_or_half_skipped_has_not(self):
        _, merge = self.one()
        for change in ("failure", "cancelled"):
            runs = self.github.skipped_round(merge)
            runs[1]["conclusion"] = change
            with self.assertRaises(live_proof.Doubt):
                self.says(merge)
        runs = self.github.skipped_round(merge)
        for place, ended in ((0, "cancelled"), (0, "success"), (-1, "failure")):
            job = self.github.jobs[runs[1]["id"]][place]
            kept, job["conclusion"] = job["conclusion"], ended
            with self.assertRaises(live_proof.Doubt):
                self.says(merge)
            job["conclusion"] = kept
        self.says(merge)

    def test_one_still_running_or_not_begun_may_yet_pass(self):
        _, merge = self.one()
        with self.assertRaises(live_proof.NotYet):
            self.says(merge)
        self.github.skipped_round(merge)[0].update(
            status="in_progress", conclusion=None
        )
        with self.assertRaises(live_proof.NotYet):
            self.says(merge)


class TheAnswerInTheWorkflow(ARound):
    """What the first job hands on: `proved=true` last, and only on a clear yes."""

    def answer(self, commit: str) -> tuple[str, str]:
        proof = self.proof(commit)
        with tempfile.TemporaryDirectory() as tmp:
            out, summary = Path(tmp, "out"), Path(tmp, "summary")
            env = {
                "GITHUB_SHA": commit,
                "GITHUB_OUTPUT": str(out),
                "GITHUB_STEP_SUMMARY": str(summary),
            }
            main_round.answer("backend-tests.yml", proof, env)
            return out.read_text(), summary.read_text()

    def test_a_yes_has_the_link_and_a_doubt_says_why(self):
        pull, merge = self.one()
        out, summary = self.answer(merge)
        link = self.of(pull["head"]["sha"])[0]["html_url"]
        self.assertEqual(out, f"by={link}\nproved=true\n")
        self.assertIn(f"proved by {link}", summary)
        self.issues = [{"title": main_round.SWITCH}]
        out, summary = self.answer(merge)
        self.assertEqual(out, "proved=false\n")
        self.assertIn("full round", summary)

    def test_an_answer_of_an_unknown_shape_is_never_a_yes(self):
        _, merge = self.one()
        for answer in ([{}], [{"title": None}], "x", 3):
            self.issues = answer
            self.assertEqual(self.answer(merge)[0], "proved=false\n")


class TheFirstRedTurnsItOff(unittest.TestCase):
    def after(self, workflow="Flutter Tests", conclusion="failure", issues=()) -> list:
        asked = []

        def gh(*args: str) -> str:
            asked.append(args)
            return json.dumps(list(issues))

        env = {
            "RUN_WORKFLOW": workflow,
            "RUN_CONCLUSION": conclusion,
            "RUN_URL": "https://github.com/x/actions/runs/1",
            "RUN_SHA": "a" * 40,
        }
        main_round.turn_off(env, gh)
        return [a for a in asked if "create" in a]

    def test_one_issue_is_opened_that_no_tool_closes(self):
        for workflow in ("Backend Tests", "Flutter Tests"):
            for conclusion in ("failure", "timed_out"):
                (made,) = self.after(workflow, conclusion)
                title = made[made.index("--title") + 1]
                self.assertTrue(title.startswith(main_round.SWITCH))
        self.assertEqual(self.after(issues=[{"title": main_round.SWITCH}]), [])

    def test_nothing_else_turns_it_off(self):
        self.assertEqual(self.after(conclusion="success"), [])
        self.assertEqual(self.after(conclusion="cancelled"), [])
        self.assertEqual(self.after("Deployed Check"), [])

    def test_main_reds_own_issue_and_this_one_are_never_taken_for_each_other(self):
        self.assertNotIn("main is red", main_round.SWITCH.lower())
        for tool in (Path(main_round.__file__).parent).glob("*.py"):
            text = tool.read_text()
            if '"close"' in text and "issue" in text and tool.name != "main_red.py":
                self.assertNotIn("SWITCH", text, tool.name)
        self.assertNotIn('"close"', Path(main_round.__file__).read_text())


class TheNumbersFit(unittest.TestCase):
    def test_a_full_round_is_due_after_25_changes_and_the_release_looks_back_further(
        self,
    ):
        self.assertEqual(live_proof.ROUND_DUE_AFTER, 25)
        self.assertLess(live_proof.ROUND_DUE_AFTER, live_proof.LOOK_BACK)


if __name__ == "__main__":
    unittest.main()
