#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""What each moment of a traced game was spent on: `tool/chrome_bench/causes.py <raw.json> <trace.json>`.

`just phone-frames --trace t.json --out o.json` keeps Chrome's trace beside the
run's numbers (`o.raw.json`). For each measured moment this prints, from the trace:
the page's main thread time by kind of work (chrome_trace.py's kinds), the functions the
script time was in (through `--map main.dart.js.map` when the build has one), the
page's drawing thread (a --wasm build draws on a worker of the page's process: its busy
time by kind and its functions; a build that draws on the main thread has none), the
graphics process's busy time, the frame's phases (build, layout, paint, torn edges, text
layout, picture decoding: phases.py) and the same for the moment's worst frame.
The compositor counts use the page's renderer and the end of each presentation.
The image resizer runs on a separate worker when present. This report ends
with the ranking: every moment's phases in one table, the dearest first. The clocks are
tied by one mark the page makes and the trace holds.

The trace slows the phone: read shares and names here, and times from an untraced run.
"""

import argparse
import json
import sys
from collections import defaultdict
from urllib.parse import urlsplit

import compositor
import phases
from chrome_trace import GPU_WAIT, SourceMap, Trace, wasm_symbols

WORKER = "DedicatedWorker thread"
UNKNOWN = {
    "worker_busy_ms": None,
    "worker_kinds_ms": None,
    "worker_groups_ms": None,
    "worker_functions_ms": None,
}


def drawing(trace, pid, a, b, top):
    """The page's drawing thread in [a, b): None (never 0) where the trace does not
    know it, as the graphics number; `no_drawing_thread` for a build without one."""
    keys, art = [], []
    urls = getattr(trace, "worker_urls", {})
    for key, name in trace.names.items():
        if name == WORKER and key[0] == pid:
            path = urlsplit(urls.get(key, "")).path
            (art if path.endswith("/art_resize.js") else keys).append(key)
    result = _workers(trace, keys, a, b, top)
    if art:
        resize = _workers(trace, art, a, b, top)
        result.update({f"art_{k}": v for k, v in resize.items()})
    return result


def _workers(trace, keys, a, b, top):
    if not keys:
        return {**UNKNOWN, "no_drawing_thread": True}
    workers = [trace.threads.get(k) for k in keys]
    if trace.partial and any(w is None or b > w.last_end() for w in workers):
        return dict(UNKNOWN)
    kinds, groups, functions = defaultdict(float), defaultdict(float), []
    for key, w in zip(keys, workers, strict=True):
        for k, us in (trace.kinds(w, a, b) if w else {}).items():
            kinds[k] += us
        for g, ms in trace.groups(*key, a, b).items():
            groups[g] += ms
        functions += trace.functions(*key, a, b, top)
    return {
        "worker_busy_ms": round(sum(kinds.values()) / 1000),
        "worker_kinds_ms": {
            k: round(v / 1000) for k, v in sorted(kinds.items(), key=lambda kv: -kv[1])
        },
        "worker_groups_ms": dict(sorted(groups.items(), key=lambda kv: -kv[1])),
        "worker_functions_ms": sorted(functions, key=lambda f: -f[1])[:top],
    }


def cut(trace, top, zero, main, pid, tid, a_ms, b_ms):
    a, b = zero + a_ms * 1000, zero + b_ms * 1000
    if not trace.holds(a, b, main):
        # Past what the trace recorded: never read as a moment of no work.
        return {"ms": round(b_ms - a_ms), "outside_trace": True}
    kinds = trace.kinds(main, a, b)
    gpu = trace.gpu_busy(a, b)
    busy = sum(kinds.values()) / 1000
    blocked = kinds.get(GPU_WAIT, 0) / 1000
    parts = trace.groups(pid, tid, a, b)
    track = trace.compositors.get(pid)
    return {
        "ms": round(b_ms - a_ms),
        # From the trace's slices: the thread was in a task.
        "main_busy_ms": round(busy),
        "blocked_ms": round(blocked),
        "processor_ms": round(busy - blocked),
        "idle_ms": round(b_ms - a_ms - busy),
        "kinds_ms": {
            k: round(v / 1000) for k, v in sorted(kinds.items(), key=lambda kv: -kv[1])
        },
        "gpu_busy_ms": None if gpu is None else round(gpu / 1000),
        "compositor": None if trace.partial or track is None else track.counts(a, b),
        # From the profiler's samples, a second measure of the same time: it
        # cannot tell blocked from working inside the hand-over.
        "groups_ms": parts,
        "sampled_ms": sum(parts.values()),
        "phases_ms": phases.spent(trace.stacks.get((pid, tid), []), a, b),
        "functions_ms": trace.functions(pid, tid, a, b, top),
        **drawing(trace, pid, a, b, top),
    }


def moment_rows(raw, trace, top):
    rows = []
    for run in raw["runs"]:
        rec = run["rec"]
        mark = next((m for m in trace.marks if m[0] == rec.get("mark")), None)
        main = trace.threads.get(mark[2:]) if mark else None
        if mark is not None and main is not None:
            _, ts, pid, tid = mark
            zero = ts - rec["markAt"] * 1000  # trace µs at the page's time 0

        for m in run["moments"]:
            frames = [f for f in rec["frames"] if m["t0"] <= f[0] < m["t1"]]
            row = {"name": m["name"], "kind": m["kind"], "frames": len(frames)}
            # A full buffer can lose a later page altogether. Keep its moments
            # visible and out of the ranking even if earlier pages were traced.
            if main is None:
                rows.append(
                    {
                        **row,
                        "ms": round(m["t1"] - m["t0"]),
                        "outside_trace": True,
                        "missing_page": True,
                    }
                )
                continue
            row.update(cut(trace, top, zero, main, pid, tid, m["t0"], m["t1"]))
            if frames and not row.get("outside_trace"):
                worst = max(frames, key=lambda f: max(f[1], f[2]))
                row["worst_frame"] = cut(
                    trace,
                    top,
                    zero,
                    main,
                    pid,
                    tid,
                    worst[0],
                    worst[0] + max(worst[1], worst[2]),
                )
            rows.append(row)
    return rows


def is_outside(row):
    return bool(
        row.get("outside_trace") or (row.get("worst_frame") or {}).get("outside_trace")
    )


def gpu_said(ms):
    return "NOT IN THE TRACE" if ms is None else f"{ms} ms"


def worker_said(part):
    if part.get("no_drawing_thread"):
        return "no drawing thread"
    if part["worker_busy_ms"] is None:
        return "drawing thread busy NOT IN THE TRACE"
    said = [f"drawing thread busy {part['worker_busy_ms']} ms"]
    for label, values in (
        ("by kind", part["worker_kinds_ms"]),
        ("by part", part["worker_groups_ms"]),
    ):
        if values:
            said.append(
                f"{label} " + "; ".join(f"{k} {round(v)}" for k, v in values.items())
            )
    return ": ".join(said[:2]) + "".join(f"; {s}" for s in said[2:])


def show(rows):
    for r in rows:
        print(f"\n{r['kind']} {r['name']}: {r['ms']} ms, {r['frames']} page callbacks")
        if r.get("outside_trace"):
            why = (
                "missing page clock or main thread"
                if r.get("missing_page")
                else "trace ends before this moment"
            )
            print(f"  NOT IN THE TRACE ({why})")
            continue
        for label, part in (
            ("all of it", r),
            ("its worst frame", r.get("worst_frame")),
        ):
            if part and part.get("outside_trace"):
                print(f"  {label}: NOT IN THE TRACE")
                continue
            if not part:
                continue
            print(
                f"  {label}: {part['ms']} ms = processor {part['processor_ms']}"
                f" + blocked on graphics {part['blocked_ms']} + idle {part['idle_ms']};"
                f" graphics process busy {gpu_said(part['gpu_busy_ms'])}"
            )
            print("    " + compositor.said(part["compositor"]))
            print(
                "    by kind: "
                + "; ".join(f"{k} {v}" for k, v in part["kinds_ms"].items())
            )
            print(
                f"    by part (samples, {part['sampled_ms']} ms against"
                f" {part['main_busy_ms']} busy: {part['main_busy_ms'] - part['sampled_ms']}"
                " apart): "
                + "; ".join(f"{k} {v}" for k, v in part["groups_ms"].items())
            )
            print(f"    by phase, overlapping: {phases.said(part['phases_ms'])}")
            for fn, ms in part["functions_ms"]:
                print(f"      {ms:8.1f} ms  {fn}")
            print("    " + worker_said(part))
            for fn, ms in part["worker_functions_ms"] or []:
                print(f"      {ms:8.1f} ms  {fn}")
            if "art_worker_busy_ms" in part:
                print(
                    f"    art resize worker busy {gpu_said(part['art_worker_busy_ms'])}"
                )


def main():
    a = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    a.add_argument("raw")
    a.add_argument("trace")
    a.add_argument("--map", default="")
    a.add_argument("--wasm-symbols", default="")
    a.add_argument("--top", type=int, default=8)
    a.add_argument("--out", default="")
    args = a.parse_args()
    with open(args.raw) as f:
        raw = json.load(f)
    trace = Trace(
        args.trace,
        SourceMap(args.map) if args.map else None,
        wasm_symbols(args.wasm_symbols) if args.wasm_symbols else None,
    )
    rows = moment_rows(raw, trace, args.top)
    if not rows or all(r.get("missing_page") for r in rows):
        print(
            "[causes] no page has both a clock mark and a main thread in the trace",
            file=sys.stderr,
        )
        sys.exit(2)
    if trace.partial:
        print(
            "[causes] Chrome cut this trace short (its buffer filled): moments past its end have no numbers"
        )
    show(rows)
    print("\n" + phases.ranking(rows))
    if args.out:
        with open(args.out, "w") as f:
            json.dump(rows, f, indent=1)
    # 3: some moment asked for is not in the trace (said above, never a zero).
    sys.exit(3 if any(is_outside(r) for r in rows) else 0)


if __name__ == "__main__":
    main()
