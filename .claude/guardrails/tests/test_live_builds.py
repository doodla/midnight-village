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

    def test_silence_and_an_unreadable_answer_are_waited_for_and_then_red(self):
        self.words[APP] = []
        self.assertEqual(self.ends(), 1)
        self.assertGreaterEqual(self.now, live_builds.WAIT)
        self.later = [(self.now + 240, APP, word("app", "success"))]
        self.assertEqual(self.ends(), 0)
        said: list[str] = []
        with mock.patch.object(promote_live, "ask_github", lambda _: (403, {})):
            self.assertFalse(live_builds.built("app", APP, say=said.append))
        self.assertIn("GitHub answered 403", said[0])

    def test_one_unreadable_answer_never_passes_for_a_build(self):
        self.words[APP] = [word("app", "pending")]
        self.later = [(240, APP, word("app", "failure", 9))]

        def asked(path: str) -> tuple[int, object]:
            return (502, {}) if self.now == 180 else self.github(path)

        with mock.patch.object(promote_live, "ask_github", asked):
            self.assertEqual(self.ends(), 1)

    def test_it_reads_the_names_vercel_gives_our_two_projects(self):
        self.assertEqual(
            live_builds.WRITTEN_BY,
            {
                "server": "Vercel \u2013 midnight-village",
                "app": "Vercel \u2013 midnight-village-app",
            },
        )


if __name__ == "__main__":
    unittest.main()
