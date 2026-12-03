"""tool/chrome_bench/chrome_trace.py: a trace's time is split by kind of work and by function.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import asyncio
import contextlib
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Any
from unittest import mock

REPO = Path(__file__).resolve().parents[3]
BENCH = REPO / "tool" / "chrome_bench"
sys.path.insert(0, str(REPO / "tool"))
sys.path.insert(0, str(BENCH))
import by_path  # noqa: E402


def load():
    return by_path.load(BENCH / "chrome_trace.py")


def x(name, ts, dur, pid=1, tid=1):
    return {"ph": "X", "name": name, "ts": ts, "dur": dur, "pid": pid, "tid": tid}


def trace_of(tool, events, **kw):
    with tempfile.TemporaryDirectory() as d:
        path = Path(d) / "t.json"
        path.write_text(json.dumps({"traceEvents": events}))
        return tool.Trace(str(path), **kw)


META = [
    {
        "ph": "M",
        "name": "thread_name",
        "pid": 1,
        "tid": 1,
        "args": {"name": "CrRendererMain"},
    },
    {
        "ph": "M",
        "name": "thread_name",
        "pid": 2,
        "tid": 9,
        "args": {"name": "CrGpuMain"},
    },
]


class KindsTest(unittest.TestCase):
    def test_a_slice_keeps_only_the_time_its_children_do_not_take(self):
        tool = load()
        t = trace_of(
            tool,
            [
                *META,
                # A frame of 1000: script 1000, inside it a wait of 600, inside
                # that nothing; then a collection of 100 after it.
                x("FunctionCall", 0, 1000),
                x("CommandBufferHelper::Finish", 200, 600),
                x("MajorGC", 1000, 100),
                x("GPUTask", 250, 500, pid=2, tid=9),
            ],
        )
        main = t.named("CrRendererMain")[0]
        kinds = t.kinds(main, 0, 2000)
        self.assertEqual(kinds[tool.SCRIPT], 400)
        self.assertEqual(kinds[tool.GPU_WAIT], 600)
        self.assertEqual(kinds[tool.GC], 100)
        self.assertEqual(t.gpu_busy(0, 2000), 500)

    def test_a_window_cuts_the_slices_it_crosses(self):
        tool = load()
        t = trace_of(
            tool,
            [
                *META,
                x("FunctionCall", 0, 1000),
                x("CommandBufferHelper::Finish", 200, 600),
            ],
        )
        main = t.named("CrRendererMain")[0]
        kinds = t.kinds(main, 100, 500)
        self.assertEqual(kinds[tool.SCRIPT], 100)
        self.assertEqual(kinds[tool.GPU_WAIT], 300)

    def test_begin_and_end_events_make_a_slice(self):
        tool = load()
        t = trace_of(
            tool,
            [
                *META,
                {"ph": "B", "name": "Layout", "ts": 10, "pid": 1, "tid": 1},
                {"ph": "E", "ts": 60, "pid": 1, "tid": 1},
            ],
        )
        main = t.named("CrRendererMain")[0]
        self.assertEqual(t.kinds(main, 0, 100), {tool.LAYOUT: 50})


class SamplesTest(unittest.TestCase):
    def profile(self):
        frame = {
            "codeType": "JS",
            "url": "https://x/main.dart.js",
            "functionName": "aB",
        }
        wasm = {
            "codeType": "wasm",
            "url": "https://x/canvaskit.wasm",
            "functionName": "wasm-function[7]",
        }
        idle = {"codeType": "other", "functionName": "(idle)"}
        return [
            {
                "ph": "P",
                "name": "Profile",
                "pid": 1,
                "tid": 1,
                "id": "0x1",
                "ts": 0,
                "args": {"data": {"startTime": 0}},
            },
            {
                "ph": "P",
                "name": "ProfileChunk",
                "pid": 1,
                "tid": 1,
                "id": "0x1",
                "ts": 1,
                "args": {
                    "data": {
                        "cpuProfile": {
                            "nodes": [
                                {
                                    "id": 1,
                                    "callFrame": {
                                        **frame,
                                        "lineNumber": 0,
                                        "columnNumber": 0,
                                    },
                                },
                                {"id": 2, "callFrame": wasm},
                                {"id": 3, "callFrame": idle},
                            ],
                            "samples": [1, 2, 2, 3, 1],
                        },
                        "timeDeltas": [1000, 1000, 1000, 1000, 1000],
                    }
                },
            },
        ]

    def test_each_sample_takes_the_time_to_the_next_and_idle_is_left_out(self):
        tool = load()
        t = trace_of(tool, META + self.profile(), wasm_symbols={"7": "SkPixmap::erase"})
        got = dict(t.functions(1, 1, 0, 10_000))
        self.assertEqual(got["CanvasKit: SkPixmap::erase"], 2.0)
        self.assertEqual(got["main.dart.js aB"], 1.0)
        self.assertNotIn("(idle)", got)
        groups = t.groups(1, 1, 0, 10_000)
        self.assertEqual(groups[tool.SHAPES], 2)

    def test_a_source_map_names_the_dart_file_and_line(self):
        tool = load()
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "m.map"
            # One mapping: built line 0, column 0 -> source 0, line 4, column 0.
            path.write_text(
                json.dumps(
                    {
                        "sources": ["/x/frontend/lib/features/a.dart"],
                        "names": [],
                        "mappings": "AAIA",
                    }
                )
            )
            source_map = tool.SourceMap(str(path))
        self.assertEqual(source_map.at(0, 0), "midnight_village/features/a.dart:5")
        t = trace_of(tool, META + self.profile(), source_map=source_map)
        self.assertIn(
            "midnight_village/features/a.dart:5", dict(t.functions(1, 1, 0, 10_000))
        )


class SymbolsTest(unittest.TestCase):
    def test_the_drawing_librarys_names_are_read_plain(self):
        tool = load()
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "s.symbols"
            path.write_text(
                "7:SkPixmap::erase\\28SkRGBA4f<\\28SkAlphaType\\293>\\20const&\\29\n"
            )
            self.assertEqual(tool.wasm_symbols(str(path)), {"7": "SkPixmap::erase"})


class SplitterTest(unittest.TestCase):
    def test_work_the_splitter_does_not_know_is_other_never_the_apps_code(self):
        tool = load()
        self.assertEqual(tool.kind_of("SomethingChromeAddedLater"), tool.OTHER)
        self.assertEqual(tool.kind_of("RunTask"), tool.OTHER)
        self.assertEqual(tool.kind_of("ThreadControllerImpl::RunTask"), tool.OTHER)

    def test_sending_commands_is_processor_work_and_only_a_stop_is_blocked(self):
        tool = load()
        self.assertEqual(
            tool.kind_of("CommandBufferProxyImpl::WaitForGetOffset"), tool.GPU_WAIT
        )
        self.assertEqual(tool.kind_of("CommandBufferHelper::Finish"), tool.GPU_WAIT)
        for sent in (
            "CommandBufferProxyImpl::Flush",
            "CommandBufferHelper::Flush",
            "GLES2Implementation::TexImage2D",
            "GLES2::ReadPixels",
        ):
            self.assertEqual(tool.kind_of(sent), tool.GPU_SEND, sent)


class MomentsTest(unittest.TestCase):
    """causes.moment_rows: a moment of the page's clock, cut out of the trace."""

    def rows(self, moments, events, partial=False, frames=()):
        causes = by_path.load(BENCH / "causes.py")
        tool = sys.modules["chrome_trace"]
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "t.json"
            path.write_text(json.dumps({"traceEvents": events}))
            if partial:
                (Path(d) / "t.json.partial").write_text("cut")
            trace = tool.Trace(str(path))
        raw = {
            "runs": [
                {
                    "rec": {
                        "mark": "pf-clock-a",
                        "markAt": 100.0,
                        "frames": list(frames),
                    },
                    "moments": moments,
                }
            ]
        }
        return causes.moment_rows(raw, trace, 5), trace

    # The page's clock mark at 100 ms is at trace time 1 000 000 µs: page 0 is 900 000.
    EVENTS = [
        *META,
        {
            "ph": "R",
            "cat": "blink.user_timing",
            "name": "pf-clock-a",
            "ts": 1_000_000,
            "pid": 1,
            "tid": 1,
        },
        x("FunctionCall", 900_000, 100_000),  # page 0 to 100 ms
        x("FunctionCall", 1_400_000, 300_000),  # page 500 to 800 ms
        x("CommandBufferHelper::Finish", 1_500_000, 100_000),  # page 600 to 700 ms
    ]

    def test_a_moment_is_cut_where_the_pages_clock_says(self):
        rows, _ = self.rows(
            [{"name": "m", "kind": "screen", "t0": 500, "t1": 800}], self.EVENTS
        )
        row = rows[0]
        self.assertNotIn("outside_trace", row)
        self.assertEqual(row["main_busy_ms"], 300)
        self.assertEqual(row["blocked_ms"], 100)
        self.assertEqual(row["processor_ms"], 200)
        self.assertEqual(row["idle_ms"], 0)

    def test_a_moment_past_the_traces_end_has_no_numbers_never_zeros(self):
        rows, trace = self.rows(
            [{"name": "late", "kind": "screen", "t0": 5000, "t1": 6000}],
            self.EVENTS,
            partial=True,
        )
        self.assertTrue(trace.partial)
        self.assertTrue(rows[0]["outside_trace"])
        self.assertNotIn("main_busy_ms", rows[0])

    MARK = {
        "ph": "R",
        "cat": "blink.user_timing",
        "name": "pf-clock-a",
        "ts": 1_000_000,
        "pid": 1,
        "tid": 1,
    }
    LATE = [{"name": "m", "kind": "screen", "t0": 4000, "t1": 5000}]

    def test_the_worst_frame_is_the_slowest_not_the_quickest(self):
        frames = [[500, 10, 5], [600, 100, 20], [700, 30, 30]]
        rows, _ = self.rows(
            [{"name": "m", "kind": "screen", "t0": 500, "t1": 800}],
            self.EVENTS,
            frames=frames,
        )
        self.assertEqual(rows[0]["frames"], 3)
        self.assertEqual(rows[0]["worst_frame"]["ms"], 100)

    def test_a_partial_trace_judges_a_moment_by_the_main_threads_own_last_event(self):
        events = [
            *META,
            self.MARK,
            x("FunctionCall", 900_000, 1_100_000),  # main thread ends at 2 s
            x("GPUTask", 6_000_000, 500_000, pid=2, tid=9),  # graphics ends at 6.5 s
        ]
        rows, _ = self.rows(self.LATE, events, partial=True)
        self.assertTrue(rows[0]["outside_trace"])
        self.assertNotIn("idle_ms", rows[0])
        rows, _ = self.rows(self.LATE, events)
        self.assertEqual(rows[0]["idle_ms"], 1000)
        self.assertEqual(rows[0]["gpu_busy_ms"], 0)

    def test_a_partial_trace_has_no_graphics_number_past_the_graphics_threads_end(self):
        events = [
            *META,
            self.MARK,
            x("FunctionCall", 900_000, 5_100_000),  # main thread ends at 6 s
            x("GPUTask", 2_000_000, 1_000_000, pid=2, tid=9),  # graphics ends at 3 s
        ]
        rows, _ = self.rows(self.LATE, events, partial=True)
        self.assertNotIn("outside_trace", rows[0])
        self.assertIsNone(rows[0]["gpu_busy_ms"])
        rows, _ = self.rows(self.LATE, events)
        self.assertEqual(rows[0]["gpu_busy_ms"], 0)


class CausesMainTest(unittest.TestCase):
    """causes.main on a tiny trace and raw json: its exit code and what it says."""

    def run_main(self, moment, partial):
        causes = by_path.load(BENCH / "causes.py")
        events = [*META, MomentsTest.MARK, x("FunctionCall", 900_000, 1_100_000)]
        raw = {
            "runs": [
                {
                    "rec": {"mark": "pf-clock-a", "markAt": 100.0, "frames": []},
                    "moments": [{"name": "m", "kind": "screen", **moment}],
                }
            ]
        }
        with tempfile.TemporaryDirectory() as d:
            (Path(d) / "raw.json").write_text(json.dumps(raw))
            (Path(d) / "t.json").write_text(json.dumps({"traceEvents": events}))
            if partial:
                (Path(d) / "t.json.partial").write_text("cut")
            out = io.StringIO()
            argv = ["causes.py", str(Path(d) / "raw.json"), str(Path(d) / "t.json")]
            with (
                mock.patch.object(sys, "argv", argv),
                contextlib.redirect_stdout(out),
                self.assertRaises(SystemExit) as stop,
            ):
                causes.main()
        return stop.exception.code, out.getvalue()

    INSIDE = {"t0": 500, "t1": 800}
    OUTSIDE = {"t0": 4000, "t1": 5000}

    def test_a_moment_outside_the_trace_exits_3_and_one_inside_exits_0(self):
        code, said = self.run_main(self.OUTSIDE, partial=True)
        self.assertEqual(code, 3)
        self.assertIn("NOT IN THE TRACE", said)
        code, _ = self.run_main(self.INSIDE, partial=True)
        self.assertEqual(code, 0)

    def test_a_trace_chrome_cut_short_is_said_and_one_not_cut_is_not(self):
        _, said = self.run_main(self.INSIDE, partial=True)
        self.assertIn("Chrome cut this trace short", said)
        _, said = self.run_main(self.INSIDE, partial=False)
        self.assertNotIn("cut this trace short", said)


class OpensTest(unittest.TestCase):
    def test_an_open_takes_the_first_frame_of_its_own_tab_only(self):
        tool = load()
        marks = [
            ("start-open", 0, 1, 1),  # never reaches a first frame
            ("start-open", 100_000, 2, 1),
            ("start-first-frame", 4_100_000, 2, 1),
            ("start-open", 200_000, 3, 1),
            ("start-first-frame", 3_200_000, 3, 1),
        ]
        self.assertEqual(
            tool.paired(marks),
            [(100_000, 4_100_000, 2, 1), (200_000, 3_200_000, 3, 1)],
        )

    def test_every_open_is_an_entry_numbered_in_the_order_opened(self):
        tool = load()
        marks = [
            ("start-open", 100_000, 1, 1),  # never reaches a first frame
            ("start-open", 200_000, 1, 2),
            ("start-first-frame", 400_000, 1, 2),
            ("start-open", 300_000, 1, 3),
            ("start-first-frame", 9_000_000, 1, 3),  # past the trace's end
        ]
        events = [
            *META,
            x("FunctionCall", 0, 1_000_000, tid=2),
            x("FunctionCall", 0, 1_000_000, tid=3),
        ]
        events += [
            {
                "ph": "R",
                "cat": "blink.user_timing",
                "name": n,
                "ts": ts,
                "pid": p,
                "tid": th,
            }
            for n, ts, p, th in marks
        ]
        got = tool.traced_opens(trace_of(tool, events))
        self.assertEqual([e["open"] for e in got], [1, 2, 3])
        self.assertEqual(got[0], {"open": 1, "first_frame": False})
        self.assertEqual(got[1]["ms"], 200)
        self.assertEqual(got[2], {"open": 3, "outside_trace": True})

    def test_an_open_partly_outside_a_partial_trace_is_kept_as_outside(self):
        tool = load()
        events = [
            *META,
            x("FunctionCall", 0, 1_000_000, tid=2),  # this thread ends at 1 s
            x("FunctionCall", 0, 9_000_000, tid=3),  # another goes on to 9 s
        ]
        events += [
            {
                "ph": "R",
                "cat": "blink.user_timing",
                "name": n,
                "ts": ts,
                "pid": 1,
                "tid": th,
            }
            for n, ts, th in [
                ("start-open", 100_000, 2),
                ("start-first-frame", 3_000_000, 2),
            ]
        ]
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "t.json"
            path.write_text(json.dumps({"traceEvents": events}))
            (Path(d) / "t.json.partial").write_text("cut")
            got = tool.traced_opens(tool.Trace(str(path)))
        self.assertEqual(got, [{"open": 1, "outside_trace": True}])


class CaptureTest(unittest.TestCase):
    def test_a_trace_chrome_cut_short_is_marked_beside_the_file(self):
        capture = by_path.load(REPO / "tool" / "phone_frames" / "capture.py")

        class Cdp:
            def __init__(self, lost):
                self.lost = lost
                self.done: Any = None

            def once(self, _name, done):
                self.done = done

            async def send(self, method, _params=None):
                if method == "Tracing.end":
                    self.done({"stream": "s", "dataLossOccurred": self.lost})
                if method == "IO.read":
                    return {"data": "[]", "eof": True}
                return {}

        with tempfile.TemporaryDirectory() as d:
            for lost in (True, False):
                c = capture.Capture(None, str(Path(d) / "t.json"))
                c.cdp = Cdp(lost)
                self.assertEqual(asyncio.run(c.stop()), lost)
                self.assertEqual((Path(d) / "t.json.partial").exists(), lost)


if __name__ == "__main__":
    unittest.main()
