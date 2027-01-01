#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""What a stretch of Chrome's own trace was spent on, by kind of work and by function.

A trace (`Tracing.start` over the whole browser, with V8's sampling profiler) holds
every task of every thread. This reads it without Chrome:

- `Trace(path)`: the threads by name, each thread's events as nested slices, and the
  profiler's samples.
- `kinds(thread, a, b)`: the thread's busy time between trace times `a` and `b` (µs),
  split by KIND of work from each slice's own time (the time not inside a child
  slice): running script, compiling script, garbage collection, style and layout,
  paint and compositing, decoding pictures, sending drawing commands, blocked waiting
  on the graphics process, other.
- `functions(pid, tid, a, b)`: where the script time went, from the profiler's
  samples: each sampled function's own time, named through the build's source map
  (`SourceMap`) when the build has one (a release build's names are shortened), and
  the drawing library's own names (CanvasKit's, or a --wasm build's skwasm) through
  its `.js.symbols`; the Dart of a --wasm build is main.dart.wasm, a group of its own.
- `gpu_busy(a, b)`: the graphics process's main thread busy time. On this machine it
  draws in software (SwiftShader), so the number says how much drawing was asked
  for, not what a phone's chip would take.

`chrome_trace.py <trace.json> [--map main.dart.js.map]` prints the threads and the
renderer's totals: a first look at a trace.
"""

import argparse
import bisect
import json
import os
import re
import sys
from collections import defaultdict
from typing import Any

import compositor
import phases

PARTIAL = ".partial"  # beside a trace Chrome cut short
SCRIPT = "running the app's code"
COMPILE = "compiling code"
GC = "garbage collection"
LAYOUT = "browser style and layout"
PAINT = "browser paint and compositing"
DECODE = "decoding pictures"
GPU_WAIT = "blocked waiting on the graphics process"
GPU_SEND = "sending drawing commands to the graphics process"
OTHER = "other browser work"

_GC = ("MajorGC", "MinorGC", "V8.GC", "BlinkGC", "CppGC", "V8.GC_")
_COMPILE = (
    "v8.compile",
    "V8.Compile",
    "v8.parse",
    "V8.Parse",
    "v8.wasm",
    "wasm.",
    "V8.Lazy",
    "v8.produceCache",
    "v8.deserialize",
    "V8.Deserialize",
    "V8.Optimize",
    "V8.Turbo",
    "V8.Baseline",
    "V8.Sparkplug",
    "V8.Maglev",
    "v8.optimizingCompile",
)
_SCRIPT = (
    "FunctionCall",
    "EvaluateScript",
    "v8.run",
    "V8.Execute",
    "RunMicrotasks",
    "TimerFire",
    "FireAnimationFrame",
    "EventDispatch",
    "v8.callFunction",
    "V8.Run",
    "XHRReadyStateChange",
    "XHRLoad",
    "WebSocketReceive",
    "FireIdleCallback",
    "v8.evaluateModule",
    "HandlePostMessage",
)
_LAYOUT = (
    "Layout",
    "UpdateLayoutTree",
    "RecalculateStyles",
    "ParseHTML",
    "ParseAuthorStyleSheet",
)
_PAINT = (
    "Paint",
    "PrePaint",
    "Layerize",
    "Commit",
    "UpdateLayer",
    "CompositeLayers",
    "RasterTask",
    "Rasterize",
    "PaintArtifactCompositor",
    "ProxyMain::BeginMainFrame",
    "LocalFrameView::",
)
_DECODE = (
    "Decode Image",
    "ImageDecodeTask",
    "Decode LazyPixelRef",
    "ImageDecoder",
    "Draw LazyPixelRef",
)
# Blocked: the page's main thread stopped until the graphics process caught up.
_GPU_WAIT = (
    "CommandBufferProxyImpl::WaitFor",
    "CommandBufferHelper::WaitFor",
    "CommandBufferHelper::Finish",
    "ImplementationBase::WaitFor",
    "SyncChannel::Send",
    "SyncToken::Wait",
)
# The page's own work of handing drawing commands over (it is processor time).
_GPU_SEND = (
    "CommandBufferProxyImpl::Flush",
    "CommandBufferProxyImpl::OrderingBarrier",
    "CommandBufferHelper::Flush",
    "CommandBuffer::",
    "GpuChannelHost::",
    "GLES2Implementation::",
    "GLES2::",
    "ImplementationBase::",
    "ClientSharedImage::",
    "WebGL",
)


def kind_of(name):
    for kind, starts in (
        (GC, _GC),
        (COMPILE, _COMPILE),
        (DECODE, _DECODE),
        (GPU_WAIT, _GPU_WAIT),
        (GPU_SEND, _GPU_SEND),
        (SCRIPT, _SCRIPT),
        (LAYOUT, _LAYOUT),
        (PAINT, _PAINT),
    ):
        if name.startswith(starts):
            return kind
    return OTHER


class SourceMap:
    """A build's source map: the Dart file and line of a place in main.dart.js."""

    _B64 = {
        c: i
        for i, c in enumerate(
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
        )
    }

    def __init__(self, path):
        with open(path) as f:
            m = json.load(f)
        self.sources = m["sources"]
        self.names = m.get("names", [])
        self.lines = []
        src = line = col = name = 0
        for text in m["mappings"].split(";"):
            row, gen = [], 0
            for seg in text.split(","):
                if not seg:
                    continue
                v = self._vlq(seg)
                gen += v[0]
                if len(v) >= 4:
                    src, line, col = src + v[1], line + v[2], col + v[3]
                    if len(v) >= 5:
                        name += v[4]
                        row.append((gen, src, line, name))
                    else:
                        row.append((gen, src, line, None))
            self.lines.append(row)

    def _vlq(self, seg):
        out, shift, value = [], 0, 0
        for c in seg:
            d = self._B64[c]
            value |= (d & 31) << shift
            if d & 32:
                shift += 5
            else:
                out.append(-(value >> 1) if value & 1 else value >> 1)
                shift = value = 0
        return out

    def at(self, line, col):
        """ "file.dart:line" for a place (both from 0) in the built file, or None."""
        if line >= len(self.lines) or not self.lines[line]:
            return None
        row = self.lines[line]
        i = bisect.bisect_right(row, (col, 1 << 60, 0, 0)) - 1
        if i < 0:
            i = 0
        _, src, src_line, _ = row[i]
        return f"{_short(self.sources[src])}:{src_line + 1}"


def _short(path):
    """A source's path from its package on: `flutter/src/rendering/object.dart`,
    `midnight_village/features/...`, `dart-sdk/lib/...`."""
    path = path.replace("org-dartlang-sdk:///", "")
    for cut, lead in (
        ("/packages/flutter/lib/", "flutter/"),
        ("/flutter_web_sdk/lib/", "engine/"),
        ("/dart-sdk/lib/", "dart-sdk/"),
        ("/frontend/lib/", "midnight_village/"),
        ("/hosted/pub.dev/", "pub/"),
    ):
        if cut in path:
            return lead + path.split(cut, 1)[1]
    if path.startswith("../") and "/lib/" in path:
        # The app's own files, as the build names them from its output folder.
        return "midnight_village/" + path.split("/lib/", 1)[1]
    if path.startswith("lib/_engine/") or path.startswith("lib/ui/"):
        return "engine/" + path[len("lib/") :]
    parts = path.split("/")
    return "/".join(parts[-4:])


# What a sampled function is part of, from its label (`Trace._label`), first match.
SHAPES = "drawing library: cutting shapes on the processor"
GROUPS = (
    (
        SHAPES,
        (
            "Blitter",
            "blit_",
            "SkPixmap::erase",
            "aaa_",
            "SkAnalyticEdge",
            "SkEdge",
            "skcpu::",
            "SkScan",
            "SkA8_",
            "SkLineClipper",
            "SkRasterClip",
            "SkAAClip",
            "SkMask",
            "SkBlitter",
        ),
    ),
    ("drawing library: the rest", ("CanvasKit: ", "skwasm: ")),
    (
        "drawing library: its calls into the browser (WebGL)",
        ("canvaskit.js", "skwasm.js", "(wasm-to-js)", "(js-to-wasm)"),
    ),
    (
        "Dart compiled to wasm (the app, Flutter, its engine)",
        ("main.dart.wasm", "main.dart.mjs"),
    ),
    ("the frame's hand-over to the graphics process", ("canvaskit/surface.dart",)),
    ("the app's own code", ("midnight_village/",)),
    ("Flutter's widgets, layout and paint", ("flutter/",)),
    ("Flutter's web engine", ("engine/", "_engine/")),
    ("Dart's own library", ("dart-sdk/", "main.dart.js")),
    ("garbage collection", ("(garbage collector)",)),
    ("the browser's own work between the app's calls", ("(program)",)),
)


def group_of(label):
    for group, parts in GROUPS:
        if any(p in label for p in parts):
            return group
    return "other"


def wasm_symbols(path):
    """{index: name} from the drawing library's `canvaskit.js.symbols` (one
    "index:name" a line), with C++ argument lists cut."""
    out = {}
    with open(path) as f:
        for line in f:
            index, _, name = line.rstrip("\n").partition(":")
            name = re.sub(r"\\([0-9a-f]{2})", lambda m: chr(int(m.group(1), 16)), name)
            out[index] = name.split("(", 1)[0][:90]
    return out


class Thread:
    def __init__(self, pid, tid, name):
        self.pid, self.tid, self.name = pid, tid, name
        self.slices = []  # (start, end, name) complete slices, sorted by start

    def self_times(self, a, b):
        """(name, own µs) for each slice's own time inside [a, b)."""
        out = defaultdict(float)
        stack = []  # [end, name, own_start_cursor]

        def close(until):
            while stack and stack[-1][0] <= until:
                end, name, cursor = stack.pop()
                _add(out, name, cursor, end, a, b)
                if stack:
                    stack[-1][2] = end

        for start, end, name in self.slices:
            if end <= a:
                continue
            if start >= b:
                break
            close(start)
            if stack:
                _add(out, stack[-1][1], stack[-1][2], start, a, b)
            stack.append([end, name, start])
        close(float("inf"))
        return out

    def busy(self, a, b):
        return sum(self.self_times(a, b).values())

    def last_end(self):
        return max((e for _, e, _ in self.slices), default=0)


def _add(out, name, start, end, a, b):
    lo, hi = max(start, a), min(end, b)
    if hi > lo:
        out[name] += hi - lo


class Trace:
    def __init__(self, path, source_map=None, wasm_symbols=None):
        with open(path) as f:
            data = json.load(f)
        events = data["traceEvents"] if isinstance(data, dict) else data
        self.map = source_map
        self.wasm = wasm_symbols or {}
        names, procs = {}, {}
        slices = defaultdict(list)
        opened = defaultdict(list)
        self.marks = []  # (name, ts, pid, tid)
        chunks = defaultdict(list)
        frames = defaultdict(list)
        self.worker_urls = {}
        for e in events:
            ph = e.get("ph")
            key = (e.get("pid"), e.get("tid"))
            if ph == "M":
                if e["name"] == "thread_name":
                    names[key] = e["args"]["name"]
                elif e["name"] == "process_name":
                    procs[e["pid"]] = e["args"]["name"]
            elif ph == "X":
                slices[key].append((e["ts"], e["ts"] + e.get("dur", 0), e["name"]))
            elif ph == "B":
                opened[key].append((e["ts"], e["name"]))
            elif ph == "E":
                if opened[key]:
                    ts, name = opened[key].pop()
                    slices[key].append((ts, e["ts"], name))
            elif ph in ("R", "I", "i", "n", "b") and "blink.user_timing" in e.get(
                "cat", ""
            ):
                self.marks.append((e["name"], e["ts"], e.get("pid"), e.get("tid")))
            elif ph == "P" and e["name"] in ("Profile", "ProfileChunk"):
                chunks[(e["pid"], e["id"])].append(e)
            elif e.get("name") in compositor.EVENTS:
                frames[e["pid"]].append(e)
            elif e.get("name") == "TracingSessionIdForWorker":
                info = e.get("args", {}).get("data", {})
                worker = (e["pid"], info.get("workerThreadId", e["tid"]))
                self.worker_urls[worker] = info.get("url") or ""
        self.compositors = {pid: compositor.Track(es) for pid, es in frames.items()}
        self.procs, self.names = procs, names
        # Chrome said its buffer filled (capture.py leaves this file beside the trace):
        # the trace stops early, and nothing after its last event is known.
        self.partial = os.path.exists(str(path) + PARTIAL)
        ends = [e for items in slices.values() for _, e, _ in items]
        starts = [a for items in slices.values() for a, _, _ in items]
        self.span = (min(starts), max(ends)) if ends else (0, 0)
        self.threads = {}
        for key, items in slices.items():
            t = Thread(key[0], key[1], names.get(key, "?"))
            # Parents before their children: by start, the longer first.
            t.slices = sorted(items, key=lambda s: (s[0], -s[1]))
            self.threads[key] = t
        self._profiles(chunks)

    def _profiles(self, chunks):
        """samples[(pid, tid)] = sorted (ts, label) where label names the function;
        stacks[(pid, tid)] = sorted (ts, the phases its whole stack is in: phases.py)."""
        self.samples, self.stacks = defaultdict(list), defaultdict(list)
        for (pid, _), evs in chunks.items():
            evs.sort(key=lambda e: e["ts"])
            nodes, within, tid, now = {}, {}, None, None
            none = frozenset()
            for e in evs:
                data = e["args"]["data"]
                if e["name"] == "Profile":
                    now = data["startTime"]
                    tid = e["tid"]
                    continue
                for n in (data.get("cpuProfile") or {}).get("nodes", []):
                    label = nodes[n["id"]] = self._label(n["callFrame"])
                    within[n["id"]] = within.get(n.get("parent"), none) | phases.of(
                        label
                    )
                ids = (data.get("cpuProfile") or {}).get("samples", [])
                deltas = data.get("timeDeltas", [])
                if now is None:
                    now = e["ts"]
                for node, dt in zip(ids, deltas, strict=False):
                    now += dt
                    self.samples[(pid, tid)].append((now, nodes.get(node, "?")))
                    self.stacks[(pid, tid)].append((now, within.get(node, none)))
        for v in self.samples.values():
            v.sort()
        for v in self.stacks.values():
            v.sort(key=lambda s: s[0])

    def _label(self, frame):
        fn, url = frame.get("functionName") or "", frame.get("url") or ""
        if frame.get("codeType") == "other" or not url:
            return fn if fn.startswith("(") else f"({fn or 'native'})"
        if frame.get("codeType") == "wasm" or fn.startswith("wasm-function"):
            file = url.rsplit("/", 1)[-1]
            index = fn[len("wasm-function[") : -1]
            for lib, said in (("canvaskit", "CanvasKit: "), ("skwasm", "skwasm: ")):
                if file.startswith(lib):
                    return said + self.wasm.get(index, fn)
            return f"{file} {fn}"
        file = url.rsplit("/", 1)[-1]
        if file.startswith("skwasm"):
            return "skwasm.js " + fn
        if "canvaskit" in url:
            return "canvaskit.js " + fn
        if url.endswith("main.dart.js") and self.map:
            where = self.map.at(
                frame.get("lineNumber", 0), frame.get("columnNumber", 0)
            )
            if where:
                return where
        return f"{url.rsplit('/', 1)[-1]} {fn}"

    def holds(self, a, b, thread=None):
        """Is [a, b) inside what the trace recorded? When Chrome cut the trace short
        each thread stopped at its own time: `thread`'s own last event ends what is
        known of it. A trace that is not partial has quiet threads, really idle."""
        if thread is not None and self.partial:
            return self.span[0] <= a and b <= thread.last_end()
        return self.span[0] <= a and b <= self.span[1]

    def named(self, name, pid=None):
        return [
            t for t in self.threads.values() if t.name == name and pid in (None, t.pid)
        ]

    def kinds(self, thread, a, b):
        out = defaultdict(float)
        for name, us in thread.self_times(a, b).items():
            out[kind_of(name)] += us
        return dict(out)

    def functions(self, pid, tid, a, b, top=8):
        """[(label, ms)] of the profiler's samples in [a, b): each sample is given
        the time until the next one."""
        s = self.samples.get((pid, tid), [])
        i = bisect.bisect_left(s, (a, ""))
        out = defaultdict(float)
        while i < len(s) - 1 and s[i][0] < b:
            out[s[i][1]] += min(s[i + 1][0], b) - s[i][0]
            i += 1
        ranked = [
            kv for kv in sorted(out.items(), key=lambda kv: -kv[1]) if kv[0] != "(idle)"
        ]
        return [(k, round(v / 1000, 1)) for k, v in ranked[:top]]

    def groups(self, pid, tid, a, b):
        """{group: ms} of every sample in [a, b) (`GROUPS`), idle left out."""
        out = defaultdict(float)
        for label, ms in self.functions(pid, tid, a, b, top=1 << 30):
            out[group_of(label)] += ms
        return {k: round(v) for k, v in sorted(out.items(), key=lambda kv: -kv[1])}

    def gpu_busy(self, a, b):
        """The graphics threads' busy µs in [a, b); None (not recorded, never 0) when
        there is no graphics thread, or the trace is partial and one's own last event
        ends before b."""
        gpus = self.named("CrGpuMain")
        if not gpus or (self.partial and any(b > t.last_end() for t in gpus)):
            return None
        return sum(t.busy(a, b) for t in gpus)


def opens_of(marks):
    """(open µs, first frame µs or None, pid, tid) for every open, in the order
    opened: the first `start-first-frame` on the SAME thread after the open and
    before that thread's next open; None when there is none, never another tab's."""
    out = []
    opens = sorted((ts, pid, tid) for n, ts, pid, tid in marks if n == "start-open")
    for ts, pid, tid in opens:
        later = [o for o in opens if o[1:] == (pid, tid) and o[0] > ts]
        until = later[0][0] if later else float("inf")
        firsts = sorted(
            f
            for n, f, p, th in marks
            if n == "start-first-frame" and (p, th) == (pid, tid) and ts < f < until
        )
        out.append((ts, firsts[0] if firsts else None, pid, tid))
    return out


def paired(marks):
    """(open µs, first frame µs, pid, tid) for each open that reached its first frame."""
    return [o for o in opens_of(marks) if o[1] is not None]


def traced_opens(t, labels=None):
    """One entry per open, in the order opened, named by `labels` (as the run printed
    them; 1, 2, ... by default): what its page's main thread spent from the navigation
    to Flutter's first frame (kinds, parts, functions); `first_frame: false` (a whole
    trace shows it never reached one); or `outside_trace: true` (the trace, or its
    thread's part of it, ends before the first frame; when the trace is partial an open
    without a first frame is this too; so is a label past the trace's last open)."""
    out: list[dict[str, Any]] = []
    opens = opens_of(t.marks)
    names = list(labels) if labels is not None else list(range(1, len(opens) + 1))
    for n, (a, b, pid, tid) in zip(names, opens, strict=False):
        if b is None:
            out.append(
                {"open": n, "outside_trace": True}
                if t.partial
                else {"open": n, "first_frame": False}
            )
            continue
        main = t.threads.get((pid, tid))
        if main is None or not t.holds(a, b, main):
            out.append({"open": n, "outside_trace": True})
            continue
        kinds = t.kinds(main, a, b)
        out.append(
            {
                "open": n,
                "ms": round((b - a) / 1000),
                "kinds_ms": {
                    k: round(v / 1000)
                    for k, v in sorted(kinds.items(), key=lambda kv: -kv[1])
                },
                "parts_ms": t.groups(pid, tid, a, b),
                "functions_ms": t.functions(pid, tid, a, b, 12),
            }
        )
    out += [{"open": n, "outside_trace": True} for n in names[len(opens) :]]
    return out


def main():
    a = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    a.add_argument("trace")
    a.add_argument("--map", default="")
    a.add_argument("--wasm-symbols", default="")
    args = a.parse_args()
    t = Trace(
        args.trace,
        SourceMap(args.map) if args.map else None,
        wasm_symbols(args.wasm_symbols) if args.wasm_symbols else None,
    )
    lo = min(s[0] for th in t.threads.values() for s in th.slices[:1])
    hi = max(s[1] for th in t.threads.values() for s in th.slices)
    print(f"{(hi - lo) / 1e6:.1f} s of trace, {len(t.threads)} threads")
    ranked = sorted(t.threads.values(), key=lambda th: -th.busy(lo, hi))
    for th in ranked[:12]:
        print(
            f"  {t.procs.get(th.pid, '?'):12} {th.name:32} busy {th.busy(lo, hi) / 1e6:6.2f} s"
        )
    for th in t.named("CrRendererMain"):
        print(f"\nrenderer main thread (pid {th.pid}):")
        for kind, us in sorted(t.kinds(th, lo, hi).items(), key=lambda kv: -kv[1]):
            print(f"  {kind:36} {us / 1000:9.0f} ms")
        for label, ms in t.functions(th.pid, th.tid, lo, hi, top=15):
            print(f"    {ms:9.1f} ms  {label}")
    sys.exit(0)


if __name__ == "__main__":
    main()
