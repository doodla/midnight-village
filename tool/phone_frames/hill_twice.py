"""A game played twice on one page, each moment's first time beside its second
(`just hill --twice`): the arithmetic, no browser.

Chrome compiles a piece of the app when it is first run, so a first time costs more than
a second. The second game is the first again: Play again on the same page, the same
seats, roles and cards. What else is over by then is said under the table (`ELSE`).
`compiling` reads a traced game: how much of a moment's longest stretch was compiling.
"""

import sys
from pathlib import Path

import hill_score as hill

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "chrome_bench"))
from chrome_trace import Trace

FIGURES = ("work_ms", "longest_ms", "decoded")
# Work done the moment code is first run. The rest of Chrome's compiling is on
# threads of its own.
COMPILES = ("wasm.CompileLazy", "v8.compile", "V8.Compile")
ELSE = (
    "The second game has the same roles, seats and cards, on the same page. Not all of"
    " the difference is compiling: pictures are decoded by then, and what the app has"
    " taught once is gone (the ring on the card, the wave at night, the nudge at the"
    " vote, the seal on My night)."
)


def paired(raws):
    """[{moment, first, second, more}], the most own work saved first. `more` is each
    game's own difference (first less second), as median and range."""
    games = [(hill.game_of(raw), hill.game_of(raw, 2)) for raw in raws]
    rows = [
        {
            "moment": name,
            "first": {k: hill.spread([a[name][k] for a, _ in games]) for k in FIGURES},
            "second": {k: hill.spread([b[name][k] for _, b in games]) for k in FIGURES},
            "more": {
                k: hill.spread([a[name][k] - b[name][k] for a, b in games])
                for k in FIGURES
            },
        }
        for name in games[0][1]
    ]
    return sorted(rows, key=lambda r: -r["more"]["work_ms"]["median"])


def compiling(raw, path):
    """{moment: {first, second: {longest_ms, slices, ms}}} of a traced game: what was
    compiled inside the moment's longest stretch, on the page's own thread. `slices` and
    `ms` are None past the end of a trace Chrome cut short."""
    rec, trace = raw["runs"][0]["rec"], Trace(path)
    marks = [m for m in trace.marks if m[0] == rec["mark"]]
    if not marks:
        raise hill.NoNumber("the trace does not hold the page's mark")
    _, ts, pid, tid = marks[0]
    zero, thread = ts - rec["markAt"] * 1000, trace.threads[(pid, tid)]
    out = {}
    for nth, said in ((1, "first"), (2, "second")):
        for name, steps in hill.moments_of(raw, nth).items():
            ms, at = max(hill.longest(rec, s["t0"], s["t1"]) for s in steps)
            a, b = zero + at * 1000, zero + (at + ms) * 1000
            got = {"longest_ms": round(ms), "slices": None, "ms": None}
            if not trace.partial or b <= thread.last_end():
                spans = [
                    (max(a, s), min(b, e))
                    for s, e, what in thread.slices
                    if what.startswith(COMPILES) and s < b and e > a
                ]
                own = sum(e - s for s, e in hill.joined(spans)) / 1000
                got.update(slices=len(spans), ms=round(own, 1))
            out.setdefault(name, {})[said] = got
    return {name: got for name, got in out.items() if "second" in got}


def text(table, rows, games, compiled):
    """The table a person reads."""

    def cell(s):
        return f"{s['median']:.0f} ({s['low']:.0f}-{s['high']:.0f})"

    head = ["moment"]
    for what in ("own work ms", "longest stretch ms"):
        head += [f"{what}: first", "second", "first less second"]
    head.append("pictures decoded: first / second")
    if compiled:
        head += [f"traced, {n}: stretch ms, compiles, their ms"
                 for n in ("first", "second")]  # fmt: skip
    lines = [head, ["---"] * len(head)]
    for r in rows:
        line = [r["moment"]]
        for k in ("work_ms", "longest_ms"):
            line += [cell(r[side][k]) for side in ("first", "second", "more")]
        line.append(
            " / ".join(f"{r[s]['decoded']['median']:.0f}" for s in ("first", "second"))
        )
        for side in ("first", "second") if compiled else ():
            c = compiled[r["moment"]][side]
            cut = c["slices"] is None
            line.append(
                f"{c['longest_ms']}, "
                + ("past the trace's end" if cut else f"{c['slices']}, {c['ms']:.0f}")
            )
        lines.append(line)
    return "\n".join(
        [f"{table}: each moment's first time beside its second, {games} games, the median"
         " (lowest-highest), the most own work saved first",
         *("| " + " | ".join(r) + " |" for r in lines), ELSE]
        + (["The traced columns are one game of their own: tracing slows the phone, so"
            " its times are not numbers."] if compiled else [])
    )  # fmt: skip
