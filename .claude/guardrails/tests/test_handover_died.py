"""A hand-over that died with its machine says so (tool/handover_died.py), and the next
`just handover` goes on from what passed.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import os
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
sys.path.insert(0, str(Path(__file__).resolve().parent))
import handover  # noqa: E402
import handover_died  # noqa: E402
import handover_file  # noqa: E402
import handover_run  # noqa: E402
import job_run  # noqa: E402
from test_handover_run import PY, Tip  # noqa: E402
from waits import until  # noqa: E402


def cut(pid: int) -> None:
    """Ends `pid`. One that went with its parent in the same moment is gone already."""
    with contextlib.suppress(ProcessLookupError):
        os.kill(pid, signal.SIGKILL)


class Died(Tip):
    def begun(self):
        """A background run whose first step passed and whose second is under way."""
        self.count = Path(self.tmp.name) / "first"
        self.second = Path(self.tmp.name) / "second"
        self.steps = [
            ("one", ".", [PY, "-c", f"open({str(self.count)!r}, 'a').write('x')"]),
            ("two", ".", [PY, "-c", "import time; time.sleep(60)"]),
        ]
        path = self.state(self.steps)[1]
        handover_run.start(path)
        until(
            lambda: (
                handover_run.state_at(path)["steps"][1]["status"]
                == handover_file.RUNNING
            ),
            "the second step runs",
        )
        return path

    def power_cut(self, path):
        """Everything of the run goes at once, its warden first, as when a machine stops."""
        run = handover_run.state_at(path)["run"]
        for entry in Path("/proc").iterdir():
            if entry.name.isdigit():
                try:
                    words = (entry / "cmdline").read_bytes().split(b"\0")
                except OSError:
                    continue
                if b"--warden" in words and str(path).encode() in words:
                    cut(int(entry.name))
        cut(run["pid"])
        for pid in job_run.marked(run["mark"]):
            cut(pid)
        until(lambda: not handover_run.holder(), "nothing holds the lock")

    def sweep(self):
        return list(handover_died.sweep(self.root))

    def first_line(self):
        return self.target.read_text().splitlines()[0]

    def test_a_run_killed_with_its_warden_is_said_to_have_stopped(self):
        path = self.begun()
        self.power_cut(path)
        self.assertIn("STILL RUNNING", self.first_line())
        said = self.sweep()
        self.assertIn("STOPPED", self.first_line())
        self.assertIn(handover_died.WHY, self.first_line())
        self.assertEqual(
            handover_run.state_at(path)["steps"][1]["status"], handover_file.WAITING
        )
        self.assertEqual(len(said), 1)
        self.assertIn(f"just handover {self.target}", said[0])
        self.assertEqual(self.sweep(), [])

    def test_the_next_hand_over_goes_on_from_what_passed(self):
        path = self.begun()
        self.power_cut(path)
        self.sweep()
        state = handover_run.state_at(path)
        self.steps[1] = ("two", ".", [PY, "-c", "print('done')"])
        state["steps"] = handover_run.steps_state(
            self.steps, lambda command: False, handover_run.load(path), False
        )
        handover_run.publish(state, path)
        handover_run.start(path)
        self.finish(path)
        self.assertIn("**READY**", self.first_line())
        self.assertEqual(self.count.read_text(), "x")

    def test_a_run_that_lives_is_left_alone(self):
        self.begun()
        before = self.first_line()
        self.assertEqual(self.sweep(), [])
        self.assertIn("STILL RUNNING", before)
        self.assertIn("STILL RUNNING", self.first_line())

    def test_the_fast_steps_of_a_command_that_lives_are_left_alone(self):
        state, path = self.state([("one", ".", [PY, "-c", "pass"])])
        state["front"] = handover_run.me()
        handover_run.publish(state, path)
        self.assertEqual(self.sweep(), [])
        state["front"] = {"pid": os.getpid(), "began": "another process of this number"}
        handover_run.publish(state, path)
        self.assertEqual(len(self.sweep()), 1)
        self.assertIn("STOPPED", self.first_line())

    def test_an_older_tip_never_writes_over_a_newer_ones_file(self):
        self.state([("one", ".", [PY, "-c", "pass"])])
        front = {"pid": 1, "began": "gone"}
        old = handover_run.state_path(self.head)
        job_run.save(handover_run.state_at(old) | {"front": front}, old)
        (self.root / "a.txt").write_text("two\n")
        self.git("commit", "-qam", "a fix")
        self.head = self.git("rev-parse", "HEAD").strip()
        path = self.state([("one", ".", [PY, "-c", "pass"])])[1]
        handover_run.start(path)
        self.finish(path)
        ready = self.target.read_text()
        self.assertIn("**READY**", ready)
        self.assertEqual(self.sweep(), [])
        self.assertEqual(self.target.read_text(), ready)
        self.assertIn("stopped", handover_run.state_at(old)["run"])

    def test_a_file_that_speaks_for_a_tip_of_another_worktree_is_left_alone(self):
        path = self.begun()
        self.power_cut(path)
        state = handover_run.state_at(path)
        state["head"] = "b" * 40
        for step in state["steps"]:
            step.update(status=handover_file.PASSED, seconds=1)
        other = handover_file.render(state)
        self.assertIn("**READY**", other)
        self.target.write_text(other)
        self.sweep()
        self.assertEqual(self.target.read_text(), other)
        self.assertEqual(
            handover_run.state_at(path)["run"]["stopped"], handover_died.WHY
        )

    def test_a_run_that_failed_a_step_and_then_died_is_marked(self):
        path = self.begun()
        self.power_cut(path)
        state = handover_run.state_at(path)
        state["steps"][0].update(status=handover_file.FAILED, first_failure="it broke")
        handover_run.progress(state, path)
        self.assertIn("still run", self.first_line())
        self.assertEqual(len(self.sweep()), 1)
        self.assertIn("FAILED", self.first_line())
        self.assertNotIn("still run", self.first_line())

    def test_a_young_state_that_does_not_say_who_began_it_is_left_alone(self):
        path = self.state([("one", ".", [PY, "-c", "pass"])])[1]
        self.assertEqual(self.sweep(), [])
        old = time.time() - handover_died.UNSIGNED - 1
        os.utime(path, (old, old))
        self.assertEqual(len(self.sweep()), 1)

    def test_a_sweep_cut_off_before_the_file_is_written_does_it_again(self):
        path = self.begun()
        self.power_cut(path)
        with (
            unittest.mock.patch.object(handover_file, "write", side_effect=OSError),
            contextlib.redirect_stderr(io.StringIO()),
        ):
            self.assertEqual(self.sweep(), [])
        self.assertEqual(len(self.sweep()), 1)
        self.assertIn("STOPPED", self.first_line())

    def test_a_run_that_ends_while_it_is_looked_at_keeps_its_result(self):
        path = self.begun()
        self.power_cut(path)
        ends = handover_run.state_at(path)
        ends["steps"][1].update(status=handover_file.PASSED, seconds=1)

        def holder():
            job_run.save(ends, path)

        with unittest.mock.patch.object(handover_run, "holder", holder):
            self.assertEqual(self.sweep(), [])

    def test_a_state_it_cannot_read_does_not_hide_the_next(self):
        path = self.begun()
        self.power_cut(path)
        broken = handover_run.state_path("0" * 40)
        job_run.save({"steps": [{}]}, broken)
        with contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(len(self.sweep()), 1)

    def test_a_finished_one_is_not_touched(self):
        state, path = self.state([("one", ".", [PY, "-c", "pass"])])
        state["steps"][0].update(status=handover_file.PASSED, seconds=1)
        handover_run.publish(state, path)
        self.assertEqual(self.sweep(), [])
        self.assertIn("**READY**", self.first_line())


class ItIsUsed(unittest.TestCase):
    def test_a_sessions_start_looks_for_them(self):
        hook = (REPO / ".claude/hooks/session-start.sh").read_text()
        self.assertRegex(hook, r"(?m)^ +\(cd .* tool/handover_died\.py\)$")

    def test_a_hand_over_signs_its_state_before_its_first_step(self):
        seen = {}

        def publish(state, path):
            job_run.save(state, path)
            return "RUNNING"

        def fast_part(state, path, started):
            seen.update(job_run.load(path) or {})
            return "stopped"

        with (
            tempfile.TemporaryDirectory() as top,
            unittest.mock.patch.object(handover_run, "fast_part", fast_part),
            unittest.mock.patch.object(handover_run, "publish", publish),
            unittest.mock.patch.object(handover_run, "start", lambda path: None),
        ):
            step = {"what": "one", "status": handover_file.WAITING, "command": ["x"]}
            state = {"steps": [step], "head": "a" * 40}
            handover.run(state, Path(top) / "state.json", 0.0)
        self.assertTrue(handover_run.alive(seen["front"]))

    def test_the_command_outlives_its_reader(self):
        code = (
            "import runpy, sys\n"
            f"sys.argv = ['handover.py']; tool = {str(REPO / 'tool')!r}\n"
            "try: runpy.run_path(tool + '/handover.py', run_name='__main__')\n"
            "except SystemExit: print(type(sys.stdout).__name__)\n"
        )
        done = subprocess.run([PY, "-c", code], capture_output=True, text=True)
        self.assertEqual(done.stdout, "Heard\n")


class AClosedPipe(unittest.TestCase):
    def test_a_reader_that_leaves_does_not_end_the_hand_over(self):
        with tempfile.TemporaryDirectory() as top:
            after = Path(top) / "after"
            code = (
                "import sys, time\n"
                f"sys.path.insert(0, {str(REPO / 'tool')!r})\n"
                "import handover\n"
                "sys.stdout = handover.Heard(sys.stdout)\n"
                "print('first', flush=True)\n"
                "time.sleep(0.5)\n"
                "for n in range(20000): print('more', n)\n"
                "print('and more', flush=True)\n"
                f"open({str(after)!r}, 'w').write('went on')\n"
            )
            done = subprocess.run(
                ["bash", "-c", '"$0" -c "$1" | head -1', PY, code],
                capture_output=True,
                text=True,
            )
            self.assertEqual(done.stdout, "first\n")
            self.assertEqual(done.stderr, "")
            self.assertEqual(after.read_text(), "went on")


del Tip  # its own tests run in test_handover_run.py


if __name__ == "__main__":
    unittest.main()
