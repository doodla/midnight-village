"""The quick checks before a merge that goes alone (tool/joined_try.py): the commit gate runs
on main with the change staged, in a throwaway worktree that is always taken away.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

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


if __name__ == "__main__":
    unittest.main()
