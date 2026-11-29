"""Jobs (tool/jobs.py on tool/job_run.py): a long command starts and returns at once with a
name; asking returns what finished and the first failure as soon as it is printed, never
past tool/foreground.py's bound; one command says where a job stands; a run killed outright
is cleaned up; the long recipes are jobs for a helper and run in the foreground everywhere
else (GitHub, a terminal, inside another job).

Every test has its own queue folder (`HEAVY_DIR`) and worktree. Waits are for a thing to
happen, never for a time.

Run with: python3 -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest
import unittest.mock
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
import foreground  # noqa: E402
import heavy  # noqa: E402
import job_run  # noqa: E402
import jobs  # noqa: E402

PY = sys.executable
HELPER = {"CLAUDECODE": "1", "HEAVY_REPORT": "0.2", "HEAVY_SAMPLE": "0.1"}
NOT_HELPER = ("CI", "HEAVY_SLOT", "HEAVY_JOB", "HEAVY_SAY_FD", "JOB_FOREGROUND")


def until(condition, what, seconds=30.0):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if condition():
            return
        time.sleep(0.05)
    raise AssertionError(f"never happened: {what}")


def gone(pid: int) -> bool:
    """Dead: no process, or a zombie (the container's first process never reaps)."""
    try:
        stat = Path(f"/proc/{pid}/stat").read_text()
    except OSError:
        return True
    return stat.rsplit(")", 1)[1].split()[0] == "Z"


class Job(unittest.TestCase):
    """A helper's shell (CLAUDECODE set) in a worktree of its own, with its own queue."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.root = self.tmp / "work"
        self.root.mkdir()
        subprocess.run(["git", "init", "-q", str(self.root)], check=True)
        env = {k: v for k, v in os.environ.items() if k not in NOT_HELPER}
        env.update(HELPER, HEAVY_DIR=str(self.tmp / "queue"), HEAVY_SLOTS="2")
        patch = unittest.mock.patch.dict(os.environ, env, clear=True)
        patch.start()
        self.addCleanup(patch.stop)
        self.addCleanup(self.stop_all)

    def stop_all(self):
        for path in jobs.jobs_dir().glob("*/state.json"):
            info = job_run.holder(jobs.lock_of(path))
            if info:
                job_run.stop(info, jobs.lock_of(path))
        shutil.rmtree(self.tmp, ignore_errors=True)

    def py(self, code: str) -> list[str]:
        return [PY, "-c", code]

    def gate(self, name: str) -> tuple[Path, str]:
        go = self.tmp / name
        return (
            go,
            f"import os, time\nwhile not os.path.exists({str(go)!r}): time.sleep(0.05)",
        )

    def start(self, name, steps, queue=True) -> Path:
        path, how = jobs.create(name, steps, self.root, queue)
        self.assertEqual(how, "started")
        return path

    def ask(self, job: str) -> tuple[int, str]:
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = jobs.ask(job)
        return code, out.getvalue()

    def ended(self, path: Path) -> dict:
        until(lambda: not jobs.alive(path), "the job ended")
        return job_run.load(path)


class Starting(Job):
    def test_a_front_in_a_helpers_shell_returns_at_once_with_a_name_and_a_result_file(
        self,
    ):
        go, wait = self.gate("go")
        began = time.monotonic()
        done = subprocess.run(
            [
                PY,
                str(REPO / "tool" / "jobs.py"),
                "front",
                "screens",
                "--",
                PY,
                "-c",
                wait,
            ],
            cwd=self.root,
            capture_output=True,
            text=True,
            timeout=30,
        )
        self.assertLess(time.monotonic() - began, 15, "it returned at once")
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertIn("job screens-1 started", done.stdout)
        self.assertIn("just heavy --ask screens-1", done.stdout)
        path = jobs.jobs_dir() / "screens-1" / "state.json"
        self.assertTrue(jobs.alive(path), "the command goes on without the starter")
        first = jobs.result_of(path).read_text().splitlines()[0]
        self.assertRegex(first, r"^\*\*(QUEUED|RUNNING)\*\*")
        go.write_text("")
        self.assertEqual(jobs.verdict(self.ended(path)), "PASSED")
        self.assertTrue(jobs.result_of(path).read_text().startswith("**PASSED**"))

    def test_everywhere_but_a_helpers_shell_the_front_runs_the_command_itself(self):
        for extra in (
            {"CI": "true"},
            {"HEAVY_SLOT": "1"},
            {"HEAVY_JOB": "x"},
            {"CLAUDECODE": ""},
        ):
            env = {**os.environ, **extra}
            done = subprocess.run(
                [PY, str(REPO / "tool" / "jobs.py"), "front", "t", "--", PY, "-c",
                 "print('ran here'); raise SystemExit(4)"],
                cwd=self.root, env=env, capture_output=True, text=True, timeout=30,
            )  # fmt: skip
            self.assertEqual(
                (done.returncode, done.stdout.strip()), (4, "ran here"), extra
            )
        self.assertEqual(list(jobs.jobs_dir().glob("*/state.json")), [])

    def test_why_it_runs_here_is_said_for_each_place(self):
        self.assertEqual(jobs.foreground_reason({"CLAUDECODE": "1"}), "")
        self.assertIn("GitHub", jobs.foreground_reason({"CLAUDECODE": "1", "CI": "1"}))
        self.assertIn(
            "job", jobs.foreground_reason({"CLAUDECODE": "1", "HEAVY_JOB": "a"})
        )
        self.assertIn("terminal", jobs.foreground_reason({}))
        self.assertTrue(jobs.foreground_reason({"CLAUDECODE": "1"}, ["--list"]))

    def test_the_same_command_attaches_to_its_run_and_after_it_returns_its_result(self):
        ran = self.tmp / "ran"
        go, wait = self.gate("go")
        steps = [
            ("count", self.root, self.py(f"open({str(ran)!r}, 'a').write('x')\n{wait}"))
        ]
        path = self.start("count", steps)
        self.assertEqual(
            jobs.create("count", steps, self.root, True), (path, "running")
        )
        go.write_text("")
        self.ended(path)
        self.assertEqual(jobs.create("count", steps, self.root, True), (path, "done"))
        self.assertEqual(ran.read_text(), "x", "it ran once")
        again, how = jobs.create("count", steps, self.root, True, again=True)
        self.assertEqual(how, "started")
        self.ended(again)
        self.assertEqual(ran.read_text(), "xx")


class Asking(Job):
    def test_a_failure_is_said_as_soon_as_it_is_printed_while_the_job_goes_on(self):
        go, wait = self.gate("go")
        code = (
            f"print('FAILED tests/test_x.py::test_vote', flush=True)\n{wait}\nexit(1)"
        )
        path = self.start("suite", [("suite", self.root, self.py(code))])
        said, out = self.ask("suite-1")
        self.assertEqual(said, 1)
        self.assertIn(
            "FAILING (it goes on): suite: FAILED tests/test_x.py::test_vote", out
        )
        self.assertTrue(jobs.alive(path), "the job was not stopped by being asked")
        go.write_text("")
        said, out = self.ask("suite-1")
        self.assertEqual(said, 1)
        self.assertIn("first failure: FAILED tests/test_x.py::test_vote", out)

    def test_an_ask_never_holds_past_the_bound_and_says_what_finished(self):
        go, wait = self.gate("go")
        path = self.start(
            "two",
            [("quick", self.root, self.py("pass")), ("long", self.root, self.py(wait))],
        )
        began = time.monotonic()
        with unittest.mock.patch.object(foreground, "FOREGROUND_SECONDS", 4):
            said, out = self.ask("two-1")
        self.assertEqual(said, 3, out)
        self.assertLessEqual(time.monotonic() - began, 4.5)
        self.assertIn("passed in", out)
        self.assertIn("now step 2 of 2, long", out)
        self.assertIn("ask again", out)
        self.assertLessEqual(jobs.stretches(path)[-1]["seconds"], 4.5)
        go.write_text("")
        self.assertEqual(self.ask("two-1")[0], 0)

    def test_steps_run_in_order_and_stop_at_the_first_failure(self):
        later = self.tmp / "later"
        path = self.start(
            "steps",
            [
                ("one", self.root, self.py("pass")),
                (
                    "two",
                    self.root,
                    self.py("print('lib/a.py:3: bad'); raise SystemExit(1)"),
                ),
                ("three", self.root, self.py(f"open({str(later)!r}, 'w')")),
            ],
        )
        state = self.ended(path)
        self.assertEqual(
            [s["status"] for s in state["steps"]],
            ["passed", "FAILED", job_run.SKIPPED],
        )
        self.assertEqual(state["steps"][1]["first_failure"], "lib/a.py:3: bad")
        self.assertFalse(later.exists())


class Standing(Job):
    def test_one_command_says_queued_behind_how_many_then_running_then_done(self):
        go_a, wait_a = self.gate("a")
        go_b, wait_b = self.gate("b")
        with unittest.mock.patch.dict(os.environ, {"HEAVY_SLOTS": "1"}):
            first = self.start("first", [("first", self.root, self.py(wait_a))])
            until(lambda: "slot" in self.status("first-1"), "the first holds the slot")
            second = self.start("second", [("second", self.root, self.py(wait_b))])
            until(
                lambda: "queued: number 1 in line (0 ahead of it)"
                in self.status("second-1"),
                "the second says it is queued",
            )
            self.assertTrue(jobs.result_of(second).read_text().startswith("**QUEUED**"))
            go_a.write_text("")
            self.ended(first)
            until(lambda: "in slot 1" in self.status("second-1"), "the second runs")
            go_b.write_text("")
            self.ended(second)
            self.assertIn("PASSED", self.status("second-1"))

    def status(self, job: str) -> str:
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            jobs.status(job)
        return out.getvalue()

    def test_the_queues_status_lists_the_jobs_that_run(self):
        go, wait = self.gate("go")
        self.start("lister", [("lister", self.root, self.py(wait))])
        self.assertIn("job lister-1", "\n".join(jobs.listing()))
        go.write_text("")


class KilledOutright(Job):
    def test_a_run_killed_hard_leaves_nothing_running_and_says_stopped(self):
        """#277's review: `kill -9` of the run left its step's child running and the file
        saying RUNNING for ever. The run's warden stops all that carries its mark."""
        pid_file = self.tmp / "pid"
        step = ["sh", "-c", f"sleep 120 & echo $! > {pid_file}; wait"]
        path = self.start("hard", [("hard", self.root, step)])
        until(pid_file.exists, "the step started its child")
        stray = int(pid_file.read_text())
        os.kill(job_run.holder(jobs.lock_of(path))["pid"], signal.SIGKILL)
        until(lambda: gone(stray), "the warden stopped the child the step left")
        state = self.ended(path)
        self.assertEqual(jobs.verdict(state), "STOPPED")
        self.assertIn("killed outright", state["run"]["stopped"])
        self.assertTrue(jobs.result_of(path).read_text().startswith("**STOPPED**"))


class TheRecipes(unittest.TestCase):
    """The long recipes are jobs for a helper: each is `tool/jobs.py front`."""

    LONG = {
        "justfile": [
            "test", "gate-full", "play-through", "phone-frames", "speed-verdict",
            "tap-hold", "phone-timing", "prove-guards", "models",
        ],
        "backend/justfile": ["test-backend", "test-fast", "test-cov"],
        "frontend/justfile": ["screens", "flutter-test", "flutter-test-cov", "test-harness"],
    }  # fmt: skip

    def test_each_long_recipe_starts_as_a_job_for_a_helper(self):
        for name, recipes in self.LONG.items():
            dump = subprocess.run(
                ["just", "--justfile", str(REPO / name), "--dump", "--dump-format", "json"],
                capture_output=True, text=True, check=True,
            ).stdout  # fmt: skip
            found = json.loads(dump)["recipes"]
            for recipe in recipes:
                body = json.dumps(found[recipe]["body"])
                self.assertIn("jobs.py", body, f"{name}: `{recipe}` is not a job")
                self.assertIn("front", body, f"{name}: `{recipe}` is not a job")

    def test_piece_check_runs_its_slow_steps_as_a_job(self):
        source = (REPO / "tool" / "piece_check.py").read_text()
        self.assertIn("jobs.create(", source)
        self.assertIn("foreground_reason", source)


class TheBound(unittest.TestCase):
    def test_the_bound_is_one_number_in_one_place(self):
        hits = []
        for path in [
            *(REPO / "tool").rglob("*.py"),
            *(REPO / ".claude" / "hooks").glob("*.py"),
        ]:
            if path.name != "foreground.py" and re.search(
                r"(?m)^\s*\w*(SECONDS|BOUND)\w*\s*=\s*2[67]\d\b", path.read_text()
            ):
                hits.append(str(path.relative_to(REPO)))
        self.assertEqual(
            hits, [], "the bound is tool/foreground.py's FOREGROUND_SECONDS"
        )

    def test_no_recorded_foreground_piece_of_this_worktree_went_over_the_bound(self):
        """A run a helper waited on in its own shell is recorded with its time (tool/heavy.py,
        `foreground`), and an answer of a job too (its foreground.jsonl): one over the bound
        in this worktree fails, naming it. Fix: make it a job (`tool/jobs.py front` in its
        recipe, or `just heavy --start`)."""
        limit = foreground.FOREGROUND_SECONDS + 5
        over = [
            f"`{row['name']}` held a helper {row['foreground']} s"
            for row in heavy.history(heavy.state_dir())
            if row.get("root") == str(REPO) and row.get("foreground", 0) > limit
        ]
        for path in jobs.jobs_dir().glob("*/state.json"):
            if (job_run.load(path) or {}).get("root") == str(REPO):
                over += [
                    f"{path.parent.name}: {s['what']} held a helper {s['seconds']} s"
                    for s in jobs.stretches(path)
                    if s["seconds"] > limit
                ]
        self.assertEqual(over, [], "Fix: make it a job (tool/jobs.py)")

    def test_piece_checks_foreground_steps_fit_the_bound(self):
        import piece_check

        now = [
            piece_check.guess(w, c)
            for w, _, c in piece_check.plan(
                ["backend/a.py", "frontend/lib/a.dart", "tool/x.py"]
            )
            if piece_check.is_fast(c)
        ]
        self.assertTrue(now, "the plan has steps it runs now")
        self.assertLessEqual(sum(now), foreground.FOREGROUND_SECONDS)


if __name__ == "__main__":
    unittest.main()
