"""The wait before the live game is tried (tool/live_served.py): it steps aside for a newer
release, and is itself no verdict on the build or the game.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool"))
import deployed_check
import live_served
import promote_live

SERVER, APP = "a" * 40, "b" * 40


class Served(unittest.TestCase):
    def setUp(self):
        self.now, self.told = 0.0, {}
        self.served_from = self.newer_from = float("inf")
        for module, name, stand_in in (
            (deployed_check, "live_commits", self.live),
            (promote_live, "clock", lambda: self.now),
            (promote_live, "sleep", self.sleep),
            (promote_live, "overtaken", self.newer),
        ):
            patched = mock.patch.object(module, name, stand_in)
            patched.start()
            self.addCleanup(patched.stop)

    def live(self, api: str, app: str) -> tuple[str, str]:
        return (SERVER, APP) if self.now >= self.served_from else (SERVER, "old")

    def newer(self) -> str:
        return "newer" if self.now >= self.newer_from else ""

    def sleep(self, seconds: float) -> None:
        self.now += seconds

    def waits(self) -> str:
        """What it told the next job; it never ends red by itself."""
        out = io.StringIO()
        with (
            contextlib.redirect_stdout(out),
            mock.patch("release_note.tell", lambda **told: self.told.update(told)),
        ):
            code = live_served.main(["https://api", "https://app", SERVER, APP])
        self.assertEqual(code, 0)
        return out.getvalue()

    def test_it_waits_until_both_sides_serve_their_own_commit(self):
        self.served_from = 200
        self.waits()
        self.assertTrue(200 <= self.now <= 210, self.now)
        self.assertEqual(self.told, {})

    def test_a_newer_release_ends_the_wait_and_no_game_is_tried(self):
        for since in (0, 100):
            with self.subTest(since=since):
                self.now, self.newer_from, self.told = 0.0, since, {}
                self.assertIn("OVERTAKEN: the live game is not tried", self.waits())
                self.assertEqual(self.told, {"overtaken": "true"})
                self.assertLessEqual(self.now, since + 10)

    def test_nothing_to_wait_for_is_nothing_to_step_aside_from(self):
        self.served_from = self.newer_from = 0
        self.waits()
        self.assertEqual((self.told, self.now), ({}, 0.0))

    def test_a_build_that_never_comes_is_left_to_the_live_check_to_say(self):
        self.assertIn("app: NO deploy", self.waits())
        self.assertEqual(self.told, {})
        self.assertGreaterEqual(self.now, live_served.WAIT)


if __name__ == "__main__":
    unittest.main()
