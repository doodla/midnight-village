"""tool/chrome_bench/opening_times.py: what an opening took, apart from what came after it.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import sys
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool" / "chrome_bench"))
import opening_times as times  # noqa: E402


def looked(at, busy, opened=100.0):
    """One look at the page's thread: `at` and `busy` in s, `opened` its navigation."""
    return {"Timestamp": at, "TaskDuration": busy, "NavigationStart": opened}


class ProcessorTime(unittest.TestCase):
    def test_it_is_read_at_the_first_screen_between_two_looks(self):
        looks = [looked(100.5, 0.2), looked(101.5, 0.8), looked(105.0, 3.0)]
        self.assertAlmostEqual(times.busy_ms(looks, 1000), 500)

    def test_the_page_before_this_one_is_left_out(self):
        looks = [looked(99.0, 9.0, opened=50.0), looked(101.0, 0.4), looked(102.0, 0.6)]
        self.assertAlmostEqual(times.busy_ms(looks, 2000), 600)
        self.assertAlmostEqual(times.busy_ms(looks, 500), 200)

    def test_a_moment_nobody_looked_after_has_no_number(self):
        self.assertIsNone(times.busy_ms([looked(101.0, 0.4)], 2000))
        self.assertIsNone(times.busy_ms([], 2000))


class ThereYet(unittest.TestCase):
    def test_a_still_picture_is_not_the_first_screen_while_a_file_is_coming(self):
        # 24 Dec 2026: a first visit held still 1.5 s waiting for its street picture.
        coming = times.Coming()
        coming.asked("page", "http://a/")
        coming.came("page", 2.0)
        coming.asked("street", "http://a/street.webp")
        self.assertFalse(times.there(9.0, 3.0, coming, still=1.5))
        coming.came("street", 8.5)
        self.assertFalse(times.there(9.0, 3.0, coming, still=1.5), "not drawn yet")
        self.assertFalse(times.there(10.1, 9.0, coming, still=1.5))
        self.assertTrue(times.there(10.6, 9.0, coming, still=1.5))

    def test_a_script_the_page_made_itself_is_not_coming(self):
        # The drawing thread's: its end is told to that thread, never to the page.
        coming = times.Coming()
        coming.asked("thread", "blob:http://a/d780")
        self.assertTrue(times.there(5.1, 3.0, coming, still=1.5))

    def test_an_empty_screen_is_not_the_first_screen_however_long_it_holds_still(self):
        # 24 Dec 2026: the launch mark gone, nothing drawn for over 1.5 s.
        night = [(19, 24), (18, 23), (41, 47)]
        self.assertTrue(times.empty(night))
        self.assertFalse(times.empty([(19, 24), (18, 23), (41, 240)]))
        self.assertFalse(times.there(9.0, 3.0, times.Coming(), 1.5, empty=True))

    def test_an_answer_to_nothing_asked_changes_nothing(self):
        coming = times.Coming()
        coming.came("before", 5.0)
        self.assertTrue(times.there(5.1, 3.0, coming, still=1.5))


class LongTasks(unittest.TestCase):
    def test_only_those_begun_before_the_first_screen_count(self):
        got = times.long_tasks([[100, 60], [900, 300], [1000, 500]], 1000)
        self.assertEqual(got, {"count": 2, "total": 360, "longest": 300})
        self.assertEqual(
            times.long_tasks([], 1000), {"count": 0, "total": 0, "longest": 0}
        )


class Answers(unittest.TestCase):
    # [started, ended (s), path, status, bytes]
    LOG = (
        [9.0, 9.5, "/before", 200, 7],
        [10.0, 10.2, "/", 200, 100],
        [10.1, 10.6, "/main.dart.wasm", 200, 1000],
        [11.0, 11.4, "/assets/a.webp", 304, 10],
        [11.8, 13.0, "/assets/b.webp", 200, 500],
    )

    def test_what_the_first_screen_took_is_apart_from_what_came_after(self):
        got = times.answers(self.LOG, opened=10.0, screen_ms=2000)
        self.assertEqual(got["files"], 3)
        self.assertEqual(got["kb"], 1.11)
        self.assertEqual(got["unchanged"], 1)
        self.assertEqual((got["files_after"], got["kb_after"]), (1, 0.5))

    def test_time_with_an_answer_on_its_way_is_counted_once(self):
        got = times.answers(self.LOG, opened=10.0, screen_ms=2000)
        self.assertAlmostEqual(got["downloading_ms"], 600 + 400 + 200)

    def test_an_opening_that_asked_for_nothing(self):
        got = times.answers([], opened=10.0, screen_ms=2000)
        self.assertEqual((got["files"], got["kb"], got["downloading_ms"]), (0, 0, 0))


if __name__ == "__main__":
    unittest.main()
