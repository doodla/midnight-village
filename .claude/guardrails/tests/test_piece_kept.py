"""`just piece-check` keeps what passed (tool/piece_kept.py): a rerun skips a step only when
nothing the step can see changed since it passed; in doubt it runs.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import os
import re
import subprocess
import sys
import tempfile
import unittest
import unittest.mock
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
import by_path  # noqa: E402
import jobs  # noqa: E402
import piece_kept  # noqa: E402
from test_jobs import Job  # noqa: E402

PY = sys.executable


class Kept(unittest.TestCase):
    """A worktree with a frontend that names nothing outside it, a backend, and a log of
    which steps ran (outside the worktree)."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name) / "work"
        self.ran = Path(self.tmp.name) / "ran.txt"
        for name, text in (
            ("frontend/lib/a.dart", "class A {}\n"),
            ("backend/app.py", "x = 1\n"),
            ("README.md", "hi\n"),
        ):
            (self.root / name).parent.mkdir(parents=True, exist_ok=True)
            (self.root / name).write_text(text)
        self.git("init", "-q", "-b", "piece")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "the piece")
        self.check = by_path.load(REPO / "tool" / "piece_check.py", "piece_check_kept")
        self.check.ROOT = self.root
        patch = unittest.mock.patch.dict(os.environ, {"HEAVY_SLOT": "1"})
        patch.start()
        self.addCleanup(patch.stop)

    def git(self, *args: str) -> str:
        return subprocess.run(
            ["git", "-C", str(self.root), "-c", "user.email=t@t", "-c", "user.name=t", *args],
            check=True, capture_output=True, text=True,
        ).stdout  # fmt: skip

    def step(self, name: str, folder: str, needs: str = ""):
        code = f"open({str(self.ran)!r}, 'a').write({name + chr(10)!r})\n"
        if needs:
            code += f"import pathlib, sys\nsys.exit(0 if pathlib.Path({needs!r}).exists() else 1)\n"
        return (name, folder, [PY, "-c", code])

    def steps(self):
        return [
            self.step("one", "frontend"),
            self.step("two", "frontend"),
            self.step("three", "frontend"),
            self.step("four", "backend", needs="fixed.txt"),
            self.step("five", "."),
        ]

    def run_steps(self, again: bool = False) -> list[str]:
        self.ran.write_text("")
        kept = piece_kept.Kept(self.root, again)
        with contextlib.redirect_stdout(io.StringIO()):
            self.check.run_until_failure(self.steps(), kept)
        return self.ran.read_text().split()

    def test_after_a_fix_the_earlier_steps_cannot_see_only_the_failed_step_on_runs(
        self,
    ):
        self.assertEqual(self.run_steps(), ["one", "two", "three", "four"])
        (self.root / "backend" / "fixed.txt").write_text("x")
        self.assertEqual(
            self.run_steps(),
            ["four", "five"],
            "piece_check.py run_until_failure: steps that cannot see backend/ ran again."
            " Fix: piece_kept.Kept",
        )

    def test_a_step_that_can_see_a_changed_file_runs_again(self):
        (self.root / "backend" / "fixed.txt").write_text("x")
        self.run_steps()
        (self.root / "frontend" / "lib" / "b.dart").write_text("class B {}\n")
        self.assertEqual(self.run_steps(), ["one", "two", "three", "five"])
        (self.root / "README.md").write_text("a file at the top is seen by all\n")
        self.assertEqual(self.run_steps(), ["one", "two", "three", "four", "five"])

    def test_again_runs_every_step(self):
        (self.root / "backend" / "fixed.txt").write_text("x")
        self.run_steps()
        self.assertEqual(
            self.run_steps(again=True), ["one", "two", "three", "four", "five"]
        )

    def test_a_folder_that_names_another_sees_it(self):
        (self.root / "backend" / "fixed.txt").write_text("x")
        (self.root / "frontend" / "lib" / "a.dart").write_text(
            "// '../backend/app.py'\n"
        )
        self.run_steps()
        (self.root / "backend" / "app.py").write_text("x = 2\n")
        self.assertEqual(self.run_steps(), ["one", "two", "three", "four", "five"])

    def test_a_step_that_failed_or_ran_while_its_files_changed_is_not_kept(self):
        kept = piece_kept.Kept(self.root)
        folder, command = "frontend", ["true"]
        held, token = kept.before(folder, command)
        self.assertFalse(held)
        kept.after(token, True)
        self.assertTrue(piece_kept.Kept(self.root).before(folder, command)[0])
        held, token = kept.before(folder, command)
        kept.after(token, False)
        self.assertFalse(piece_kept.Kept(self.root).before(folder, command)[0])
        held, token = kept.before(folder, command)
        (self.root / "frontend" / "lib" / "c.dart").write_text("class C {}\n")
        kept.after(token, True)
        self.assertFalse(piece_kept.Kept(self.root).before(folder, command)[0])

    def test_a_step_a_job_ran_is_kept_once_it_passed_on_the_same_files(self):
        kept = piece_kept.Kept(self.root)
        _, passed = kept.before("frontend", ["true"])
        _, failed = kept.before("frontend", ["false"])
        steps = [
            {"status": "passed", "kept_as": passed},
            {"status": "FAILED", "kept_as": failed},
            {"status": "passed"},
        ]
        piece_kept.after_job(steps)
        fresh = piece_kept.Kept(self.root)
        self.assertTrue(fresh.before("frontend", ["true"])[0])
        self.assertFalse(fresh.before("frontend", ["false"])[0])

    def test_the_closing_message_says_how_many_steps_were_kept(self):
        kept = piece_kept.Kept(self.root)
        self.assertIn("This is the fast check", kept.closing(3))
        for what, folder, command in self.steps()[:3]:
            token = kept.now(1, what, folder, command)
            kept.after(token, True)
        with contextlib.redirect_stdout(io.StringIO()):
            for what, folder, command in self.steps()[:3]:
                self.assertIsNone(kept.now(1, what, folder, command))
        self.assertIn("All 3 steps were kept", kept.closing(3))
        self.assertIn("3 of 5 steps were kept", kept.closing(5))
        self.assertNotIn("This is the fast check", kept.closing(5))

    def test_outside_a_git_worktree_nothing_is_kept(self):
        kept = piece_kept.Kept(Path(self.tmp.name) / "nowhere")
        _, token = kept.before(".", ["true"])
        kept.after(token, True)
        self.assertFalse(kept.before(".", ["true"])[0])


class OnlyItsFolder(unittest.TestCase):
    def test_the_recipes_said_to_see_only_the_frontend_read_nothing_outside_it(self):
        """piece_kept.ONLY_ITS_FOLDER: these see the frontend alone, so their recipes
        may name no file outside it; one that does is seen by every change instead."""
        text = (REPO / "frontend" / "justfile").read_text()
        for folder, command in piece_kept.ONLY_ITS_FOLDER:
            self.assertEqual(folder, "frontend")
            recipe = command[1]
            body = re.search(
                rf"(?ms)^{re.escape(recipe)}\b[^\n]*:\n((?:[ \t]+[^\n]*\n)+)", text
            )
            if body is None:
                self.fail(f"frontend/justfile has no recipe {recipe}")
            self.assertNotIn("..", body.group(1), f"{recipe} reads outside frontend/")


class AsAJob(Job):
    def test_a_job_records_what_passed_and_the_rerun_keeps_it(self):
        import piece_check

        (self.root / "f.txt").write_text("x\n")
        slow = [("slow step", ".", [PY, "-c", "pass"])]
        here = piece_check.piece_kept.Kept

        def run() -> str:
            with (
                unittest.mock.patch.object(
                    piece_check.piece_kept,
                    "Kept",
                    lambda _, again: here(self.root, again),
                ),
                unittest.mock.patch.object(
                    piece_check, "changed_files", lambda _: ["x"]
                ),
                unittest.mock.patch.object(piece_check, "plan", lambda *a, **k: slow),
                unittest.mock.patch.object(piece_check, "for_the_description", str),
                contextlib.redirect_stdout(io.StringIO()) as out,
            ):
                self.assertEqual(piece_check.main([]), 0)
            return out.getvalue()

        self.assertIn("job piece-check-1 started", run())
        path = jobs.jobs_dir() / "piece-check-1" / "state.json"
        self.assertEqual(jobs.verdict(self.ended(path)), "PASSED")
        again = run()
        self.assertIn(
            "== 1 kept", again, "jobs.py publish: piece_kept.after_job records"
        )
        self.assertNotIn(
            "This is the fast check",
            again,
            "piece_check.py in_pieces: every slow step was kept and it said none was."
            " Fix: kept.closing()",
        )
        self.assertIn("All 1 steps were kept", again)

    def test_whoever_reads_that_a_step_passed_finds_it_kept(self):
        """The state file says "passed" first of all; a rerun may come at that moment."""
        (self.root / "f.txt").write_text("x\n")
        kept = piece_kept.Kept(self.root)
        steps = [
            {"what": name, "folder": ".", "command": [name], "status": status}
            | {"kept_as": kept.before(".", [name])[1], "seconds": 1}
            for name, status in (("one", "passed"), ("two", "running"))
        ]
        path = self.tmp / "state.json"
        found = []

        def save(state, _path):
            fresh = piece_kept.Kept(self.root)
            found.append([fresh.before(".", [s["what"]])[0] for s in state["steps"]])

        with (
            unittest.mock.patch.object(jobs, "save", save),
            unittest.mock.patch.object(jobs, "write_result"),
        ):
            jobs.publish({"steps": steps}, path)
            steps[1]["status"] = "passed"
            jobs.publish({"steps": steps}, path)
        self.assertEqual(found, [[True, False], [True, True]])


if __name__ == "__main__":
    unittest.main()
