"""The Bash guard on merges (.claude/hooks/merge_rules.py): every merge into main goes
through `just release`, and nothing else is stopped.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import io
import json
import sys
import time
import unittest
from contextlib import redirect_stderr
from pathlib import Path
from unittest import mock

HOOKS = Path(__file__).resolve().parents[2] / "hooks"
sys.path.insert(0, str(HOOKS))

import git_guard  # noqa: E402
import merge_rules  # noqa: E402

PULL = "repos/o/r/pulls/481"
BY_HAND = [
    f"gh api -X PUT {PULL}/merge -f merge_method=squash",
    f"gh api {PULL}/merge --method PUT -f sha=abc",
    f"gh api --method=put /{PULL}/merge",
    f"gh api -XPUT '{PULL}/merge'",
    "R=repos/o/r; gh api -X PUT $R/pulls/481/merge",
    'gh api -X PUT "repos/{owner}/{repo}/pulls/481/merge"',
    f"cd backend && gh api -X PUT {PULL}/merge && echo done",
    f"timeout 60 gh api -X PUT {PULL}/merge",
    f"bash -c 'gh api -X PUT {PULL}/merge'",
    f"said=$(gh api -X PUT {PULL}/merge)",
    f"gh api {PULL}/ccr/auto_merge -X PUT -f merge_method=squash",
    f"curl -sS -X PUT https://api.github.com/{PULL}/merge",
    f"curl --request PUT https://api.github.com/{PULL}/merge",
    "gh pr merge 481 --squash",
    "gh pr merge --auto 481",
    "gh -R o/r pr merge 481",
    "gh pr --repo o/r merge 481",
    f"gh api -X PUT {PULL}/merge>/dev/null",
    f"gh api -X=PUT {PULL}/merge 2>&1 | tail -1",
]
GOES_ON = [
    "just release 481",
    "just release --merge 481",
    "just release --merge 481 482",
    "just revert-release 481",
    "just revert-release 485 484 --push",
    f"gh api {PULL}/merge",  # asks whether it was merged
    f"gh api {PULL} --jq .merged_at",
    f"gh api -X PUT {PULL}/ccr/ready_for_review",
    f"gh api -X PUT {PULL}/update-branch",
    "gh pr view 481",
    "gh pr merge --help",
    "gh pr merge 481 --disable-auto",
    f"echo 'gh api -X PUT {PULL}/merge'",
    f"grep -rn 'gh api -X PUT {PULL}/merge' docs",
    f"git commit -m 'docs: never gh api -X PUT {PULL}/merge or gh pr merge 481'",
    f"cat > docs/a.md <<'EOF'\ngh api -X PUT {PULL}/merge\nEOF",
    "git merge --no-edit origin/main",
]


class MergeRules(unittest.TestCase):
    def setUp(self):
        self.base = "main"
        asked = mock.patch.object(merge_rules, "base_of", lambda *_: self.base)
        asked.start()
        self.addCleanup(asked.stop)

    def problems(self, command):
        return " ".join(git_guard.problems_with(command, str(HOOKS))[0])

    def test_a_merge_by_hand_is_refused_and_told_the_right_command(self):
        for command in BY_HAND:
            with self.subTest(command=command):
                self.assertIn("`just release --merge 481`", self.problems(command))

    def test_the_release_tool_reading_and_words_go_on(self):
        for command in GOES_ON:
            with self.subTest(command=command):
                self.assertEqual(self.problems(command), "")

    def test_a_number_the_shell_fills_in_is_refused_too(self):
        for command in (
            "gh api -X PUT repos/o/r/pulls/$n/merge",
            "gh pr merge $n",
        ):
            with self.subTest(command=command):
                self.assertIn("`just release --merge <N>`", self.problems(command))

    def test_a_merge_into_a_specs_own_branch_goes_on(self):
        self.base = "spec/lobby"
        for command in BY_HAND:
            with self.subTest(command=command):
                self.assertEqual(self.problems(command), "")

    def test_the_word_gh_hides_no_git_call_after_it(self):
        for command in (
            "sudo -u curl git commit --no-verify -m x",
            "find . -name gh -o -name x -exec git commit --no-verify {} +",
        ):
            with self.subTest(command=command):
                self.assertIn("--no-verify", self.problems(command))

    def test_the_repository_is_read_from_the_address(self):
        for address in (PULL, "/" + PULL, "https://api.github.com/" + PULL):
            with mock.patch.object(merge_rules, "base_of", return_value="") as asked:
                merge_rules.merge_by_hand("gh", ["api", "-XPUT", address + "/merge"])
            asked.assert_called_once_with("repos/o/r", "481")

    def test_a_very_long_line_is_read_once(self):
        """Reading it again from every place in it took 30 seconds at this length."""
        began = time.process_time()
        for text in ("a" * 200_000, "repos/" * 40_000, "/pulls/" * 30_000):
            merge_rules.merge_by_hand("gh", ["api", "-XPUT", "-f", text])
        self.assertLess(time.process_time() - began, 5)

    def test_no_answer_about_the_branch_refuses(self):
        self.base = ""
        self.assertIn("just release", self.problems(BY_HAND[0]))

    def test_the_hook_itself_blocks_a_command_that_never_says_git(self):
        def ended(command):
            call = io.StringIO(json.dumps({"tool_input": {"command": command}}))
            with mock.patch.object(sys, "stdin", call), redirect_stderr(io.StringIO()):
                return git_guard.main()

        self.assertEqual(ended(BY_HAND[0]), 2)
        self.assertEqual(ended("just release --merge 481"), 0)


class AskingForTheBranch(unittest.TestCase):
    def test_only_a_clear_answer_counts(self):
        def answer(code, text):
            done = mock.Mock(returncode=code, stdout=text)
            with mock.patch.object(merge_rules.subprocess, "run", return_value=done):
                return merge_rules.base_of("repos/o/r", "481")

        self.assertEqual(answer(0, "spec/lobby\n"), "spec/lobby")
        self.assertEqual(answer(1, '{"message": "Not Found"}'), "")
        self.assertEqual(merge_rules.base_of("repos/o/r", "$n"), "")
        with mock.patch.object(merge_rules.subprocess, "run", side_effect=OSError):
            self.assertEqual(merge_rules.base_of("repos/o/r", "481"), "")


if __name__ == "__main__":
    unittest.main()
