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
from page_probe import CARET  # noqa: E402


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
        self.compositor_ms = list(changed)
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
                    "slow": max(
                        (b for a, b in phone.owing if b <= now and b - a >= CARET),
                        default=0,
                    ),
                    "frames": [f for f in phone.frames if f[0] <= now],
                }

        self.page = Inner()

    def ms(self):
        return (self.clock.now - 100) * 1000

    @property
    def loading(self):
        return {r for r in self.requests if r[0] <= self.ms() < r[1]}

    @property
    def ended(self):
        return sum(r[1] <= self.ms() for r in self.requests)

    def changed(self):
        return max((c for c in self.changes if c <= self.ms()), default=0)


def caret(start, end, long=6):
    return [[t, 5, long] for t in range(start, end, CARET)]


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

    def test_a_file_still_coming_holds_it_until_it_is_drawn(self):
        frames = self.MOTION + caret(2400, 30000)
        for ends in (9000, 9010, 9240):
            with self.subTest(ends=ends):
                end, gave_up, known = opening(
                    frames=frames, requests=[(1500, ends)], changed=[9300]
                )
                self.assertEqual((end, gave_up), (9300, None))
                self.assertGreaterEqual(known, 9300 + stillness.REST)

    def test_a_file_that_comes_and_goes_between_two_looks_holds_it_too(self):
        end, *_ = opening(
            frames=self.MOTION + caret(2400, 30000),
            requests=[(3810, 3990)],
            changed=[5200],
        )
        self.assertEqual(end, 5200)

    def test_a_picture_long_owed_holds_it_until_it_is_on_the_screen(self):
        end, gave_up, _ = opening(
            frames=self.MOTION + caret(2400, 30000),
            owing=[(2010, 4240)],
            changed=[4280],
        )
        self.assertEqual((end, gave_up), (4280, None))

    def test_the_carets_own_pictures_do_not_hold_it(self):
        # At 4x its picture is owed for 0.14 to 0.3 s of every 0.5 s.
        end, gave_up, _ = opening(
            frames=self.MOTION + caret(2400, 30000),
            owing=[(t + 5, t + 300) for t in range(2400, 30000, CARET)],
        )
        self.assertEqual((end, gave_up), (2022, None))

    def test_the_javascript_builds_long_caret_frames_are_a_beat(self):
        # That build draws in the page's own frame: 230 to 390 ms for a caret at 4x.
        busy = [[2400, 300, 600], [3100, 300, 440]]
        frames = self.MOTION + busy + caret(3800, 40000, long=300)
        end, gave_up, _ = opening(frames=frames)
        self.assertEqual((end, gave_up), (4100, None))

    def test_long_frames_off_the_beat_are_work(self):
        frames = self.MOTION + [[t, 5, 300] for t in range(2400, 60000, 700)]
        self.assertIsNotNone(opening(frames=frames)[1])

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
        run.P.page.evaluate = mock.AsyncMock(return_value={})
        for name in ("g1 Drunk: 04 Ready", "another"):
            run.moments.append({"name": name, "kind": "tap", "t0": 0, "t1": 9})
        asyncio.run(run.collect())
        self.assertEqual(run.rec["compositor_ms"], [])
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
        self.assertEqual(phone.ended, 0)
        for f in heard["requestfinished"]:
            f(art)
        for f in heard["requestfailed"]:
            f(code)
        self.assertEqual((phone.loading, phone.ended), (set(), 2))


WASM = {"build": "wasm", "own_thread": True, "isolated": True, "files": {"a.wasm": {}}}
JS = {**WASM, "build": "js", "own_thread": False}


class AColdOpening(unittest.TestCase):
    """moments.Run.cold, both passes, on a page that answers at once."""

    def opened(self, ran, measuring, gave_up=None):
        answers = {moments.build_ran.RAN: ran, "window.__pf.first": 900}
        phone = mock.AsyncMock(film=None, width=412, shots=[])
        phone.page.evaluate = mock.AsyncMock(side_effect=answers.get)
        phone.origin.return_value = 0
        args = mock.Mock(build="wasm", thread="own", app="http://a", slow_at="")
        run = moments.Run(args, phone, None, {}, measuring)
        run.check = run.record = run.note = run.quiet = mock.AsyncMock()
        with (
            mock.patch.object(
                stillness, "opened", mock.AsyncMock(return_value=(1234, gave_up))
            ),
            mock.patch.object(moments, "changes", lambda *_: [(1.2, 0.5)]),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            asyncio.run(run.cold("first screen", "/", ["words"]))
        return run

    def test_its_end_and_its_give_up_are_the_openings_own(self):
        lost = {"name": "first screen", "after_s": 20, "owed": 1, "requests": 0}
        run = self.opened(WASM, True, {**lost, "last_frame_ms": 5})
        self.assertEqual([m["t1"] for m in run.moments], [1234])
        self.assertEqual([g["owed"] for g in run.gave_up], [1])

    def test_each_pass_reads_the_build_and_ends_on_another(self):
        for measuring in (False, True):
            with self.subTest(measuring=measuring):
                run = self.opened(WASM, measuring)
                self.assertEqual(run.ran, WASM)
                if measuring:
                    run.P.page.add_init_script.assert_awaited_once_with(
                        moments.event_timing.OBSERVER
                    )
                else:
                    run.P.page.add_init_script.assert_not_awaited()
                with self.assertRaisesRegex(RuntimeError, "JavaScript build ran"):
                    self.opened(JS, measuring)


class AnotherBuild(unittest.TestCase):
    def test_an_opening_of_another_build_ends_the_run(self):
        args = mock.Mock(build="wasm", thread="own")
        run = moments.Run(args, mock.Mock(), None, {}, True)
        run.P.page.evaluate = mock.AsyncMock(return_value=JS)
        with self.assertRaisesRegex(RuntimeError, "but the JavaScript build ran"):
            asyncio.run(run._built())
        run.args.build = "js"
        asyncio.run(run._built())
        self.assertEqual(run.ran, JS)

    def test_the_pages_own_thread_ends_it_unless_the_headers_were_changed(self):
        args = mock.Mock(build="wasm", thread="own")
        run = moments.Run(args, mock.Mock(), None, {}, True)
        run.P.page.evaluate = mock.AsyncMock(return_value={**WASM, "own_thread": False})
        with self.assertRaisesRegex(RuntimeError, "drawing on the page's thread"):
            asyncio.run(run._built())
        run.args.thread = "any"
        asyncio.run(run._built())


class HeldReference(unittest.TestCase):
    def test_an_open_face_cannot_be_saved_as_a_button_reference(self):
        phone = mock.AsyncMock()
        phone.find.side_effect = [{"x": 10, "y": 20, "w": 100, "h": 40}, LookupError()]
        run = moments.Run(mock.Mock(dump=False), phone, None, {}, False)
        run.quiet = mock.AsyncMock()
        run.record = mock.AsyncMock()
        with self.assertRaises(LookupError):
            asyncio.run(run.tap("hold", "hidden", ["Ready"], hold=3.5))
        phone.touch.assert_awaited_once_with(60, 40, 3.5)
        run.record.assert_not_awaited()

    def test_wait_for_the_face_before_closing_and_for_the_cover_before_cropping(self):
        phone = mock.AsyncMock()
        phone.find.return_value = {"x": 10, "y": 20, "w": 100, "h": 40}
        run = moments.Run(mock.Mock(dump=False), phone, None, {}, False)
        log = mock.Mock()
        run.quiet = mock.AsyncMock()
        run.record = mock.AsyncMock()
        log.attach_mock(run.quiet, "settle")
        log.attach_mock(phone.put_down, "close")
        log.attach_mock(run.record, "crop")
        asyncio.run(run.tap("hold", "hidden", ["Ready"], hold=3.5))
        self.assertEqual(
            [call[0] for call in log.mock_calls], ["settle", "close", "settle", "crop"]
        )


class DrawingSamples(unittest.TestCase):
    def test_only_the_drawing_jobs_inside_the_moment_count(self):
        rec = {"owed": {"jobs": [[0, 10], [10, 20], [25, 30], [35, 50]]}}
        self.assertEqual(
            report.drawing(rec, 10, 50),
            {
                "drawing_jobs": 2,
                "drawing_ms_p50": 5,
                "drawing_ms_p95": 10,
                "drawing_ms_max": 10,
            },
        )
        self.assertEqual(report.drawing(rec, 40, 60), {})
        self.assertEqual(report.drawing({"owed": {"drawn": 7}}, 0, 60), {})

    def test_unavailable_heaps_do_not_look_like_zero_memory(self):
        rec = {"mem": [[3, 0, 0], [8, 0, 0]]}
        self.assertEqual(report.drawing(rec, 0, 10), {"memory_samples": 2})

    def test_moments_share_no_samples_and_missing_data_is_not_zero(self):
        self.assertEqual(report.drawing({}, 0, 10), {})
        rec = {
            "compositor_ms": [0, 5, 15, 20],
            "mem": [[1, 100, 0], [19, 80, 200], [20, 300, 0]],
        }
        self.assertEqual(
            report.drawing(rec, 0, 20),
            {
                "captured_frames": 3,
                "capture_gap_ms_p50": 5,
                "capture_gap_ms_p95": 10,
                "memory_samples": 2,
                "js_heap_peak_bytes": 100,
                "drawing_heap_peak_bytes": 200,
            },
        )
        self.assertEqual(
            report.drawing(rec, 20, 21),
            {"captured_frames": 1, "memory_samples": 1, "js_heap_peak_bytes": 300},
        )


if __name__ == "__main__":
    unittest.main()
