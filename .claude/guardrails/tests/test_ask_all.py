"""`just heavy --ask` with no job answers for every job of this worktree in one reply: one
line per job (the newest of each name), and one exit code: failed wins, then stopped, then
still running, then passed; a job out of date is listed and not counted, and exit 5 means
every job is out of date (tool/job_ask.py).

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests -p test_ask_all.py
"""

import contextlib
import io
import os
import subprocess
import sys
import time
import unittest
import unittest.mock
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool"))
import foreground
import job_run
import jobs
from test_jobs import Job
from waits import until


class AskingAll(Job):
    def setUp(self):
        super().setUp()
        here = os.getcwd()
        os.chdir(self.root)
        self.addCleanup(os.chdir, here)

    def ask_all(self, seconds=4) -> tuple[int, str]:
        out = io.StringIO()
        with unittest.mock.patch.object(foreground, "FOREGROUND_SECONDS", seconds):
            with contextlib.redirect_stdout(out):
                code = jobs.ask(None)
        return code, out.getvalue()

    def finished(self, name, code) -> Path:
        path = self.start(name, [(name, self.root, self.py(code))])
        self.ended(path)
        return path

    def job_lines(self, out: str) -> list[str]:
        return [line for line in out.splitlines() if line.startswith("job ")]

    def test_every_job_gets_one_line_and_a_failure_wins(self):
        self.finished("lint", "pass")
        self.finished("suite", "print('tests/test_x.py:3: bad'); raise SystemExit(1)")
        go, wait = self.gate("go")
        self.start("screens", [("screens", self.root, self.py(wait))])
        with self.counted(4) as clock:
            code, out = self.ask_all()
        self.assertEqual(code, 1, out)
        self.assertEqual(clock.slept, 0, "a known failure waits on nothing")
        lines = self.job_lines(out)
        self.assertEqual(len(lines), 3, out)
        self.assertRegex(out, r"(?m)^job lint-1: PASSED after")
        self.assertRegex(out, r"(?m)^job suite-1: FAILED after")
        self.assertRegex(out, r"(?m)^job screens-1: (RUNNING|QUEUED) after")
        self.assertIn("first failure: tests/test_x.py:3: bad", out)
        go.write_text("")

    def test_still_running_wins_over_passed_and_never_past_the_bound(self):
        self.finished("lint", "pass")
        go, wait = self.gate("go")
        path = self.start("screens", [("screens", self.root, self.py(wait))])
        until((self.tmp / "go.started").exists, "screens runs", self.running(path))
        with self.counted(4) as clock:
            code, out = self.ask_all(seconds=4)
        self.assertEqual(code, 3, out)
        self.assertGreater(clock.slept, 0, "it waited before it said still running")
        self.assertIn("ask again (`just heavy --ask`)", out)
        go.write_text("")
        code, out = self.ask_all(seconds=30)
        self.assertEqual(code, 0, out)
        self.assertEqual(len(self.job_lines(out)), 2, out)

    def test_a_failure_while_waiting_on_a_running_job_ends_the_wait(self):
        """The job prints its failure only once the ask waits on it, in its slot by then:
        its time in the queue is not the ask's."""
        fail, wait_to_fail = self.gate("fail")
        go, wait = self.gate("go")
        code = (
            f"{wait_to_fail}\nprint('FAILED tests/test_x.py::test_vote', flush=True)\n"
            f"{wait}\nexit(1)"
        )
        path = self.start("suite", [("suite", self.root, self.py(code))])
        until(
            (self.tmp / "fail.started").exists,
            "the job's command runs, in its slot",
            self.running(path),
        )
        real, ends = job_run.follow, []

        def follow(*args, **kwargs):
            fail.write_text("")
            ends.append(real(*args, **kwargs))
            return ends[-1]

        with unittest.mock.patch.object(job_run, "follow", follow):
            said, out = self.ask_all(seconds=60)
        self.assertEqual(ends, ["FAILING"], "the failure ended the wait, not the bound")
        self.assertEqual(said, 1, out)
        self.assertIn("FAILING (it goes on): FAILED tests/test_x.py::test_vote", out)
        self.assertTrue(jobs.alive(path))
        go.write_text("")

    def test_only_the_newest_of_each_name_and_only_this_worktree(self):
        self.finished("lint", "raise SystemExit(1)")
        self.finished("lint", "pass")
        other = self.tmp / "other"
        other.mkdir()
        subprocess.run(["git", "init", "-q", str(other)], check=True)
        path, _ = jobs.create(
            "elsewhere", [("elsewhere", other, self.py("pass"))], other, True
        )
        self.ended(path)
        code, out = self.ask_all()
        self.assertEqual(code, 0, out)
        self.assertEqual(
            self.job_lines(out),
            [line for line in self.job_lines(out) if "lint-2" in line],
            out,
        )
        self.assertEqual(len(self.job_lines(out)), 1, out)

    def test_a_stopped_job_wins_over_running(self):
        path = jobs.named("lost")
        job_run.save({
            "job": "lost-1", "what": "lost", "root": str(self.root), "cwd": str(self.root),
            "key": "", "files": "", "created": time.time() - 3600,
            "steps": [{"what": "lost", "folder": str(self.root), "command": ["true"],
                       "status": job_run.WAITING}],
        }, path)  # fmt: skip
        go, wait = self.gate("go")
        self.start("screens", [("screens", self.root, self.py(wait))])
        code, out = self.ask_all(seconds=4)
        self.assertEqual(code, jobs.STOPPED_EXIT, out)
        self.assertRegex(out, r"(?m)^job lost-1: STOPPED")
        go.write_text("")

    def test_failed_wins_over_stopped(self):
        path = jobs.named("lost")
        job_run.save({
            "job": "lost-1", "what": "lost", "root": str(self.root), "cwd": str(self.root),
            "key": "", "files": "", "created": time.time() - 3600,
            "steps": [{"what": "lost", "folder": str(self.root), "command": ["true"],
                       "status": job_run.WAITING}],
        }, path)  # fmt: skip
        self.finished("suite", "raise SystemExit(1)")
        code, out = self.ask_all()
        self.assertEqual(code, 1, out)
        self.assertRegex(out, r"(?m)^job lost-1: STOPPED")

    def test_an_out_of_date_job_is_listed_but_does_not_set_the_code(self):
        self.finished("screens", "pass")
        (self.root / "edited.txt").write_text("changed after screens\n")
        self.finished("lint", "pass")
        code, out = self.ask_all()
        self.assertEqual(code, 0, out)
        self.assertRegex(out, r"(?m)^job screens-1: .*older files")
        self.assertIn("out of date, not counted in the answer: screens-1", out)
        self.assertNotIn("start it again", out)

    def test_an_out_of_date_job_does_not_hide_a_failure_or_a_wait(self):
        self.finished("screens", "pass")
        (self.root / "edited.txt").write_text("changed after screens\n")
        self.finished("suite", "raise SystemExit(1)")
        self.assertEqual(self.ask_all()[0], 1)

    def test_exit_5_only_when_every_job_is_out_of_date(self):
        self.finished("screens", "pass")
        self.finished("lint", "pass")
        (self.root / "edited.txt").write_text("changed after both\n")
        code, out = self.ask_all()
        self.assertEqual(code, jobs.OLDER_EXIT, out)
        self.assertIn("start it again", out)
        self.assertNotIn("not counted", out)

    def test_no_job_in_this_worktree_says_so(self):
        code, _ = self.ask_all()
        self.assertEqual(code, 2)

    def test_a_named_ask_is_unchanged(self):
        self.finished("lint", "pass")
        self.finished("suite", "raise SystemExit(1)")
        self.assertEqual(self.ask("lint-1")[0], 0)


if __name__ == "__main__":
    unittest.main()
