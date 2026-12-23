"""Plain `flutter test` runs of one worktree run at once; a job that holds its build folders
waits for them (tool/heavy_uses.py's `clash`, through tool/heavy.py).

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import subprocess
import sys
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
from heavy_uses import clash, uses  # noqa: E402
from test_heavy import HEAVY, Heavy  # noqa: E402
from waits import until  # noqa: E402


class Sharing(unittest.TestCase):
    def test_plain_flutter_tests_of_one_worktree_share_its_build_folders(self):
        tree = REPO
        plain = uses(
            ["flutter", "test", "--reporter", "failures-only", "a_test.dart"], tree
        )
        self.assertFalse(clash(plain, plain))
        for holds in (
            uses(["true"], tree / "frontend"),
            uses(["just", "screens"], tree),
            uses(["flutter", "test", "--update-goldens"], tree),
            uses(["flutter", "test", "--coverage"], tree),
            uses(["flutter", "test", "--file-reporter", "json:x"], tree),
        ):
            self.assertTrue(holds)
            self.assertTrue(clash(plain, holds), holds)
            self.assertTrue(clash(holds, plain), holds)
        self.assertFalse(clash(plain, uses(["uv", "run", "pytest"], tree)))


class TheQueue(Heavy):
    """Through heavy.py itself: two plain flutter tests of one worktree run at once, and a
    job that holds the build folders waits for both."""

    def setUp(self):
        super().setUp()
        self.env["HEAVY_SLOTS"] = "3"
        self.tree = self.tmp / "one"
        (self.tree / "frontend").mkdir(parents=True)
        subprocess.run(["git", "init", "-q", str(self.tree)], check=True)
        bin_dir = self.tmp / "bin"
        bin_dir.mkdir()
        self.flutter = bin_dir / "flutter"
        self.flutter.write_text(
            f"#!{sys.executable}\nimport pathlib, sys, time\n"
            "pathlib.Path(sys.argv[-2]).write_text('x')\n"
            "while not pathlib.Path(sys.argv[-1]).exists(): time.sleep(0.02)\n"
        )
        self.flutter.chmod(0o755)

    def job(self, name: str, *words: str) -> tuple[Path, Path]:
        held, go = self.tmp / f"{name}.held", self.tmp / f"{name}.go"
        process = subprocess.Popen(
            [sys.executable, str(HEAVY), "--name", name, "--",
             str(self.flutter), *words, str(held), str(go)],
            cwd=self.tree, env=self.env,
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )  # fmt: skip
        self.started.append(process)
        return held, go

    def test_two_plain_flutter_tests_run_at_once_and_a_build_waits_for_both(self):
        a_held, a_go = self.job("a", "test")
        b_held, b_go = self.job("b", "test")
        until(lambda: a_held.exists() and b_held.exists(), "a and b run side by side")
        c_held, c_go = self.job("c", "build", "web")
        until(lambda: "waiting 1: `c`" in self.status(), "c waits for the folders")
        a_go.write_text("x")
        self.assertFalse(c_held.exists(), "c never ran beside b")
        b_go.write_text("x")
        until(c_held.exists, "c runs once both are done")
        c_go.write_text("x")


if __name__ == "__main__":
    unittest.main()
