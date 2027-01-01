"""Jobs (tool/jobs.py on tool/job_run.py): a long command starts and returns at once with a
name; asking returns what finished and the first failure as soon as it is printed, never
past tool/foreground.py's bound; one command says where a job stands; a run killed outright
is cleaned up; the long recipes are jobs for a helper and run in the foreground everywhere
else (GitHub, a terminal, inside another job).

Every test has its own queue folder (`HEAVY_DIR`) and worktree. Waits are for a thing to
happen, never for a time.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import fcntl
import io
import json
import os
import queue
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import types
import unittest
import unittest.mock
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import foreground  # noqa: E402
import heavy  # noqa: E402
import job_ask  # noqa: E402
import job_run  # noqa: E402
import jobs  # noqa: E402
from job_run import FAILED  # noqa: E402
from waits import BOUND, gone, until  # noqa: E402

PY = sys.executable
HELPER = {"CLAUDECODE": "1", "HEAVY_REPORT": "0.2", "HEAVY_SAMPLE": "0.1"}
NOT_HELPER = ("CI", "HEAVY_SLOT", "HEAVY_JOB", "HEAVY_SAY_FD", "JOB_FOREGROUND")


class Clock:
    """The time follow() waits, counted: each of its polls adds its seconds and returns at
    once. Nothing else is skipped or counted: a wait for a lock is a real one, and real
    time in git or /proc is not in the count. No real time passes between two polls, so
    another process must already be where the test needs it before the ask."""

    def __init__(self, bound: float):
        self.bound, self.slept = bound, 0.0

    def monotonic(self) -> float:
        return self.slept

    def sleep(self, seconds: float) -> None:
        self.slept += seconds
        if self.slept > self.bound:
            raise AssertionError(
                f"follow() polled for {self.slept:.1f} s, past its bound of {self.bound} s."
                " Fix: job_run.py follow() ends a poll or two before foreground.left is 0"
            )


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
        self.stop_running()
        shutil.rmtree(self.tmp, ignore_errors=True)

    def stop_running(self):
        for path in jobs.jobs_dir().glob("*/state.json"):
            info = job_run.holder(jobs.lock_of(path))
            if info:
                job_run.stop(info, jobs.lock_of(path))

    def py(self, code: str) -> list[str]:
        return [PY, "-c", code]

    def gate(self, name: str) -> tuple[Path, str]:
        """A step that waits for `go`; it writes `<name>.started` first, which says the
        queue let it into a slot."""
        go = self.tmp / name
        started = self.tmp / f"{name}.started"
        return (
            go,
            f"import os, time\nopen({str(started)!r}, 'w').close()\n"
            f"while not os.path.exists({str(go)!r}): time.sleep(0.05)",
        )

    def start(self, name, steps, queue=True) -> Path:
        path, how = jobs.create(name, steps, self.root, queue)
        self.assertEqual(how, "started")
        return path

    def ask(self, job: str | None) -> tuple[int, str]:
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = jobs.ask(job)
        return code, out.getvalue()

    @contextlib.contextmanager
    def counted(self, bound: float):
        """An ask in here has `bound` seconds, counted by a Clock only follow() has: the
        rest of job_run.py keeps the real one."""
        clock, real = Clock(bound), job_run.follow
        follow = types.FunctionType(
            real.__code__, {**vars(job_run), "time": clock}, argdefs=real.__defaults__
        )
        with (
            unittest.mock.patch.object(foreground, "FOREGROUND_SECONDS", bound),
            unittest.mock.patch.object(foreground, "time", clock),
            unittest.mock.patch.object(job_ask, "time", clock),
            unittest.mock.patch.object(job_run, "follow", follow),
        ):
            yield clock

    def ended(self, path: Path) -> dict:
        until(lambda: not jobs.alive(path), "the job ended")
        return job_run.state_at(path)

    def running(self, path: Path):
        """True until the job's run is known gone: it began and no longer holds its lock."""
        return lambda: jobs.alive(path) or not (job_run.load(path) or {}).get("run")


class Starting(Job):
    def test_a_front_in_a_helpers_shell_returns_at_once_with_a_name_and_a_result_file(
        self,
    ):
        go, wait = self.gate("go")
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
            timeout=BOUND,
        )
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
                cwd=self.root, env=env, capture_output=True, text=True, timeout=BOUND,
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

    def test_a_start_of_the_same_command_on_the_same_files_joins_its_run(self):
        ran = self.tmp / "ran"
        go, wait = self.gate("go")
        steps = [
            ("count", self.root, self.py(f"open({str(ran)!r}, 'a').write('x')\n{wait}"))
        ]
        path = self.start("count", steps)
        os.environ.update(OLDPWD="/elsewhere", PWD=str(self.tmp), SHLVL="7")
        self.assertEqual(
            jobs.create("count", steps, self.root, True), (path, "running")
        )
        go.write_text("")
        self.ended(path)
        self.assertEqual(ran.read_text(), "x", "it ran once")


class Joining(Job):
    """A job's answer is for exactly what was asked: these files, this command, this
    environment. A start joins the job that runs it only when all three are the same; a
    run on files that changed since is stopped, and a finished job's result is never
    handed to a new start (it can still be asked by name)."""

    CHECK = (
        "import os, pathlib\n"
        "ok = open('f.txt').read() == 'good\\n' and not os.path.exists('new.txt')"
        " and not os.environ.get('TAP_HOLD_BREAK')\n"
        "pathlib.Path({read!r}).write_text('')\n"
        "{wait}\n"
        "raise SystemExit(0 if ok else 1)"
    )

    def setUp(self):
        super().setUp()
        (self.root / "f.txt").write_text("good\n")
        self.commit("f.txt")
        self.git("update-ref", "refs/remotes/origin/main", "HEAD")

    def git(self, *args):
        base = [
            "git",
            "-C",
            str(self.root),
            "-c",
            "user.name=t",
            "-c",
            "user.email=t@t",
        ]
        subprocess.run([*base, *args], check=True)

    def commit(self, name):
        self.git("add", name)
        self.git("-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null",
                 "commit", "-qm", name)  # fmt: skip

    def changes(self):
        """(what changed between two starts, the change, the second start's steps from the
        first's, the second's verdict, the first's)."""
        return [
            (
                "a tracked file edited",
                lambda: (self.root / "f.txt").write_text("broken\n"),
                lambda steps: steps,
                FAILED,
                "STOPPED",
            ),
            (
                "an untracked file added",
                lambda: (self.root / "new.txt").write_text("x"),
                lambda steps: steps,
                FAILED,
                "STOPPED",
            ),
            (
                "an environment variable set",
                lambda: os.environ.update(TAP_HOLD_BREAK="1"),
                lambda steps: steps,
                FAILED,
                "PASSED",
            ),
            (
                "an argument changed",
                lambda: None,
                lambda steps: [(w, f, [*c, "--other"]) for w, f, c in steps],
                "PASSED",
                "PASSED",
            ),
        ]

    def test_a_start_on_other_files_or_environment_never_gets_another_runs_result(self):
        for number, (change, make, steps_of, second_said, first_said) in enumerate(
            self.changes(), 1
        ):
            with self.subTest(change):
                self.stop_running()
                (self.root / "f.txt").write_text("good\n")
                (self.root / "new.txt").unlink(missing_ok=True)
                os.environ.pop("TAP_HOLD_BREAK", None)
                go, wait = self.gate(f"go-{number}")
                read = self.tmp / f"read-{number}"
                code = self.CHECK.format(read=str(read), wait=wait)
                steps = [("chk", self.root, self.py(code))]
                first = self.start("chk", steps)
                until(read.exists, "the first run read its files", self.running(first))
                make()
                second, how = jobs.create("chk", steps_of(steps), self.root, True)
                self.assertEqual(
                    how,
                    "started",
                    f"jobs.py create(): a start after {change} got job"
                    f" {first.parent.name}'s run. Fix: join only a running job of these"
                    " files, this command and this environment",
                )
                self.assertNotEqual(second, first)
                go.write_text("")
                self.assertEqual(jobs.verdict(self.ended(second)), second_said, change)
                state = self.ended(first)
                self.assertEqual(jobs.verdict(state), first_said, change)
                if first_said == "STOPPED":
                    self.assertIn(second.parent.name, state["run"]["stopped"])

    def file_changes(self):
        return [change for change in self.changes() if change[4] == "STOPPED"]

    def test_an_ask_on_files_changed_since_the_start_names_them_and_never_passes(self):
        for number, (change, make, *_) in enumerate(self.file_changes(), 1):
            with self.subTest(change):
                go, wait = self.gate(f"go-{number}")
                read = self.tmp / f"read-{number}"
                code = self.CHECK.format(read=str(read), wait=wait)
                path = self.start("chk", [("chk", self.root, self.py(code))])
                job = path.parent.name
                until(read.exists, "the run read its files", self.running(path))
                make()
                names = jobs.git(self.root, "status", "--porcelain").split()[1::2]
                began = time.monotonic()
                with unittest.mock.patch.object(foreground, "FOREGROUND_SECONDS", 15):
                    said, out = self.ask(job)
                self.assertEqual(said, jobs.OLDER_EXIT, out)
                self.assertLess(time.monotonic() - began, 8, "said at once")
                go.write_text("")
                self.ended(path)
                with contextlib.chdir(self.root):
                    for asked in (job, None):
                        said, out = self.ask(asked)
                        self.assertEqual(
                            said,
                            jobs.OLDER_EXIT,
                            f"jobs.py:ask: job {job} answered {said} for files that"
                            f" changed since it started ({change}). Fix: ask compares"
                            ' state["files"] with the files now (since) and says so',
                        )
                        [line] = [x for x in out.splitlines() if "older files" in x]
                        for name in names:
                            self.assertIn(name, line)
                self.assertFalse(
                    jobs.result_of(path).read_text().startswith("**PASSED**")
                )
                (self.root / "f.txt").write_text("good\n")
                (self.root / "new.txt").unlink(missing_ok=True)
                said, out = self.ask(job)
                self.assertEqual(said, 0, out)
                self.assertIn("for the files", out)
                self.assertTrue(
                    jobs.result_of(path).read_text().startswith("**PASSED**")
                )

    def test_a_commit_of_the_files_a_job_ran_on_changes_nothing(self):
        (self.root / "other.txt").write_text("x")
        path = self.start("count", [("count", self.root, self.py("pass"))])
        self.ended(path)
        self.commit("other.txt")
        said, out = self.ask(path.parent.name)
        self.assertEqual(said, 0, out)

    def test_a_finished_job_is_never_handed_to_a_new_start(self):
        ran = self.tmp / "ran"
        for exit_code in (0, 1):
            steps = [
                (
                    "count",
                    self.root,
                    self.py(f"open({str(ran)!r}, 'a').write('x'); exit({exit_code})"),
                )
            ]
            first = self.start("count", steps)
            self.ended(first)
            second = self.start("count", steps)
            self.assertNotEqual(second, first)
            self.ended(second)
        self.assertEqual(ran.read_text(), "xxxx", "each start ran")
        again, how = jobs.create("count", steps, self.root, True, again=True)
        self.assertEqual(how, "started")
        self.ended(again)
        self.assertEqual(ran.read_text(), "xxxxx")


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
        began = time.monotonic()
        with unittest.mock.patch.object(foreground, "FOREGROUND_SECONDS", 15):
            said, out = self.ask("suite-1")
        self.assertEqual(said, 1, "asked again, a failing job is still failing")
        self.assertLess(time.monotonic() - began, 8, "and it says so at once")
        self.assertIn("FAILING (it goes on)", out)
        go.write_text("")
        self.ended(path)
        said, out = self.ask("suite-1")
        self.assertEqual(said, 1)
        self.assertIn("first failure: FAILED tests/test_x.py::test_vote", out)

    def test_a_run_that_never_started_says_stopped(self):
        path = jobs.named("lost")
        state = {
            "job": "lost-1",
            "what": "lost",
            "root": str(self.root),
            "cwd": str(self.root),
            "key": "",
            "files": "",
            "created": time.time() - 3600,
            "steps": [
                {
                    "what": "lost",
                    "folder": str(self.root),
                    "command": ["true"],
                    "status": job_run.WAITING,
                }
            ],
        }
        job_run.save(state, path)
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            jobs.status("lost-1")
        self.assertIn("STOPPED", out.getvalue())
        said, out = self.ask("lost-1")
        self.assertEqual(said, jobs.STOPPED_EXIT, out)
        self.assertIn("the run never started", out)

    def test_an_ask_never_holds_past_the_bound_and_says_what_finished(self):
        go, wait = self.gate("go")
        path = self.start(
            "two",
            [("quick", self.root, self.py("pass")), ("long", self.root, self.py(wait))],
        )
        until(
            (self.tmp / "go.started").exists,
            "the quick step passed and the long one runs",
            self.running(path),
        )
        with self.counted(4) as clock:
            said, out = self.ask("two-1")
        self.assertEqual(said, 3, out)
        self.assertGreater(clock.slept, 0, "it waited before it said still running")
        self.assertIn("passed in", out)
        self.assertIn("now step 2 of 2, long", out)
        self.assertIn("ask again", out)
        go.write_text("")
        self.assertEqual(self.ask("two-1")[0], 0)

    def test_an_ask_of_a_job_that_goes_on_ends_by_the_real_clock(self):
        go, wait = self.gate("go")
        path = self.start("long", [("long", self.root, self.py(wait))])
        code = (
            f"import sys\nsys.path.insert(0, {str(REPO / 'tool')!r})\n"
            "import foreground, jobs\nforeground.FOREGROUND_SECONDS = 3\n"
            "sys.exit(jobs.ask('long-1'))"
        )
        done = subprocess.run(
            self.py(code), cwd=self.root, capture_output=True, text=True, timeout=BOUND
        )
        self.assertEqual(done.returncode, 3, done.stdout + done.stderr)
        self.assertTrue(jobs.alive(path), "it answered while the job went on")
        go.write_text("")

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
            gate = self.slow_to_queue()
            first = self.start("first", [("first", self.root, self.py(wait_a))])
            until(
                lambda: "not waiting for the queue" in self.status("first-1"),
                "the first's step runs, its queue command not yet in the queue",
                self.running(first),
            )
            self.assertNotIn("in slot", self.status("first-1"))
            os.close(gate)
            until(
                lambda: "in slot 1 of the heavy queue" in self.status("first-1"),
                "the first holds the slot",
                self.running(first),
            )
            second = self.start("second", [("second", self.root, self.py(wait_b))])
            until(
                lambda: (
                    "queued: number 1 in line (0 ahead of it)"
                    in self.status("second-1")
                ),
                "the second says it is queued",
                self.running(second),
            )
            until(
                lambda: jobs.result_of(second).read_text().startswith("**QUEUED**"),
                "the second's result says it is queued",
                self.running(second),
            )
            go_a.write_text("")
            self.ended(first)
            until(
                lambda: "in slot 1" in self.status("second-1"),
                "the second runs",
                self.running(second),
            )
            go_b.write_text("")
            self.ended(second)
            self.assertIn("PASSED", self.status("second-1"))

    def slow_to_queue(self) -> int:
        """Holds the queue's gate, as a busy machine holds up a queue command on its way in:
        until it is let go the step runs and holds no slot. A wait that took any line
        naming slots for holding one ("0 of 1 slots busy") let the second job take the
        only slot, so it was never queued (300 s, a hand-over's guardrail run)."""
        root = heavy.state_dir()
        root.mkdir(parents=True, exist_ok=True)
        gate = heavy.open_lock(root / "gate.lock")
        fcntl.flock(gate, fcntl.LOCK_EX)
        return gate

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


class OneWriter(Job):
    """A hand-over's guardrail run: a job nobody stopped said STOPPED after 1 s, "the run was
    killed outright". `just heavy --status` saved the job's state as its run did; both wrote
    one part file, the look's rename took the run's and the run's own rename failed and
    ended it. Only the run writes a job while it lives; a look writes only what it read
    after the run let go; and no two writers share a part file."""

    def lost(self) -> tuple[Path, dict]:
        path = jobs.named("lost")
        state = {
            "job": path.parent.name, "what": "lost", "root": str(self.root),
            "cwd": str(self.root), "key": "", "files": "", "created": time.time(),
            "steps": [{"what": "lost", "folder": str(self.root), "command": ["true"],
                       "status": job_run.PASSED, "seconds": 0}],
        }  # fmt: skip
        return path, state

    def test_two_writers_of_a_jobs_files_at_once_each_land_whole(self):
        path, state = self.lost()
        first, second = {**state, "what": "first"}, {**state, "what": "second"}
        reached, go_on, errors = queue.Queue(), queue.Queue(), []
        real = os.replace

        def paused(src, dst, *rest):
            if threading.current_thread().name == "run":
                reached.put(Path(dst).name)
                go_on.get()
            return real(src, dst, *rest)

        def run():
            try:
                jobs.publish(first, path)
            except OSError as error:
                errors.append(repr(error))

        writer = threading.Thread(target=run, name="run", daemon=True)
        looks = {
            "state.json": lambda: job_run.save(second, path),
            "result.md": lambda: jobs.write_result(second, path),
        }
        with unittest.mock.patch.object(os, "replace", paused):
            writer.start()
            for _ in looks:
                until(
                    lambda: not reached.empty() or not writer.is_alive(),
                    "the run's write waits for its rename",
                )
                if reached.empty():
                    break
                looks[reached.get()]()
                go_on.put(None)
            writer.join(BOUND)
        self.assertEqual(
            errors,
            [],
            "job_run.py whole(): a look's write took the run's part file and the run's"
            " rename failed, which ends the run (STOPPED, killed outright). Fix: a part"
            " file of the writer's own",
        )
        self.assertEqual(job_run.state_at(path)["what"], "first")
        self.assertIn("`first`", jobs.result_of(path).read_text())
        self.assertEqual([p.name for p in path.parent.glob(".*part")], [])

    def ran(self, gate: str) -> tuple[Path, Path]:
        go, wait = self.gate(gate)
        path = self.start("end", [("end", self.root, self.py(wait))])
        until(
            (self.tmp / f"{gate}.started").exists,
            "the step's own command runs, in its slot (a step said RUNNING may still"
            " wait in the queue, and a look then says QUEUED)",
            self.running(path),
        )
        return path, go

    def test_a_look_at_a_live_job_writes_none_of_its_files(self):
        path, go = self.ran("go")
        wrote = []
        with unittest.mock.patch.object(job_run, "whole", lambda p, t: wrote.append(p)):
            self.assertIn("RUNNING", self.status(path))
        self.assertEqual(
            wrote,
            [],
            "jobs.py status: a look wrote a live job's files beside its run. Fix: only"
            " the run writes a job while it lives; the look prints what it found",
        )
        go.write_text("")
        self.ended(path)

    def test_a_look_the_run_ends_under_never_writes_over_its_end(self):
        """The look reads the job as it runs, the run ends and lets go, then the look sees no
        run: it must not write its old copy (no end, so STOPPED) over the PASSED."""
        for asked in ("status", "ask"):
            with self.subTest(asked):
                self.stop_running()
                path, go = self.ran(f"go-{asked}")
                real, looked = jobs.load, []

                def load_as_it_ends(p, real=real, looked=looked, go=go, path=path):
                    state = real(p)
                    if not looked:
                        looked.append(p)
                        go.write_text("")
                        until(lambda: not jobs.alive(path), "the run ended")
                    return state

                with unittest.mock.patch.object(jobs, "load", load_as_it_ends):
                    if asked == "status":
                        out = self.status(path)
                    else:
                        out = self.ask(path.parent.name)[1]
                self.assertEqual(
                    jobs.verdict(job_run.state_at(path)),
                    "PASSED",
                    f"jobs.py look: `just heavy --{asked}` read the job before its run"
                    " ended and wrote that copy over its end. Fix: see the run first,"
                    f" read the state after.\n{out}",
                )
                self.assertIn("PASSED", self.status(path))

    def status(self, path: Path) -> str:
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            jobs.status(path.parent.name)
        return out.getvalue()


class Cancelling(Job):
    def cancel(self, path: Path) -> tuple[int, str]:
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            code = jobs.cancel(path.parent.name)
        return code, out.getvalue()

    def setUp(self):
        super().setUp()
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(self.root)

    def test_a_running_job_and_a_queued_one_stop_and_say_so(self):
        os.environ["HEAVY_SLOTS"] = "1"
        _, first = self.gate("first")
        _, second = self.gate("second")
        runs = self.start("runs", [("it", self.root, self.py(first))])
        until((self.tmp / "first.started").exists, "the first runs", self.running(runs))
        waits = self.start("waits", [("it", self.root, self.py(second))])
        until(lambda: jobs.alive(waits), "the second is in line")
        for path in (waits, runs):
            code, said = self.cancel(path)
            self.assertEqual((code, jobs.alive(path)), (0, False), said)
            self.assertIn("STOPPED", said)
            self.assertIn("cancelled", jobs.result_of(path).read_text())
            self.assertEqual(self.ask(path.parent.name)[0], 4)
        self.assertFalse((self.tmp / "second.started").exists(), "the queued one ran")

    def test_a_job_that_passed_stays_passed(self):
        path = self.start("quick", [("it", self.root, self.py("pass"))])
        self.ended(path)
        code, said = self.cancel(path)
        self.assertEqual(code, 0)
        self.assertIn("PASSED", said)

    def test_a_job_whose_run_is_not_up_yet_is_not_called_cancelled(self):
        with unittest.mock.patch.object(job_run, "start"):
            path = self.start("early", [("it", self.root, self.py("pass"))])
        code, said = self.cancel(path)
        self.assertEqual(code, 1)
        self.assertIn("was not stopped", said)

    def test_another_worktrees_job_is_left_alone(self):
        go, code = self.gate("theirs")
        path = self.start("theirs", [("it", self.root, self.py(code))])
        until((self.tmp / "theirs.started").exists, "it runs", self.running(path))
        other = self.tmp / "other"
        subprocess.run(["git", "init", "-q", str(other)], check=True)
        os.chdir(other)
        self.assertEqual(self.cancel(path)[0], 2)
        self.assertTrue(jobs.alive(path))
        go.write_text("")
        self.assertEqual(self.ended(path)["steps"][0]["status"], job_run.PASSED)


class Slow(Job):
    """A busy machine: the run comes up late, or takes long to stop."""

    def test_a_run_that_comes_up_late_is_waited_for(self):
        """However late: the run itself says when it holds its lock."""
        late = self.tmp / "late.py"
        late.write_text(
            f"import sys, time\nsys.path.insert(0, {str(REPO / 'tool')!r})\nimport job_run, jobs\n"
            "job_run.daemon(sys.argv[1:])\ntime.sleep(2)\n"
            "sys.exit(jobs.run(jobs.Path(sys.argv[2])))\n"
        )
        go, code = self.gate("late")
        with unittest.mock.patch.object(jobs, "ENTRY", late):
            path = self.start("late", [("it", self.root, self.py(code))])
        self.assertTrue(jobs.alive(path), "start left before the run had its lock")
        go.write_text("")
        self.assertEqual(self.ended(path)["steps"][0]["status"], job_run.PASSED)

    def test_a_run_that_is_gone_at_once_is_not_waited_for(self):
        gone = self.tmp / "gone.py"
        gone.write_text("")
        began = time.monotonic()
        with unittest.mock.patch.object(jobs, "ENTRY", gone):
            self.start("gone", [("it", self.root, self.py("pass"))])
        self.assertLess(time.monotonic() - began, job_run.STARTING / 2)

    def test_a_run_slow_to_stop_still_says_why(self):
        _, code = self.gate("slow")
        path = self.start("slow", [("it", self.root, self.py(code))])
        until((self.tmp / "slow.started").exists, "it runs", self.running(path))
        info = job_run.holder(jobs.lock_of(path))
        assert info, "nothing holds the lock"
        job_run.stop(info, jobs.lock_of(path), grace=0, why="its files changed")
        self.assertEqual(self.ended(path)["run"]["stopped"], "its files changed")


class KilledOutright(Job):
    def test_a_run_killed_hard_leaves_nothing_running_and_says_stopped(self):
        """#277's review: `kill -9` of the run left its step's child running and the file
        saying RUNNING for ever. The run's warden stops all that carries its mark."""
        pid_file = self.tmp / "pid"
        step = ["sh", "-c", f"sleep 120 & echo $! > {pid_file}; wait"]
        path = self.start("hard", [("hard", self.root, step)])
        until(
            lambda: pid_file.exists() and pid_file.stat().st_size > 0,
            "the step started its child and wrote its number",
            self.running(path),
        )
        stray = int(pid_file.read_text())
        held = job_run.holder(jobs.lock_of(path))
        assert held, "the run holds no lock"
        os.kill(held["pid"], signal.SIGKILL)
        until(lambda: gone(stray), "the warden stopped the child the step left")
        state = self.ended(path)
        self.assertEqual(jobs.verdict(state), "STOPPED")
        self.assertIn("killed outright", state["run"]["stopped"])
        self.assertTrue(jobs.result_of(path).read_text().startswith("**STOPPED**"))
        self.assertEqual(self.ask(path.parent.name)[0], jobs.STOPPED_EXIT)


class TheRecipes(unittest.TestCase):
    """The long recipes are jobs for a helper: each is `tool/jobs.py front`."""

    LONG = {
        "justfile": [
            "test", "gate-full", "play-through", "phone-frames", "speed-verdict",
            "tap-hold", "phone-timing", "prove-guards", "models", "replay",
        ],
        "backend/justfile": ["test-backend", "test-fast", "test-cov"],
        "frontend/justfile": ["screens", "flutter-test", "flutter-test-cov", "test-harness"],
    }  # fmt: skip

    def test_each_long_recipe_runs_its_front_first(self):
        """What `just` would run for each long recipe in a helper's shell: its
        dependencies' lines, then the front (anything else first would hold the helper)."""
        for name, recipes in self.LONG.items():
            dump = subprocess.run(
                ["just", "--justfile", str(REPO / name), "--dump", "--dump-format", "json"],
                capture_output=True, text=True, check=True,
            ).stdout  # fmt: skip
            found = json.loads(dump)["recipes"]
            for recipe in recipes:
                first = [d["recipe"] for d in found[recipe]["dependencies"]]
                before = [line for dep in first for line in self.would_run(name, dep)]
                lines = self.would_run(name, recipe)
                self.assertEqual(lines[: len(before)], before, f"{name}: `{recipe}`")
                self.assertRegex(
                    (lines[len(before) :] or [""])[0],
                    r"^(\.\./)?tool/jobs\.py front ",
                    f"{name}: `{recipe}` does not start as a job for a helper",
                )

    def would_run(self, name: str, recipe: str) -> list[str]:
        done = subprocess.run(
            ["just", "--justfile", str(REPO / name), "--dry-run", recipe],
            cwd=(REPO / name).parent, capture_output=True, text=True,
            env={**os.environ, "CLAUDECODE": "1"},
        )  # fmt: skip
        return [line for line in done.stderr.splitlines() if line.strip()]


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
