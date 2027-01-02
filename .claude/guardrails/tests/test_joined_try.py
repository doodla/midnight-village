"""The quick checks before a merge that goes alone (tool/joined_try.py): the commit gate runs
on main with the change staged, in a throwaway worktree that is always taken away.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import os
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool"))
import joined_try

# refuses when a file uses what no file has; prints what it was given
GATE = """#!/bin/sh
git diff --cached --name-only
if grep -q reachOf uses.txt && ! grep -q reachOf has.txt; then
  echo "reachOf is not defined"; exit 2
fi
"""


class Tries(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.sh("init", "-q", "-b", "main")
        self.sh("config", "user.email", "t@t")
        self.sh("config", "user.name", "t")
        gate = self.root / joined_try.GATE
        gate.parent.mkdir(parents=True)
        gate.write_text(GATE)
        gate.chmod(0o755)
        self.base = self.commit(has="reachOf", uses="nothing")

    def sh(self, *args: str) -> str:
        done = subprocess.run(
            ["git", "-C", str(self.root), *args],
            capture_output=True,
            text=True,
            check=True,
        )
        return done.stdout.strip()

    def commit(self, **files: str) -> str:
        for name, text in files.items():
            (self.root / f"{name}.txt").write_text(text + "\n")
        self.sh("add", "-A")
        self.sh("commit", "-q", "-m", "work")
        return self.sh("rev-parse", "HEAD")

    def test_two_changes_that_only_break_together_are_found(self):
        main = self.commit(uses="reachOf")
        both = self.commit(has="nothing")
        said = joined_try.what_breaks(self.root, main, both)
        self.assertIn("reachOf is not defined", said)
        self.assertIn("has.txt", said)
        self.assertNotIn("uses.txt", said, "judged more than the change")

    def test_what_holds_together_passes_and_nothing_stays_behind(self):
        merged = self.commit(uses="reachOf")
        self.assertEqual(joined_try.what_breaks(self.root, self.base, merged), "")
        self.assertEqual(len(self.sh("worktree", "list").splitlines()), 1)

    def test_a_gate_that_refuses_without_a_word_still_refuses(self):
        (self.root / joined_try.GATE).write_text("#!/bin/sh\nexit 3\n")
        merged = self.commit(uses="reachOf")
        self.assertIn(
            "ended with 3", joined_try.what_breaks(self.root, self.base, merged)
        )

    def gate(self, script: str) -> None:
        """Another gate, on main and in the change alike."""
        (self.root / joined_try.GATE).write_text(f"#!/bin/sh\n{script}\n")
        self.base = self.commit(has="reachOf")

    def test_running_out_of_time_is_no_fault_of_the_change(self):
        self.gate('echo "guardrails: TOO SLOW: 18 not started"; exit 2')
        with self.assertRaises(joined_try.NotJudged):
            joined_try.what_breaks(self.root, self.base, self.commit(uses="x"))

    def test_a_gate_that_takes_longer_than_allowed_is_ended_and_judges_nothing(self):
        self.gate(f"timeout 60 sh -c 'echo $$ > \"{self.root}/alive\"; sleep 60'")
        merged, began = self.commit(uses="x"), time.monotonic()
        with self.assertRaises(joined_try.NotJudged):
            joined_try.what_breaks(self.root, self.base, merged, 1)
        self.assertLess(time.monotonic() - began, 20)
        with self.assertRaises(ProcessLookupError):
            os.kill(int((self.root / "alive").read_text()), 0)
        self.assertEqual(len(self.sh("worktree", "list").splitlines()), 1)

    def test_the_gate_judges_with_nothing_of_the_callers_own_commit(self):
        self.gate('env | grep -E "^(GATE|GIT)_"; git diff --cached --name-only; exit 2')
        merged = self.commit(uses="x")
        (self.root / "mine.txt").write_text("mine\n")
        self.sh("add", "mine.txt")
        inherited = {
            "GIT_DIR": str(self.root / ".git"),
            "GIT_INDEX_FILE": str(self.root / ".git/index"),
            "GATE_BLOCK_TIMEOUT": "5",
            "GATE_MERGING": "1",
        }
        with mock.patch.dict(os.environ, inherited):
            said = joined_try.what_breaks(self.root, self.base, merged)
        self.assertNotIn("GATE_MERGING", said)
        self.assertNotIn("GATE_BLOCK_TIMEOUT=5\n", said)
        self.assertEqual(said.splitlines()[-1], "uses.txt")
        self.assertEqual(self.sh("diff", "--cached", "--name-only"), "mine.txt")

    def test_a_long_log_does_not_hide_which_check_refused(self):
        self.gate('echo "BLOCKED: frontend checks"; echo F821; seq 100; exit 2')
        said = joined_try.what_breaks(self.root, self.base, self.commit(uses="x"))
        self.assertIn("BLOCKED: frontend checks\nF821", said)

    def test_a_stopped_run_leaves_nothing_behind(self):
        alive = self.root / "alive"
        # as gate.sh runs its checks: `timeout` takes them out of the gate's own group
        self.gate(f'timeout 60 sh -c \'trap "" TERM; echo $$ > "{alive}"; sleep 60\'')
        merged, ask = self.commit(uses="x"), "import joined_try, pathlib, sys;"
        ask += "joined_try.PATIENCE = 1;"
        ask += "joined_try.what_breaks(pathlib.Path(sys.argv[1]), *sys.argv[2:])"
        for number in (signal.SIGTERM, signal.SIGHUP):
            alive.unlink(missing_ok=True)
            run = subprocess.Popen(
                [sys.executable, "-c", ask, str(self.root), self.base, merged],
                env=os.environ | {"PYTHONPATH": str(Path(joined_try.__file__).parent)},
            )
            until = time.monotonic() + 20
            while not (alive.exists() and alive.read_text()):
                self.assertLess(time.monotonic(), until, "the gate never began")
                time.sleep(0.02)
            run.send_signal(number)
            time.sleep(0.3)
            run.send_signal(number)  # to the whole group and by name: it comes twice
            self.assertEqual(run.wait(timeout=20), 128 + number)
            state = subprocess.run(
                ["ps", "-o", "stat=", "-p", alive.read_text().strip()],
                capture_output=True,
                text=True,
            )
            # killed, and perhaps not yet cleared away by the machine's first process
            self.assertIn(state.stdout.strip()[:1], ("", "Z"))
            self.assertEqual(len(self.sh("worktree", "list").splitlines()), 1)


if __name__ == "__main__":
    unittest.main()
