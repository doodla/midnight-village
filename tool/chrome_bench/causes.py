#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
"""What each moment of a traced game was spent on: `tool/chrome_bench/causes.py <raw.json> <trace.json>`.

`just phone-frames --trace t.json --out o.json` keeps Chrome's trace beside the
run's numbers (`o.raw.json`). For each measured moment this prints, from the trace:
the page's main thread time by kind of work (chrome_trace.py's kinds), the functions the
script time was in (through `--map main.dart.js.map` when the build has one), the
graphics process's busy time, and the same for the moment's worst frame. The clocks
are tied by one mark the page makes and the trace holds.

The trace slows the phone: read shares and names here, and times from an untraced run.
"""

import argparse
import json
import sys

from chrome_trace import GPU_WAIT, SourceMap, Trace, wasm_symbols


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
        # From the profiler's samples, a second measure of the same time: it
        # cannot tell blocked from working inside the hand-over.
        "groups_ms": parts,
        "sampled_ms": sum(parts.values()),
        "functions_ms": trace.functions(pid, tid, a, b, top),
    }


def moment_rows(raw, trace, top):
    rows = []
    for run in raw["runs"]:
        rec = run["rec"]
        mark = [m for m in trace.marks if m[0] == rec.get("mark")]
        if not mark:
            continue
        _, ts, pid, tid = mark[0]
        zero = ts - rec["markAt"] * 1000  # trace µs at the page's time 0
        main = trace.threads.get((pid, tid))
        if main is None:
            continue

        for m in run["moments"]:
            row = {
                "name": m["name"],
                "kind": m["kind"],
                **cut(trace, top, zero, main, pid, tid, m["t0"], m["t1"]),
            }
            frames = [f for f in rec["frames"] if m["t0"] <= f[0] < m["t1"]]
            row["frames"] = len(frames)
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


def show(rows):
    for r in rows:
        print(f"\n{r['kind']} {r['name']}: {r['ms']} ms, {r['frames']} frames")
        if r.get("outside_trace"):
            print("  NOT IN THE TRACE (it ends before this moment): no numbers")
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
            for fn, ms in part["functions_ms"]:
                print(f"      {ms:8.1f} ms  {fn}")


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
    if not rows:
        print("[causes] the trace holds none of the run's clock marks", file=sys.stderr)
        sys.exit(2)
    if trace.partial:
        print(
            "[causes] Chrome cut this trace short (its buffer filled): moments past its end have no numbers"
        )
    show(rows)
    if args.out:
        with open(args.out, "w") as f:
            json.dump(rows, f, indent=1)
    # 3: some moment asked for is not in the trace (said above, never a zero).
    sys.exit(3 if any(is_outside(r) for r in rows) else 0)


if __name__ == "__main__":
    main()
