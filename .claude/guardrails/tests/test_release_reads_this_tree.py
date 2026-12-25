"""`just release` runs from main, so main's own release tool judges a change before it is
merged: it must find every required check in the workflow files of this tree. A change to how
a job is named that main's tool cannot read yet is told here, on its branch, and not when it
is about to be merged.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import io
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool"))
import change_base  # noqa: E402

WORKFLOWS = ".github/workflows"
ASK = "import sys, release; release.proof().workflows(sys.argv[1])"


class MainsReleaseToolReadsThisTree(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.there = Path(tmp.name)

    def mains_tool(self, repo: Path) -> None:
        """Main's tool/ and its list of required checks, alone in a folder. GitHub's checkout
        holds one commit: main's is fetched, and without it this fails, never skips."""
        main = change_base.MAIN
        change_base.fetch(repo, main)
        packed = subprocess.run(
            ["git", "-C", str(repo), "archive", main, "tool", "docs/dev"],
            capture_output=True,
        )
        if packed.returncode != 0:
            self.fail(
                f"{main} is not here and could not be fetched, so nobody knows whether its"
                f" release tool reads this tree: git fetch origin. {packed.stderr.decode()}"
            )
        with tarfile.open(fileobj=io.BytesIO(packed.stdout)) as files:
            files.extractall(self.there, filter="data")

    def git(self, *args: str) -> str:
        done = subprocess.run(
            ["git", "-C", str(self.there), *args], capture_output=True, text=True
        )
        self.assertEqual(done.returncode, 0, done.stderr)
        return done.stdout.strip()

    def ask(self) -> subprocess.CompletedProcess:
        """In a process of its own: none of this branch's modules is loaded there."""
        self.git("init", "-q")
        self.git("add", "-f", WORKFLOWS)
        return subprocess.run(
            [sys.executable, "-c", ASK, self.git("write-tree")],
            cwd=self.there / "tool",
            capture_output=True,
            text=True,
        )

    def test_it_finds_every_required_check(self):
        self.mains_tool(ROOT)
        shutil.copytree(ROOT / WORKFLOWS, self.there / WORKFLOWS)
        said = self.ask()
        self.assertEqual(
            said.returncode,
            0,
            "main's release tool can't read this yet: bring the reading side in first, as a"
            " change of its own (tool/live_proof.py), and then this one. If it is on main"
            f" already: git fetch origin.\n{said.stderr}",
        )

    def test_a_name_it_cannot_read_is_told(self):
        self.mains_tool(ROOT)
        shutil.copytree(ROOT / WORKFLOWS, self.there / WORKFLOWS)
        file = self.there / WORKFLOWS / "pr-description.yml"
        text = file.read_text()
        new = text.replace("    name: PR description", "    name: PR description, new")
        self.assertNotEqual(new, text)
        file.write_text(new)
        said = self.ask()
        self.assertNotEqual(said.returncode, 0)
        self.assertIn("not the job of exactly one workflow", said.stderr)

    def test_without_main_it_fails_and_says_so(self):
        self.git("init", "-q")
        with self.assertRaisesRegex(self.failureException, "could not be fetched"):
            self.mains_tool(self.there)


if __name__ == "__main__":
    unittest.main()
