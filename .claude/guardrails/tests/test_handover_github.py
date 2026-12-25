"""GitHub's part of `just handover` (tool/handover_github.py): READY only on a completed
success of every required check on exactly the tip's commit, and the draft it opens.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import copy
import json
import re
import signal
import subprocess
import sys
import tempfile
import time
import unittest
import unittest.mock
from pathlib import Path
from types import SimpleNamespace

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import github_checks  # noqa: E402
import handover_file  # noqa: E402
import handover_github as github  # noqa: E402
import handover_run  # noqa: E402
import piece_check  # noqa: E402
import promote_live  # noqa: E402
from live_proof import Doubt, Proof  # noqa: E402
from release_repo import UNFILLED  # noqa: E402
from test_handover_run import PY, Tip  # noqa: E402

HEAD = subprocess.run(
    ["git", "-C", str(REPO), "rev-parse", "HEAD"], capture_output=True, text=True
).stdout.strip()
BACKEND = ".github/workflows/backend-tests.yml"
FLUTTER = ".github/workflows/flutter-tests.yml"
DESCRIPTION = ".github/workflows/pr-description.yml"
WIDGETS = ["Widget Tests", "Golden Tests"]


def job(name, conclusion="success", status="completed"):
    return {
        "name": name,
        "status": status,
        "conclusion": conclusion if status == "completed" else None,
        "html_url": f"https://github.com/log/{name.replace(' ', '-')}",
    }


def run(number, path, **other):
    fields = {
        "id": number,
        "path": path,
        "head_sha": HEAD,
        "event": "pull_request",
        "head_branch": "piece",
        "status": "completed",
        "conclusion": "success",
        "created_at": "2026-01-02T03:04:05Z",
        "repository": {"full_name": github.REPO},
        "head_repository": {"full_name": github.REPO},
    }
    return fields | other


def pull(number, state="open", base="main", head=HEAD):
    return {
        "number": number,
        "draft": False,
        "state": state,
        "base": {"ref": base},
        "head": {"sha": head},
    }


class FakeGitHub:
    def __init__(self):
        self.down = False
        self.runs = [run(1, BACKEND), run(2, FLUTTER)]
        self.jobs = {
            1: [
                job("Backend tests"),
                job("Backend privacy cases"),
                job("Backend Checks"),
            ],
            2: [job(n) for names in github.CHECKS.values() for n in names]
            + [job(f"Widget Tests part {n} of 5") for n in range(1, 6)],
        }
        self.jobs[2] = list({j["name"]: j for j in self.jobs[2]}.values())
        self.jobs[2] = [j for j in self.jobs[2] if j["name"] != "Backend Checks"]
        self.pulls: object = [pull(7)]
        self.events = [{"event": "labeled"}]

    def __call__(self, path):
        if self.down:
            raise Doubt("GitHub did not answer")
        if path.startswith("pulls?"):
            return self.pulls
        if path.startswith("issues/"):
            return self.events
        found = re.match(r"actions/runs/(\d+)/jobs", path)
        if found:
            return {"jobs": copy.deepcopy(self.jobs[int(found[1])])}
        return {"workflow_runs": copy.deepcopy(self.runs)}

    def of(self, number, name):
        return next(j for j in self.jobs[number] if j["name"] == name)


class Clock:
    def __init__(self):
        self.now = 1000.0

    def __call__(self):
        return self.now


class Asked(unittest.TestCase):
    def setUp(self):
        self.hub, self.clock = FakeGitHub(), Clock()
        patch = unittest.mock.patch.object(github, "clock", self.clock)
        patch.start()
        self.addCleanup(patch.stop)
        proved = Proof(
            promote_live.git, self.hub, github.REPO, promote_live.required_checks()
        )
        self.ask = github.Asking(proved)

    def step(self, checks=("Backend Checks",)):
        step = {
            "what": "tests",
            "status": handover_file.WAITING,
            "github": list(checks),
        }
        self.state = {
            "head": HEAD,
            "branch": "piece",
            "onto": "origin/main",
            "pull": 7,
            "steps": [step],
        }
        return step

    def later(self, seconds=github.EVERY):
        self.clock.now += seconds
        return self.ask(self.state)

    def fails(self, step, why):
        self.assertEqual(step["status"], handover_file.FAILED)
        self.assertIn(why, step["first_failure"])
        self.assertFalse(self.later(), "the same answer is no news")


class OnlyAGreenPasses(Asked):
    def test_a_completed_success_on_this_commit_passes(self):
        step = self.step()
        self.assertTrue(self.ask(self.state))
        self.assertEqual(step["status"], handover_file.PASSED)
        self.assertEqual(self.state["tested"], "2026-01-02T03:04:05Z")

    def test_every_other_ending_of_the_check_is_no_pass(self):
        for ended in ("skipped", "cancelled", "neutral", "stale", "action_required"):
            with self.subTest(ended):
                self.setUp()
                self.hub.of(2, "End-to-end Harness")["conclusion"] = ended
                step = self.step(["End-to-end Harness"])
                self.ask(self.state)
                self.fails(step, ended)

    def test_a_check_that_is_missing_from_a_finished_run_is_no_pass(self):
        self.hub.jobs[2] = [
            j for j in self.hub.jobs[2] if j["name"] != "End-to-end Harness"
        ]
        step = self.step(["End-to-end Harness"])
        self.ask(self.state)
        self.fails(step, "did not run")

    def test_two_jobs_of_one_name_are_no_pass(self):
        self.hub.jobs[2].append(job("End-to-end Harness"))
        step = self.step(["End-to-end Harness"])
        self.ask(self.state)
        self.fails(step, "2 jobs")

    def test_a_name_that_is_not_required_is_no_pass(self):
        step = self.step(["Backend privacy cases"])
        self.ask(self.state)
        self.fails(step, "not a required check")

    def test_a_run_that_is_not_this_ones_never_passes(self):
        for other in (
            {"head_sha": "0" * 40},
            {"event": "push"},
            {"head_branch": "another"},
            {"path": ".github/workflows/other.yml"},
            {"head_repository": {"full_name": "someone/fork"}},
            {"repository": {"full_name": "someone/fork"}},
        ):
            with self.subTest(other):
                self.setUp()
                self.hub.runs = [run(1, BACKEND) | other]
                step = self.step()
                self.assertFalse(self.ask(self.state))
                self.assertTrue(self.later(github.SILENT))
                self.fails(step, "no full run on this commit")

    def test_a_newer_run_still_going_is_waited_for_not_the_older_green(self):
        self.hub.runs.append(run(3, BACKEND, status="in_progress", conclusion=None))
        self.hub.jobs[3] = [job("Backend Checks", status="queued")]
        step = self.step()
        self.assertFalse(self.ask(self.state))
        self.assertIn("github", step)

    def test_a_drafts_run_is_no_answer_and_the_full_one_after_it_is(self):
        sum_ = job("Backend Checks", conclusion="failure")
        sum_["steps"] = [{"name": github_checks.DRAFT_STEP, "conclusion": "failure"}]
        left_out = job(f"Backend tests{UNFILLED}", conclusion="skipped")
        self.hub.runs[0].update(conclusion="failure", run_attempt=1)
        self.hub.jobs[1] = [left_out, job("Backend privacy cases"), sum_]
        step = self.step()
        self.assertFalse(self.ask(self.state))
        self.assertEqual(step["status"], handover_file.WAITING)
        self.hub.runs.append(run(3, BACKEND))
        self.hub.jobs[3] = [job("Backend Checks")]
        self.assertTrue(self.later())
        self.assertEqual(step["status"], handover_file.PASSED)

    def test_a_drafts_run_still_going_is_no_answer_once_it_is_ready(self):
        sum_ = job("Backend Checks", conclusion="failure")
        sum_["steps"] = [{"name": github_checks.DRAFT_STEP, "conclusion": "failure"}]
        self.hub.runs[0].update(status="in_progress", conclusion=None)
        self.hub.jobs[1] = [job("Backend privacy cases", status="in_progress"), sum_]
        step = self.step()
        self.assertFalse(self.ask(self.state))
        self.assertEqual(step["status"], handover_file.WAITING)

    def test_main_is_compared_from_the_full_round_on_not_from_the_draft(self):
        self.hub.runs = [
            run(1, BACKEND, created_at="2026-01-02T05:00:00Z"),
            run(2, FLUTTER, created_at="2026-01-02T05:00:01Z"),
            run(20, DESCRIPTION, created_at="2026-01-02T03:00:00Z"),
        ]
        self.hub.jobs[20] = [job("PR description")]
        self.step(["Backend Checks", "Widget Tests", "PR description"])
        self.assertTrue(self.ask(self.state))
        self.assertEqual(self.state["tested"], "2026-01-02T05:00:00Z")

    def test_a_second_pull_request_opened_while_waiting_takes_the_pass_away(self):
        self.hub.pulls = [pull(7), pull(8, base="spec/x")]
        step = self.step()
        self.assertFalse(self.ask(self.state))
        self.assertTrue(self.later(github.SILENT))
        self.fails(step, "2 open pull requests")

    def test_a_step_with_two_checks_needs_both(self):
        self.hub.runs[1].update(status="in_progress", conclusion=None)
        self.hub.of(2, "Golden Tests").update(status="in_progress", conclusion=None)
        step = self.step(WIDGETS)
        self.assertFalse(self.ask(self.state))
        self.hub.of(2, "Golden Tests").update(status="completed", conclusion="success")
        self.assertTrue(self.later())
        self.assertEqual(step["status"], handover_file.PASSED)


class ARedOneFails(Asked):
    def test_it_fails_at_once_with_its_name_and_log(self):
        for ended in github.RED:
            with self.subTest(ended):
                self.setUp()
                self.hub.runs[1].update(status="in_progress", conclusion=None)
                self.hub.of(2, "Golden Tests")["conclusion"] = ended
                self.hub.of(2, "Widget Tests").update(status="queued", conclusion=None)
                step = self.step(WIDGETS)
                self.assertTrue(self.ask(self.state))
                self.assertEqual(step["status"], handover_file.FAILED)
                self.assertIn("Golden Tests is red", step["first_failure"])
                self.assertEqual(step["log"], "https://github.com/log/Golden-Tests")

    def test_a_red_part_fails_it_before_the_other_parts_end(self):
        self.hub.runs[1].update(status="in_progress", conclusion=None)
        self.hub.of(2, "Widget Tests part 3 of 5")["conclusion"] = "failure"
        self.hub.jobs[2] = [j for j in self.hub.jobs[2] if j["name"] != "Widget Tests"]
        step = self.step(WIDGETS)
        self.ask(self.state)
        self.assertIn("Widget Tests part 3 of 5 is red", step["first_failure"])

    def test_a_check_red_only_because_a_part_was_cut_off_is_no_pass(self):
        self.hub.of(1, "Backend privacy cases")["conclusion"] = "cancelled"
        self.hub.of(1, "Backend Checks")["conclusion"] = "failure"
        step = self.step()
        self.ask(self.state)
        self.fails(step, "Backend Checks ended failure")

    def test_a_description_edited_since_is_judged_again(self):
        self.hub.of(2, "Golden Tests")["conclusion"] = "failure"
        step = self.step(WIDGETS)
        self.ask(self.state)
        self.assertEqual(step["status"], handover_file.FAILED)
        again = {"status": "in_progress", "conclusion": None, "run_attempt": 2}
        self.hub.runs[1].update(again)
        self.hub.of(2, "Golden Tests").update(status="queued", conclusion=None)
        self.assertTrue(self.later())
        self.assertEqual(step["status"], handover_file.WAITING)
        self.assertNotIn("first_failure", step)
        self.hub.of(2, "Golden Tests").update(status="completed", conclusion="success")
        self.assertTrue(self.later())
        self.assertEqual(step["status"], handover_file.PASSED)


class TheWaitEnds(Asked):
    def test_no_run_yet_is_waited_for_a_while_then_fails(self):
        self.hub.runs = []
        step = self.step()
        self.assertFalse(self.ask(self.state))
        self.assertFalse(self.later(github.SILENT - 1))
        self.assertTrue(self.later())
        self.fails(step, "no full run on this commit")

    def test_after_an_early_green_one_lost_answer_is_not_a_long_silence(self):
        step = self.step()
        self.assertTrue(self.ask(self.state))
        for _ in range(10):  # the pictures are still drawn
            self.assertFalse(self.later())
        step["status"] = handover_file.WAITING
        self.hub.down = True
        self.assertFalse(self.later())
        self.assertEqual(step["status"], handover_file.WAITING)

    def test_a_red_stays_when_the_pull_request_is_in_doubt(self):
        self.hub.jobs[1][0]["conclusion"] = "failure"
        self.hub.pulls = [pull(7), pull(8)]
        step = self.step()
        self.assertTrue(self.ask(self.state))
        self.fails(step, "Backend tests is red")

    def test_one_check_without_a_run_is_not_waited_for_because_another_has_one(self):
        self.hub.runs = [run(20, DESCRIPTION)]
        self.hub.jobs[20] = [job("PR description")]
        step = self.step(["Widget Tests", "PR description"])
        self.assertFalse(self.ask(self.state))
        self.assertFalse(self.later(github.SILENT - 1))
        self.assertTrue(self.later())
        self.fails(step, "no full run on this commit")

    def test_no_answer_fails_and_one_lost_answer_does_not(self):
        self.hub.down = True
        step = self.step()
        self.assertFalse(self.ask(self.state))
        self.hub.down = False
        self.hub.runs[0].update(status="in_progress", conclusion=None)
        self.hub.jobs[1] = []
        self.assertFalse(self.later(github.SILENT))
        self.hub.down = True
        self.assertFalse(self.later(github.SILENT - 1))
        self.assertTrue(self.later())
        self.fails(step, "did not answer")

    def test_no_error_while_asking_ends_the_run(self):
        for error in (OSError("gone"), promote_live.Refused("no list"), KeyError("x")):
            with self.subTest(error):
                self.setUp()
                step = self.step()
                with unittest.mock.patch.object(github, "read", side_effect=error):
                    self.assertFalse(self.ask(self.state))
                    self.assertTrue(self.later(github.SILENT))
                    self.fails(step, str(error))

    def test_a_check_still_running_long_past_the_usual_fails(self):
        self.hub.runs[0].update(status="in_progress", conclusion=None)
        self.hub.jobs[1] = [job("Backend tests", status="in_progress")]
        step = self.step()
        self.assertFalse(self.ask(self.state))
        self.assertFalse(self.later(github.LONG - 1))
        self.assertTrue(self.later())
        self.fails(step, "not done after 90 minutes")

    def test_turned_back_into_a_draft_nothing_is_waited_for_and_no_green_counts(self):
        for name, change in {
            "still running": {"status": "in_progress", "conclusion": None},
            "cut off": {"status": "completed", "conclusion": "cancelled"},
            "green in the same moment": {},
            "red in its fast checks": {"conclusion": "failure", "status": "completed"},
        }.items():
            with self.subTest(name):
                self.setUp()
                step = self.step()
                self.hub.runs[0].update(status="in_progress", conclusion=None)
                self.hub.jobs[1] = [job("Backend tests", status="in_progress")]
                self.assertFalse(self.ask(self.state))
                self.hub.runs[0].update(change or run(1, BACKEND))
                if not change:
                    self.hub.jobs[1] = [job("Backend Checks")]
                if "red" in name:
                    self.hub.jobs[1] = [job("Backend static", conclusion="failure")]
                self.hub.pulls = [pull(7) | {"draft": True}]
                self.assertTrue(self.later())
                self.assertEqual(step["status"], handover_file.WAITING)
                self.assertTrue(self.state["draft"])
                self.assertFalse(self.later(github.LONG), "it asks no more")
                self.assertEqual(step["status"], handover_file.WAITING)

    def test_marked_ready_while_other_steps_run_the_wait_begins_anew(self):
        self.hub.pulls = [pull(7) | {"draft": True}]
        self.hub.runs = []
        step = self.step()
        self.state["draft"] = True
        self.assertFalse(self.ask(self.state))
        self.assertFalse(self.later(github.LONG))
        self.hub.down = True
        self.assertFalse(self.later(github.LONG))
        self.hub.down, self.hub.pulls = False, [pull(7)]
        self.assertTrue(self.later(github.LONG))
        self.assertFalse(self.state["draft"])
        self.assertFalse(self.later(), "silent only since it is ready")
        self.assertEqual(step["status"], handover_file.WAITING)
        self.hub.runs = [run(1, BACKEND)]
        self.assertTrue(self.later())
        self.assertEqual(step["status"], handover_file.PASSED)

    def test_it_asks_no_more_often_than_it_should(self):
        self.hub.runs = []
        self.step()
        self.ask(self.state)
        with unittest.mock.patch.object(github, "read") as read:
            self.later(github.EVERY - 1)
            read.assert_not_called()


class ThePullRequest(unittest.TestCase):
    def found(self, hub):
        return github.pull_request("piece", "main", HEAD, hub)

    def test_the_one_open_one_into_main_draft_or_not(self):
        hub = FakeGitHub()
        hub.pulls = [pull(7), pull(6, state="closed", head="0" * 40)]
        self.assertEqual(self.found(hub), (7, False))
        hub.pulls[0]["draft"] = True
        self.assertEqual(self.found(hub), (7, True))

    def test_none_is_told_from_one_that_proves_nothing(self):
        for pulls in ([], [pull(7, state="closed", head="0" * 40)]):
            with self.subTest(pulls):
                hub = FakeGitHub()
                hub.pulls = pulls
                self.assertRaises(github.NoPull, self.found, hub)
        for pulls in (
            [pull(7, state="closed")],
            [pull(7, base="spec/x")],
            [pull(7), pull(8)],
            [pull(7), pull(6, state="closed", base="spec/x")],
            {"message": "no"},
            [pull(7), *(pull(n, state="closed", head="0" * 40) for n in range(8, 107))],
        ):
            with self.subTest(pulls):
                hub = FakeGitHub()
                hub.pulls = pulls
                with self.assertRaises(Doubt) as doubt:
                    self.found(hub)
                self.assertNotIsInstance(doubt.exception, github.NoPull)

    def test_one_that_once_had_another_base_proves_nothing(self):
        for events in (
            [{"event": "base_ref_changed"}],
            [{"event": "automatic_base_change_succeeded"}],
            [{"event": "x"}] * 100,
        ):
            with self.subTest(events[0]):
                hub = FakeGitHub()
                hub.events = events
                self.assertRaises(Doubt, self.found, hub)

    def words(self, text, code=0):
        said = SimpleNamespace(returncode=code, stdout="add: Guards changed", stderr="")
        with (
            tempfile.TemporaryDirectory() as tmp,
            unittest.mock.patch.object(
                github.subprocess, "run", return_value=said
            ) as run,
        ):
            file = Path(tmp) / "words.md"
            if text is not None:
                file.write_text(text)
            got = github.words(file)
        self.assertEqual(run.call_args.args[0][1:], ["description-check", str(file)])
        return got

    def test_it_is_opened_as_a_draft_with_its_authors_words(self):
        title, body = self.words(
            "fix(vote): show the whole tick\n\nA player sees it.\n"
        )
        sent = []

        def ask(path, send):
            sent.append((path, send))
            return {"number": 9}

        state = {"onto": "origin/main", "branch": "piece"}
        self.assertEqual(github.open_draft(state, title, body, ask), 9)
        self.assertEqual(
            sent,
            [
                (
                    "pulls",
                    {
                        "title": "fix(vote): show the whole tick",
                        "body": "A player sees it.\n",
                        "head": "piece",
                        "base": "main",
                        "draft": True,
                    },
                )
            ],
        )

    def test_words_github_would_refuse_open_nothing_and_say_what_is_missing(self):
        good = "fix(vote): show the tick\n\nA player sees it.\n"
        for text, code, why in (
            (None, 0, "could not be read"),
            ("The tick\n\nA player sees it.\n", 0, "its first line is the title"),
            ("fix(vote): show the tick\n", 0, "could go wrong"),
            (good, 1, "add: Guards changed"),
        ):
            with self.subTest(why), self.assertRaisesRegex(Doubt, why):
                self.words(text, code)

    def test_githubs_own_words_are_kept_when_it_refuses(self):
        said = {"message": "Validation Failed", "errors": [{"message": "No commits"}]}
        done = SimpleNamespace(returncode=1, stdout=json.dumps(said), stderr="gh: 422")
        with (
            unittest.mock.patch.object(github.subprocess, "run", return_value=done),
            self.assertRaisesRegex(Doubt, "pulls: Validation Failed; No commits"),
        ):
            github.api("pulls", {"title": "x"})


class WhichSteps(unittest.TestCase):
    STEPS = [
        ("server tests", ".", ["just", "test-fast"]),
        ("app tests", "frontend", ["flutter", "test", "a_test.dart"]),
        ("lint", ".", ["just", "check"]),
        ("tap and hold", ".", ["just", "tap-hold"]),
    ]

    def test_what_github_runs_is_not_run_here_too_and_its_checks_come_last(self):
        steps = github.here(self.STEPS, ["backend/apps/onuw/views.py"])
        self.assertEqual(
            [s[0] for s in steps], ["lint", "tap and hold", handover_file.WALL]
        )

    def test_a_change_to_githubs_jobs_does_not_vouch_for_itself(self):
        steps = github.here(self.STEPS, [".github/workflows/x.yml", "a.txt"])
        self.assertEqual(steps[:-1], self.STEPS)
        self.assertEqual(steps[-1][0], handover_file.WALL)

    def test_the_wall_is_every_required_check_and_an_older_answer_never_stands(self):
        for status in (handover_file.WAITING, handover_file.PASSED):
            step = {"what": handover_file.WALL, "status": status}
            github.mark({"steps": [step], "onto": "HEAD"})
            self.assertEqual(step["status"], handover_file.WAITING)
            self.assertIn("PR description", step["github"])

    def test_what_is_required_is_read_where_the_piece_goes_not_from_the_piece(self):
        rule = {"parameters": {"required_status_checks": [{"context": "Its own"}]}}
        theirs = json.dumps({"rules": [{"type": "required_status_checks"} | rule]})
        for code in (0, 1):
            said = SimpleNamespace(returncode=code, stdout=theirs)
            with unittest.mock.patch.object(
                promote_live, "git", return_value=said
            ) as g:
                if code:
                    self.assertRaises(Doubt, github.required, "origin/main")
                else:
                    self.assertEqual(github.required("origin/main"), ["Its own"])
            self.assertTrue(g.call_args.args[1].startswith("origin/main:"))

    def test_each_named_check_is_required_and_runs_what_the_step_runs(self):
        text = {
            n: (REPO / n).read_text() for n in (BACKEND, FLUTTER)
        }  # the jobs of each required check, held to the recipes they call
        required = promote_live.required_checks()
        for names in github.CHECKS.values():
            for name in names:
                self.assertIn(name, required)
        for recipe in ("just test-privacy-wide", "just test\n"):
            self.assertIn(recipe, text[BACKEND])
        for recipe in (
            "just gen-check",
            "just test-harness",
            "just test-widgets",
            "just flutter-test-golden",
            "just screens ${{ matrix.width }} strict",
        ):
            self.assertIn(recipe, text[FLUTTER])
        for name, start in github.PARTS.items():
            self.assertRegex("".join(text.values()), rf"name: {start}\S")
            self.assertIn(name, required)

    def test_every_slow_step_of_a_plan_is_known_as_here_or_github(self):
        changed = [
            "backend/apps/onuw/migrations/0001_a.py",
            "contract_samples/index.json",
            "tool/x.py",
            "frontend/lib/main.dart",
        ]
        here = {"just tap-hold"}
        for what, _, command in piece_check.plan(changed):
            if not piece_check.is_fast(command):
                with self.subTest(what):
                    known = " ".join(command[:2]) in here
                    self.assertNotEqual(known, bool(github.checks_for(command)))


class InTheRun(Tip):
    """The background run beside a GitHub that answers as `answer` says."""

    def play(self, steps, answer, pull=7, draft=False):
        state, path = self.state(steps)
        state["pull"], state["draft"] = pull, draft
        for step in state["steps"]:
            if step["what"] == handover_file.WALL:
                step["github"] = ["Widget Tests"]
        handover_run.publish(state, path)
        numbers = (signal.SIGTERM, signal.SIGHUP, signal.SIGINT)
        for number in numbers:
            self.addCleanup(signal.signal, number, signal.getsignal(number))
        with (
            unittest.mock.patch.object(github, "Asking", lambda: answer),
            unittest.mock.patch.object(handover_run.job_run, "POLL", 0.05),
        ):
            handover_run.background(path)
        return self.finish(path)

    def settle(self, state, **fields):
        for step in state["steps"]:
            if github.waits(step):
                step.update(fields)
                return True
        return False

    def test_a_red_answer_is_in_the_file_while_the_pictures_are_still_drawn(self):
        seen = Path(self.tmp.name) / "seen"
        wait = (
            "import pathlib, shutil, time\n"
            f"file = pathlib.Path({str(self.target)!r})\n"
            "end = time.monotonic() + 30\n"
            "while 'FAILED' not in file.read_text() and time.monotonic() < end:\n"
            "    time.sleep(0.05)\n"
            f"shutil.copy(file, {str(seen)!r})\n"
        )
        steps = [
            ("pictures", ".", [PY, "-c", wait]),
            (handover_file.WALL, ".", [PY, "-c", "raise SystemExit('never run here')"]),
        ]
        began = time.monotonic()

        def answer(state):
            if time.monotonic() - began < 0.5:
                return False
            return self.settle(
                state,
                status=handover_file.FAILED,
                seconds=1,
                first_failure="GitHub: Widget Tests is red: https://x/log",
                log="https://x/log",
            )

        done = self.play(steps, answer)
        # its command would have written its own failure over GitHub's
        self.assertEqual(done["steps"][1]["log"], "https://x/log")
        first = seen.read_text().splitlines()[0]
        self.assertIn("NOT READY", first)
        self.assertIn("Widget Tests is red: https://x/log", first)

    def test_a_green_answer_after_the_local_steps_makes_it_ready(self):
        steps = [
            ("pictures", ".", [PY, "-c", "print('drawn')"]),
            (handover_file.WALL, ".", [PY, "-c", "raise SystemExit(1)"]),
        ]
        calls = []

        def answer(state):
            calls.append(1)
            if state["steps"][0]["status"] != handover_file.PASSED or len(calls) < 9:
                return False
            return self.settle(state, status=handover_file.PASSED, seconds=1)

        self.play(steps, answer)
        text = self.target.read_text()
        self.assertTrue(text.startswith("**READY**"), text[:200])
        self.assertIn(f"| passed | 1 s | GitHub | {handover_file.WALL} |", text)
        self.assertRegex(text, r"\| passed \| .* \| here \| pictures")

    def test_a_green_heard_before_the_local_steps_ended_is_asked_for_again(self):
        def red(hub):
            hub.runs.append(run(21, DESCRIPTION, conclusion="failure"))
            hub.jobs[21] = [job("PR description", conclusion="failure")]

        def closed(hub):
            hub.pulls = [pull(7, state="closed")]

        def pushed_over(hub):
            hub.pulls = [pull(7, head="0" * 40)]

        steps = [
            ("pictures", ".", [PY, "-c", "import time; time.sleep(0.5)"]),
            (handover_file.WALL, ".", ["GitHub"]),
        ]
        names = ["Widget Tests", "PR description"]
        for change, first in (
            (None, "**READY"),
            (red, "PR description is red"),
            (closed, "#7 had this commit and is closed. Fix: reopen it"),
            (pushed_over, "is at 000000000"),
        ):
            with self.subTest(getattr(change, "__name__", "nothing changed")):
                hub, heard = FakeGitHub(), []
                hub.runs.append(run(20, DESCRIPTION))
                hub.jobs[20] = [job("PR description")]
                asking = github.Asking(
                    Proof(
                        promote_live.git,
                        hub,
                        github.REPO,
                        promote_live.required_checks(),
                    )
                )

                def answer(state, hub=hub, heard=heard, asking=asking, change=change):
                    wall = state["steps"][1]
                    wall["github"] = names
                    seen = {"head": HEAD, "branch": "piece", "onto": "origin/main"}
                    said = asking(state | seen)
                    if wall["status"] == handover_file.PASSED and not heard:
                        heard.append(state["steps"][0]["status"])
                        if change:
                            change(hub)
                    return said

                with (
                    unittest.mock.patch.object(github, "EVERY", 0.05),
                    unittest.mock.patch.object(github, "SILENT", 0.5),
                ):
                    self.play(steps, answer)
                self.assertEqual(heard, [handover_file.WAITING], "green came first")
                line = self.target.read_text().splitlines()[0]
                self.assertIn(first, line)

    def test_without_one_or_on_a_draft_it_draws_and_ends_for_the_review_and_asks_github_nothing(
        self,
    ):
        steps = [
            ("pictures", ".", [PY, "-c", "print('drawn')"]),
            (handover_file.WALL, ".", ["GitHub"]),
        ]
        asking, calls = (
            github.Asking(unittest.mock.Mock(side_effect=AssertionError)),
            [],
        )

        def answer(state):
            calls.append(1)
            if len(calls) > 200:
                raise RuntimeError("the run waits for a pull request nobody opened")
            return asking(state)

        for pull_, why in (
            (None, "no pull request yet"),
            (
                7,
                "#7 is a draft: read it, then mark it ready: GitHub then runs the full",
            ),
        ):
            with (
                self.subTest(why),
                unittest.mock.patch.object(github, "SILENT", 0),
            ):
                calls.clear()
                done = self.play(steps, answer, pull=pull_, draft=bool(pull_))
                self.assertEqual(done["steps"][0]["status"], handover_file.PASSED)
                first = self.target.read_text().splitlines()[0]
                self.assertRegex(first, rf"NOT READY.*REVIEW NOW: .*{why}")

    def test_a_failure_on_a_draft_is_a_failure(self):
        state, _ = self.state(
            [("pictures", ".", [PY]), (handover_file.WALL, ".", ["GitHub"])]
        )
        state["pull"], state["draft"] = 7, True
        for status, verdict in (("FAILED", "FAILED"), ("PASSED", "REVIEW")):
            state["steps"][0]["status"] = getattr(handover_file, status)
            self.assertEqual(handover_file.verdict(state), verdict)

    def test_marked_ready_while_the_sheets_are_drawn_the_same_run_asks_github(self):
        drawn = Path(self.tmp.name) / "drawn"
        steps = [
            ("pictures", ".", [PY, "-c", f"open({str(drawn)!r}, 'w').write('x')"]),
            (handover_file.WALL, ".", ["GitHub"]),
        ]
        hub = FakeGitHub()
        hub.pulls = [pull(7, head=self.head) | {"draft": True}]
        asking = github.Asking(unittest.mock.Mock(api=hub))

        def answer(state):
            state["onto"] = "origin/main"
            if drawn.exists():
                hub.pulls = [pull(7, head=self.head)]
            if not state["draft"]:
                return self.settle(state, status=handover_file.PASSED, seconds=1)
            return asking(state)

        # EVERY as it is: the last question is asked right before the run would end
        done = self.play(steps, answer, draft=True)
        self.assertFalse(done["draft"])
        self.assertTrue(self.target.read_text().startswith("**READY**"))

    def test_a_red_step_without_a_pull_request_leaves_nothing_said_to_be_running(self):
        steps = [
            ("pictures", ".", [PY, "-c", "raise SystemExit(1)"]),
            (handover_file.WALL, ".", ["GitHub"]),
        ]
        self.play(steps, lambda state: False, pull=None)
        first = self.target.read_text().splitlines()[0]
        self.assertIn("`pictures` FAILED", first)
        self.assertNotIn("still run", first)

    def test_the_file_says_so_once_only_github_still_runs(self):
        steps = [
            ("pictures", ".", [PY, "-c", "print('drawn')"]),
            (handover_file.WALL, ".", ["GitHub"]),
        ]
        seen = []

        def answer(state):
            if state["steps"][0]["status"] != handover_file.PASSED:
                return False
            seen.append(self.target.read_text().splitlines()[0])
            return len(seen) > 1 and self.settle(
                state, status=handover_file.PASSED, seconds=1
            )

        self.play(steps, answer)
        self.assertRegex(seen[-1], r"^\*\*NOT READY\*\*: ON GITHUB: ")


del Tip  # its own tests run in test_handover_run.py


if __name__ == "__main__":
    unittest.main()
