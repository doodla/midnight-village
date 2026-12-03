"""What each moment of a traced game was spent on: `causes.py <raw.json> <trace.json>`.

`just phone-frames --trace t.json --out o.json` keeps Chrome's trace beside the
run's numbers (`o.raw.json`). For each measured moment this prints, from the trace:
the page's main thread time by kind of work (trace.py's kinds), the functions the
script time was in (through `--map main.dart.js.map` when the build has one), the
graphics process's busy time, and the same for the moment's worst frame. The clocks
are tied by one mark the page makes and the trace holds.

The trace slows the phone: read shares and names here, and times from an untraced run.
"""

import argparse
import json
import sys

from trace import SourceMap, Trace, wasm_symbols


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

        def cut(a_ms, b_ms):
            a, b = zero + a_ms * 1000, zero + b_ms * 1000
            kinds = trace.kinds(main, a, b)
            return {
                "ms": round(b_ms - a_ms),
                "main_busy_ms": round(sum(kinds.values()) / 1000),
                "kinds_ms": {
                    k: round(v / 1000)
                    for k, v in sorted(kinds.items(), key=lambda kv: -kv[1])
                    if v >= 500
                },
                "gpu_busy_ms": round(trace.gpu_busy(a, b) / 1000),
                "groups_ms": trace.groups(pid, tid, a, b),
                "functions_ms": trace.functions(pid, tid, a, b, top),
            }

        for m in run["moments"]:
            row = {"name": m["name"], "kind": m["kind"], **cut(m["t0"], m["t1"])}
            frames = [f for f in rec["frames"] if m["t0"] <= f[0] < m["t1"]]
            row["frames"] = len(frames)
            if frames:
                worst = max(frames, key=lambda f: max(f[1], f[2]))
                row["worst_frame"] = cut(worst[0], worst[0] + max(worst[1], worst[2]))
            rows.append(row)
    return rows


def show(rows):
    for r in rows:
        print(f"\n{r['kind']} {r['name']}: {r['ms']} ms, {r['frames']} frames")
        for label, part in (("all of it", r), ("its worst frame", r.get("worst_frame"))):
            if not part:
                continue
            print(
                f"  {label}: main thread busy {part['main_busy_ms']} of {part['ms']} ms;"
                f" graphics process busy {part['gpu_busy_ms']} ms"
            )
            print("    " + "; ".join(f"{k} {v}" for k, v in part["kinds_ms"].items()))
            print("    by part: " + "; ".join(f"{k} {v}" for k, v in part["groups_ms"].items()))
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
    show(rows)
    if args.out:
        with open(args.out, "w") as f:
            json.dump(rows, f, indent=1)
    sys.exit(0)


if __name__ == "__main__":
    main()
