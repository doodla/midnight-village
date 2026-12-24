"""What a screen costs while a player only looks at it (tool/phone_frames/at_rest.py).

Ambient motion plays a short burst and rests for 8 to 16 s, so the bench's 3 s look at a
screen can miss it whole. Here a pretend page and pretend traces, no browser.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import argparse
import asyncio
import contextlib
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
sys.path.insert(0, str(ROOT / "backend"))
import at_rest  # noqa: E402
import moments  # noqa: E402
import script  # noqa: E402
from apps.onuw.engine.validation import validate_timer_settings  # noqa: E402

PAGE, WORKER = (1, 1), (1, 7)
ZERO = 5_000_000  # µs: where the look begins on the trace's clock


def x(name, at_ms, ms, thread=PAGE):
    """A slice `at_ms` into the look, `ms` long."""
    return {
        "ph": "X",
        "name": name,
        "ts": ZERO + at_ms * 1000,
        "dur": ms * 1000,
        "pid": thread[0],
        "tid": thread[1],
    }


def task(at_ms, ms, *inside):
    """A task of the page's main thread with slices inside: (name, ms after its start, ms;
    None: an instant, as Chrome writes a socket's message)."""
    held = [x(n, at_ms + a, d or 0) for n, a, d in inside]
    for event, (_, _, d) in zip(held, inside, strict=True):
        if d is None:
            event["ph"] = "I"
            del event["dur"]
    return [x("RunTask", at_ms, ms), *held]


def frame(at_ms, ms=3):
    return task(at_ms, ms, ("FireAnimationFrame", 0, ms - 1))


def burst(start_ms, frames, every=16, ms=3):
    return [e for i in range(frames) for e in frame(start_ms + i * every, ms)]


def traced(events, seconds=30):
    """The file Chrome would leave: `events` between the look's two marks."""
    marks = [
        {
            "ph": "I",
            "cat": "blink.user_timing",
            "name": name,
            "ts": ZERO + at * 1000,
            "pid": PAGE[0],
            "tid": PAGE[1],
        }
        for name, at in ((at_rest.FROM, 0), (at_rest.TO, seconds * 1000))
    ]
    named = {
        "ph": "M",
        "name": "thread_name",
        "pid": PAGE[0],
        "tid": PAGE[1],
        "args": {"name": "CrRendererMain"},
    }
    # The task each mark is made in: the tool's own, half of it inside the look.
    own = [x("RunTask", -1, 2), x("RunTask", seconds * 1000 - 1, 2)]
    return json.dumps({"traceEvents": [named, *marks, *own, *events]})


def cost(events, seconds=30):
    with tempfile.TemporaryDirectory() as d:
        path = Path(d) / "t.json"
        path.write_text(traced(events, seconds))
        return at_rest.cost(str(path))


class Cost(unittest.TestCase):
    def test_a_burst_inside_a_long_rest_is_seen_in_30_s_and_not_in_3(self):
        events = burst(17_000, frames=120)
        short = cost(events, seconds=3)
        self.assertEqual((short["frames"], short["frames_ms_per_s"]), (0, 0))
        long = cost(events)
        self.assertEqual(long["frames"], 120)
        self.assertEqual(long["frames_ms_per_s"], 12.0)
        self.assertEqual(long["dearest_ms"], 3.0)
        self.assertEqual(long["longest_run"]["frames"], 120)
        self.assertEqual(long["longest_run"]["seconds"], 1.9)

    def test_a_screen_with_nothing_moving_is_0(self):
        got = cost([])
        self.assertEqual(
            [got[k] for k in ("frames", "frames_ms_per_s", "median_ms", "dearest_ms")],
            [0, 0, 0, 0],
        )
        self.assertEqual(got["longest_run"], {"frames": 0, "seconds": 0})
        self.assertEqual((got["network_ms_per_s"], got["unsorted_ms_per_s"]), (0, 0))

    def test_the_wait_on_the_labs_drawing_is_left_out(self):
        wait = ("CommandBufferProxyImpl::WaitForGetOffset", 5, 60)
        inner = ("ImplementationBase::WaitForCmd", 10, 20)
        got = cost(task(1000, 70, ("FireAnimationFrame", 0, 69), wait, inner))
        self.assertEqual(got["dearest_ms"], 10.0)
        self.assertEqual(got["waited_ms_per_s"], 2.0)

    def test_the_pages_own_background_work_is_not_a_frames(self):
        events = [
            *frame(1000, 9),
            *task(4000, 6, ("WebSocketReceive", 1, None)),
            *task(5000, 3, ("ResourceReceivedData", 0, None)),
            *task(6000, 12, ("TimerFire", 1, 10)),
        ]
        got = cost(events)
        self.assertEqual(got["frames"], 1)
        self.assertEqual(got["frames_ms_per_s"], 0.3)
        self.assertEqual(got["network_ms_per_s"], 0.3)
        self.assertEqual(got["unsorted_ms_per_s"], 0.4)

    def test_what_a_frame_brings_after_it_is_a_part_of_it(self):
        # The drawing thread's answer and the browser putting the picture up.
        events = [
            *frame(1000, 9),
            *task(1040, 4, ("HandlePostMessage", 0, 3)),
            *task(1050, 5, ("Commit", 1, 2)),
            *frame(2000, 10),
        ]
        got = cost(events)
        self.assertEqual(got["each"], [[1000, 18.0], [2000, 10.0]])
        self.assertEqual(got["dearest_ms"], 18.0)

    def test_a_picture_with_no_frame_before_it_in_the_look_is_not_a_frames(self):
        got = cost(task(100, 6, ("Commit", 1, 2)))
        self.assertEqual((got["frames"], got["unsorted_ms_per_s"]), (0, 0.2))

    def test_a_clock_that_ticks_each_second_rests_between_its_frames(self):
        events = [e for s in range(1, 30) for e in frame(s * 1000 - 500, 30)]
        got = cost(events)
        self.assertEqual((got["frames"], got["longest_run"]["frames"]), (29, 1))

    def test_a_loop_with_no_rest_is_one_run(self):
        got = cost(burst(5, frames=299, every=100, ms=50))
        self.assertEqual(got["longest_run"]["frames"], 299)
        self.assertGreater(got["longest_run"]["seconds"], 29)

    def test_another_threads_work_is_not_the_main_threads(self):
        self.assertEqual(
            cost([x("RunTask", 1000, 500, WORKER)])["unsorted_ms_per_s"], 0
        )

    def test_a_trace_chrome_cut_short_gives_no_number(self):
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "t.json"
            path.write_text(traced([]))
            Path(str(path) + ".partial").touch()
            with self.assertRaises(at_rest.NoNumber):
                at_rest.cost(str(path))


class Clock:
    def __init__(self):
        self.now = 0.0

    async def sleep(self, seconds):
        self.now += seconds


class Look(unittest.TestCase):
    """One screen looked at through the bench's own `rest`, a pretend phone under it."""

    def look(self, stages, events=(), page_frames=None):
        clock, spent = Clock(), {}
        asked = iter(stages)
        frames = len([e for e in events if e["name"] == "FireAnimationFrame"])

        class Page:
            handlers = {}

            def on(self, what, do):
                self.handlers[what] = do

            async def evaluate(self, js, arg=None):
                if js != at_rest.MARK:
                    return clock.now * 1000
                spent.setdefault("from", clock.now)
                spent["to"] = clock.now
                n = frames if page_frames is None else page_frames
                return {"frames": 0 if arg == at_rest.FROM else n, "pictures": 0}

        class Phone:
            page, film, shots = Page(), None, []

            async def now(self):
                return clock.now * 1000

        class Capture:
            def __init__(self, _browser, path, _categories):
                self.path = path

            async def start(self):
                return None

            async def stop(self):
                Path(self.path).write_text(traced(list(events)))

        async def stage(_run):
            return next(asked)

        args = argparse.Namespace(app="", dump="", slow_at="", film="")
        run = at_rest.Resting(args, Phone(), None, {}, True)
        with (
            mock.patch.object(asyncio, "sleep", clock.sleep),
            mock.patch.object(at_rest, "Capture", Capture),
            mock.patch.object(at_rest.Resting, "browser", None),
            mock.patch.object(at_rest.Resting, "stage", stage),
        ):
            asyncio.run(run.rest("g1 Drunk: 08 talk"))
        self.assertEqual(run.looks[0]["screen"], "08")
        return run.looks[0], spent

    def test_it_watches_30_s(self):
        got, spent = self.look(["talk", "talk"], burst(17_000, 60))
        self.assertGreaterEqual(spent["to"] - spent["from"], 30)
        self.assertEqual((got["frames"], got["no_number"]), (60, None))

    def test_a_look_the_game_cut_short_has_no_number_and_says_so(self):
        got, _ = self.look(["talk", "voting"], burst(17_000, 60))
        self.assertNotIn("frames", got)
        self.assertIn("talk", got["no_number"])
        self.assertIn("voting", got["no_number"])
        self.assertIn(got["no_number"], at_rest.table([got]))

    def test_a_trace_that_disagrees_with_the_page_has_no_number(self):
        got, _ = self.look(["talk", "talk"], [], page_frames=40)
        self.assertNotIn("frames", got)
        self.assertIn("40", got["no_number"])


class Kept(unittest.TestCase):
    def finish(self, rows, lost=None):
        with tempfile.TemporaryDirectory() as d:
            out = Path(d) / "f.json"
            args = argparse.Namespace(cpu=4, seed=1, out=str(out))
            run = argparse.Namespace(looks=rows, ran=None)
            with contextlib.redirect_stdout(io.StringIO()) as said:
                with contextlib.redirect_stderr(said):
                    code = at_rest.finish(args, [run], "WebGL2", lost)
            return code, said.getvalue(), json.loads(out.read_text())

    def test_the_output_says_what_it_does_not_tell_apart_or_watch(self):
        row = {"screen": "02", "moment": "02 table", "no_number": None} | cost([])
        code, said, kept = self.finish([row])
        self.assertEqual((code, kept["rows"]), (0, [row]))
        for words in (at_rest.UNSORTED, *at_rest.NOT_WATCHED):
            self.assertIn(words, said)

    def test_a_look_with_no_number_or_a_lost_step_is_not_a_whole_run(self):
        row = {"screen": "08", "moment": "08 talk", "no_number": "cut short"}
        self.assertEqual(self.finish([row])[0], 3)
        self.assertEqual(self.finish([], {"at": "a", "why": "b"})[0], 3)


class Mode(unittest.TestCase):
    def test_the_default_run_is_the_same_run(self):
        absent = ("playwright", "playwright.async_api", "httpx")
        with mock.patch.dict(sys.modules, {n: mock.MagicMock() for n in absent}):
            import phone_frames
        plain = phone_frames.options().parse_args([])
        lengths = dict(script.LENGTHS)
        self.assertIs(at_rest.kind(plain), moments.Run)
        self.assertEqual(script.LENGTHS, lengths)
        asked = phone_frames.options().parse_args(["--at-rest"])
        with mock.patch.dict(script.LENGTHS):
            self.assertIs(at_rest.kind(asked), at_rest.Resting)
            self.assertEqual(asked.games, 1)

    def test_it_is_refused_with_what_would_change_its_numbers(self):
        for other in ("trace", "film", "moments", "analyse"):
            args = argparse.Namespace(
                **{
                    "at_rest": True,
                    "trace": "",
                    "film": "",
                    "moments": "",
                    "analyse": "",
                }
                | {other: "x"}
            )
            with self.subTest(other=other), self.assertRaises(SystemExit) as e:
                with contextlib.redirect_stderr(io.StringIO()) as said:
                    at_rest.kind(args)
            self.assertEqual(e.exception.code, 2)
            self.assertIn(f"--{other}", said.getvalue())

    def test_the_tables_lengths_leave_room_for_a_look_and_are_settings_it_takes(self):
        settings = script.LENGTHS | at_rest.LENGTHS
        self.assertEqual(validate_timer_settings(settings), [])
        for key in (
            "card_look_seconds",
            "night_wave_seconds",
            "discussion_seconds",
            "voting_seconds",
        ):
            self.assertGreaterEqual(settings[key], 3 * at_rest.SECONDS, key)

    def test_every_screen_the_game_rests_on_has_its_number(self):
        rests = [m["name"] for m in script.names(1) if m["kind"] == "screen"]
        seen = {at_rest.screen(name) for name in rests}
        self.assertEqual(seen, {"01", "02", "03", "04", "06", "08", "09", "10"})


if __name__ == "__main__":
    unittest.main()
