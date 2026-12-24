"""`just handover`'s run (tool/handover_run.py): the fast steps answer at once and stop at
the first failure, the slow ones run once per tip in the background, and no foreground
stretch holds the builder past tool/foreground.py's bound.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import os
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import unittest.mock
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import foreground  # noqa: E402
import handover_file  # noqa: E402
import handover_run  # noqa: E402
import heavy  # noqa: E402
import job_run  # noqa: E402
from waits import BOUND, until  # noqa: E402

PY = sys.executable


class Clock:
    """The tool's clock in this process, moved only by what the tool sleeps: a stretch is
    as long as the tool made it, however busy the machine. With `begun` it stands still
    until that file has text (the step that writes it runs), and is then a second before
    the bound: a stop that comes too early shows too."""

    def __init__(self, case: unittest.TestCase, begun: Path | None = None):
        self.started = self.now = time.monotonic()
        self.begun, self.rest, self.over = begun, time.sleep, False
        for name, ours in (("monotonic", lambda: self.now), ("sleep", self.sleep)):
            patch = unittest.mock.patch.object(time, name, ours)
            patch.start()
            case.addCleanup(patch.stop)

    def sleep(self, seconds: float) -> None:
        self.rest(min(seconds, 0.05))
        if self.begun is not None:
            if self.begun.exists() and self.begun.read_text():
                self.now, self.begun = foreground.deadline(self.started) - 1, None
            return
        self.now += seconds
        if self.now > foreground.deadline(self.started) + 60 and not self.over:
            self.over = True  # said once: the tool still stops what it started
            raise AssertionError("it held the builder a minute past the bound")


class Tip(unittest.TestCase):
    """A worktree at a commit, with a tip state of its own: steps are small Python runs."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        # first in, so run last: after stop_any has stopped what still writes into it
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name) / "work"
        self.root.mkdir()
        self.git("init", "-q", "-b", "piece")
        (self.root / ".gitignore").write_text("frontend/build/\n")
        (self.root / "a.txt").write_text("one\n")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "the piece")
        self.head = self.git("rev-parse", "HEAD").strip()
        patches = [
            unittest.mock.patch.object(handover_run, "ROOT", self.root),
            unittest.mock.patch.dict(os.environ, {"HEAVY_SLOT": "1"}),
        ]
        for patch in patches:
            patch.start()
            self.addCleanup(patch.stop)
        self.addCleanup(self.stop_any)
        self.target = Path(self.tmp.name) / "handover.md"

    def stop_any(self):
        running = handover_run.holder()
        if running:
            handover_run.stop(running)
        # its warden opens the lock file, so makes it again, until it has left
        until(lambda: not self.runs(), "the tip's runs and their wardens left")

    def runs(self) -> list[int]:
        """The live runs of this test's tip, and their wardens."""
        found = []
        for args in Path("/proc").glob("[0-9]*/cmdline"):
            try:
                said = args.read_bytes()
            except OSError:
                continue
            if b"handover_run.py" in said and os.fsencode(self.tmp.name) in said:
                found.append(int(args.parent.name))
        return found

    def git(self, *args: str) -> str:
        return subprocess.run(
            [
                "git",
                "-C",
                str(self.root),
                "-c",
                "user.email=t@t",
                "-c",
                "user.name=t",
                *args,
            ],
            check=True,
            capture_output=True,
            text=True,
        ).stdout

    def state(self, steps, fast_words=("fast",)) -> tuple[dict, Path]:
        def fast(command):
            return any(word in " ".join(command) for word in fast_words)

        path = handover_run.state_path(self.head)
        state = {
            "root": str(self.root),
            "branch": "piece",
            "head": self.head,
            "behind": 0,
            "changed": ["a.txt"],
            "states": [],
            "why_all": "",
            "bound": foreground.FOREGROUND_SECONDS,
            "foreground": [],
            "pictures": None,
            "found": {
                "guards": [],
                "words": [],
                "specs": [],
                "screen_code": [],
            },
            "steps": handover_run.steps_state(steps, fast, None, False),
        }
        handover_run.add_target(path, self.target)
        handover_run.publish(state, path)
        return state, path

    def finish(self, path: Path) -> dict:
        until(
            lambda: (
                handover_file.finished(handover_run.state_at(path))
                and not handover_run.holder()
            ),
            "the background run ended",
        )
        return handover_run.state_at(path)


class FastPart(Tip):
    def test_it_stops_at_the_first_failure_and_names_the_failing_line(self):
        marker = Path(self.tmp.name) / "later-ran"
        state, path = self.state(
            [
                ("fast one", ".", [PY, "-c", "print('fine')", "fast"]),
                (
                    "fast two",
                    ".",
                    [
                        PY,
                        "-c",
                        "print('lib/a.py:3: E501 too long'); raise SystemExit(1)",
                        "fast",
                    ],
                ),
                ("fast three", ".", [PY, "-c", f"open({str(marker)!r}, 'w')", "fast"]),
                ("slow", ".", [PY, "-c", f"open({str(marker)!r}, 'w')"]),
            ]
        )
        with contextlib.redirect_stdout(io.StringIO()):
            said = handover_run.fast_part(state, path, time.monotonic())
        self.assertEqual(said, "failed")
        self.assertEqual(
            [s["status"] for s in state["steps"]],
            ["passed", "FAILED", handover_file.SKIPPED, handover_file.SKIPPED],
        )
        self.assertEqual(
            state["steps"][1]["first_failure"], "lib/a.py:3: E501 too long"
        )
        self.assertFalse(marker.exists(), "nothing after the failure ran")

    def test_a_fast_step_still_running_at_the_bound_moves_to_the_background(self):
        """At the bound the step still running is stopped and moves, with the rest, to the
        background. What it held the builder is recorded: at least the bound."""
        pid = Path(self.tmp.name) / "slow-pid"
        slow = f"import os, time; open({str(pid)!r}, 'w').write(str(os.getpid())); time.sleep(300)"
        state, path = self.state(
            [
                ("fast quick", ".", [PY, "-c", "pass", "fast"]),
                ("fast slow", ".", [PY, "-c", slow, "fast"]),
                ("fast after", ".", [PY, "-c", "pass", "fast"]),
            ]
        )
        clock = Clock(self, begun=pid)
        with contextlib.redirect_stdout(io.StringIO()):
            said = handover_run.fast_part(state, path, clock.started)
        self.assertEqual(said, "moved")
        moved = [(s["status"], s["part"]) for s in state["steps"][1:]]
        self.assertEqual(moved, [(handover_file.WAITING, "slow")] * 2)
        self.assertEqual(state["steps"][0]["status"], handover_file.PASSED)
        stat = Path(f"/proc/{pid.read_text()}/stat")
        self.assertTrue(
            not stat.exists() or stat.read_text().rsplit(")", 1)[1].split()[0] == "Z",
            "the step still running at the bound was left running",
        )
        [stretch] = handover_run.stretches(path)
        self.assertGreaterEqual(stretch["seconds"], foreground.FOREGROUND_SECONDS)
        handover_run.publish(state, path)
        self.assertIn("Waited in the foreground: ", self.target.read_text())


class FirstFailure(unittest.TestCase):
    def test_a_test_named_as_failing_comes_before_a_warning_with_a_file_line(self):
        log = (
            "....../usr/lib/python3/unittest/suite.py:107: ResourceWarning: unclosed file\n"
            "FAIL: test_vote (test_x.Vote.test_vote)\n"
            "AssertionError: 1 != 2\n"
        )
        self.assertEqual(
            handover_run.first_failure(log), "FAIL: test_vote (test_x.Vote.test_vote)"
        )

    def test_a_lint_line_names_its_file(self):
        log = "Found 1 error.\nbackend/apps/a.py:3:1: E501 line too long\n"
        self.assertEqual(
            handover_run.first_failure(log), "backend/apps/a.py:3:1: E501 line too long"
        )


class TheNoticeFd(unittest.TestCase):
    def test_a_step_outside_the_queue_is_never_handed_the_queues_notice_fd(self):
        """A light step given HEAVY_SAY_FD passed it on to the heavy runs inside its tests,
        where fd 4 was a queue file: the notices went into it (test_speed_verdict, red)."""
        light = [PY, "-c", "import os; print(os.environ.get('HEAVY_SAY_FD'))"]
        with tempfile.TemporaryDirectory() as tmp:
            log = Path(tmp) / "step.log"
            with unittest.mock.patch.dict(os.environ, {"HEAVY_SAY_FD": "4"}):
                with unittest.mock.patch.object(
                    heavy, "wrap", lambda command, _what: command
                ):
                    ok = handover_run.run_step(
                        {"what": "light", "folder": ".", "command": light}, log
                    )
            self.assertTrue(ok)
            self.assertEqual(log.read_text().strip(), "None")


class Background(Tip):
    def test_it_outlives_its_starter_fills_the_file_and_says_ready_only_at_the_end(
        self,
    ):
        gate = Path(self.tmp.name) / "go"
        _state, path = self.state(
            [
                ("first", ".", [PY, "-c", "pass"]),
                (
                    "second",
                    ".",
                    [
                        PY,
                        "-c",
                        f"import os, time\nwhile not os.path.exists({str(gate)!r}): time.sleep(0.05)",
                    ],
                ),
            ]
        )
        starter = (
            f"import sys; sys.path.insert(0, {str(REPO / 'tool')!r}); import handover_run;"
            f" from pathlib import Path; handover_run.ROOT = Path({str(self.root)!r});"
            f" handover_run.start(Path({str(path)!r}))"
        )
        subprocess.run([PY, "-c", starter], check=True, timeout=BOUND)
        until(
            lambda: (
                self.target.is_file()
                and "| passed |" in self.target.read_text()
                and "| running |" in self.target.read_text()
            ),
            "the file says the first step passed and the second runs",
            lambda: (
                handover_run.holder() is not None
                or not (handover_run.load(path) or {}).get("run")
            ),
        )
        text = self.target.read_text()
        self.assertTrue(text.startswith("**NOT READY**: STILL RUNNING"), text[:200])
        self.assertNotIn("**READY", text)
        self.assertIn("| passed |", text)
        self.assertIn("| running |", text)
        gate.write_text("")
        done = self.finish(path)
        self.assertEqual(handover_file.verdict(done), "READY")
        self.assertTrue(self.target.read_text().startswith("**READY**"))

    def test_a_second_start_on_the_same_tip_attaches_and_runs_nothing_twice(self):
        ran, gate = Path(self.tmp.name) / "ran", Path(self.tmp.name) / "go"
        step = (
            f"import os, time; open({str(ran)!r}, 'a').write('x')\n"
            f"while not os.path.exists({str(gate)!r}): time.sleep(0.05)"
        )
        _state, path = self.state([("count", ".", [PY, "-c", step])])
        handover_run.start(path)
        held = handover_run.holder()
        assert held, "nothing holds the lock"
        self.assertEqual(held["head"], self.head)
        until(ran.exists, "the step runs")
        first = set(self.runs())
        handover_run.start(path)
        until(
            lambda: set(self.runs()) <= first or ran.read_text() != "x",
            "the second start left, or ran the step again",
        )
        gate.write_text("")
        self.finish(path)
        self.assertEqual(ran.read_text(), "x")

    def test_a_start_that_read_the_state_before_the_last_run_ended_runs_nothing_again(
        self,
    ):
        ran = Path(self.tmp.name) / "ran"
        count = [PY, "-c", f"open({str(ran)!r}, 'a').write('x')"]
        _state, path = self.state([("count", ".", count)])
        read_early = job_run.state_at(path)
        handover_run.start(path)
        self.finish(path)
        with unittest.mock.patch.object(
            handover_run, "state_at", return_value=read_early
        ):
            pid = os.fork()
            if not pid:
                try:
                    handover_run.background(path)
                finally:
                    os._exit(0)
            os.waitpid(pid, 0)
        self.assertEqual(ran.read_text(), "x")

    def test_a_run_seen_before_it_wrote_its_name_is_waited_for(self):
        lock = Path(self.tmp.name) / "a.lock"
        fd = heavy.open_lock(lock)
        self.assertTrue(heavy.try_lock(fd))
        named = {"pid": os.getpid(), "head": self.head}
        late = threading.Timer(0.3, heavy.write_info, (fd, named))
        late.start()
        self.assertEqual(job_run.holder(lock), named)
        late.join()
        job_run.let_go(fd)
        self.assertIsNone(job_run.holder(lock))

        following = heavy.open_lock(lock)
        self.addCleanup(os.close, following)
        self.assertTrue(heavy.try_lock(following))
        with unittest.mock.patch.object(job_run, "NAMING", 0.1):
            self.assertEqual(
                job_run.holder(lock), {"pid": 0}, "the ended run's name is still there"
            )

    def test_a_run_that_ended_leaves_no_name_behind(self):
        _state, path = self.state([("quick", ".", [PY, "-c", "pass"])])
        handover_run.start(path)
        self.finish(path)
        self.assertEqual(heavy.read_info(handover_run.lock_path()), {})

    def test_a_tip_that_moves_during_the_run_stops_it_and_never_says_ready(self):
        _state, path = self.state(
            [
                (
                    "commit",
                    ".",
                    [
                        PY,
                        "-c",
                        "import subprocess; subprocess.run(['git', '-c', 'user.email=t@t', '-c', 'user.name=t', 'commit', '-q', '--allow-empty', '-m', 'more'])",
                    ],
                ),
                ("after", ".", [PY, "-c", "pass"]),
            ]
        )
        handover_run.start(path)
        done = self.finish(path)
        self.assertEqual(handover_file.verdict(done), "STOPPED")
        self.assertIn("the branch moved", done["run"]["stopped"])
        self.assertTrue(self.target.read_text().startswith("**NOT READY**: STOPPED"))

    def test_a_failing_step_that_rewrites_a_file_fails_and_does_not_stop_the_run(self):
        """`just gen-check` regenerates code and then fails on the difference: that is
        its failure to report, not an edit made during the run."""
        rewrite = "open('a.txt', 'w').write('two'); raise SystemExit(1)"
        _state, path = self.state([("gen check", ".", [PY, "-c", rewrite])])
        handover_run.start(path)
        done = self.finish(path)
        self.assertEqual(handover_file.verdict(done), "FAILED")
        self.assertFalse(done["run"]["stopped"])

    def test_a_step_that_leaves_a_process_running_has_it_stopped(self):
        pid_file = Path(self.tmp.name) / "pid"
        _state, path = self.state(
            [("leaves one", ".", ["sh", "-c", f"sleep 60 & echo $! > {pid_file}"])]
        )
        handover_run.start(path)
        self.finish(path)
        pid = int(pid_file.read_text())

        def gone() -> bool:
            try:
                stat = Path(f"/proc/{pid}/stat").read_text()
            except OSError:
                return True
            return stat.rsplit(")", 1)[1].split()[0] == "Z"

        until(gone, "the sleep a step left behind was stopped")

    def test_a_failed_slow_step_leaves_the_others_to_run_and_say_their_results(self):
        """One failed tool test cost the wide tests and the contact sheets: every step
        after it said "not run". The slow steps need nothing of each other."""
        marker = Path(self.tmp.name) / "after-ran"
        _state, path = self.state(
            [
                (
                    "breaks",
                    ".",
                    [PY, "-c", "print('FAILED test_x'); raise SystemExit(1)"],
                ),
                ("after", ".", [PY, "-c", f"open({str(marker)!r}, 'w')"]),
            ]
        )
        handover_run.start(path)
        done = self.finish(path)
        self.assertEqual(
            [s["status"] for s in done["steps"]],
            ["FAILED", "passed"],
            "handover_run.py background: a failed slow step marked the rest not run."
            " Fix: run_steps(..., go_on=True)",
        )
        self.assertTrue(marker.exists())
        self.assertEqual(handover_file.verdict(done), "FAILED")
        self.assertTrue(
            self.target.read_text().startswith("**NOT READY**: `breaks` FAILED")
        )

    def test_a_slow_failure_is_kept_for_the_tip_and_run_again_only_when_asked(self):
        _state, path = self.state(
            [("breaks", ".", [PY, "-c", "print('FAILED test_x'); raise SystemExit(1)"])]
        )
        handover_run.start(path)
        done = self.finish(path)
        steps = [("breaks", ".", done["steps"][0]["command"])]
        kept = handover_run.steps_state(steps, lambda c: False, done, again=False)
        self.assertEqual(kept[0]["status"], "FAILED")
        self.assertEqual(kept[0]["first_failure"], "FAILED test_x")
        again = handover_run.steps_state(steps, lambda c: False, done, again=True)
        self.assertEqual(again[0]["status"], handover_file.WAITING)


class TheTree(Tip):
    """READY names one commit: every step it counts ran on exactly that commit's files,
    nothing edited and nothing untracked but what .gitignore names. Each way the worktree
    can differ, through the real fast part and the real background run."""

    def assert_not_ready_while_it_differed(self, state: dict) -> None:
        said = handover_file.verdict(state)
        tree = self.git("status", "--porcelain").strip().splitlines()
        self.assertNotEqual(
            said,
            "READY",
            f"READY on {self.head[:9]} while the tree differed: {tree[:1]}."
            " Fix: at_tip must see it (tool/handover_run.py)",
        )
        self.assertEqual(said, "STOPPED")
        self.assertIn("**NOT READY**: STOPPED", self.target.read_text())

    def background(self, steps) -> dict:
        _state, path = self.state(steps)
        handover_run.start(path)
        return self.finish(path)

    def fast(self, steps) -> tuple[str, dict, Path]:
        state, path = self.state(steps, fast_words=("fast",))
        with contextlib.redirect_stdout(io.StringIO()):
            said = handover_run.fast_part(state, path, time.monotonic())
        return said, handover_run.state_at(path), path

    def make(self, name: str, text: str = "x") -> list[str]:
        return [PY, "-c", f"open({str(self.root / name)!r}, 'w').write({text!r})"]

    def needs(self, name: str) -> list[str]:
        there = f"import os, sys; sys.exit(0 if os.path.exists({str(self.root / name)!r}) else 1)"
        return [PY, "-c", there]

    def test_a_file_made_during_a_slow_step_that_a_later_step_reads(self):
        done = self.background(
            [("maker", ".", self.make("b.txt")), ("reader", ".", self.needs("b.txt"))]
        )
        self.assert_not_ready_while_it_differed(done)
        self.assertIn("b.txt", done["run"]["stopped"])
        self.assertEqual(done["steps"][0]["status"], handover_file.WAITING)

    def test_a_tracked_file_edited_during_a_slow_step(self):
        done = self.background([("edit", ".", self.make("a.txt", "edited"))])
        self.assert_not_ready_while_it_differed(done)

    def test_a_tracked_file_edited_during_a_fast_step(self):
        said, state, _ = self.fast(
            [("fast edit", ".", [*self.make("a.txt", "e"), "fast"])]
        )
        self.assertEqual(said, "stopped")
        self.assert_not_ready_while_it_differed(state)

    def test_a_file_made_during_a_fast_step(self):
        said, state, _ = self.fast([("fast make", ".", [*self.make("c.txt"), "fast"])])
        self.assertEqual(said, "stopped")
        self.assert_not_ready_while_it_differed(state)

    def test_a_step_that_ran_on_other_files_is_not_kept_once_they_are_gone(self):
        _said, state, _path = self.fast(
            [("fast make", ".", [*self.make("c.txt"), "fast"])]
        )
        (self.root / "c.txt").unlink()
        steps = [(s["what"], s["folder"], s["command"]) for s in state["steps"]]
        again = handover_run.steps_state(steps, lambda c: True, state, False)
        self.assertEqual(again[0]["status"], handover_file.WAITING)

    def test_what_gitignore_names_is_not_a_difference(self):
        done = self.background([("build", ".", self.make("frontend/build/out.txt"))])
        self.assertEqual(handover_file.verdict(done), "READY")

    def test_a_tree_that_differs_before_a_kept_ready_tip_is_published(self):
        _state, path = self.state([("first", ".", [PY, "-c", "pass"])])
        handover_run.start(path)
        done = self.finish(path)
        self.assertEqual(handover_file.verdict(done), "READY")
        (self.root / "d.txt").write_text("x")
        self.assertEqual(handover_run.publish(done, path), "STOPPED")


class Wait(Tip):
    def test_wait_answers_within_the_bound_while_the_run_goes_on(self):
        _state, path = self.state(
            [("long", ".", [PY, "-c", "import time; time.sleep(300)"])]
        )
        handover_run.start(path)
        self.assertTrue(handover_run.holder(), "the run began")
        clock, wrote = Clock(self), []
        with (
            unittest.mock.patch.object(foreground, "FOREGROUND_SECONDS", 3),
            unittest.mock.patch.object(handover_run, "POLL", 0.2),
            unittest.mock.patch.object(
                handover_run.handover_file, "write", lambda *a: wrote.append(a)
            ),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            said = handover_run.wait(path, clock.started)
        self.assertEqual(
            wrote,
            [],
            "handover_run.py wait: it wrote the hand-over file beside the live run, whose"
            " own write it could take or undo. Fix: write only once the run let go",
        )
        self.assertEqual(said, "RUNNING")
        self.assertLessEqual(clock.now - clock.started, 3)
        self.assertLessEqual(handover_run.stretches(path)[-1]["seconds"], 3)
        self.assertTrue(handover_run.holder(), "the run goes on without the waiter")

    def test_wait_returns_the_result_as_soon_as_the_run_ends(self):
        _state, path = self.state([("quick", ".", [PY, "-c", "pass"])])
        handover_run.start(path)
        with unittest.mock.patch.object(handover_run, "POLL", 0.1):
            with contextlib.redirect_stdout(io.StringIO()):
                said = handover_run.wait(path, time.monotonic())
        self.assertEqual(said, "READY")


class TheBound(Tip):
    def test_the_bound_is_under_the_caches_five_minutes_and_says_why(self):
        self.assertLess(foreground.FOREGROUND_SECONDS, 300)
        self.assertIn("five minutes", foreground.__doc__ or "")

    def test_a_step_that_will_not_stop_holds_the_builder_seconds_past_the_bound(self):
        """The longest stretch there is: the step running at the bound ignores the ask to
        stop. The stretch the hand-over records stays within 5 s of the bound."""
        pid = Path(self.tmp.name) / "deaf-pid"
        deaf = (
            "import os, signal, time; signal.signal(signal.SIGTERM, signal.SIG_IGN)\n"
            f"open({str(pid)!r}, 'w').write(str(os.getpid())); time.sleep(300)"
        )
        state, path = self.state([("fast deaf", ".", [PY, "-c", deaf, "fast"])])
        clock = Clock(self, begun=pid)
        with contextlib.redirect_stdout(io.StringIO()):
            said = handover_run.fast_part(state, path, clock.started)
        self.assertEqual(said, "moved")
        [stretch] = handover_run.stretches(path)
        self.assertLessEqual(
            stretch["seconds"],
            foreground.FOREGROUND_SECONDS + 5,
            f"{stretch['what']} held its builder {stretch['seconds']} s",
        )


if __name__ == "__main__":
    unittest.main()
