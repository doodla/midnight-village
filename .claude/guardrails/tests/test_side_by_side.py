"""The hand-over's frontend test files run first in its background run, in parts side by
side as GitHub runs them (tool/handover_parts.py, tool/job_run.py's `run_steps`,
tool/heavy_uses.py's `clash`): a failing widget test is heard in minutes, not after the
pictures.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import subprocess
import sys
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import handover_file  # noqa: E402
import handover_parts  # noqa: E402
import handover_run  # noqa: E402
from heavy_uses import clash, uses  # noqa: E402
from test_handover_run import PY, Tip  # noqa: E402
from test_heavy import HEAVY, Heavy  # noqa: E402
from waits import until  # noqa: E402

FLAGS = ["flutter", "test", "--dart-define=ENV=dev", "--reporter", "failures-only"]


def selected(count: int) -> tuple[str, str, list[str]]:
    files = [f"test/t{n:03}_test.dart" for n in range(count)]
    return (
        f"{count} frontend test files that can see the change",
        "frontend",
        [*FLAGS, *files],
    )


class InParts(unittest.TestCase):
    def test_the_files_are_dealt_into_up_to_three_parts_each_once_with_the_same_flags(
        self,
    ):
        whole = selected(217)
        parts = handover_parts.in_parts([whole], 3)
        self.assertEqual(len(parts), 3)
        files = []
        for what, folder, command in parts:
            self.assertEqual(folder, "frontend")
            self.assertEqual(command[: len(FLAGS)], FLAGS)
            mine = command[len(FLAGS) :]
            self.assertTrue(what.startswith(f"{len(mine)} frontend test files"), what)
            self.assertTrue(handover_parts.together(what), what)
            files += mine
        self.assertEqual(sorted(files), sorted(whole[2][len(FLAGS) :]))
        self.assertLessEqual(
            max(len(c) for _, _, c in parts) - min(len(c) for _, _, c in parts), 1
        )

    def test_a_small_selection_or_one_slot_stays_one_step(self):
        for steps, slots in (([selected(12)], 3), ([selected(217)], 1)):
            self.assertEqual(handover_parts.in_parts(steps, slots), steps)

    def test_every_other_step_is_left_as_it_is(self):
        others = [
            ("all frontend tests (pubspec)", "frontend", ["just", "flutter-test"]),
            ("40 tests that scan all of lib/", "frontend", ["flutter", "test"]),
            ("checks", ".", ["just", "check"]),
        ]
        self.assertEqual(handover_parts.in_parts(others, 3), others)
        self.assertFalse(any(handover_parts.together(w) for w, _, _ in others))


class SideBySide(Tip):
    """Each part waits for the other's mark: they pass only when they run at once."""

    def part(self, name: str, other: str, fail: bool = False) -> list[str]:
        mine, theirs = Path(self.tmp.name) / name, Path(self.tmp.name) / other
        code = (
            f"import pathlib, time\npathlib.Path({str(mine)!r}).write_text('x')\n"
            f"while not pathlib.Path({str(theirs)!r}).exists(): time.sleep(0.02)\n"
        )
        if fail:
            code = "print('FAILED test_seat'); raise SystemExit(1)"
        return [PY, "-c", code]

    def test_the_parts_run_at_once_and_each_says_when_it_began(self):
        _state, path = self.state(
            [
                ("3 frontend test files, part 1 of 2", ".", self.part("a", "b")),
                ("3 frontend test files, part 2 of 2", ".", self.part("b", "a")),
                ("after", ".", [PY, "-c", "pass"]),
            ]
        )
        handover_run.start(path)
        done = self.finish(path)
        self.assertEqual(
            [s["status"] for s in done["steps"]],
            ["passed"] * 3,
            "job_run.py run_steps: the parts ran one after another. Fix: `together`",
        )
        self.assertTrue(all("at" in s for s in done["steps"]))
        self.assertIn("from 0 s", self.target.read_text())
        heads = (path.parent / "background.log").read_text().splitlines()
        self.assertFalse(
            [line for line in heads if line.count("== ") > 1],
            "job_run.py run_steps: two parts' lines in the log ran into one. Fix: `guard`",
        )

    def test_a_failing_part_says_failed_while_its_sibling_still_runs(self):
        go = Path(self.tmp.name) / "go"
        _state, path = self.state(
            [
                ("3 frontend test files, part 1 of 2", ".", self.part("a", "go")),
                ("3 frontend test files, part 2 of 2", ".", self.part("", "", True)),
            ]
        )
        handover_run.start(path)
        until(
            lambda: handover_file.verdict(handover_run.state_at(path)) == "FAILED",
            "the failed part is said at once",
        )
        self.assertEqual(handover_run.state_at(path)["steps"][0]["status"], "running")
        self.assertTrue(self.target.read_text().startswith("**NOT READY**"))
        go.write_text("x")
        done = self.finish(path)
        self.assertEqual([s["status"] for s in done["steps"]], ["passed", "FAILED"])

    def test_a_tip_that_moves_during_the_parts_stops_them_and_never_says_ready(self):
        _state, path = self.state(
            [
                ("3 frontend test files, part 1 of 2", ".", self.part("a", "never")),
                (
                    "3 frontend test files, part 2 of 2",
                    ".",
                    [PY, "-c", f"open({str(self.root / 'a.txt')!r}, 'w').write('2')"],
                ),
            ]
        )
        handover_run.start(path)
        done = self.finish(path)
        self.assertTrue(done["run"]["stopped"])
        self.assertNotEqual(handover_file.verdict(done), "READY")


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
