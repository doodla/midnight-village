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
from test_heavy import HEAVY, Heavy, runs  # noqa: E402
from waits import BOUND, until  # noqa: E402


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
        self.env.update(HEAVY_SLOTS="3", HEAVY_REPORT="0.1")  # it says so at each look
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
        self.saying[name] = self.tmp / f"{name}.said"
        with self.saying[name].open("w") as said:
            process = subprocess.Popen(
                [sys.executable, str(HEAVY), "--name", name, "--",
                 str(self.flutter), *words, str(held), str(go)],
                cwd=self.tree, env=self.env, stdout=subprocess.DEVNULL, stderr=said,
            )  # fmt: skip
        self.started.append(process)
        return held, go

    def looked_again(self, name: str) -> None:
        """Returns once the waiting job, the last one started, has tried for a slot again,
        from now: it says it waits before each try, so between its next two notices lies
        a whole one. Also returns when it got in."""

        def notices() -> int:
            return self.said(name).count("heavy: waiting")

        before = notices()
        held = self.tmp / f"{name}.held"
        until(
            lambda: held.exists() or notices() >= before + 2,
            f"{name} tried for a slot again",
            runs(self.started[-1]),
        )

    def test_two_plain_flutter_tests_run_at_once_and_a_build_waits_for_both(self):
        """Whichever of the two ends first: a holds the first slot and b the second, so
        a tool that sees only one of them lets c in on one of the two rounds."""
        for first, last in (("a", "b"), ("b", "a")):
            with self.subTest(ends_first=first):
                self.a_build_waits_for_both(first, last)

    def a_build_waits_for_both(self, first: str, last: str) -> None:
        jobs = {}
        for name in ("a", "b"):
            jobs[name] = self.job(name, "test")
            until(
                jobs[name][0].exists,
                f"{name} runs, beside any before it",
                runs(self.started[-1]),
            )
        ending = self.started[-2 if first == "a" else -1]
        c_held, c_go = self.job("c", "build", "web")
        until(
            lambda: "waiting 1: `c`" in self.status() or c_held.exists(),
            "c waits for the folders",
            runs(self.started[-1]),
        )
        self.assertFalse(c_held.exists(), "c never ran beside a and b")
        jobs[first][1].write_text("x")
        self.assertEqual(ending.wait(timeout=BOUND), 0)
        self.looked_again("c")
        self.assertFalse(c_held.exists(), f"c never ran beside {last}")
        jobs[last][1].write_text("x")
        until(c_held.exists, "c runs once both are done", runs(self.started[-1]))
        c_go.write_text("x")
        for process in self.started[-3:]:
            self.assertEqual(process.wait(timeout=BOUND), 0)
        for name in ("a", "b", "c"):
            for left in ("held", "go"):
                (self.tmp / f"{name}.{left}").unlink()


if __name__ == "__main__":
    unittest.main()
