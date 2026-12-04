"""tool/chrome_bench: a trace or an open of either build (WebAssembly drawing on its own
thread, or JavaScript with CanvasKit) is named for what it is, and what cannot be named
is said plainly.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parents[3]
BENCH = REPO / "tool" / "chrome_bench"
sys.path.insert(0, str(REPO / "tool"))
sys.path.insert(0, str(BENCH))
import by_path  # noqa: E402


def load(name="chrome_trace"):
    return by_path.load(BENCH / f"{name}.py")


def profile(*frames, pid=1, tid=1):
    """One sample of each frame, 1 ms apart, then an idle one."""
    nodes = [{"id": i + 1, "callFrame": f} for i, f in enumerate(frames)]
    nodes.append(
        {"id": 99, "callFrame": {"codeType": "other", "functionName": "(idle)"}}
    )
    ids = [n["id"] for n in nodes]
    return [
        {
            "ph": "M",
            "name": "thread_name",
            "pid": pid,
            "tid": tid,
            "args": {"name": "CrRendererMain"},
        },
        {
            "ph": "P",
            "name": "Profile",
            "pid": pid,
            "tid": tid,
            "id": "0x1",
            "ts": 0,
            "args": {"data": {"startTime": 0}},
        },
        {
            "ph": "P",
            "name": "ProfileChunk",
            "pid": pid,
            "tid": tid,
            "id": "0x1",
            "ts": 1,
            "args": {
                "data": {
                    "cpuProfile": {"nodes": nodes, "samples": ids},
                    "timeDeltas": [1000] * len(ids),
                }
            },
        },
    ]


def wasm(url, fn):
    return {"codeType": "wasm", "url": url, "functionName": fn}


def trace_of(tool, events, **kw):
    with tempfile.TemporaryDirectory() as d:
        path = Path(d) / "t.json"
        path.write_text(json.dumps({"traceEvents": events}))
        return tool.Trace(str(path), **kw)


class LibraryTest(unittest.TestCase):
    def test_each_drawing_library_is_its_own_by_its_place_under_canvaskit(self):
        names = load("wasm_names")
        for path, lib in (
            ("https://x/canvaskit/skwasm.wasm", "skwasm"),
            ("https://x/canvaskit/skwasm_heavy.wasm?v=1", "skwasm_heavy"),
            ("https://x/canvaskit/canvaskit.wasm", "canvaskit"),
            ("https://x/canvaskit/chromium/canvaskit.wasm", "chromium/canvaskit"),
            ("/b/web/canvaskit/skwasm_heavy.js.symbols", "skwasm_heavy"),
            ("/b/web/canvaskit/chromium/canvaskit.js.symbols", "chromium/canvaskit"),
            ("https://x/main.dart.wasm", "main.dart"),
        ):
            self.assertEqual(names.library_of(path), lib, path)


class LabelTest(unittest.TestCase):
    SKWASM = "https://x/canvaskit/skwasm.wasm"
    HEAVY = "https://x/canvaskit/skwasm_heavy.wasm"

    def test_a_librarys_symbols_name_only_that_library(self):
        tool = load()
        t = trace_of(
            tool,
            profile(
                wasm(self.SKWASM, "wasm-function[7]"),
                wasm(self.HEAVY, "wasm-function[7]"),
            ),
            wasm_symbols={"skwasm_heavy": {"7": "SkCanvas::drawRect"}},
        )
        got = dict(t.functions(1, 1, 0, 10_000))
        self.assertIn("skwasm: SkCanvas::drawRect", got)
        self.assertIn("skwasm: wasm-function[7]", got)

    def test_the_nameless_dart_of_a_wasm_build_is_one_plain_label(self):
        tool = load()
        t = trace_of(
            tool,
            profile(
                wasm("https://x/main.dart.wasm", "wasm-function[12]"),
                wasm("https://x/main.dart.wasm", "$func40"),
                wasm("https://x/main.dart.wasm", "Widget.build"),
            ),
        )
        got = dict(t.functions(1, 1, 0, 10_000))
        names = sys.modules["wasm_names"]
        self.assertEqual(got[names.DART_WASM], 2.0)
        self.assertEqual(got["main.dart.wasm Widget.build"], 1.0)
        self.assertEqual(tool.group_of(names.DART_WASM)[:4], "Dart")


class NotesTest(unittest.TestCase):
    def notes(self, frames, **kw):
        tool = load()
        return trace_of(tool, profile(*frames), **kw).notes()

    def test_a_wasm_builds_dart_says_it_cannot_be_split(self):
        said = self.notes([wasm("https://x/main.dart.wasm", "wasm-function[1]")])
        self.assertTrue(
            any("main.dart.wasm" in s and "not split" in s for s in said), said
        )

    def test_a_drawing_library_without_its_symbols_says_where_they_are(self):
        said = self.notes([wasm(LabelTest.SKWASM, "wasm-function[1]")])
        self.assertTrue(any("canvaskit/skwasm.js.symbols" in s for s in said), said)

    def test_symbols_of_a_library_that_never_ran_say_so(self):
        said = self.notes(
            [wasm(LabelTest.SKWASM, "wasm-function[1]")],
            wasm_symbols={
                "skwasm": {"1": "a"},
                "canvaskit": {"1": "b"},
            },
        )
        self.assertEqual(
            next(s for s in said if "never ran" in s).split(":")[0],
            "--wasm-symbols canvaskit",
        )
        self.assertFalse(any("skwasm" in s for s in said), said)

    def test_a_map_on_a_trace_that_never_ran_main_dart_js_says_so(self):
        tool = load()
        source_map = mock.Mock()
        t = trace_of(
            tool,
            profile(wasm("https://x/main.dart.wasm", "wasm-function[1]")),
            source_map=source_map,
        )
        self.assertTrue(any(s.startswith("--map") for s in t.notes()), t.notes())

    def test_a_javascript_build_with_its_map_and_symbols_has_nothing_to_say(self):
        js = {
            "codeType": "JS",
            "url": "https://x/main.dart.js",
            "functionName": "aB",
            "lineNumber": 0,
            "columnNumber": 0,
        }
        tool = load()
        source_map = mock.Mock()
        source_map.at.return_value = "flutter/src/a.dart:1"
        t = trace_of(
            tool,
            profile(js, wasm("https://x/canvaskit/canvaskit.wasm", "wasm-function[1]")),
            source_map=source_map,
            wasm_symbols={"canvaskit": {"1": "SkPixmap::erase"}},
        )
        self.assertEqual(t.notes(), [])


class SymbolsFilesTest(unittest.TestCase):
    def test_each_symbols_file_is_keyed_by_its_library(self):
        names = load("wasm_names")
        with tempfile.TemporaryDirectory() as d:
            (Path(d) / "chromium").mkdir()
            a = Path(d) / "skwasm.js.symbols"
            b = Path(d) / "chromium" / "canvaskit.js.symbols"
            a.write_text("7:SkCanvas::drawRect\\28\\29\n")
            b.write_text("3:SkPixmap::erase\n")
            got = names.symbols_of([str(a), str(b)])
        self.assertEqual(
            got,
            {
                "skwasm": {"7": "SkCanvas::drawRect"},
                "chromium/canvaskit": {"3": "SkPixmap::erase"},
            },
        )


class CausesNotesTest(unittest.TestCase):
    def test_causes_prints_what_the_trace_cannot_name(self):
        causes = load("causes")
        events = [
            *profile(wasm("https://x/main.dart.wasm", "wasm-function[1]")),
            {
                "ph": "R",
                "cat": "blink.user_timing",
                "name": "pf-clock-a",
                "ts": 1_000_000,
                "pid": 1,
                "tid": 1,
            },
            {
                "ph": "X",
                "name": "FunctionCall",
                "ts": 900_000,
                "dur": 1_100_000,
                "pid": 1,
                "tid": 1,
            },
        ]
        raw = {
            "runs": [
                {
                    "rec": {"mark": "pf-clock-a", "markAt": 100.0, "frames": []},
                    "moments": [{"name": "m", "kind": "screen", "t0": 500, "t1": 800}],
                }
            ]
        }
        with tempfile.TemporaryDirectory() as d:
            (Path(d) / "raw.json").write_text(json.dumps(raw))
            (Path(d) / "t.json").write_text(json.dumps({"traceEvents": events}))
            out = io.StringIO()
            argv = ["causes.py", str(Path(d) / "raw.json"), str(Path(d) / "t.json")]
            with (
                mock.patch.object(sys, "argv", argv),
                contextlib.redirect_stdout(out),
                self.assertRaises(SystemExit),
            ):
                causes.main()
        self.assertIn("[causes] main.dart.wasm", out.getvalue())


if __name__ == "__main__":
    unittest.main()
