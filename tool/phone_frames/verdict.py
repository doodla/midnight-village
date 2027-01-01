"""Better, level or worse, per moment, from interleaved runs of two sides.

The rule (RULE, below, is what the table prints): a moment is better (or worse) only
when every run of one side beat every run of the other, and the gap between the
medians is wider than the spread either side's own runs show, and at least
FLOOR_SHARE of the base's median and FLOOR_MS. Anything else is level: "no measurable
difference". Why this and not a test of means: run-to-run noise on the slowed phone
is heavy-tailed (one run in ten is 30% off; one row is bimodal), so a mean or a t-test
is moved by one run. Order and the runs' own spread are not. The floor is also the
owner's test: under 10% (50 ms) of a tap, friends at the table do not notice.

The proof is same-code runs (`just speed-verdict origin/main origin/main`), which
must come out level on every moment. 13 such runs of main (28 Nov 2026, 23 moments,
CPU 4x, the heavy queue held alone), judged on every split into two sides: at 2 runs
a side a verdict called something in 87% of them, at 3 in 33%, at 4 (the default) in
5.2% (0.24% of moments), at 5 in 0.8%, at 6 in 0.1%. The one whole A/A verdict at 4
called every moment level. Plain non-overlap of ranges, simulated on the lab's own
noise, called something in 93% at 3 runs a side.

Those 13 runs were of the JavaScript build, the default until 24 Dec 2026. The rates are
not measured again on the WebAssembly build, the default now, whose noise may differ.

A small shift on every moment passes that rule every time (Flutter 3.50: head slower
on 16 of 16, 15 called level), so `across` reads all moments together: a sign test on
the paired medians, printed only, never a verdict.

Pure: no browser, no files. `speed_verdict.py` feeds it the runs.
"""

import math
import statistics

FLOOR_SHARE = 0.10
FLOOR_MS = 50
MIN_ACROSS = 6
LOPSIDED = 1 / 20
METRIC = {
    "tap": "tap.first_ms",
    "event": "first_change_ms",
    "cold": "content_ms",
    "confirmation": "confirmed_ms",
    "answer": "checked_ms",
    "draw": "drawing_ms_max",
}
WHAT = {
    "tap": "first control feedback",
    "event": "the first visible change",
    "cold": "screen content",
    "confirmation": "verified confirmation",
}
RULE = (
    "better/worse only when every run of one side beat every run of the other, by more"
    f" than either side's own spread and by at least {FLOOR_SHARE:.0%} of the base"
    f" (and {FLOOR_MS} ms); else level"
)


def side(values):
    return {
        "median": round(statistics.median(values)),
        "min": round(min(values)),
        "max": round(max(values)),
        "runs": [round(v) for v in values],
    }


def judge(base, head, floor_share=FLOOR_SHARE, floor_ms=FLOOR_MS):
    """One moment: {verdict, gap_ms, base, head, why}. `base` and `head` are its
    numbers (ms, lower is sooner), one per run, each side at least 2."""
    if len(base) < 2 or len(head) < 2:
        raise ValueError("a verdict needs at least 2 runs a side")
    b, h = side(base), side(head)
    gap = statistics.median(head) - statistics.median(base)
    spread = max(max(base) - min(base), max(head) - min(head))
    floor = max(floor_ms, floor_share * statistics.median(base))
    out = {"gap_ms": round(gap), "base": b, "head": h}
    if min(head) > max(base):
        direction = "worse"
    elif max(head) < min(base):
        direction = "better"
    else:
        out["verdict"] = "level"
        out["why"] = "the runs overlap"
        return out
    if abs(gap) <= spread:
        out["verdict"] = "level"
        out["why"] = (
            f"the gap ({abs(gap):.0f} ms) is inside the runs' own spread ({spread:.0f} ms)"
        )
        return out
    if abs(gap) < floor:
        out["verdict"] = "level"
        out["why"] = f"the gap ({abs(gap):.0f} ms) is under the floor ({floor:.0f} ms)"
        return out
    out["verdict"] = direction
    out["why"] = (
        f"every run {'sooner' if direction == 'better' else 'later'}, by {abs(gap):.0f} ms:"
        f" over the spread ({spread:.0f} ms) and the floor ({floor:.0f} ms)"
    )
    return out


def compare(moments, base_runs, head_runs, runs):
    """Every moment asked for, in order: its verdict, or `not measured` with why.

    `moments`: [{name, kind, plain}]. `base_runs`, `head_runs`: one dict per run,
    {"values": {name: ms}, "lost": {"at": name, "why": ...} or None, "failed": why or
    None}. A moment needs a number from each of `runs` runs a side."""
    out = []
    for m in moments:
        name = m["name"]
        row = {"name": name, "kind": m["kind"], "plain": m.get("plain", name)}
        row["metric"] = METRIC[m["kind"]]
        got, why = {}, []
        for label, side_runs in (("base", base_runs), ("head", head_runs)):
            values = [
                r["values"][name]
                for r in side_runs
                if r["values"].get(name) is not None
            ]
            got[label] = values
            if len(values) < runs:
                why.append(
                    f"{label}: {len(values)} of {runs} runs measured it"
                    + _reasons(side_runs, name)
                )
        if why:
            row["verdict"] = "not measured"
            row["why"] = "; ".join(why)
            for label in ("base", "head"):
                if got[label]:
                    row[label] = side(got[label])
        else:
            row.update(judge(got["base"][:runs], got["head"][:runs]))
        out.append(row)
    return out


def compare_readings(pool, runs, field, kind, moments=None):
    """Use the same paired rule on the verified answers or observed drawings.
    Sparse screens can draw on just one build. Do not substitute a zero."""
    if moments is None:
        names = dict.fromkeys(
            name for side in pool.values() for run in side for name in run[field]
        )
        moments = [{"name": name} for name in names]

    def readings(label):
        return [dict(r, values=r[field]) for r in pool[label]]

    return compare(
        [dict(m, kind=kind) for m in moments], readings("base"), readings("head"), runs
    )


def _reasons(side_runs, name):
    said = []
    for r in side_runs:
        if r.get("failed"):
            said.append(r["failed"])
        elif r.get("lost") and r["values"].get(name) is None:
            said.append(f"lost at {r['lost']['at']!r}: {r['lost']['why']}")
        elif r["values"].get(name) is None and not r.get("lost"):
            said.append("the run kept no number for it")
    uniq = list(dict.fromkeys(said))
    return f" ({'; '.join(uniq)})" if uniq else ""


def _seconds(ms):
    ms = abs(ms)
    if ms < 95:
        return f"{ms:.0f} ms"
    return f"{ms / 1000:.1f} s"


def sign_test(up, down):
    """Two-sided exact sign test: the chance of a split at least this lopsided if
    each moment were a coin toss (ties already dropped)."""
    n = up + down
    if n == 0:
        return 1.0
    tail = sum(math.comb(n, i) for i in range(min(up, down) + 1))
    return min(1.0, 2 * tail / 2**n)


def _one_in(chance):
    n = 1 / chance
    digits = max(0, len(str(round(n))) - 2)
    return f"{round(n, -digits):,.0f}"


def across(results):
    """Every moment measured on both sides, read together: how many are slower on
    head, how many faster, the median ratio, and the sign test's chance. A small
    shift on every moment passes the per-moment rule each time; this says so."""
    pairs = [
        (r["base"]["median"], r["head"]["median"])
        for r in results
        if r["verdict"] != "not measured" and r["base"]["median"] > 0
    ]
    slower = sum(1 for b, h in pairs if h > b)
    faster = sum(1 for b, h in pairs if h < b)
    n = len(pairs)
    out = {
        "measured": n,
        "slower": slower,
        "faster": faster,
        "equal": n - slower - faster,
    }
    if not n:
        return {**out, "ratio": None, "chance": None, "direction": None, "line": None}
    ratio = statistics.median(h / b for b, h in pairs)
    word = "slower" if ratio > 1 else "faster"
    typical = (
        f"typically {abs(ratio - 1):.0%} {word}" if ratio != 1 else "typically equal"
    )
    ways = [("slower", slower), ("faster", faster), ("equal", out["equal"])]
    if faster > slower:
        ways[:2] = ways[1::-1]
    counts = ", ".join(
        f"{w} on {k}" + (f" of {n}" if i == 0 else "")
        for i, (w, k) in enumerate(ways)
        if i == 0 or k
    )
    out["ratio"] = round(ratio, 3)
    out["typical"] = f"{abs(ratio - 1):.0%}"
    if n < MIN_ACROSS:
        line = f"head is {counts} ({typical}); too few moments for odds."
        return {
            **out,
            "chance": None,
            "direction": None,
            "line": f"Across moments: {line}",
        }
    chance = sign_test(slower, faster)
    out["chance"] = chance
    if chance > LOPSIDED:
        line = f"no consistent direction: {counts}."
        return {**out, "direction": None, "line": f"Across moments: {line}"}
    line = (
        f"head is {counts} ({typical}). If the two builds were equal, that many the same"
        f" way would happen by chance about 1 time in {_one_in(chance)}; moments share"
        " runs, so read the odds as rough."
    )
    out["direction"] = "slower" if slower > faster else "faster"
    return {**out, "line": f"Across moments: {line}"}


def sentence(results):
    """One plain sentence for the owner: what got sooner, what got later, the rest
    level; when the moments lean one way together (across), that comes first."""
    groups = {"better": {}, "worse": {}}
    for r in results:
        if r["verdict"] in groups:
            subject = f"{r['plain']} shows {WHAT[r['kind']]}"
            groups[r["verdict"]].setdefault(subject, []).append(r["gap_ms"])
    parts = []
    for verdict, word in (("better", "sooner"), ("worse", "later")):
        for plain, gaps in groups[verdict].items():
            parts.append(f"{plain} about {_seconds(statistics.median(gaps))} {word}")
    unmeasured = sum(1 for r in results if r["verdict"] == "not measured")
    if unmeasured == len(results):
        return "No moment had enough measurements on both builds."
    lean = across(results)
    if lean["direction"]:
        many = lean[lean["direction"]]
        who = (
            "Every measured moment is"
            if many == lean["measured"]
            else f"{many} of {lean['measured']} measured moments are"
        )
        text = f"{who} {lean['direction']}, typically {lean['typical']}; "
        text += (
            _join(parts) + ", beyond the noise"
            if parts
            else "no one moment is beyond its own noise"
        )
    elif not parts:
        text = "No measurable difference: everything measured is level"
    else:
        text = _join(parts)
        text = text[0].upper() + text[1:]
        if any(r["verdict"] == "level" for r in results):
            text += "; everything else is level"
    if unmeasured:
        text += f" ({unmeasured} moment{'s' if unmeasured > 1 else ''} could not be measured)"
    return text + "."


def _join(parts):
    if len(parts) == 1:
        return parts[0]
    return ", ".join(parts[:-1]) + " and " + parts[-1]


def table(results, base_label, head_label):
    head = f"{'moment':46} {'metric (ms)':15} {'verdict':12} {base_label[:22]:>22} {head_label[:22]:>22} {'gap':>7}"
    lines = [head, "-" * len(head)]
    for r in results:

        def cell(s):
            if not s:
                return "-"
            return f"{s['median']} ({s['min']}-{s['max']})"

        gap = f"{r['gap_ms']:+d}" if "gap_ms" in r else ""
        lines.append(
            f"{r['name'][:46]:46} {METRIC[r['kind']]:15} {r['verdict']:12} {cell(r.get('base')):>22}"
            f" {cell(r.get('head')):>22} {gap:>7}"
        )
        if r["verdict"] == "not measured":
            lines.append(f"{'':62}   {r['why']}")
    return "\n".join(lines)


def target_summary(sides):
    """The base can miss a limit. Both sides need complete measurements."""
    issues = []
    passed = True
    for label, side in sides.items():
        for run in side.runs:
            score = run["targets"]
            if score["status"] == "pass":
                continue
            if (
                label == "head"
                or score["status"] != "miss"
                or score["missing"]
                or score["reason"]
            ):
                passed = False
            metrics = ", ".join(score["misses"] + score["missing"])
            affected = " · ".join(filter(None, (metrics, score["reason"])))
            issues.append(
                f"{run['name']} {score['status']}"
                + (f" ({affected})" if affected else "")
            )
    return passed, "Absolute targets · " + (" / ".join(issues) or "all attempts passed")
