"""A failed Vercel build is seen after every release, though the live game is tried only
once in ten changes (tool/live_builds.py).

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool"))
import live_builds
import promote_live

SERVER, APP = "a" * 40, "b" * 40


def word(side: str, state: str, number: int = 1, by: str = "vercel[bot]") -> dict:
    context = live_builds.WRITTEN_BY[side]
    return {"id": number, "context": context, "state": state, "creator": {"login": by}}


class Builds(unittest.TestCase):
    def setUp(self):
        self.now = 0.0
        self.words = {
            SERVER: [word("server", "success")],
            APP: [word("app", "success")],
        }
        self.later: list[tuple[float, str, dict]] = []
        for name, stand_in in (
            ("ask_github", self.github),
            ("clock", lambda: self.now),
            ("sleep", self.sleep),
        ):
            patched = mock.patch.object(promote_live, name, stand_in)
            patched.start()
            self.addCleanup(patched.stop)

    def github(self, path: str) -> tuple[int, object]:
        commit = path.split("/")[1]
        come = [w for at, c, w in self.later if c == commit and at <= self.now]
        return 200, self.words[commit] + come

    def sleep(self, seconds: float) -> None:
        self.now += seconds

    def ends(self) -> int:
        return live_builds.main([SERVER, APP])

    def test_both_built(self):
        self.assertEqual(self.ends(), 0)

    def test_a_failed_build_of_either_side_is_red(self):
        for side, commit in (("server", SERVER), ("app", APP)):
            for state in ("failure", "error"):
                with self.subTest(side, state=state):
                    self.words[commit] = [word(side, state)]
                    self.assertEqual(self.ends(), 1)
                    self.words[commit] = [word(side, "success")]

    def test_the_newest_word_counts_and_a_build_still_going_is_waited_for(self):
        self.words[APP] = [word("app", "pending", 5), word("app", "success", 2)]
        self.later = [(120, APP, word("app", "failure", 9))]
        self.assertEqual(self.ends(), 1)
        self.later = [(120, APP, word("app", "success", 9))]
        self.now = 0.0
        self.assertEqual(self.ends(), 0)
        self.later = []
        self.assertEqual(self.ends(), 1)  # never done

    def test_only_vercels_own_word_on_this_side_counts(self):
        self.words[APP] = [
            word("server", "success", 1),
            word("app", "success", 2, by="somebody"),
            word("app", "failure", 1),
        ]
        self.assertEqual(self.ends(), 1)

    def test_no_word_at_all_stops_nothing_but_is_said(self):
        self.words[APP] = []
        said: list[str] = []
        self.assertTrue(live_builds.built("app", APP, say=said.append))
        self.assertIn("not known", said[0])


if __name__ == "__main__":
    unittest.main()
