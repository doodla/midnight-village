"""What an opening took, apart from what came after it (tool/chrome_bench/opening_times.py),
and which visits are refused a number (start.py, openings.py), on a pretend phone.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import argparse
import asyncio
import base64
import contextlib
import io
import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool" / "phone_frames"))
sys.path.insert(0, str(REPO / "tool" / "chrome_bench"))
import opening_times as times  # noqa: E402

import app_server  # noqa: E402
import build_ran  # noqa: E402
import page_probe  # noqa: E402

# The browser's package is the bench's own (run.sh brings it): the phone here is pretend.
with mock.patch.dict(
    sys.modules, {k: mock.MagicMock() for k in ("playwright", "playwright.async_api")}
):
    import openings
    import start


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
    # [started, ended (s), path, status, bytes, the worker's own?, sent whole?]
    LOG = (
        [9.0, 9.5, "/before", 200, 7, False, True],
        [10.0, 10.2, "/", 200, 100, False, True],
        [10.1, 10.6, "/main.dart.wasm", 200, 1000, False, True],
        [11.0, 11.4, "/assets/a.webp", 304, 10, False, True],
        [11.8, 13.0, "/assets/b.webp", 200, 500, False, True],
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

    def test_the_workers_own_files_are_apart_whenever_they_come(self):
        alone = times.answers(self.LOG, opened=10.0, screen_ms=2000)
        for at in (11.5, 14.0):
            with self.subTest(at=at):
                line = [at, at + 0.2, "/main.dart.wasm", 304, 300, True, True]
                got = times.answers([*self.LOG, line], opened=10.0, screen_ms=2000)
                self.assertEqual((got["files_worker"], got["kb_worker"]), (1, 0.3))
                self.assertEqual({**alone, "files_worker": 1, "kb_worker": 0.3}, got)

    def test_a_file_that_failed_is_named_but_not_the_browsers_own_icon(self):
        lines = [
            *self.LOG,
            [12.0, 12.1, "/favicon.ico", 404, 60, False, True],
            [12.0, 12.1, "/assets/street.webp", 404, 60, False, True],
            [12.0, 12.1, "/assets/moon.webp", 200, 60, True, False],
        ]
        self.assertEqual(
            times.failed(lines),
            ["/assets/street.webp (404)", "/assets/moon.webp (dropped)"],
        )
        self.assertEqual(times.failed(self.LOG), [])


EMPTY, SCREEN, OTHER, MARK = b"empty", b"01", b"02", b"mark"
WASM = {"build": "wasm", "own_thread": True, "isolated": True, "files": {"a.wasm": {}}}
APP = "http://a"


class Phone:
    """A browser, its page and its clock at once: `does` is a list of (s since the
    page opened, a picture or (event, what it tells)); `mark` when the launch mark goes."""

    def __init__(self, *does, ran=WASM, first=0.4, mark=0.0):
        self.now, self.does, self.ran, self.first = 1000.0, list(does), ran, first
        self.hears, self.opened, self.scripts = {}, 0.0, []
        self.mark = mark
        self.chromium = self.browser = self

    def time(self):
        return self.now

    monotonic = time

    async def sleep(self, seconds):
        self.now += seconds
        while self.does and self.opened + self.does[0][0] <= self.now:
            at, what = self.does.pop(0)
            if isinstance(what, bytes):
                seen = {"timestamp": self.opened + at}
                shot = base64.b64encode(what)
                frame = {"metadata": seen, "data": shot, "sessionId": 1}
                what = ("Page.screencastFrame", frame)
            self.hears[what[0]](what[1])

    async def launch_persistent_context(self, profile, **_):
        return self

    async def new_page(self):
        return self

    async def new_cdp_session(self, _):
        return self

    async def add_init_script(self, script):
        self.scripts.append(script)

    async def close(self):
        pass

    async def goto(self, url, **_):
        self.opened = self.now

    async def screenshot(self, path):
        Path(path).write_bytes(b"page")

    def on(self, event, hear):
        self.hears[event] = hear

    async def send(self, method, _=None):
        if method != "Performance.getMetrics":
            return {}
        busy = {"Timestamp": self.now, "TaskDuration": (self.now - self.opened) / 2}
        looks = {**busy, "NavigationStart": self.opened}
        return {"metrics": [{"name": k, "value": v} for k, v in looks.items()]}

    async def evaluate(self, js):
        first = None if self.now < self.opened + self.first else self.first * 1000
        if js == build_ran.RAN:
            return self.ran
        if js == "performance.timeOrigin":
            return self.opened * 1000
        if "serviceWorker" in js:
            return "activated"
        if "'resource'" in js:
            return []
        if "ttfb" in js:
            told = {"ttfb": 1, "fcp": 2, "first_frame": first, "lt": [], "heap": None}
            return told
        if "getElementById('launch')" in js and self.now < self.opened + self.mark:
            return None
        return None if first is None else self.opened * 1000 + first


def asked(name, path):
    at = {"requestId": name, "request": {"url": APP + path}}
    return ("Network.requestWillBeSent", at)


def answered(name, path, status):
    told = {"url": APP + path, "status": status}
    return ("Network.responseReceived", {"requestId": name, "response": told})


def lost(name, **more):
    return ("Network.loadingFailed", {"requestId": name, **more})


def finished(name):
    return ("Network.loadingFinished", {"requestId": name, "timestamp": 1})


HEALTHY = ((0.3, EMPTY), (1.2, SCREEN))
FOREVER = tuple((n / 2, (SCREEN, OTHER)[n % 2]) for n in range(1, 60))


class OnAPretendPhone(unittest.TestCase):
    def setUp(self):
        self.dir = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.dir)
        self.log = self.dir / "log"
        self.log.write_text("")
        self.args = argparse.Namespace(
            net="phone", cpu=4, most=20.0, shot="", chrome="/chrome", trace="",
            out=str(self.dir / "o.json"), api="http://b", app=APP, path="/",
            build="wasm", thread="own",
        )  # fmt: skip

    def on(self, phone, work):
        clock = SimpleNamespace(sleep=phone.sleep, ensure_future=asyncio.ensure_future)
        looks = {EMPTY: [(19, 24)] * 3}
        with (
            mock.patch.object(start, "time", phone),
            mock.patch.object(start, "asyncio", clock),
            mock.patch.object(start, "share_changed", lambda a, b: float(a != b)),
            mock.patch.object(start, "colours", lambda s: looks.get(s, [(0, 255)] * 3)),
            mock.patch.object(openings, "quiet", mock.AsyncMock()),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            return asyncio.run(work())

    def opened(self, *does, **more):
        phone = Phone(*does, **more)
        return self.on(phone, lambda: start.Open(phone, self.args).run())[1]

    def visit(self, *does, **more):
        phone = self.phone = Phone(*does, **more)
        said = (phone, self.args, "profile", str(self.log), "/", "cold-first-1")
        return self.on(phone, lambda: openings.visit(*said))


class AnOpen(OnAPretendPhone):
    def test_its_network_is_the_file_servers(self):
        self.assertIs(start.NETS, app_server.NETS)

    def test_its_screen_is_the_last_change(self):
        got = self.opened(*HEALTHY)
        self.assertAlmostEqual(got["settled"], 1200)
        self.assertIsNone(start.refused(got))
        self.assertEqual(start.summary([got])["settled"]["median"], 1200)

    def test_one_that_gave_up_has_no_number_and_says_why(self):
        # 24 Dec 2026: a page that never drew was kept as a first screen of 612 ms,
        # better than a healthy one.
        waits = (0.5, asked("s", "/assets/street.webp"))
        for does, first, why in (
            ([(0.3, EMPTY)], 0.4, "the screen was still empty"),
            (FOREVER, 0.4, "the picture never held still"),
            ([(0.3, EMPTY), waits, (1.2, SCREEN)], 0.4, "/assets/street.webp"),
            ([(0.3, SCREEN)], 99, "Flutter's first frame never came"),
            ([], 0.4, "a picture never came"),
        ):
            with self.subTest(why=why):
                got = self.opened(*does, first=first)
                self.assertIsNone(got["settled"])
                self.assertIn("gave up after 20 s", got["gave_up"])
                self.assertIn(why, got["gave_up"])
                with self.assertRaisesRegex(RuntimeError, "open 2: gave up after 20 s"):
                    start.summary([self.opened(*HEALTHY), got])

    def test_the_launch_mark_holding_still_is_not_the_first_screen(self):
        # 24 Dec 2026: the mark stays over Flutter's empty first frame until 01 is drawn.
        got = self.opened((0.3, MARK), (4.0, SCREEN), mark=3.9)
        self.assertAlmostEqual(got["settled"], 4000)
        stuck = self.opened((0.3, MARK), mark=99)
        self.assertIsNone(stuck["settled"])
        self.assertIn("the launch mark never went", stuck["gave_up"])


class AVisit(OnAPretendPhone):
    def test_a_healthy_one_is_measured(self):
        got = self.visit(*HEALTHY)
        self.assertAlmostEqual(got["screen"], 1200)
        self.assertAlmostEqual(got["busy"], 600)
        self.assertIn(page_probe.OWING, self.phone.scripts, "own_thread reads it")

    def test_one_that_never_reached_a_first_screen_is_refused(self):
        for does in ([(0.3, EMPTY)], FOREVER, []):
            with (
                self.subTest(does=does[:1]),
                self.assertRaisesRegex(RuntimeError, "cold-first-1: gave up after"),
            ):
                self.visit(*does)

    def test_its_last_picture_is_kept_beside_the_numbers_refused_or_not(self):
        kept = self.dir / "o-cold-first-1.jpg"
        self.visit(*HEALTHY)
        self.assertEqual(kept.read_bytes(), SCREEN)
        with self.assertRaises(RuntimeError):
            self.visit((0.3, EMPTY))
        self.assertEqual(kept.read_bytes(), EMPTY)

    def test_another_build_than_asked_for_is_refused(self):
        js = {**WASM, "build": "js", "own_thread": False}
        with self.assertRaisesRegex(RuntimeError, "but the JavaScript build ran"):
            self.visit(*HEALTHY, ran=js)
        with self.assertRaisesRegex(RuntimeError, "on the page's thread"):
            self.visit(*HEALTHY, ran={**WASM, "own_thread": False})
        self.args.build = "js"
        self.assertTrue(self.visit(*HEALTHY, ran=js))

    def test_one_that_lost_a_file_is_refused(self):
        street = asked("s", "/assets/street.webp")
        missing = [answered("s", "/assets/street.webp", 404), finished("s")]
        for end, why in ((missing, "404"), ([lost("s")], "dropped")):
            ends = [(0.6, one) for one in end]
            with (
                self.subTest(why=why),
                self.assertRaisesRegex(RuntimeError, rf"street.webp \({why}\)"),
            ):
                self.visit((0.3, EMPTY), (0.5, street), *ends, (1.2, SCREEN))

    def test_a_request_the_page_called_off_itself_is_not_a_lost_file(self):
        off = lost("s", canceled=True)
        self.visit((0.3, EMPTY), (0.5, asked("s", "/a")), (0.6, off), (1.2, SCREEN))

    def test_a_lost_answer_of_the_servers_is_not_a_lost_file(self):
        api = asked("s", "/api/onuw/lobbies/CODE/")
        self.visit((0.3, EMPTY), (0.5, api), (0.6, lost("s")), (1.2, SCREEN))

    def served(self, line, *does):
        """A visit after which the file server's log holds `line`."""
        self.log.write_text("")
        phone = Phone(*does)

        async def work():
            said = (phone, self.args, "profile", str(self.log), "/", "cold-first-1")
            with mock.patch.object(
                openings,
                "quiet",
                mock.AsyncMock(
                    side_effect=lambda _: self.log.write_text(json.dumps(line) + "\n")
                ),
            ):
                return await openings.visit(*said)

        return self.on(phone, work)

    def test_a_file_the_worker_lost_is_read_from_the_servers_log(self):
        line = [1000.5, 1000.6, "/main.dart.wasm", 404, 60, True, True]
        with self.assertRaisesRegex(RuntimeError, r"main.dart.wasm \(404\)"):
            self.served(line, *HEALTHY)

    def test_a_file_the_page_called_off_part_way_is_not_dropped(self):
        cut = [1000.5, 1000.6, "/a.webp", 200, 60, False, False]
        workers = [*cut[:5], True, False]
        does = [(0.3, EMPTY), (0.5, asked("s", "/a.webp?v=1")), (1.2, SCREEN)]
        off = [*does[:2], (0.6, lost("s", canceled=True)), does[2]]
        self.served(cut, *off)
        for line, seen in (
            (workers, off),
            (cut, [*does[:2], (0.6, finished("s")), does[2]]),
        ):
            with (
                self.subTest(line=line),
                self.assertRaisesRegex(RuntimeError, "dropped"),
            ):
                self.served(line, *seen)


if __name__ == "__main__":
    unittest.main()
