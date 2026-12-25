"""When `just handover` (tool/handover.py) opens the draft, and when its READY stands: asked
of GitHub each time, taken back when it is true no longer.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import json
import os
import sys
import time
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_handover import Piece


class GitHubJudges(Piece):
    """The hand-over opens the draft, and READY is taken back once main moved in its files."""

    def setUp(self):
        super().setUp()
        (self.root / ".gitignore").write_text("build/\n")
        self.commit(self.root, "what the steps write")
        self.push()
        self.file = Path(self.tmp.name) / "handover.md"
        self.github, self.run_ = self.tool.handover_github, self.tool.handover_run
        self.checks, self.tested = "not yet started", ""
        self.none = self.github.NoPull("this branch has no open pull request")
        self.step = ("a check", ".", ["true"])
        fake = {
            "piece_check": SimpleNamespace(
                changed_files=lambda base: ["b.txt"],
                plan=lambda changed: [self.step],
                is_fast=lambda command: command == ["true"],
                guess=lambda what, command: 1,
                minutes=str,
            ),
            "piece_screens": None,
            "handover_pictures": SimpleNamespace(
                reached_states=lambda *_: ([], ""), seen_not_drawn=lambda *_: []
            ),
        }
        facts = {"guards": [], "words": [], "specs": [], "screen_code": []}
        for where, name, new in (
            (self.tool, "tool", fake.get),
            (self.tool.handover_file, "facts", lambda *_: facts),
            (self.tool.app_tests, "left_out", lambda *_: []),
            (self.run_, "ROOT", self.root),
            (self.github, "required", lambda onto: ["Widget Tests"]),
            (self.github, "Asking", lambda: self.answer),
            (self.run_, "start", mock.Mock()),
        ):
            self.enterContext(mock.patch.object(where, name, new))
        self.start = self.run_.start

    def answer(self, state) -> bool:
        """GitHub's answer about the wall: `self.checks`, tested a moment ago."""
        wall = state["steps"][-1]
        state["tested"] = self.tested
        if self.checks != "not yet started":
            wall.update(status=self.checks, seconds=1, first_failure="GitHub: red: x")
        return True

    def main(self, *more, pull=7) -> tuple[int, str]:
        said = io.StringIO()
        answer = mock.Mock(side_effect=[pull], return_value=pull)
        with (
            mock.patch.object(self.github, "pull_request", answer),
            contextlib.redirect_stderr(said),
            contextlib.redirect_stdout(said),
        ):
            return self.tool.main([str(self.file), *more]), said.getvalue()

    def test_without_a_pull_request_or_words_for_one_nothing_runs(self):
        code, said = self.main(pull=self.none)
        self.assertEqual(code, 1)
        self.assertIn("--draft <that file>", said)
        self.assertFalse(self.file.exists())

    def test_the_draft_is_opened_after_the_fast_steps_and_never_on_a_red_one(self):
        words = Path(self.tmp.name) / "words.md"
        words.write_text("fix: the piece\n\nIt works.\n")
        opened = mock.Mock(return_value=9)
        with (
            mock.patch.object(self.github, "open_draft", opened),
            mock.patch.object(self.github, "words", return_value=("fix: it", "b\n")),
        ):
            self.step = ("a check", ".", ["false"])
            with mock.patch.object(
                self.tool.tool("piece_check"), "is_fast", lambda c: c == ["false"]
            ):
                code, _ = self.main("--draft", str(words), pull=self.none)
            self.assertEqual((code, opened.call_count), (1, 0))
            self.step = ("a check", ".", ["true"])
            code, said = self.main("--draft", str(words), pull=self.none)
        self.assertEqual((code, opened.call_count), (3, 1), said)
        self.assertIn("opened pull request #9, a draft", said)
        self.assertEqual(self.start.call_count, 1)
        self.assertIn("- Pull request #9.", self.file.read_text())

    def green(self) -> None:
        self.tested = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
        self.checks = "not yet started"
        self.main()
        self.checks = "passed"
        path = self.run_.state_path(self.git(self.root, "rev-parse", "HEAD").strip())
        state = self.run_.load(path)
        for step in state["steps"]:
            step.update(status="passed", seconds=1)
        self.assertEqual(self.run_.publish(state, path), "READY")

    def main_moves(self, name: str, text: str) -> None:
        other = Path(self.tmp.name) / "other"
        self.git(Path(self.tmp.name), "clone", "-q", str(self.remote), str(other))
        (other / name).write_text(text)
        later = str(int(time.time()) + 60) + " +0000"
        with mock.patch.dict(os.environ, GIT_COMMITTER_DATE=later):
            self.commit(other, "main moves")
        self.git(other, "push", "-q", "origin", "main")

    def first(self) -> str:
        return self.file.read_text().splitlines()[0]

    def test_ready_stays_when_main_moved_elsewhere(self):
        self.green()
        self.main_moves("c.txt", "elsewhere\n")
        self.assertEqual(self.main("--wait")[0], 0)
        self.assertTrue(self.first().startswith("**READY**"), self.first())

    def test_ready_is_asked_of_github_each_time(self):
        for now, code in (("FAILED", 1), ("passed", 0), ("not yet started", 3)):
            with self.subTest(now):
                self.green()
                self.checks = now
                self.assertEqual(self.main()[0], code)
                self.assertEqual(self.first().startswith("**READY**"), code == 0)

    def test_ready_is_taken_back_when_the_pull_request_proves_nothing_now(self):
        self.green()
        self.assertEqual(self.main(pull=self.none)[0], 1)
        self.assertRegex(self.first(), "NOT READY.*it was READY, but .*no open pull")

    def test_a_draft_github_refuses_stops_and_says_so(self):
        no = self.github.Doubt("GitHub refused pulls: No commits")
        with (
            mock.patch.object(self.github, "open_draft", side_effect=no),
            mock.patch.object(self.github, "words", return_value=("fix: it", "b\n")),
        ):
            code, _ = self.main("--draft", "words.md", pull=self.none)
        self.assertEqual((code, self.start.call_count), (1, 0))
        self.assertRegex(self.first(), "STOPPED.*No commits.*--draft <words>")

    def test_ready_is_taken_back_when_main_changed_the_same_file(self):
        self.green()
        self.main_moves("b.txt", "the piece\n")  # the same words: git sees no conflict
        code, _ = self.main("--wait")
        self.assertEqual(code, 1)
        self.assertRegex(self.first(), r"NOT READY.*origin/main changed `b.txt` too")

    def test_ready_is_taken_back_when_the_branch_moved_or_clashes(self):
        self.green()
        self.main_moves("b.txt", "other words\n")
        self.assertEqual(self.main("--wait")[0], 1)
        self.assertRegex(self.first(), r"NOT READY.*it was READY, but .*conflicts")

    def test_a_step_that_ended_while_this_start_planned_is_not_run_again(self):
        real = self.run_.holder

        def holder():
            path = self.run_.state_path(
                self.tool.git("rev-parse", "HEAD").stdout.strip()
            )
            step: dict = {"what": "a check", "folder": ".", "command": ["true"]}
            step.update(part="fast", status="passed", seconds=77)
            path.write_text(json.dumps({**self.planned, "steps": [step]}))
            return real()

        self.main()
        path = self.run_.state_path(self.git(self.root, "rev-parse", "HEAD").strip())
        self.planned = self.run_.load(path)
        path.unlink()
        with mock.patch.object(self.run_, "holder", holder):
            self.main()
        self.assertIn("77 s", self.file.read_text())


del Piece  # its other users' tests run in test_handover.py


if __name__ == "__main__":
    unittest.main()
