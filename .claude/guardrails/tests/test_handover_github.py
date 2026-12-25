"""What `just handover` takes from GitHub (tool/handover_github.py): only a completed success
of the named required check on exactly the tip's commit; everything else runs here.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import copy
import io
import re
import signal
import subprocess
import sys
import time
import unittest
import unittest.mock
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import by_path  # noqa: E402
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
WIDGETS = ["Widget Tests", "Golden Tests"]
A_DRAFT = "#7 is a draft: mark it ready first: GitHub then runs the full round"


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
            "steps": [step],
        }
        return step

    def later(self, seconds=github.EVERY):
        self.clock.now += seconds
        return self.ask(self.state)

    def runs_here(self, step, why):
        self.assertEqual(step["status"], handover_file.WAITING)
        self.assertNotIn("github", step)
        self.assertNotIn("by", step)
        self.assertIn(why, step["here"])


class OnlyAGreenPasses(Asked):
    def test_a_completed_success_on_this_commit_passes(self):
        step = self.step()
        self.assertTrue(self.ask(self.state))
        self.assertEqual((step["status"], step["by"]), (handover_file.PASSED, "GitHub"))

    def test_every_other_ending_of_the_check_runs_here(self):
        for ended in ("skipped", "cancelled", "neutral", "stale", "action_required"):
            with self.subTest(ended):
                self.setUp()
                self.hub.of(2, "End-to-end Harness")["conclusion"] = ended
                step = self.step(["End-to-end Harness"])
                self.ask(self.state)
                self.runs_here(step, ended)

    def test_a_check_that_is_missing_from_a_finished_run_runs_here(self):
        self.hub.jobs[2] = [
            j for j in self.hub.jobs[2] if j["name"] != "End-to-end Harness"
        ]
        step = self.step(["End-to-end Harness"])
        self.ask(self.state)
        self.runs_here(step, "did not run")

    def test_two_jobs_of_one_name_run_here(self):
        self.hub.jobs[2].append(job("End-to-end Harness"))
        step = self.step(["End-to-end Harness"])
        self.ask(self.state)
        self.runs_here(step, "2 jobs")

    def test_a_name_that_is_not_required_runs_here(self):
        step = self.step(["Backend privacy cases"])
        self.ask(self.state)
        self.runs_here(step, "not a required check")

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
                self.runs_here(step, "no full run on this commit")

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
        self.assertIn("github", step)
        self.hub.runs.append(run(3, BACKEND))
        self.hub.jobs[3] = [job("Backend Checks")]
        self.assertTrue(self.later())
        self.assertEqual(step["status"], handover_file.PASSED)

    def test_a_second_pull_request_opened_while_waiting_takes_the_pass_away(self):
        self.hub.pulls = [pull(7), pull(8, base="spec/x")]
        step = self.step()
        self.assertFalse(self.ask(self.state))
        self.assertTrue(self.later(github.SILENT))
        self.runs_here(step, "is not one")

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

    def test_a_check_red_only_because_a_part_was_cut_off_runs_here(self):
        self.hub.of(1, "Backend privacy cases")["conclusion"] = "cancelled"
        self.hub.of(1, "Backend Checks")["conclusion"] = "failure"
        step = self.step()
        self.ask(self.state)
        self.runs_here(step, "Backend Checks ended failure")


class TheWaitEnds(Asked):
    def test_no_run_yet_is_waited_for_a_while_then_runs_here(self):
        self.hub.runs = []
        step = self.step()
        self.assertFalse(self.ask(self.state))
        self.assertFalse(self.later(github.SILENT - 1))
        self.assertTrue(self.later())
        self.runs_here(step, "no full run on this commit")

    def test_no_answer_runs_here_and_one_lost_answer_does_not(self):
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
        self.runs_here(step, "did not answer")

    def test_no_error_while_asking_ends_the_run(self):
        for error in (OSError("gone"), promote_live.Refused("no list"), KeyError("x")):
            with self.subTest(error):
                self.setUp()
                step = self.step()
                with unittest.mock.patch.object(github, "read", side_effect=error):
                    self.assertFalse(self.ask(self.state))
                    self.assertTrue(self.later(github.SILENT))
                self.runs_here(step, str(error))

    def test_a_check_still_running_long_past_the_usual_runs_here(self):
        self.hub.runs[0].update(status="in_progress", conclusion=None)
        self.hub.jobs[1] = [job("Backend tests", status="in_progress")]
        step = self.step()
        self.assertFalse(self.ask(self.state))
        self.assertFalse(self.later(github.LONG - 1))
        self.assertTrue(self.later())
        self.runs_here(step, "not done after 20 minutes")

    def test_turned_back_into_a_draft_it_stops_at_the_next_asking(self):
        for name, change in {
            "still running": {"status": "in_progress", "conclusion": None},
            "cut off": {"status": "completed", "conclusion": "cancelled"},
            "green in the same moment": {},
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
                self.hub.pulls = [pull(7) | {"draft": True}]
                with self.assertRaises(github.Stopped) as end:
                    self.later()
                self.assertEqual(str(end.exception), A_DRAFT)
                self.assertEqual(step["status"], handover_file.WAITING)
                self.assertNotIn("here", step)

    def test_it_asks_no_more_often_than_it_should(self):
        self.hub.runs = []
        self.step()
        self.ask(self.state)
        with unittest.mock.patch.object(github, "read") as read:
            self.later(github.EVERY - 1)
            read.assert_not_called()


class WhichSteps(unittest.TestCase):
    def state(self, changed, *commands):
        return {
            "branch": "piece",
            "onto": "origin/main",
            "head": HEAD,
            "changed": changed,
            "steps": [
                {"what": "x", "status": handover_file.WAITING, "part": "slow"}
                | {"command": c}
                for c in commands
            ],
        }

    def test_the_slow_tests_are_asked_for_and_the_rest_stays_here(self):
        state = self.state(
            ["backend/apps/onuw/views.py"],
            ["just", "test-fast"],
            ["just", "tap-hold"],
            ["just", "test-guardrails"],
            [PY, "tool/handover_pictures.py"],
        )
        said = github.mark(state, FakeGitHub())
        self.assertIn("#7", said)
        self.assertEqual(
            ["github" in s for s in state["steps"]], [True, False, False, False]
        )

    def test_a_change_to_the_checks_does_not_vouch_for_itself(self):
        for path in (
            "tool/handover_github.py",
            ".github/workflows/flutter-tests.yml",
            ".claude/guardrails/tests/test_handover.py",
            "frontend/justfile",
            "backend/tests/conftest.py",
            "frontend/pubspec.yaml",
        ):
            with self.subTest(path):
                state = self.state([path, "a.txt"], ["just", "test-fast"])
                self.assertIn(path, github.mark(state, FakeGitHub()))
                self.assertNotIn("github", state["steps"][0])

    def test_without_one_open_pull_request_into_main_it_runs_here(self):
        for pulls in (
            [],
            [pull(7, base="spec/x")],
            [pull(7), pull(8)],
            [pull(7) | {"draft": True}, pull(8)],
            [pull(7), pull(6, state="closed", base="spec/x")],
            [pull(7, state="closed")],
            {"message": "no"},
        ):
            with self.subTest(pulls):
                hub = FakeGitHub()
                hub.pulls = pulls
                state = self.state(["a.txt"], ["just", "test-fast"])
                self.assertIn("GitHub was not asked", github.mark(state, hub))
                self.assertNotIn("github", state["steps"][0])
                self.assertNotIn("draft", state)

    def test_on_a_draft_no_slow_step_may_start_whatever_it_is(self):
        hub = FakeGitHub()
        hub.pulls = [pull(7) | {"draft": True}, pull(6, state="closed")]
        for changed, command in (
            ("a.txt", ["just", "test-fast"]),
            ("a.txt", [PY, "tool/handover_pictures.py"]),
            ("tool/handover.py", ["just", "test-guardrails"]),
        ):
            with self.subTest(command):
                state = self.state([changed], command)
                self.assertEqual(github.mark(state, hub), A_DRAFT)
                self.assertEqual(state["draft"], A_DRAFT)
                self.assertNotIn("github", state["steps"][0])
        for state in (self.state(["a.txt"]), self.state(["a.txt"], ["just", "lint"])):
            for step in state["steps"]:
                step["part"] = "fast"
            self.assertEqual(github.mark(state, hub), "")
            self.assertNotIn("draft", state)

    def test_no_answer_is_no_draft(self):
        hub = FakeGitHub()
        hub.down = True
        state = self.state(["a.txt"], ["just", "test-fast"])
        self.assertIn("did not answer", github.mark(state, hub))
        self.assertNotIn("draft", state)

    def test_an_older_pull_request_of_another_commit_does_not_matter(self):
        hub = FakeGitHub()
        hub.pulls = [pull(7), pull(6, state="closed", head="0" * 40)]
        state = self.state(["a.txt"], ["just", "test-fast"])
        self.assertIn("on pull request #7", github.mark(state, hub))
        self.assertIn("github", state["steps"][0])

    def test_a_list_that_may_be_cut_short_proves_nothing(self):
        for name in ("pulls", "events"):
            with self.subTest(name):
                hub = FakeGitHub()
                more = [pull(n, state="closed", head="0" * 40) for n in range(8, 107)]
                full = {"pulls": [pull(7), *more], "events": [{"event": "x"}] * 100}
                setattr(hub, name, full[name])
                state = self.state(["a.txt"], ["just", "test-fast"])
                self.assertIn("GitHub was not asked", github.mark(state, hub))
                self.assertNotIn("github", state["steps"][0])

    def test_one_that_once_had_another_base_runs_here(self):
        for event in ("base_ref_changed", "automatic_base_change_succeeded"):
            with self.subTest(event):
                hub = FakeGitHub()
                hub.events = [{"event": event}]
                state = self.state(["a.txt"], ["just", "test-fast"])
                self.assertIn("another base", github.mark(state, hub))
                self.assertNotIn("github", state["steps"][0])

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
        here = {"just test-guardrails", "just tap-hold"}
        for what, _, command in piece_check.plan(changed):
            if not piece_check.is_fast(command):
                with self.subTest(what):
                    known = " ".join(command[:2]) in here
                    self.assertNotEqual(known, bool(github.checks_for(command)))


class InTheRun(Tip):
    """The background run beside a GitHub that answers as `answer` says."""

    def play(self, steps, answer):
        state, path = self.state(steps)
        for step in state["steps"]:
            if step["what"].startswith("on github"):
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
                del step["github"]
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
            ("on github", ".", [PY, "-c", "raise SystemExit('never run here')"]),
        ]
        began = time.monotonic()

        def answer(state):
            if time.monotonic() - began < 0.5:
                return False
            return self.settle(
                state,
                status=handover_file.FAILED,
                by="GitHub",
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
            ("on github", ".", [PY, "-c", "raise SystemExit(1)"]),
        ]
        calls = []

        def answer(state):
            calls.append(1)
            if state["steps"][0]["status"] != handover_file.PASSED or len(calls) < 9:
                return False
            return self.settle(
                state, status=handover_file.PASSED, by="GitHub", seconds=1
            )

        self.play(steps, answer)
        text = self.target.read_text()
        self.assertTrue(text.startswith("**READY**"), text[:200])
        self.assertIn("| passed | 1 s | GitHub | on github |", text)
        self.assertRegex(text, r"\| passed \| .* \| here \| pictures")

    def test_a_second_hand_over_still_says_who_passed_it(self):
        was = {"status": handover_file.PASSED, "seconds": 1, "command": ["a"]}
        for kept in ({"by": "GitHub"}, {"here": "it was skipped"}):
            step = handover_run.steps_state(
                [("on github", ".", ["a"])],
                lambda command: False,
                {"steps": [was | kept]},
                False,
            )[0]
            self.assertEqual(kept.items() & step.items(), kept.items())

    def test_a_step_github_will_not_answer_runs_here_and_says_why(self):
        ran = Path(self.tmp.name) / "ran"
        steps = [("on github", ".", [PY, "-c", f"open({str(ran)!r}, 'w')"])]
        self.play(steps, lambda state: self.settle(state, here="it was skipped"))
        self.assertTrue(ran.exists())
        self.assertIn("(run here: it was skipped)", self.target.read_text())

    def test_turned_back_into_a_draft_the_run_ends_and_says_so(self):
        steps = [
            ("pictures", ".", [PY, "-c", "import time; time.sleep(300)"]),
            ("on github", ".", [PY, "-c", "raise SystemExit('never run here')"]),
        ]

        def answer(state):
            if state["steps"][0]["status"] == handover_file.RUNNING:
                raise github.Stopped(A_DRAFT)
            return False

        began = time.monotonic()
        done = self.play(steps, answer)
        self.assertLess(time.monotonic() - began, 60)
        self.assertEqual(done["run"]["stopped"], A_DRAFT)
        for step in done["steps"]:
            self.assertEqual(step["status"], handover_file.WAITING)
        first = self.target.read_text().splitlines()[0]
        self.assertIn("NOT READY", first)
        self.assertIn(A_DRAFT, first)

    def test_on_a_draft_the_fast_steps_run_and_no_slow_one_starts(self):
        handover = by_path.load(REPO / "tool" / "handover.py")
        steps = [
            ("lint", ".", [PY, "-c", "print('fast')"]),
            ("pictures", ".", [PY, "-c", "print('drawn')"]),
        ]
        for draft in (A_DRAFT, ""):
            with self.subTest(draft=draft):
                state, path = self.state(steps)
                state |= {"draft": draft} if draft else {}
                said = io.StringIO()
                with (
                    contextlib.redirect_stdout(said),
                    unittest.mock.patch.object(handover_run, "start") as start,
                ):
                    ended = handover.run(state, path, time.monotonic())
                    if draft:
                        self.assertEqual(
                            handover.report(state, path, self.target, ended), 1
                        )
                self.assertEqual(start.called, not draft)
                self.assertEqual(
                    [s["status"] for s in state["steps"]],
                    [handover_file.PASSED, handover_file.WAITING],
                )
                if draft:
                    self.assertIn(A_DRAFT, said.getvalue())
                    self.assertIn(A_DRAFT, self.target.read_text().splitlines()[0])


del Tip  # its own tests run in test_handover_run.py


if __name__ == "__main__":
    unittest.main()
