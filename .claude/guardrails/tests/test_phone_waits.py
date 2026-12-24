"""When phone-frames' waits end (tool/phone_frames/stillness.py, moments.py): an opening
at its last change, and any wait that gave up says so and is kept with its moment.

The two opening screens' caret asks for a frame every 0.5 s, so the old wait for a gap of
0.8 s always ran its whole 20 s, and 18 s of a screen at rest were counted as the opening.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import asyncio
import contextlib
import io
import sys
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
import moments  # noqa: E402
import page_probe  # noqa: E402
import report  # noqa: E402
import stillness  # noqa: E402


class Clock:
    """Time that moves only when the code under test sleeps."""

    def __init__(self):
        self.now = 100.0

    def monotonic(self):
        return self.now

    async def sleep(self, seconds):
        self.now += seconds


class Phone:
    """A page that plays a list of frames, of the drawing thread's spells of owing, of
    picture changes and of requests, all in page ms (0 = the clock's 100 s)."""

    width = page_probe.WIDTH
    inflight = 0

    def __init__(self, clock, frames, owing=(), changed=(), requests=()):
        self.clock, self.frames, self.owing = clock, frames, owing
        self.changes, self.requests, self.shots = changed, requests, []
        phone = self

        class Inner:
            async def evaluate(self, js, arg=None):
                assert js in (stillness.STATE, page_probe.STILL), js
                if js == page_probe.STILL:
                    return 0
                now = phone.ms()
                return {
                    "now": now,
                    "owed": int(any(a <= now < b for a, b in phone.owing)),
                    "frames": [f for f in phone.frames if f[0] <= now],
                }

        self.page = Inner()

    def ms(self):
        return (self.clock.now - 100) * 1000

    @property
    def loading(self):
        return {r for r in self.requests if r[0] <= self.ms() < r[1]}

    def changed(self):
        return max((c for c in self.changes if c <= self.ms()), default=0)


def caret(start, end):
    return [[t, 5, 6] for t in range(start, end, 500)]


def opening(first=0, most=20, **page):
    """(the opening's end, its gave_up fields, when it was known), in page ms."""
    clock = Clock()
    phone = Phone(clock, **page)
    with (
        mock.patch.object(stillness.time, "monotonic", clock.monotonic),
        mock.patch.object(stillness.asyncio, "sleep", clock.sleep),
    ):
        end, gave_up = asyncio.run(
            stillness.opened(phone, "first screen", phone, first, most)
        )
    return end, gave_up, phone.ms()


class AnOpening(unittest.TestCase):
    MOTION = [[t, 20, 30] for t in range(1000, 2000, 16)]

    def test_a_caret_does_not_hold_it_and_is_not_counted(self):
        end, gave_up, known = opening(frames=self.MOTION + caret(2400, 30000))
        self.assertEqual((end, gave_up), (1992 + 30, None))
        self.assertLessEqual(known, end + stillness.REST + 300)

    def test_a_picture_that_comes_after_the_last_working_frame_is_its_end(self):
        # The traced run of 24 Dec: its last frame at 10.6 s, its picture at 13.0 s.
        end, *_ = opening(
            frames=self.MOTION + caret(2400, 30000),
            owing=[(2010, 4300)],
            changed=[4400],
        )
        self.assertEqual(end, 4400)

    def test_a_lone_long_frame_is_work(self):
        frames = self.MOTION + caret(2500, 3500) + [[3500, 300, 320]]
        self.assertEqual(opening(frames=frames + caret(4300, 30000))[0], 3820)

    def test_a_file_still_coming_holds_it(self):
        frames = self.MOTION + caret(2400, 30000)
        end, _, known = opening(frames=frames, requests=[(1500, 9000)])
        self.assertEqual(end, 2022)
        self.assertGreaterEqual(known, 9000)

    def test_an_app_that_never_rests_gives_up_and_says_what_it_owes(self):
        end, gave_up, _ = opening(
            frames=self.MOTION + caret(2400, 60000), owing=[(2000, 90000)]
        )
        self.assertEqual(end, 20000)
        self.assertEqual((gave_up["name"], gave_up["owed"]), ("first screen", 1))

    def test_the_picture_is_looked_at_frame_by_frame_and_a_step_dates_it(self):
        phone = mock.Mock(shots=[(100.0, b"a")], width=412)
        picture = stillness.Picture(phone, 100_000)
        seen = []

        def changes(shots, since, width):
            seen.append((len(shots), since))
            return [(0.25, 0.4)] if len(shots) == 2 else []

        with mock.patch.object(stillness, "changes", changes):
            self.assertEqual(picture.changed(), 0)
            phone.shots.append((100.25, b"b"))
            self.assertEqual(picture.changed(), 250)
            phone.shots.append((100.75, b"b"))
            self.assertEqual(picture.changed(), 250)
        self.assertEqual(seen, [(1, 100.0), (2, 100.0), (3, 100.25)])


class Args:
    dump = False
    slow_at = ""


class AWaitThatGaveUp(unittest.TestCase):
    def waited(self, owing):
        clock = Clock()
        run = moments.Run(
            Args(), Phone(clock, [[0, 5, 5]], owing=owing), None, {}, True
        )
        out = io.StringIO()
        with (
            mock.patch.object(moments.time, "monotonic", clock.monotonic),
            mock.patch.object(moments.asyncio, "sleep", clock.sleep),
            contextlib.redirect_stdout(out),
        ):
            asyncio.run(run.quiet(most=6, name="g1 Drunk: 04 Ready"))
        return run, out.getvalue()

    def test_it_says_so_with_the_pictures_owed(self):
        run, said = self.waited([(0, 99000)])
        self.assertIn("g1 Drunk: 04 Ready: the wait for a still screen gave up", said)
        self.assertIn("after 6 s (1 picture(s) owed, 0 request(s)", said)
        self.assertEqual(run.gave_up[0]["owed"], 1)

    def test_its_moment_keeps_it_and_the_table_marks_it(self):
        run, _ = self.waited([(0, 99000)])
        run.P.page.evaluate = mock.AsyncMock(return_value=None)
        for name in ("g1 Drunk: 04 Ready", "another"):
            run.moments.append({"name": name, "kind": "tap", "t0": 0, "t1": 9})
        asyncio.run(run.collect())
        rec = {"frames": [], "lt": [], "loaf": []}
        rows = report.measure(rec, run.moments)
        self.assertEqual([bool(r.get("gave_up")) for r in rows], [True, False])
        for text in (report.table(rows), report.markdown(rows)):
            marked = [x for x in text.splitlines() if report.GAVE_UP in x]
            self.assertEqual(len(marked), 1)
            self.assertIn("04 Ready", marked[0])


class Requests(unittest.TestCase):
    def test_every_request_under_way_is_known_until_it_ends(self):
        page, heard = mock.Mock(), {}
        page.on = lambda kind, f: heard.setdefault(kind, []).append(f)
        phone = page_probe.Page(page, mock.Mock())
        art, code = (
            mock.Mock(url=f"http://a/{n}") for n in ("a.png", "main.dart.wasm")
        )
        art.timing = {"startTime": 0}
        for req in (art, code):
            for f in heard["request"]:
                f(req)
        self.assertEqual((phone.loading, phone.inflight), ({art, code}, 0))
        for f in heard["requestfinished"]:
            f(art)
        for f in heard["requestfailed"]:
            f(code)
        self.assertEqual(phone.loading, set())


class AnotherBuild(unittest.TestCase):
    def test_an_opening_of_another_build_ends_the_run(self):
        run = moments.Run(mock.Mock(build="wasm"), mock.Mock(), None, {}, True)
        ran = {"build": "js", "own_thread": False, "files": {"main.dart.js": {}}}
        run.P.page.evaluate = mock.AsyncMock(return_value=ran)
        with self.assertRaisesRegex(RuntimeError, "but the JavaScript build ran"):
            asyncio.run(run._built())
        run.args.build = "js"
        asyncio.run(run._built())
        self.assertEqual(run.ran, ran)


if __name__ == "__main__":
    unittest.main()
