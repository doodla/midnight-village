"""A heavy job that has the machine alone (tool/heavy.py `--alone`): the tap/hold check
always, whoever starts it, and one inside a single slot says it is not alone.

Every test has its own queue (`HEAVY_DIR`), so none touches the real one.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import importlib.util
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import unittest.mock
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
HEAVY = ROOT / "tool" / "heavy.py"
sys.path.insert(0, str(ROOT / "tool"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
from waits import BOUND, until  # noqa: E402


def piece_check():
    spec = importlib.util.spec_from_file_location(
        "piece_check_alone", ROOT / "tool" / "piece_check.py"
    )
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class Alone(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="heavy-alone-"))
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)
        # A `just` that only writes down the slot it was given.
        fake = self.tmp / "bin" / "just"
        fake.parent.mkdir()
        fake.write_text(f'#!/bin/sh\necho "$HEAVY_SLOT" > {self.tmp}/slot\n')
        fake.chmod(0o755)
        outside = ("CI", "HEAVY_SLOT", "HEAVY_JOB", "HEAVY_SAY_FD")
        env = {k: v for k, v in os.environ.items() if k not in outside}
        self.env = env | {
            "HEAVY_DIR": str(self.tmp / "queue"),
            "HEAVY_SLOTS": "2",
            "PATH": f"{fake.parent}:{os.environ['PATH']}",
        }

    def heavy(self, *args, **env):
        return subprocess.run(
            [sys.executable, str(HEAVY), *args],
            env=self.env | env,
            capture_output=True,
            text=True,
            timeout=BOUND,
        )

    def test_piece_checks_step_has_every_slot(self):
        tool = piece_check()
        step = next(
            command
            for what, _, command in tool.plan(["tool/tap_hold/check.py"])
            if "tap/hold check" in what
        )
        with unittest.mock.patch.dict(os.environ, self.env, clear=True):
            self.assertEqual(tool.run_aloud(step, ROOT, "the tap/hold check", 0.0), 0)
        self.assertEqual((self.tmp / "slot").read_text().strip(), "alone")

    def test_its_recipe_has_every_slot(self):
        self.assertIn(
            "-- tool/heavy.py --alone -- tool/tap_hold/run.sh",
            (ROOT / "justfile").read_text(),
        )

    def test_another_step_has_one(self):
        self.assertEqual(self.heavy("--", "just", "test").returncode, 0)
        self.assertEqual((self.tmp / "slot").read_text().strip(), "1")

    def test_inside_one_slot_it_does_not_wait_and_says_it_is_not_alone(self):
        go, held = self.tmp / "go", self.tmp / "held"
        code = (
            f"import pathlib,time; pathlib.Path({str(held)!r}).touch()\n"
            f"while not pathlib.Path({str(go)!r}).exists(): time.sleep(0.02)"
        )
        beside = subprocess.Popen(
            [sys.executable, str(HEAVY), "--", sys.executable, "-c", code],
            env=self.env,
            stderr=subprocess.DEVNULL,
        )
        self.addCleanup(beside.wait)
        self.addCleanup(go.touch)
        until(held.exists, "another job holds a slot", lambda: beside.poll() is None)
        for args in (("--alone", "--", "echo", "ran"), ("--", "just", "tap-hold")):
            with self.subTest(args=args):
                inner = self.heavy(*args, HEAVY_SLOT="1")
                self.assertEqual(inner.returncode, 0)
                self.assertIn("NOT alone", inner.stderr)

    def test_inside_an_alone_command_or_on_github_it_is_alone(self):
        for env in ({"HEAVY_SLOT": "alone"}, {"CI": "true"}):
            with self.subTest(env=env):
                inner = self.heavy("--alone", "--", "echo", "ran", **env)
                self.assertEqual((inner.stdout, inner.stderr), ("ran\n", ""))


if __name__ == "__main__":
    unittest.main()
