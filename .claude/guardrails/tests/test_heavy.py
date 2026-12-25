"""The heavy queue (tool/heavy.py): a counting queue that never lets a child hold a slot.

Every test has its own state folder (`HEAVY_DIR`), so none touches the real queue.
Waits are for a thing to happen (a file to appear, a process to be gone), never for time.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import unittest.mock
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
HEAVY = ROOT / "tool" / "heavy.py"
sys.path.insert(0, str(ROOT / "tool"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import heavy  # noqa: E402
from waits import BOUND, gone, until  # noqa: E402


def runs(*processes):
    return lambda: all(p.poll() is None for p in processes)


class Heavy(unittest.TestCase):
    """A heavy of its own: its state folder, two slots, and what it says kept by name."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.env = {
            **{
                k: v
                for k, v in os.environ.items()
                if k not in ("CI", "HEAVY_SLOT", "HEAVY_SAY_FD")
            },
            "HEAVY_DIR": str(self.tmp / "state"),
            "HEAVY_SLOTS": "2",
            "HEAVY_REPORT": "0.2",
            "HEAVY_SAMPLE": "0.1",
        }
        self.started = []
        self.saying: dict[str, Path] = {}

    def tearDown(self):
        for process in self.started:
            if process.poll() is None:
                process.kill()
            process.wait()
        shutil.rmtree(self.tmp, ignore_errors=True)

    def start(self, *command, name="job", env=None, alone=False, tool=HEAVY):
        """heavy running `command`, not waited for. What it says goes to `said(name)`."""
        self.saying[name] = self.tmp / f"{name}-{len(self.started)}.said"
        with open(self.saying[name], "w") as said:
            process = subprocess.Popen(
                [
                    sys.executable,
                    str(tool),
                    *(["--alone"] if alone else []),
                    "--name",
                    name,
                    "--",
                    *command,
                ],
                env={**self.env, **(env or {})},
                stdout=subprocess.PIPE,
                stderr=said,
                text=True,
            )
        self.started.append(process)
        return process

    def said(self, name: str) -> str:
        return self.saying[name].read_text()

    def holder(self, name):
        """A job that holds its slot until `<name>.go` exists, and says when it has it."""
        go, held = self.tmp / f"{name}.go", self.tmp / f"{name}.held"
        code = f"import pathlib,time; pathlib.Path({str(held)!r}).write_text('x')\nwhile not pathlib.Path({str(go)!r}).exists(): time.sleep(0.02)"
        return self.start(sys.executable, "-c", code, name=name), held, go

    def status(self):
        done = subprocess.run(
            [sys.executable, str(HEAVY), "--status"],
            env=self.env,
            capture_output=True,
            text=True,
        )
        return done.stdout


class Queue(Heavy):
    def test_only_as_many_run_at_once_as_there_are_slots(self):
        a, a_held, a_go = self.holder("a")
        b, b_held, b_go = self.holder("b")
        until(
            lambda: a_held.exists() and b_held.exists(),
            "two jobs hold the two slots",
            runs(a, b),
        )
        c, c_held, c_go = self.holder("c")
        until(
            lambda: "waiting 1: `c`" in self.status() or c_held.exists(),
            "the third waits, its name written",
            runs(c),
        )
        self.assertFalse(c_held.exists(), "the third ran with both slots held")
        out = self.status()
        self.assertIn("2 of 2 slots busy, 1 waiting", out)
        self.assertIn("`a`", out)
        self.assertIn("`c`", out)
        a_go.write_text("x")
        until(c_held.exists, "the third runs when a slot is free", runs(c))
        for go in (b_go, c_go):
            go.write_text("x")
        for process in (a, b, c):
            self.assertEqual(process.wait(timeout=BOUND), 0)

    def test_the_line_is_first_come_first_served(self):
        self.env["HEAVY_SLOTS"] = "1"
        a, a_held, a_go = self.holder("a")
        until(a_held.exists, "a holds the slot", runs(a))
        b, b_held, b_go = self.holder("b")
        until(lambda: "waiting 1" in self.status(), "b waits", runs(b))
        c, c_held, c_go = self.holder("c")
        until(lambda: "waiting 2" in self.status(), "c waits behind b", runs(c))
        a_go.write_text("x")
        until(b_held.exists, "b is next", runs(b))
        self.assertFalse(c_held.exists())
        b_go.write_text("x")
        until(c_held.exists, "then c", runs(c))
        c_go.write_text("x")

    def holder_alone(self, name):
        go, held = self.tmp / f"{name}.go", self.tmp / f"{name}.held"
        code = f"import pathlib,time; pathlib.Path({str(held)!r}).write_text('x')\nwhile not pathlib.Path({str(go)!r}).exists(): time.sleep(0.02)"
        process = self.start(sys.executable, "-c", code, name=name, alone=True)
        return process, held, go

    def test_an_alone_job_waits_for_every_slot_and_nothing_behind_it_starts(self):
        a, a_held, a_go = self.holder("a")
        until(a_held.exists, "a holds a slot", runs(a))
        alone, alone_held, alone_go = self.holder_alone("speed")
        until(lambda: "waiting 1" in self.status(), "the alone job waits", runs(alone))
        # A slot is still free, but the alone job is first in line: a later job waits.
        c, c_held, c_go = self.holder("c")
        until(lambda: "waiting 2" in self.status(), "the job behind it waits", runs(c))
        self.assertFalse(alone_held.exists(), "it ran beside another job")
        self.assertFalse(
            c_held.exists(), "a job behind the alone one took the free slot"
        )
        a_go.write_text("x")
        until(alone_held.exists, "it runs once every slot is free", runs(alone))
        out = self.status()
        self.assertIn("2 of 2 slots busy", out)
        self.assertIn("alone: every slot", out)
        self.assertFalse(c_held.exists(), "a job ran beside the alone one")
        alone_go.write_text("x")
        until(c_held.exists, "the next job runs when it is done", runs(c))
        c_go.write_text("x")
        for process in (a, alone, c):
            self.assertEqual(process.wait(timeout=BOUND), 0)

    def test_an_alone_job_says_it_waits_for_every_slot(self):
        """Said once its first try finds a slot held. In line is not yet said: a waiter
        held up between the two on a busy machine found every slot free (`a` gone)."""
        a, a_held, a_go = self.holder("a")
        until(a_held.exists, "a holds a slot", runs(a))
        alone, alone_held, alone_go = self.holder_alone("speed")
        until(
            lambda: (
                "waiting for every slot (alone: it holds 1 of 2)" in self.said("speed")
            ),
            "the alone job says it waits for every slot",
            runs(alone),
        )
        a_go.write_text("x")
        until(alone_held.exists, "it runs", runs(alone))
        alone_go.write_text("x")
        self.assertEqual(alone.wait(timeout=BOUND), 0)

    def test_waiting_says_where_it_stands_at_once_and_does_not_poll(self):
        self.env["HEAVY_SLOTS"] = "1"
        a, a_held, a_go = self.holder("a")
        until(a_held.exists, "a holds the slot", runs(a))
        b = self.start("true", name="b")
        until(lambda: "number 1 in line" in self.said("b"), "b says it waits", runs(b))
        a_go.write_text("x")
        self.assertEqual(b.wait(timeout=BOUND), 0)
        said = self.said("b")
        self.assertIn("`a`", said)
        self.assertIn("just heavy --start", said)

    def test_the_exit_code_is_the_commands(self):
        done = self.start(sys.executable, "-c", "raise SystemExit(7)")
        self.assertEqual(done.wait(timeout=BOUND), 7)

    def test_a_command_that_leaves_a_daemon_holds_no_slot_and_the_daemon_is_stopped(
        self,
    ):
        self.env["HEAVY_SLOTS"] = "1"
        marker = self.tmp / "pid"
        done = self.start("bash", "-c", f"sleep 300 & echo $! > {marker}; sleep 0.2")
        self.assertEqual(done.wait(timeout=BOUND), 0)
        said = self.said("job")
        self.assertIn("left 1 process", said)
        pid = int(marker.read_text())
        until(lambda: gone(pid), "the daemon is gone")
        # and the slot is free at once
        queue = heavy.Queue(self.tmp / "state", 1)
        self.assertEqual(queue.holders(), [])

    def test_a_slot_is_released_when_heavy_is_killed_and_its_command_dies_with_it(self):
        self.env["HEAVY_SLOTS"] = "1"
        marker = self.tmp / "pid"
        process = self.start("bash", "-c", f"echo $$ > {marker}; exec sleep 300")
        until(
            lambda: marker.exists() and marker.stat().st_size > 0,
            "the command started",
            runs(process),
        )
        pid = int(marker.read_text())
        process.send_signal(signal.SIGKILL)
        process.wait(timeout=BOUND)
        until(lambda: gone(pid), "the command is gone")
        self.assertEqual(heavy.Queue(self.tmp / "state", 1).holders(), [])

    def test_ctrl_c_reaches_the_whole_command(self):
        marker = self.tmp / "pid"
        process = self.start("bash", "-c", f"sleep 300 & echo $! > {marker}; wait")
        until(
            lambda: marker.exists() and marker.stat().st_size > 0,
            "started",
            runs(process),
        )
        pid = int(marker.read_text())
        process.send_signal(signal.SIGINT)
        process.wait(timeout=BOUND)
        until(lambda: gone(pid), "the background part is gone too")

    def test_a_signal_the_moment_the_command_starts_still_reaches_it(self):
        """On a busy machine Ctrl-C can come before heavy has said where it goes."""
        script = (
            "import os, signal, subprocess, sys\n"
            f"sys.path.insert(0, {str(ROOT / 'tool')!r})\n"
            "import heavy\n"
            "real = subprocess.Popen\n"
            "def at_once(*args, **kwargs):\n"
            "    child = real(*args, **kwargs)\n"
            "    os.kill(os.getpid(), signal.SIGTERM)\n"
            "    return child\n"
            "heavy.subprocess.Popen = at_once\n"
            "code, _ = heavy.run_command(['sleep', '300'], dict(os.environ))\n"
            "print(code)\n"
        )
        done = subprocess.run(
            [sys.executable, "-c", script],
            env=self.env,
            capture_output=True,
            text=True,
            timeout=BOUND,
        )
        self.assertEqual(
            (done.returncode, done.stdout.strip()), (0, "143"), done.stderr
        )

    def test_a_command_run_inside_a_slot_runs_at_once(self):
        """A recipe that calls a recipe must not wait for the slot its parent holds."""
        self.env["HEAVY_SLOTS"] = "1"
        a, a_held, a_go = self.holder("a")
        until(a_held.exists, "a holds the only slot", runs(a))
        inner = self.start("echo", "ran", env={"HEAVY_SLOT": "1"})
        out, _ = inner.communicate(timeout=BOUND)
        self.assertEqual(out.strip(), "ran")
        a_go.write_text("x")

    def test_a_command_run_inside_a_slot_gets_the_variable(self):
        done = self.start("printenv", "HEAVY_SLOT")
        out, _ = done.communicate(timeout=BOUND)
        self.assertEqual(out.strip(), "1")

    def test_on_github_nothing_queues(self):
        self.env["HEAVY_SLOTS"] = "1"
        a, a_held, a_go = self.holder("a")
        until(a_held.exists, "a holds the only slot", runs(a))
        done = self.start("echo", "ran", env={"CI": "true"})
        out, _ = done.communicate(timeout=BOUND)
        self.assertEqual(out.strip(), "ran")
        a_go.write_text("x")

    def test_peak_memory_and_time_are_kept_and_shown(self):
        """The command holds its memory until heavy has looked at it: two looks ended after
        it had it, so the second began after too."""
        held, go, looks = (self.tmp / name for name in ("held", "go", "looks"))
        looks.touch()
        tool = self.tmp / "heavy_seen.py"
        tool.write_text(
            f"import sys\nsys.path.insert(0, {str(ROOT / 'tool')!r})\n"
            "import heavy\nreal = heavy.tree_memory_mb\n"
            "def seen(session):\n"
            "    found = real(session)\n"
            f"    with open({str(looks)!r}, 'a') as out: out.write('x')\n"
            "    return found\n"
            "heavy.tree_memory_mb = seen\n"
            "sys.exit(heavy.main(sys.argv[1:]))\n"
        )
        code = (
            "import pathlib,time\n"
            "b = bytearray(300 * 2**20); b[::4096] = b'x' * len(b[::4096])\n"
            f"pathlib.Path({str(held)!r}).touch()\n"
            f"while not pathlib.Path({str(go)!r}).exists(): time.sleep(0.02)"
        )
        done = self.start(sys.executable, "-c", code, name="big", tool=tool)
        until(held.exists, "the command has its memory", runs(done))
        before = looks.stat().st_size
        until(
            lambda: looks.stat().st_size >= before + 2,
            "heavy looked at its memory",
            runs(done),
        )
        go.write_text("x")
        self.assertEqual(done.wait(timeout=BOUND), 0)
        said = self.said("big")
        self.assertRegex(said, r"peak memory \d\.\d GB")
        rows = [
            json.loads(line)
            for line in (self.tmp / "state" / "history.jsonl").read_text().splitlines()
        ]
        self.assertEqual(rows[-1]["name"], "big")
        self.assertGreater(rows[-1]["peak_mb"], 250)
        self.assertIn("`big`", self.status())

    def test_a_dead_waiter_does_not_hold_up_the_line(self):
        self.env["HEAVY_SLOTS"] = "1"
        a, a_held, a_go = self.holder("a")
        until(a_held.exists, "a holds the slot", runs(a))
        b = self.start("true", name="b")
        until(lambda: "waiting 1" in self.status(), "b waits", runs(b))
        b.send_signal(signal.SIGKILL)
        b.wait(timeout=BOUND)
        c, c_held, c_go = self.holder("c")
        a_go.write_text("x")
        until(c_held.exists, "c runs although b died in the line", runs(c))
        c_go.write_text("x")


class TheNumberIsItsOwn(unittest.TestCase):
    """What a command left is stopped by its session's number. Once the command is reaped
    Linux may give that number to another process (a busy machine goes round its 32768 in
    a minute or two), whose session it then is: another builder's job. So a session is
    stopped while its command is a zombie, never after it is reaped."""

    def stopped_while_its_own(self, run) -> list[bool]:
        seen = []

        def stop_session(session, grace=3.0):
            stat = Path(f"/proc/{session}/stat")
            seen.append(
                stat.exists() and stat.read_text().rsplit(")", 1)[1].split()[0] == "Z"
            )
            return 0

        with unittest.mock.patch.object(heavy, "stop_session", stop_session):
            run()
        return seen

    def test_heavy_stops_its_commands_session_before_it_reaps_it(self):
        seen = self.stopped_while_its_own(
            lambda: heavy.run_command(["true"], dict(os.environ))
        )
        self.assertEqual(
            seen, [True], "heavy.py run_command: it reaped first. Fix: heavy.ended"
        )

    def test_a_job_step_is_stopped_before_it_is_reaped(self):
        import job_run

        with tempfile.TemporaryDirectory() as tmp:
            step = {"what": "t", "folder": tmp, "command": ["true"]}
            log = Path(tmp) / "log"
            seen = self.stopped_while_its_own(
                lambda: job_run.run_step(step, log, queue=False)
            )
        self.assertEqual(
            seen, [True], "job_run.py run_step: it reaped first. Fix: heavy.ended"
        )


class KeptApart(Heavy):
    """Two jobs that write one worktree's Flutter build folders never run at once; jobs of
    two worktrees do, and one kept waiting for that never holds back one behind it."""

    def setUp(self):
        super().setUp()
        self.env["HEAVY_SLOTS"] = "3"
        bin_dir = self.tmp / "bin"
        bin_dir.mkdir()
        self.flutter = bin_dir / "flutter"
        self.flutter.write_text(
            f"#!{sys.executable}\nimport pathlib, sys, time\n"
            "pathlib.Path(sys.argv[1]).write_text('x')\n"
            "while not pathlib.Path(sys.argv[2]).exists(): time.sleep(0.02)\n"
        )
        self.flutter.chmod(0o755)
        self.trees = {}
        for name in ("one", "two"):
            tree = self.tmp / name
            (tree / "frontend").mkdir(parents=True)
            subprocess.run(["git", "init", "-q", str(tree)], check=True)
            self.trees[name] = tree

    def job(self, name, tree, command=None):
        held, go = self.tmp / f"{name}.held", self.tmp / f"{name}.go"
        process = subprocess.Popen(
            [sys.executable, str(HEAVY), "--name", name, "--",
             *(command or [str(self.flutter)]), str(held), str(go)],
            cwd=self.trees[tree], env=self.env,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        )  # fmt: skip
        self.started.append(process)
        return held, go

    def test_one_worktrees_flutter_jobs_take_turns_and_two_worktrees_run_side_by_side(
        self,
    ):
        a_held, a_go = self.job("a", "one")
        until(a_held.exists, "a runs")
        b_held, b_go = self.job("b", "one")
        until(
            lambda: "waiting 1: `b`" in self.status(), "b waits for one's build folders"
        )
        c_held, c_go = self.job("c", "two")
        until(c_held.exists, "c, in another worktree, runs beside a")
        light = [sys.executable, "-c", "import pathlib, sys, time\npathlib.Path(sys.argv[1]).write_text('x')\nwhile not pathlib.Path(sys.argv[2]).exists(): time.sleep(0.02)"]  # fmt: skip
        d_held, d_go = self.job("d", "one", ["env", "-C", "/", *light])
        until(d_held.exists, "d needs nothing a holds: b waiting does not hold it back")
        self.assertFalse(b_held.exists(), "b never ran beside a")
        a_go.write_text("x")
        until(b_held.exists, "b runs once a is done")
        for go in (b_go, c_go, d_go):
            go.write_text("x")

    def test_what_a_job_uses_is_read_from_its_command_and_its_folder(self):
        from heavy_uses import uses

        tree = self.trees["one"]
        self.assertEqual(
            uses(["flutter", "build", "web"], tree), uses(["true"], tree / "frontend")
        )
        self.assertTrue(uses(["just", "screens"], ROOT))
        self.assertEqual(uses(["uv", "run", "pytest"], tree), [])
        for line in (
            "cd frontend && flutter test",
            "true; just screens",
            "timeout 900 flutter test",
            "(A=1 just screens)",
        ):
            self.assertTrue(uses(["bash", "-c", line], ROOT), line)
        for line in ("echo hi && uv run pytest", "echo just screens"):
            self.assertEqual(uses(["bash", "-c", line], tree), [], line)


class Looking(unittest.TestCase):
    """A look at whether a lock is held (`is_held`: a job's start, an ask, a hand-over
    attaching) never makes the one taking it think another holds it: a run that took its
    lock while a look was paused on a busy machine said "another run holds this lock" and
    ended, its step never started."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.lock = self.tmp / "run.lock"
        self.lock.touch()

    def test_a_look_paused_as_the_lock_is_taken_is_waited_out(self):
        looking, go_on, waited = threading.Event(), threading.Event(), threading.Event()
        self.addCleanup(go_on.set)
        close, sleep = os.close, time.sleep

        def paused_close(fd):
            if threading.current_thread().name == "looker":
                looking.set()
                go_on.wait()
            close(fd)

        def heard_sleep(seconds):
            if threading.current_thread().name == "taker":
                waited.set()
            sleep(seconds)

        fd, took = heavy.open_lock(self.lock), []
        self.addCleanup(os.close, fd)
        looker = threading.Thread(
            target=heavy.is_held, args=(self.lock,), name="looker", daemon=True
        )
        taker = threading.Thread(
            target=lambda: took.append(heavy.try_lock(fd)), name="taker", daemon=True
        )
        with (
            unittest.mock.patch.object(heavy.os, "close", paused_close),
            unittest.mock.patch.object(heavy.time, "sleep", heard_sleep),
        ):
            looker.start()
            until(looking.is_set, "the look holds the lock", looker.is_alive)
            taker.start()
            until(waited.is_set, "the taker waits for the look to end", taker.is_alive)
            go_on.set()
            taker.join(BOUND)
        self.assertEqual(took, [True], "the taker has the lock")

    def test_a_holder_is_never_taken_for_a_look(self):
        held = heavy.open_lock(self.lock)
        self.addCleanup(os.close, held)
        self.assertTrue(heavy.try_lock(held))
        other = heavy.open_lock(self.lock)
        self.addCleanup(os.close, other)
        self.assertTrue(heavy.is_held(self.lock))
        self.assertFalse(heavy.try_lock(other))


class AsItWasTyped(Heavy):
    """`just heavy`, through the real recipe: the quotes, the folder and the options."""

    def just(self, *words, cwd=ROOT):
        return subprocess.run(
            ["just", "heavy", *words],
            cwd=cwd, env=self.env, capture_output=True, text=True, timeout=BOUND,
        )  # fmt: skip

    def test_the_quotes_are_kept(self):
        done = self.just("bash", "-c", 'echo "one  two"; echo "$0"', "it's $HOME")
        self.assertEqual(done.stdout, "one  two\nit's $HOME\n", done.stderr)

    def test_one_text_is_a_shells_line(self):
        self.assertEqual(self.just("echo one && echo two").stdout, "one\ntwo\n")

    def test_it_runs_in_the_folder_it_was_typed_in(self):
        for folder in (ROOT, ROOT / "frontend", ROOT / "tool" / "phone_frames"):
            self.assertEqual(self.just("pwd", cwd=folder).stdout.strip(), str(folder))

    def test_no_words_run_nothing_and_say_so(self):
        for words in ([""], ["  "], ["--start", ""]):
            done = self.just(*words)
            self.assertEqual(
                (done.returncode, "nothing to run" in done.stderr), (2, True)
            )
        self.assertNotIn("Traceback", self.just("bash", "-c").stderr)

    def test_an_option_nobody_knows_runs_nothing(self):
        for words in (["--stop", "x"], ["--start", "--soon", "true"], ["--name", "x"]):
            done = self.just(*words)
            self.assertNotEqual(done.returncode, 0, words)
            self.assertIn("nothing was run. Known: --status", done.stderr, words)
        self.assertEqual(list((self.tmp / "state").glob("jobs/*")), [])


class Usage(Heavy):
    def test_help_prints_the_usage_and_runs_nothing(self):
        for flag in ("--help", "-h"):
            done = subprocess.run(
                [sys.executable, str(HEAVY), flag],
                env=self.env,
                capture_output=True,
                text=True,
                timeout=BOUND,
            )
            self.assertEqual(done.returncode, 0, done.stderr)
            for word in ("--status", "--start", "--alone", "just heavy"):
                self.assertIn(word, done.stdout, f"heavy.py {flag}: usage lacks {word}")


class Counting(unittest.TestCase):
    LARGEST_MEASURED_MB = 6041  # whole-suite Flutter run, history.jsonl, 11 Dec 2026

    def slots_on(self, mb: int) -> int:
        with unittest.mock.patch.object(heavy, "memory_mb", return_value=mb):
            with unittest.mock.patch.dict(os.environ):
                os.environ.pop("HEAVY_SLOTS", None)
                return heavy.slot_count()

    def test_a_slot_is_sized_for_the_largest_job_ever_measured(self):
        self.assertGreaterEqual(
            heavy.JOB_PEAK_MB,
            self.LARGEST_MEASURED_MB,
            "heavy.py JOB_PEAK_MB is below a peak its own history recorded."
            " Fix: raise it to the largest peak in history.jsonl",
        )

    def test_slots_follow_the_memory_the_machine_has(self):
        self.assertEqual(self.slots_on(16087), 2, "this machine: two Flutter suites")
        self.assertEqual(self.slots_on(64000), heavy.MAX_SLOTS)
        for mb in range(0, 70000, 500):
            slots = self.slots_on(mb)
            self.assertGreaterEqual(slots, 1, f"{mb} MB: never below one slot")
            if slots > 1:
                self.assertLessEqual(
                    slots * heavy.JOB_PEAK_MB + heavy.HEADROOM_MB,
                    mb,
                    f"{mb} MB: {slots} jobs at their peak and the headroom do not fit",
                )

    def test_a_machine_too_small_for_two_still_runs_one(self):
        self.assertEqual(self.slots_on(4000), 1)
        self.assertEqual(self.slots_on(0), 1)

    def test_the_slot_count_can_be_set(self):
        os.environ["HEAVY_SLOTS"] = "5"
        try:
            self.assertEqual(heavy.slot_count(), 5)
        finally:
            del os.environ["HEAVY_SLOTS"]


class Wrapping(unittest.TestCase):
    def test_a_light_recipe_is_not_queued_and_a_heavy_one_is(self):
        for light in (
            ["just", "check"],
            ["just", "analyze"],
            ["just", "format-check"],
            ["just", "test-guardrails"],
        ):
            self.assertEqual(heavy.wrap(light, "x"), light)
        for big in (
            ["just", "test"],
            ["flutter", "test", "a_test.dart"],
            ["just", "test-harness"],
            ["python3", "tool/piece_screens.py"],
        ):
            wrapped = heavy.wrap(big, "a step")
            self.assertEqual(wrapped[-len(big) :], big)
            self.assertIn("heavy.py", wrapped[1])
            self.assertEqual(wrapped[wrapped.index("--name") + 1], "a step")


class EveryHeavyRecipeUsesIt(unittest.TestCase):
    """A helper cannot forget the queue: a recipe that runs a test suite, a build or the
    harness goes through tool/heavy.py by itself (inside another heavy command it runs at
    once), so a new heavy recipe fails here until it does."""

    HEAVY_WORDS = re.compile(
        r"(^|\s)(flutter (test|drive|build (web|apk))|dart run build_runner build|uv run pytest|pytest|"
        r"tool/run_harness\.sh|tool/phone_frames/run\.sh|tool/phone_timing/run\.sh|"
        r"tool/web_smoke/run\.sh|tool/scene_web_check\.sh|tool/check_release_has_no_debug\.sh)\b"
    )

    def test_each_command_that_is_heavy_goes_through_the_queue(self):
        missing = []
        for name in ("justfile", "frontend/justfile", "backend/justfile"):
            lines = (ROOT / name).read_text().splitlines()
            logical, carry = [], ""
            for line in lines:
                carry += line.rstrip("\\") if line.rstrip().endswith("\\") else line
                if not line.rstrip().endswith("\\"):
                    logical.append(carry)
                    carry = ""
            for text in logical:
                if not text.startswith((" ", "\t")) or text.lstrip().startswith("#"):
                    continue
                words = text.strip()
                for part in re.split(r"\|\||&&|;", words):
                    part = part.strip().removeprefix("@")
                    if self.HEAVY_WORDS.search(" " + part) and "heavy.py" not in part:
                        # a command that only names the thing (an echo, a comment, a path to read)
                        if part.startswith(("echo", "#", "uv run tool/", "just ", "{")):
                            continue
                        missing.append(f"{name}: {part[:90]}")
        self.assertEqual(
            missing, [], "these commands are heavy and do not use tool/heavy.py"
        )

    def test_the_recipes_the_helpers_run_most_use_it(self):
        """piece-check and every background run (tool/job_run.py: the hand-over's, every
        job's) queue each heavy step themselves; the rest are recipes."""
        for tool in ("piece_check.py", "job_run.py"):
            self.assertIn("heavy.wrap(", (ROOT / "tool" / tool).read_text(), tool)
        for tool in ("handover_run.py", "jobs.py"):
            self.assertIn(
                "job_run.run_steps(", (ROOT / "tool" / tool).read_text(), tool
            )
        root = (ROOT / "justfile").read_text()
        self.assertRegex(root, r'(?m)^heavy \*args:\n    @".*/tool/heavy\.py" "\$@"$')
        # A speed measurement holds every slot: a test suite beside it skews its numbers.
        self.assertIn(
            "tool/heavy.py --alone --name phone-frames -- tool/phone_frames/run.sh",
            root,
        )


class NothingStartsABackendItDoesNotStop(unittest.TestCase):
    """A script that boots the backend (`harness-serve`) in the background must give it a
    process group of its own and stop the whole group on any exit: killing one pid left
    `runserver` up (phone-frames until #200, phone-timing until now)."""

    def test_every_script_that_boots_the_backend_stops_its_group(self):
        scripts = [
            path
            for folder in ("tool", "frontend/tool")
            for path in (ROOT / folder).rglob("*.sh")
            if "harness-serve" in path.read_text()
        ]
        names = {p.name for p in scripts}
        self.assertTrue({"run_harness.sh", "run.sh"} <= names, names)
        for path in scripts:
            text = path.read_text()
            self.assertIn(
                "set -m", text, f"{path.name}: the backend needs a group of its own"
            )
            self.assertRegex(
                text, r'kill -TERM -- "-\$backend', f"{path.name}: stop the group"
            )
            self.assertRegex(
                text, r"kill -KILL -- ", f"{path.name}: and kill it after a grace"
            )
            self.assertRegex(text, r"trap [^\n]*EXIT", f"{path.name}: on any exit")

    def test_no_script_starts_a_server_in_a_subshell_it_then_kills_by_pid(self):
        text = (ROOT / "frontend" / "tool" / "scene_web_check.sh").read_text()
        self.assertNotIn(
            '(cd "$WEB" && uv run --quiet --no-project python -m http.server', text
        )


if __name__ == "__main__":
    unittest.main()
