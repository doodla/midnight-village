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
        self.told: dict[str, str] = {}
        self.words = {
            SERVER: [word("server", "success")],
            APP: [word("app", "success")],
        }
        self.later: list[tuple[float, str, dict]] = []
        self.newer_from = float("inf")  # when a newer release comes to wait
        for name, stand_in in (
            ("ask_github", self.github),
            ("clock", lambda: self.now),
            ("sleep", self.sleep),
            ("tell", lambda **told: self.told.update(told)),
            ("overtaken", lambda: "newer" if self.now >= self.newer_from else ""),
            ("step_aside", self.step_aside),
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

    def step_aside(self, newer: str, left: str) -> int:
        self.told = {"aside": newer}
        return 0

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
        self.now = 0.0
        self.later = [(120, APP, word("app", "success", 9))]
        self.assertEqual(self.ends(), 0)
        self.assertEqual(self.told, {"unsure": "false"})

    def test_a_newer_release_ends_the_wait_within_one_look(self):
        for side, commit in (("server", SERVER), ("app", APP)):
            for since in (0, 100):
                with self.subTest(side, since=since):
                    self.now, self.newer_from = 0.0, since
                    self.words[commit] = [word(side, "pending")]
                    self.assertEqual(self.ends(), 0)
                    self.assertEqual(self.told, {"aside": "newer"})
                    self.assertLessEqual(self.now, since + promote_live.POLL)
                    self.words[commit] = [word(side, "success")]

    def test_a_failure_already_known_stays_red_however_new_the_next_is(self):
        self.newer_from = 0
        self.words = {
            SERVER: [word("server", "pending")],
            APP: [word("app", "failure")],
        }
        self.assertEqual(self.ends(), 1)
        self.words = {
            SERVER: [word("server", "failure")],
            APP: [word("app", "pending")],
        }
        self.assertEqual(self.ends(), 1)
        self.assertEqual((self.told, self.now), ({}, 0.0))

    def test_with_both_builds_ended_there_is_no_wait_to_step_aside_from(self):
        self.newer_from = 0
        self.assertEqual(self.ends(), 0)
        self.assertEqual(self.told, {"unsure": "false"})

    def test_only_vercels_own_word_on_this_side_counts(self):
        self.words[APP] = [
            word("server", "success", 1),
            word("app", "success", 2, by="somebody"),
            word("app", "failure", 1),
        ]
        self.assertEqual(self.ends(), 1)

    def test_a_build_nobody_can_speak_for_has_the_live_game_tried(self):
        for words in ([], [word("app", "pending")]):
            with self.subTest(words):
                self.now, self.words[APP] = 0.0, words
                self.assertEqual(self.ends(), 0)
                self.assertEqual(self.told, {"unsure": "true"})
        self.now = 0.0
        with mock.patch.object(promote_live, "ask_github", lambda _: (403, {})):
            self.assertEqual(self.ends(), 0)
        self.assertEqual(self.told, {"unsure": "true"})
        # both sides silent: one wait for the two, or the job runs out of its time
        self.assertLess(self.now, live_builds.WAIT + 2 * promote_live.POLL)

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
