"""A pull request that adds words a player reads says so (tool/words_added.py).

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import os
import sys
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
import by_path  # noqa: E402


def load():
    return by_path.load(REPO / "tool" / "words_added.py")


class WordsAdded(unittest.TestCase):
    def setUp(self):
        self.tool = load()

    def test_a_word_is_a_piece_with_a_letter_and_a_gap_is_not(self):
        count = self.tool.count
        self.assertEqual(count("Ready to vote"), 3)
        self.assertEqual(count("{d} of {n} locked"), 2)
        self.assertEqual(count("14 s"), 1)
        self.assertEqual(count("{name}"), 0)
        self.assertEqual(count("Ready ✓"), 1)
        self.assertEqual(count(""), 0)

    def test_a_class_with_more_words_is_named_with_the_keys_that_grew(self):
        was = {"TalkCopy": {"ready": "Ready", "headline": "The village wakes"}}
        now = {"TalkCopy": {"ready": "Ready to vote", "headline": "The village wakes"}}
        (item,) = self.tool.grown(was, now)
        self.assertEqual((item["name"], item["added"]), ("TalkCopy", 2))
        self.assertEqual(item["keys"], [("ready", "Ready", "Ready to vote")])

    def test_fewer_words_or_the_same_number_needs_nothing(self):
        was = {"TalkCopy": {"ready": "Ready to vote", "wait": "One moment"}}
        self.assertEqual(
            self.tool.grown(
                was, {"TalkCopy": {"ready": "Ready", "wait": "One moment"}}
            ),
            [],
        )
        # a line reworded to the same length, and words moved between two keys
        self.assertEqual(
            self.tool.grown(
                was, {"TalkCopy": {"ready": "Vote when ready", "wait": "One moment"}}
            ),
            [],
        )
        self.assertEqual(
            self.tool.grown(
                was, {"TalkCopy": {"ready": "Ready", "wait": "One moment to vote"}}
            ),
            [],
        )

    def test_a_new_class_and_a_new_key_count_as_added(self):
        (item,) = self.tool.grown({}, {"ScanCopy": {"close": "Close"}})
        self.assertEqual((item["name"], item["added"]), ("ScanCopy", 1))
        self.assertEqual(item["keys"], [("close", "", "Close")])

    def test_the_line_names_the_class_and_gives_a_reason(self):
        said = self.tool.explained
        self.assertTrue(
            said(
                "TalkCopy",
                "## Words added\n- TalkCopy: the button says what it does now\n",
            )
        )
        self.assertTrue(
            said(
                "TalkCopy",
                "Words added\n- `TalkCopy`: the owner asked on 23 November\n",
            )
        )
        self.assertFalse(said("TalkCopy", "Words added\n- TalkCopy: ok\n"))
        self.assertFalse(
            said("TalkCopy", "Words added\n- VoteCopy: the lock says its name now\n")
        )

    def test_a_pull_requests_step_not_given_the_description_fails(self):
        """The same decision as guard_edits.py's: a pull request's run with no `PR_BODY` is
        not "not on GitHub" (the review of #336)."""
        item = {"name": "TalkCopy", "added": 2, "keys": [("go", "Go", "Go on now")]}
        self.tool.change_base = lambda *_: "base"
        self.tool.copy_at = lambda _: {}
        self.tool.all_copy = lambda: []
        self.tool.grown = lambda *_: [item]
        runs = {
            "pull_request": ({}, 1),
            "push": ({"PR_BODY": ""}, 0),
        }
        for event, (extra, status) in runs.items():
            env = {"GITHUB_EVENT_NAME": event, **extra}
            with (
                self.subTest(event=event),
                mock.patch.dict(os.environ, env, clear=True),
            ):
                self.assertEqual(self.tool.main([]), status)

    def test_the_copy_on_main_has_not_grown_against_itself(self):
        now = self.tool.by_class(self.tool.all_copy())
        self.assertEqual(self.tool.grown(now, now), [])
        self.assertGreater(len(now), 15, "the copy classes were found")


if __name__ == "__main__":
    unittest.main()
