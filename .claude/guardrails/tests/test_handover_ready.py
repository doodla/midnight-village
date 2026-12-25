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
sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool"))
import by_path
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
        self.checks, self.tested, self.a_draft = "not yet started", "", False
        self.none = self.github.NoPull("this branch has no open pull request")
        self.steps = [("a check", ".", ["true"])]
        fake = {
            "piece_check": SimpleNamespace(
                changed_files=lambda base: ["b.txt"],
                plan=lambda changed: self.steps,
                is_fast=lambda command: command in (["true"], ["false"]),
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
        if state["pull"] and self.checks != "not yet started":
            wall.update(status=self.checks, seconds=1, first_failure="GitHub: red: x")
        return True

    def main(self, *more, pull=7) -> tuple[int, str]:
        said = io.StringIO()
        pull = pull if pull is self.none else (pull, self.a_draft)
        answer = mock.Mock(side_effect=[pull], return_value=pull)
        with (
            mock.patch.object(self.github, "pull_request", answer),
            contextlib.redirect_stderr(said),
            contextlib.redirect_stdout(said),
        ):
            return self.tool.main([str(self.file), *more]), said.getvalue()

    @contextlib.contextmanager
    def opening(self, **how):
        self.words = Path(self.tmp.name) / "words.md"
        opened = mock.Mock(**how or {"return_value": 9})
        with (
            mock.patch.object(self.github, "open_draft", opened),
            mock.patch.object(self.github, "words", return_value=("fix: it", "b\n")),
        ):
            yield opened

    def draft(self) -> tuple[int, str]:
        return self.main("--draft", str(self.words), pull=self.none)

    def test_without_the_word_no_draft_opens_and_the_file_says_review_now(self):
        with self.opening() as opened:
            code, _ = self.main(pull=self.none)
            self.assertEqual(
                (code, opened.call_count, self.start.call_count), (4, 0, 0)
            )
            self.assertRegex(
                self.first(), r"NOT READY\*\*: REVIEW NOW: .*--draft <words>"
            )
            for more in ([], ["--wait"], ["--again"]):
                self.assertEqual(self.main(*more, pull=self.none)[0], 4, more)
            code, said = self.draft()
        self.assertEqual((code, opened.call_count), (4, 1), said)
        self.assertIn("opened pull request #9, a draft", said)
        self.assertIn("- Pull request #9.", self.file.read_text())
        self.assertRegex(self.first(), r"NOT READY\*\*: REVIEW NOW: .*#9 is a draft")
        self.a_draft = True
        self.assertEqual(self.main(pull=9)[0], 4)
        self.assertEqual(self.start.call_count, 0, "nothing is left to run or to ask")
        self.a_draft = False
        self.assertEqual(self.main(pull=9)[0], 3)
        self.assertEqual(self.start.call_count, 1)
        self.assertRegex(self.first(), r"NOT READY\*\*: ON GITHUB")

    def test_a_clash_with_another_piece_is_said_and_stops_nothing(self):
        self.clashes = ["clashes with #8 theirs in a.txt"]
        code, said = self.main(pull=self.none)
        self.assertEqual(code, 4)
        self.assertIn("handover: clashes with #8 theirs in a.txt", said)
        self.assertIn("- Clashes with #8 theirs in a.txt.", self.file.read_text())

    def test_the_first_command_opens_the_draft_beside_the_slow_steps(self):
        self.steps = [*self.steps, ("a slow one", ".", ["sleep", "0"])]
        with self.opening() as opened:
            code, said = self.draft()
        self.assertEqual((code, opened.call_count, self.start.call_count), (3, 1, 1))
        self.assertIn("opened pull request #9, a draft", said)
        self.assertRegex(said, "1 steps still to run(.*\n)+.*a slow one\n.*REVIEW NOW")

    def test_no_draft_while_a_fast_step_moved_to_the_background_has_not_passed(self):
        with (
            self.opening() as opened,
            mock.patch.object(self.run_, "run_step", return_value=None),
        ):
            code, said = self.draft()
        self.assertEqual((code, opened.call_count, self.start.call_count), (3, 0, 1))
        self.assertIn("no draft yet", said)

    def test_a_draft_asked_for_while_the_slow_steps_run_opens_at_once(self):
        self.steps = [*self.steps, ("a slow one", ".", ["sleep", "0"])]
        head = self.git(self.root, "rev-parse", "HEAD").strip()
        running = {"head": head, "pid": 1}
        with self.opening() as opened:
            self.assertEqual(self.main(pull=self.none)[0], 3)
            with mock.patch.object(self.run_, "holder", return_value=running):
                code, said = self.draft()
                self.assertEqual((code, opened.call_count), (3, 1), said)
                self.assertIn("once it ends, `just handover", said)
                path = self.run_.state_path(head)
                state = self.run_.load(path)
                state["steps"][0]["status"] = "waiting"
                path.write_text(json.dumps(state))
                self.assertIn("no draft yet", self.draft()[1])
        self.assertEqual((opened.call_count, self.start.call_count), (1, 1))

    def test_no_draft_when_a_step_left_other_files_behind(self):
        self.steps = [*self.steps, ("a slow one", ".", ["sleep", "0"])]

        def wrote(*_, **__) -> bool:
            (self.root / "b.txt").write_text("not what was pushed\n")
            return True

        with (
            self.opening() as opened,
            mock.patch.object(self.run_, "run_step", wrote),
        ):
            code, _ = self.draft()
        self.assertEqual((code, opened.call_count, self.start.call_count), (1, 0, 0))

    def test_no_draft_on_a_red_step(self):
        self.steps = [("a check", ".", ["false"])]
        with self.opening() as opened:
            code, _ = self.draft()
        self.assertEqual((code, opened.call_count, self.start.call_count), (1, 0, 0))

    def test_a_hand_over_waiting_for_its_reviewer_did_not_die(self):
        self.main(pull=self.none)
        path = self.run_.state_path(self.git(self.root, "rev-parse", "HEAD").strip())
        died = by_path.load(Path(by_path.__file__).with_name("handover_died.py"))
        self.assertFalse(died.unfinished(self.run_.load(path)))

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
        self.assertEqual(self.main(pull=self.none)[0], 4)
        self.assertRegex(self.first(), "NOT READY.*no pull request yet")

    def test_a_draft_github_refuses_stops_and_says_so(self):
        no = self.github.Doubt("GitHub refused pulls: No commits")
        with self.opening(side_effect=no):
            self.main(pull=self.none)
            code, _ = self.draft()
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
