"""A hand-over that died with its machine says so (tool/handover_died.py), and the next
`just handover` goes on from what passed.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import os
import signal
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import handover_died  # noqa: E402
import handover_file  # noqa: E402
import handover_run  # noqa: E402
import job_run  # noqa: E402
from test_handover_run import PY, Tip  # noqa: E402
from waits import until  # noqa: E402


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
                    os.kill(int(entry.name), signal.SIGKILL)
        os.kill(run["pid"], signal.SIGKILL)
        for pid in job_run.marked(run["mark"]):
            os.kill(pid, signal.SIGKILL)
        until(lambda: not handover_run.holder(), "nothing holds the lock")

    def first_line(self):
        return self.target.read_text().splitlines()[0]

    def test_a_run_killed_with_its_warden_is_said_to_have_stopped(self):
        path = self.begun()
        self.power_cut(path)
        self.assertIn("STILL RUNNING", self.first_line())
        said = handover_died.sweep(self.root)
        self.assertIn("STOPPED", self.first_line())
        self.assertIn(handover_died.WHY, self.first_line())
        self.assertEqual(len(said), 1)
        self.assertIn(f"just handover {self.target}", said[0])
        self.assertEqual(handover_died.sweep(self.root), [])

    def test_the_next_hand_over_goes_on_from_what_passed(self):
        path = self.begun()
        self.power_cut(path)
        handover_died.sweep(self.root)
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
        self.assertEqual(handover_died.sweep(self.root), [])
        self.assertIn("STILL RUNNING", before)
        self.assertIn("STILL RUNNING", self.first_line())

    def test_the_fast_steps_of_a_command_that_lives_are_left_alone(self):
        state, path = self.state([("one", ".", [PY, "-c", "pass"])])
        state["front"] = handover_run.me()
        handover_run.publish(state, path)
        self.assertEqual(handover_died.sweep(self.root), [])
        state["front"] = {"pid": os.getpid(), "began": "another process of this number"}
        handover_run.publish(state, path)
        self.assertEqual(len(handover_died.sweep(self.root)), 1)
        self.assertIn("STOPPED", self.first_line())

    def test_a_finished_one_is_not_touched(self):
        state, path = self.state([("one", ".", [PY, "-c", "pass"])])
        state["steps"][0].update(status=handover_file.PASSED, seconds=1)
        handover_run.publish(state, path)
        self.assertEqual(handover_died.sweep(self.root), [])
        self.assertIn("**READY**", self.first_line())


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
