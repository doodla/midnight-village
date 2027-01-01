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


def thread(pid, tid, name):
    return {
        "ph": "M",
        "name": "thread_name",
        "pid": pid,
        "tid": tid,
        "args": {"name": name},
    }


def trace_of(tool, events, **kw):
    with tempfile.TemporaryDirectory() as d:
        path = Path(d) / "t.json"
        path.write_text(json.dumps({"traceEvents": events}))
        return tool.Trace(str(path), **kw)


FRAME = "disabled-by-default-devtools.timeline.frame"


def report(start, end, state="PRESENTED_ALL", key="0xea", pid=1):
    event = {
        "name": "PipelineReporter",
        "cat": f"cc,benchmark,{FRAME}",
        "pid": pid,
        "tid": 7,
        "id2": {"local": key},
    }
    args = {"frame_reporter": {"state": f"STATE_{state}", "layer_tree_host_id": 1}}
    return [
        {**event, "ph": "b", "ts": start, "args": args},
        {**event, "ph": "e", "ts": end},
    ]


def instant(at, name="DroppedFrame", **args):
    return {
        "name": name,
        "ts": at,
        "cat": FRAME,
        "pid": 1,
        "tid": 7,
        "ph": "I",
        "args": args,
    }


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
    def profile(self, wasm_file="canvaskit.wasm"):
        frame = {
            "codeType": "JS",
            "url": "https://x/main.dart.js",
            "functionName": "aB",
        }
        wasm = {
            "codeType": "wasm",
            "url": f"https://x/{wasm_file}",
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

    def test_a_wasm_builds_dart_is_not_the_drawing_library_and_skwasm_is(self):
        tool = load()
        symbols = {"7": "SkPixmap::erase"}
        t = trace_of(tool, META + self.profile("main.dart.wasm"), wasm_symbols=symbols)
        got = dict(t.functions(1, 1, 0, 10_000))
        self.assertEqual(got["main.dart.wasm wasm-function[7]"], 2.0)
        self.assertEqual(tool.group_of("main.dart.wasm wasm-function[7]")[:4], "Dart")
        t = trace_of(tool, META + self.profile("skwasm.wasm"), wasm_symbols=symbols)
        self.assertEqual(
            dict(t.functions(1, 1, 0, 10_000))["skwasm: SkPixmap::erase"], 2.0
        )
        self.assertEqual(
            tool.group_of("skwasm: SkCanvas::drawRect"), "drawing library: the rest"
        )
        js = {
            "codeType": "JS",
            "url": "https://x/canvaskit/skwasm.js",
            "functionName": "Mb",
        }
        self.assertEqual(t._label(js), "skwasm.js Mb")
        self.assertEqual(
            tool.group_of("skwasm.js Mb"), tool.group_of("canvaskit.js Mb")
        )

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

    def test_graphics_busy_is_none_for_a_moment_crossing_the_graphics_end(self):
        events = [
            *META,
            self.MARK,
            x("FunctionCall", 900_000, 5_100_000),
            x("GPUTask", 2_000_000, 1_000_000, pid=2, tid=9),
        ]
        crossing = [{"name": "m", "kind": "screen", "t0": 1500, "t1": 2500}]
        rows, _ = self.rows(crossing, events, partial=True)
        self.assertIsNone(rows[0]["gpu_busy_ms"])
        rows, _ = self.rows(crossing, events)
        self.assertEqual(rows[0]["gpu_busy_ms"], 600)

    def test_graphics_busy_is_none_when_there_are_no_graphics_slices(self):
        for partial in (True, False):
            rows, _ = self.rows(
                [{"name": "m", "kind": "screen", "t0": 500, "t1": 800}],
                self.EVENTS,
                partial=partial,
            )
            self.assertIsNone(rows[0]["gpu_busy_ms"])

    def test_one_graphics_thread_ending_early_makes_the_number_unknown(self):
        events = [
            *META,
            {
                "ph": "M",
                "name": "thread_name",
                "pid": 3,
                "tid": 9,
                "args": {"name": "CrGpuMain"},
            },
            self.MARK,
            x("FunctionCall", 900_000, 5_100_000),
            x("GPUTask", 2_000_000, 4_500_000, pid=2, tid=9),
            x("GPUTask", 2_000_000, 1_000_000, pid=3, tid=9),
        ]
        rows, _ = self.rows(self.LATE, events, partial=True)
        self.assertIsNone(rows[0]["gpu_busy_ms"])

    def test_a_threads_last_end_is_its_longest_slice_not_its_last_child(self):
        tool = load()
        t = trace_of(tool, [*META, x("Parent", 0, 1000), x("Child", 100, 100)])
        self.assertEqual(t.named("CrRendererMain")[0].last_end(), 1000)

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

    MOMENT = [{"name": "m", "kind": "screen", "t0": 500, "t1": 800}]

    def test_each_display_is_counted_once_at_its_end_in_this_renderer(self):
        # Page [500, 800) is trace [1_400_000, 1_700_000). Ids are reused,
        # reports can overlap, and the trace file need not be in time order.
        events = [
            *self.EVENTS,
            *report(1_430_000, 1_500_000, "PRESENTED_PARTIAL"),
            *report(1_320_000, 1_400_000),
            *report(1_310_000, 1_400_000, key="0xeb"),
            *report(1_440_000, 1_500_000, key="0xeb"),
            *report(1_510_000, 1_600_000, "PRESENTED_PARTIAL"),
            *report(1_610_000, 1_620_000, "NO_UPDATE_DESIRED"),
            *report(1_630_000, 1_640_000, "DROPPED"),
            *report(1_650_000, 1_700_000),
            *report(1_430_000, 1_460_000, pid=2),
            instant(1_400_000, hasPartialUpdate=True),
            instant(1_620_000, hasPartialUpdate=False),
            instant(1_700_000, hasPartialUpdate=True),
            {**instant(1_420_000), "pid": 2},
        ]
        rows, _ = self.rows(self.MOMENT, events, frames=[[500, 20, 10]])
        self.assertEqual(
            rows[0]["compositor"],
            {
                "presented_all": 1,
                "presented_partial": 2,
                "mixed": 1,
                "dropped_frame_events": 2,
                "drops_with_partial_update": 1,
            },
        )
        worst = rows[0]["worst_frame"]["compositor"]
        self.assertEqual(worst["presented_all"], 1)
        self.assertEqual(worst["presented_partial"], 0)
        self.assertEqual(worst["dropped_frame_events"], 1)

    def test_missing_cut_and_ambiguous_compositor_tracks_stay_unknown(self):
        pair = report(1_450_000, 1_460_000)
        for extra, cut in [
            ([], False),
            (pair[:1], False),
            (pair[-1:], False),
            ([*pair, *pair], False),
            ([*pair, instant(1_450_000, layerTreeId=2)], False),
            ([*pair, instant(1_450_000)], True),
        ]:
            rows, _ = self.rows(self.MOMENT, [*self.EVENTS, *extra], partial=cut)
            self.assertIsNone(rows[0]["compositor"])

    def test_a_real_zero_requires_the_corresponding_track(self):
        def counts(*events):
            rows, _ = self.rows(self.MOMENT, [*self.EVENTS, *events])
            return rows[0]["compositor"]

        idle = counts(*report(1_450_000, 1_460_000, "NO_UPDATE_DESIRED"))
        self.assertEqual(idle["presented_all"], 0)
        self.assertIsNone(idle["dropped_frame_events"])
        begun = counts(instant(1_450_000, "BeginFrame"))
        self.assertIsNone(begun["presented_partial"])
        self.assertEqual(begun["dropped_frame_events"], 0)
        dropped = counts(instant(1_450_000), *report(1_420_000, 1_430_000, "UNKNOWN"))
        self.assertEqual(dropped["dropped_frame_events"], 1)
        self.assertIsNone(dropped["drops_with_partial_update"])
        self.assertIsNone(dropped["presented_all"])

    def test_the_image_worker_is_reported_separately_from_drawing(self):
        events = [
            *self.EVENTS,
            thread(1, 5, "DedicatedWorker thread"),
            thread(1, 6, "DedicatedWorker thread"),
            instant(
                1_200_000,
                "TracingSessionIdForWorker",
                data={"workerThreadId": 5, "url": "https://game/art_resize.js?v=2"},
            ),
            x("FunctionCall", 1_400_000, 100_000, tid=5),
            x("FunctionCall", 1_400_000, 300_000, tid=6),
        ]
        rows, _ = self.rows(self.MOMENT, events)
        self.assertEqual(rows[0]["worker_busy_ms"], 300)
        self.assertEqual(rows[0]["art_worker_busy_ms"], 100)
        rows, _ = self.rows(self.MOMENT, events, partial=True)
        self.assertEqual(rows[0]["worker_busy_ms"], 300)
        self.assertIsNone(rows[0]["art_worker_busy_ms"])

    def test_the_drawing_thread_is_the_pages_dedicated_worker(self):
        events = [
            *self.EVENTS,
            thread(1, 5, "DedicatedWorker thread"),
            thread(1, 6, "ServiceWorker thread"),
            thread(3, 5, "DedicatedWorker thread"),
            x("FunctionCall", 1_450_000, 200_000, tid=5),
            x("CommandBufferHelper::Finish", 1_500_000, 50_000, tid=5),
            x("FunctionCall", 1_400_000, 300_000, tid=6),
            x("FunctionCall", 1_400_000, 300_000, pid=3, tid=5),
        ]
        row = self.rows(self.MOMENT, events)[0][0]
        self.assertEqual(row["worker_busy_ms"], 200)
        self.assertEqual(
            row["worker_kinds_ms"],
            {
                "running the app's code": 150,
                "blocked waiting on the graphics process": 50,
            },
        )
        self.assertNotIn("no_drawing_thread", row)

    def test_a_build_without_a_drawing_thread_says_so_never_zero(self):
        events = [*self.EVENTS, thread(1, 6, "ServiceWorker thread")]
        for partial in (True, False):
            row = self.rows(self.MOMENT, events, partial=partial)[0][0]
            self.assertTrue(row["no_drawing_thread"])
            self.assertIsNone(row["worker_busy_ms"])
            self.assertIsNone(row["worker_kinds_ms"])

    def test_a_drawing_thread_that_ends_inside_a_partial_moment_is_unknown(self):
        events = [
            *self.EVENTS,
            thread(1, 5, "DedicatedWorker thread"),
            x("FunctionCall", 1_400_000, 100_000, tid=5),
        ]
        row = self.rows(self.MOMENT, events, partial=True)[0][0]
        self.assertIsNone(row["worker_busy_ms"])
        self.assertNotIn("no_drawing_thread", row)
        row = self.rows(self.MOMENT, events)[0][0]
        self.assertEqual(row["worker_busy_ms"], 100)


class Worker:
    def __init__(self, end):
        self.end = end

    def last_end(self):
        return self.end


class TwoWorkers:
    """A trace of two drawing threads in the page's process (pid 1), ending at
    `ends` µs, each busy 100 ms and sampled 2 ms in one part."""

    def __init__(self, ends, partial=True):
        self.partial = partial
        self.names = {(1, t): "DedicatedWorker thread" for t in range(5, 5 + len(ends))}
        self.threads = {k: Worker(e) for k, e in zip(self.names, ends, strict=True)}

    def kinds(self, w, a, b):
        return {"running the app's code": 100_000.0}

    def groups(self, pid, tid, a, b):
        return {"drawing library: the rest": 2.0}

    def functions(self, pid, tid, a, b, top):
        return []


class DrawingTest(unittest.TestCase):
    """causes.drawing and its line: every drawing thread counts, a 0 is a 0."""

    def drawing(self, trace):
        causes = by_path.load(BENCH / "causes.py")
        return causes, causes.drawing(trace, 1, 0, 1000, 5)

    def test_one_drawing_thread_ending_early_makes_the_number_unknown(self):
        _, got = self.drawing(TwoWorkers([5000, 500]))
        self.assertIsNone(got["worker_busy_ms"])
        _, got = self.drawing(TwoWorkers([5000, 500], partial=False))
        self.assertEqual(got["worker_busy_ms"], 200)

    def test_every_drawing_threads_parts_are_added_up(self):
        _, got = self.drawing(TwoWorkers([5000, 5000]))
        self.assertEqual(got["worker_groups_ms"], {"drawing library: the rest": 4.0})

    def test_a_drawing_thread_that_did_nothing_says_0_not_unknown(self):
        causes, _ = self.drawing(TwoWorkers([5000]))
        idle = {"worker_busy_ms": 0, "worker_kinds_ms": {}, "worker_groups_ms": {}}
        self.assertEqual(causes.worker_said(idle), "drawing thread busy 0 ms")


class CausesMainTest(unittest.TestCase):
    """causes.main on a tiny trace and raw json: its exit code and what it says."""

    def run_main(
        self, moment, partial, frames=(), extra=(), pages=(("pf-clock-a", "m"),)
    ):
        causes = by_path.load(BENCH / "causes.py")
        events = [
            *META,
            MomentsTest.MARK,
            x("FunctionCall", 900_000, 1_100_000),
            *extra,
        ]
        moments = moment if isinstance(moment, list) else [moment]
        raw = {
            "runs": [
                {
                    "rec": {
                        "mark": mark,
                        "markAt": 100.0,
                        "frames": list(frames),
                    },
                    "moments": [{"name": name, "kind": "screen", **m} for m in moments],
                }
                for mark, name in pages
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

    def test_the_compositor_line_distinguishes_presentations_from_drops(self):
        events = [
            *report(1_420_000, 1_460_000),
            *report(1_430_000, 1_460_000, "PRESENTED_PARTIAL", key="0xeb"),
            instant(1_430_000, hasPartialUpdate=True),
        ]
        _, said = self.run_main(self.INSIDE, partial=False, extra=events)
        self.assertIn("0 fully presented, 1 partial (including 1 mixed)", said)
        self.assertIn("1 DroppedFrame", said)
        self.assertIn("1 with a partial update", said)
        _, said = self.run_main(self.INSIDE, partial=True, extra=events)
        self.assertIn("compositor counts unavailable", said)
        self.assertNotIn("fully presented", said)

    def test_a_moment_outside_the_trace_exits_3_and_one_inside_exits_0(self):
        code, said = self.run_main(self.OUTSIDE, partial=True)
        self.assertEqual(code, 3)
        self.assertIn("NOT IN THE TRACE", said)
        code, _ = self.run_main(self.INSIDE, partial=True)
        self.assertEqual(code, 0)

    def test_one_moment_outside_among_several_still_exits_3(self):
        code, _ = self.run_main([self.INSIDE, self.OUTSIDE], partial=True)
        self.assertEqual(code, 3)

    def test_a_missing_page_cannot_hide_behind_a_traced_leg(self):
        mark = {**MomentsTest.MARK, "name": "pf-clock-b", "pid": 30}
        for extra in ([], [mark]):
            with self.subTest(has_mark=bool(extra)):
                code, said = self.run_main(
                    self.INSIDE,
                    partial=True,
                    extra=extra,
                    pages=(("pf-clock-a", "join"), ("pf-clock-b", "host")),
                )
                self.assertEqual(code, 3)
                self.assertIn("screen host", said)
                self.assertIn("NOT IN THE TRACE (missing page", said)
                self.assertIn("| join |", said)
                self.assertNotIn("| host |", said)

    def test_an_unrelated_trace_still_exits_2(self):
        with contextlib.redirect_stderr(io.StringIO()):
            code, _ = self.run_main(
                self.INSIDE, partial=False, pages=(("other", "host"),)
            )
        self.assertEqual(code, 2)

    def test_a_worst_frame_past_the_trace_is_said_and_exits_3(self):
        code, said = self.run_main(self.INSIDE, partial=True, frames=[[790, 500, 0]])
        self.assertEqual(code, 3)
        self.assertIn("its worst frame: NOT IN THE TRACE", said)

    def test_the_graphics_line_says_the_number_or_that_it_is_not_in_the_trace(self):
        gpu = x("GPUTask", 1_450_000, 300_000, pid=2, tid=9)
        _, said = self.run_main(self.INSIDE, partial=True, extra=[gpu])
        self.assertIn("graphics process busy 250 ms", said)
        for partial in (True, False):
            _, said = self.run_main(self.INSIDE, partial=partial)
            self.assertIn("graphics process busy NOT IN THE TRACE", said)
            self.assertNotIn("busy 0 ms", said)

    def test_the_drawing_thread_line_says_its_number_none_or_not_in_the_trace(self):
        worker = thread(1, 5, "DedicatedWorker thread")
        busy = x("FunctionCall", 1_450_000, 300_000, tid=5)
        _, said = self.run_main(self.INSIDE, partial=True, extra=[worker, busy])
        self.assertIn(
            "drawing thread busy 250 ms: by kind running the app's code 250", said
        )
        early = x("FunctionCall", 1_400_000, 50_000, tid=5)
        _, said = self.run_main(self.INSIDE, partial=True, extra=[worker, early])
        self.assertIn("drawing thread busy NOT IN THE TRACE", said)
        for partial in (True, False):
            _, said = self.run_main(self.INSIDE, partial=partial)
            self.assertIn("no drawing thread", said)
            self.assertNotIn("drawing thread busy", said)

    def test_a_trace_chrome_cut_short_is_said_and_one_not_cut_is_not(self):
        _, said = self.run_main(self.INSIDE, partial=True)
        self.assertIn("Chrome cut this trace short", said)
        _, said = self.run_main(self.INSIDE, partial=False)
        self.assertNotIn("cut this trace short", said)


def stacks(*samples, names=None):
    """A profile of page samples 1 ms apart from page 500 ms on, each the functions on
    the stack, outermost first; the first name is under the root."""
    nodes, ids, seen = [{"id": 1, "callFrame": {"functionName": "(root)"}}], [], {}
    for stack in samples:
        parent = 1
        for name in stack:
            if (parent, name) not in seen:
                seen[(parent, name)] = len(nodes) + 1
                frame = {
                    "codeType": "wasm",
                    "url": "https://x/main.dart.wasm",
                    "functionName": (names or {}).get(name, name),
                }
                if name.startswith("("):
                    frame = {"codeType": "other", "functionName": name}
                nodes.append(
                    {"id": len(nodes) + 1, "parent": parent, "callFrame": frame}
                )
            parent = seen[(parent, name)]
        ids.append(parent)
    head = {"ph": "P", "pid": 1, "tid": 1, "id": "0x1"}
    data = {
        "cpuProfile": {"nodes": nodes, "samples": ids},
        "timeDeltas": [1000] * len(ids),
    }
    start = {"data": {"startTime": 1_399_000}}
    return [
        {**head, "name": "Profile", "ts": 1_399_000, "args": start},
        {**head, "name": "ProfileChunk", "ts": 1_399_001, "args": {"data": data}},
    ]


class PhasesTest(unittest.TestCase):
    """phases.py: a phase has the time of everything that ran inside it."""

    BUILD, LAYOUT = "BuildOwner.buildScope", "PipelineOwner.flushLayout"
    PAINT, TORN = "PipelineOwner.flushPaint", "DeckleParts.paint"
    TEXT, DECODE = "TextPainter.layout", "createImageBitmap"
    FRAME = (
        [(BUILD,)] * 3
        + [(BUILD, "a"), (LAYOUT,)]
        + [(LAYOUT, BUILD)] * 2
        + [(LAYOUT, TEXT), (PAINT,)]
        + [(PAINT, TORN, "b")] * 2
        + [(DECODE,), ("(idle)",), ("(idle)",)]
    )

    def ranked(self, *moments, frame=FRAME, names=None):
        run = CausesMainTest().run_main
        _, said = run(list(moments), False, extra=stacks(*frame, names=names))
        return said

    def test_a_phase_has_all_that_ran_inside_it_and_phases_overlap(self):
        said = self.ranked({"t0": 500, "t1": 800})
        line = (
            "by phase, overlapping: build 6; layout 4; paint 3; torn edges 2;"
            " text layout 1; picture decoding 1"
        )
        self.assertIn(line, said)
        self.assertIn("| m | 12 | 6 | 4 | 3 | 2 | 1 | 1 |", said)
        self.assertIn("do not add them up", said)
        self.assertIn("LayoutBuilder", said)

    def test_a_moment_and_its_worst_frame_have_their_own_part(self):
        run = CausesMainTest().run_main
        _, said = run(
            {"t0": 500, "t1": 800},
            False,
            frames=[[508, 3, 3], [505, 1, 1]],
            extra=stacks(*self.FRAME),
        )
        worst = said.split("its worst frame")[1]
        self.assertIn("build 0; layout 0; paint 3; torn edges 2;", worst)

    def test_a_name_the_trace_never_holds_is_a_dash_never_a_zero(self):
        # A build without names, or a function renamed: 0 would read as free.
        said = self.ranked(
            {"t0": 500, "t1": 800}, names={self.PAINT: "xY", self.TORN: "zZ"}
        )
        self.assertIn("| m | 12 | 6 | 4 | - | - | 1 | 1 |", said)
        self.assertIn("--no-strip-wasm", said)

    def test_a_phase_this_moment_never_ran_is_zero_when_the_trace_knows_it(self):
        said = self.ranked({"t0": 500, "t1": 503})
        self.assertIn("| m | 3 | 3 | 0 | 0 | 0 | 0 | 0 |", said)
        self.assertNotIn("--no-strip-wasm", said)

    def test_a_sample_that_outlasts_the_moment_counts_only_to_its_end(self):
        phases = by_path.load(BENCH / "phases.py")
        one = [(0, frozenset({"build"})), (10_000, frozenset())]
        self.assertEqual(phases.spent(one, 0, 4_000)["build"], 4)
        self.assertEqual(phases.spent(one, 0, 20_000)["build"], 10)

    def test_the_ranking_is_dearest_first_and_leaves_out_what_was_not_traced(self):
        said = self.ranked(
            {"name": "small", "t0": 508, "t1": 510},
            {"name": "large", "t0": 500, "t1": 508},
            {"name": "late", "t0": 4000, "t1": 5000},
        )
        table = said.split("| step |")[1]
        self.assertLess(table.index("| large |"), table.index("| small |"))
        self.assertNotIn("| late |", table)

    def test_the_apps_own_name_for_torn_edges_is_still_in_the_app(self):
        phases = by_path.load(BENCH / "phases.py")
        code = (REPO / "frontend/lib/design_system/primitives/deckle.dart").read_text()
        self.assertRegex(code, rf"class {phases.PHASES['torn edges']}")


class CutAnywhereTest(unittest.TestCase):
    """One whole game read whole, then cut at each of its event times (each thread
    stops at its own time): whatever the cut trace still says must be what the whole
    one says, or say it is outside the trace (None for graphics and the drawing thread)."""

    GPU_LAG = 400_000
    LAGS = {(2, 9): GPU_LAG, (1, 5): GPU_LAG}
    UNKNOWABLE = ("gpu_busy_ms", "worker_busy_ms", "worker_kinds_ms")
    UNKNOWABLE += ("worker_groups_ms", "worker_functions_ms")
    LABELS = ["cold 1", "warm 1", "warm 2", "warm 3", "cold 2"]
    MOMENTS = [
        {"name": "m1", "kind": "screen", "t0": 1000, "t1": 1500},
        {"name": "m2", "kind": "screen", "t0": 3000, "t1": 4000},
        {"name": "m3", "kind": "touch", "t0": 5000, "t1": 6000},
    ]
    FRAMES = [[1050, 60, 40], [3200, 100, 30], [3500, 150, 50], [5200, 200, 10]]

    def game(self):
        mark = {"cat": "blink.user_timing", "ph": "R", "pid": 1, "tid": 1}
        marks = [("pf-clock-a", 1_000_000)]
        for open_at, first in [
            (100_000, 500_000),
            (1_000_000, 1_600_000),
            (2_500_000, 3_000_000),
            (5_000_000, 5_500_000),
            (7_000_000, 7_400_000),
        ]:
            marks += [("start-open", open_at), ("start-first-frame", first)]
        events = [{"name": n, "ts": ts, **mark} for n, ts in marks]
        events += [
            x("FunctionCall", 100_000, 400_000),
            x("FunctionCall", 1_000_000, 600_000),
            x("FunctionCall", 1_950_000, 200_000),
            x("CommandBufferHelper::Finish", 2_150_000, 100_000),
            x("FunctionCall", 2_500_000, 500_000),
            x("FunctionCall", 4_000_000, 400_000),
            x("CommandBufferHelper::Finish", 4_400_000, 300_000),
            x("FunctionCall", 4_800_000, 100_000),
            x("FunctionCall", 5_000_000, 500_000),
            x("FunctionCall", 6_000_000, 700_000),
            x("MajorGC", 6_700_000, 200_000),
            x("FunctionCall", 7_000_000, 400_000),
            x("GPUTask", 1_900_000, 300_000, pid=2, tid=9),
            x("GPUTask", 4_000_000, 300_000, pid=2, tid=9),
            x("GPUTask", 4_600_000, 200_000, pid=2, tid=9),
            x("GPUTask", 4_820_000, 130_000, pid=2, tid=9),
            x("GPUTask", 6_000_000, 500_000, pid=2, tid=9),
            x("FunctionCall", 1_950_000, 300_000, tid=5),
            x("FunctionCall", 3_950_000, 300_000, tid=5),
            x("CommandBufferHelper::Finish", 4_500_000, 300_000, tid=5),
            x("FunctionCall", 6_000_000, 500_000, tid=5),
        ]
        return events

    def read(self, events, partial):
        tool = by_path.load(BENCH / "chrome_trace.py", keep=True)
        causes = by_path.load(BENCH / "causes.py")
        rec = {"mark": "pf-clock-a", "markAt": 100.0, "frames": self.FRAMES}
        raw = {"runs": [{"rec": rec, "moments": self.MOMENTS}]}
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "t.json"
            worker = thread(1, 5, "DedicatedWorker thread")
            path.write_text(json.dumps({"traceEvents": [*META, worker, *events]}))
            if partial:
                (Path(d) / "t.json.partial").write_text("cut")
            trace = tool.Trace(str(path))
        return causes.moment_rows(raw, trace, 5), tool.traced_opens(trace, self.LABELS)

    @staticmethod
    def end(e):
        return e["ts"] + e.get("dur", 0)

    def lag(self, e):
        return self.LAGS.get((e.get("pid"), e.get("tid")), 0)

    def cut(self, events, at):
        return [e for e in events if self.end(e) <= at - self.lag(e)]

    def differences(self, whole, cut, label):
        found = []
        for key, said in cut.items():
            if key in self.UNKNOWABLE and said is None:
                continue
            if key == "worst_frame":
                if not said.get("outside_trace"):
                    found += self.differences(whole[key], said, label + " worst frame")
            elif whole.get(key) != said:
                found.append(
                    f"{label}: {key} says {said}, whole trace says {whole.get(key)}"
                )
        return found

    def test_a_cut_trace_says_what_the_whole_one_says_or_that_it_does_not_know(self):
        events = self.game()
        whole_rows, whole_opens = self.read(events, partial=False)
        self.assertEqual(len(whole_rows), 3)
        self.assertTrue(all("worst_frame" in r for r in whole_rows))
        self.assertTrue(all("ms" in o for o in whole_opens))
        self.assertEqual([r["worker_busy_ms"] for r in whole_rows], [300, 600, 500])

        times = sorted(
            {t + self.lag(e) for e in events for t in (e["ts"], self.end(e))}
        )
        problems = []
        for at in times:
            rows, opens = self.read(self.cut(events, at), partial=True)
            for w, c in zip(whole_rows, rows, strict=False):
                if not c.get("outside_trace"):
                    problems += self.differences(
                        w, c, f"cut at {at}: moment {w['name']}"
                    )
            self.assertEqual(len(opens), len(whole_opens), f"cut at {at}")
            for w, c in zip(whole_opens, opens, strict=True):
                if c != {"open": w["open"], "outside_trace": True}:
                    self.assertEqual(set(c), set(w), f"cut at {at}: open {w['open']}")
                    problems += self.differences(w, c, f"cut at {at}: open {w['open']}")
        self.assertEqual(problems, [])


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
        names = ["cold 1", "warm 1", "warm 2", "warm 3"]
        labelled = tool.traced_opens(trace_of(tool, events), names)
        self.assertEqual([e["open"] for e in labelled], names)
        self.assertEqual(labelled[3], {"open": "warm 3", "outside_trace": True})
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
    def test_the_capture_requests_the_devtools_frame_track(self):
        capture = by_path.load(REPO / "tool" / "phone_frames" / "capture.py")
        self.assertIn(FRAME, capture.CATEGORIES)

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
