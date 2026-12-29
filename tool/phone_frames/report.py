"""The numbers for each moment of the game, and the budgets they are held to.

A moment is a resting screen, a transition, a tap or a drag. Drag windows run
through settling after release. We time animation frame callbacks through
the next task and count those over 16.7 and 50 ms. Multiple callbacks can share
a display frame. We also record the drawing worker's separate round trips,
the worst callback, the long tasks (count and total ms), the long
animation frames, and the time to its content. From pointerdown, tap.first_ms
measures the first captured change above 0.2% of the touched control. tap.answer_ms
times when the mapped answer first stays visible through settling. tap.final_ms
is the last substantial visual change (above 3% of the screen or 5% of the control).
An animation can cause either. tap.server_ms is the first relevant reply, even
an error. tap.action_2xx_ms is the first successful game action reply.
"""

import itertools
import json
import math

import api_link
import bar
import event_timing
import lab_vitals
import runtime_events
from bar import BUDGETS, FRAME
from bar import hold as _hold
from bar import opening as _opening
from checks import count_action

DEFAULT_TAP_MS = 70


GAVE_UP = "the wait gave up: not its end"


def run_profile(args, network, plan, games):
    """Settings saved in the raw recording and reused on replay."""
    return {
        "cpu": args.cpu,
        "dpr": args.dpr,
        "width": args.width,
        "tap_ms": getattr(args, "tap_ms", DEFAULT_TAP_MS),
        "net": network,
        **({"api_link": api_link.MODE} if getattr(args, "api_link", False) else {}),
        "table": args.table,
        "guest": args.guest,
        "asked": sorted(plan.names) if plan.names else None,
        "games": games,
        "seed": args.seed,
        "memory": args.memory,
        **({"lab_vitals": True} if getattr(args, "vitals_js", "") else {}),
        "film": bool(args.film),
        "trace": bool(args.trace),
        "slow_at": args.slow_at,
        "deck_scroll": args.deck_scroll,
    }


def window(rec, a, b):
    frames = [f for f in rec["frames"] if a <= f[0] < b]
    spans = [max(f[1], f[2]) for f in frames]
    lts = [t for t in rec["lt"] if a <= t[0] < b]
    loafs = [x for x in rec["loaf"] if a <= x["start"] < b]
    top = {}
    for x in loafs:
        for s in x["scripts"]:
            key = f"{s['type']}:{s['inv']}"
            top[key] = top.get(key, 0) + s["dur"]
    return {
        "seconds": round((b - a) / 1000, 2),
        "frames": len(frames),
        "over16": sum(1 for s in spans if s > FRAME),
        "over50": sum(1 for s in spans if s > 50),
        "worst_ms": round(max(spans, default=0), 1),
        "frame_ms_median": round(sorted(spans)[len(spans) // 2], 1) if spans else 0,
        "longtasks": len(lts),
        "longtask_ms": round(sum(t[1] for t in lts)),
        "loaf": len(loafs),
        "loaf_worst_ms": round(max((x["dur"] for x in loafs), default=0)),
        "loaf_scripts": dict(sorted(top.items(), key=lambda kv: -kv[1])[:3]),
    }


def _percentiles(name, observations, places=1):
    """Nearest rank on individual samples, never an average of moment percentiles."""
    values = sorted(observations)

    def rank(p):
        if not values:
            return None
        value = values[math.ceil(len(values) * p / 100) - 1]
        return value if places is None else round(value, places)

    return {f"{name}_ms_p{p}": rank(p) for p in (50, 95)}


def _draws(rec, a, b):
    # Render request through the return message on the main thread, including
    # queueing. Both ends must be in this moment.
    return [
        end - start
        for start, end in (rec.get("owed") or {}).get("jobs", ())
        if a <= start <= end < b
    ]


def _pictures(rec, a, b):
    pictures = [t for t in rec.get("compositor_ms", ()) if a <= t < b]
    return len(pictures), [y - x for x, y in itertools.pairwise(pictures)]


def drawing(rec, a, b):
    """Optional observations for this moment. Keep the two heaps separate.

    Screencast skips frames and may include pauses (a held card, for example).
    Its intervals describe captured pictures, never a device refresh rate.
    Old raw files can be replayed and a short tap may have no heap sample.
    """
    observed = {}
    jobs = _draws(rec, a, b)
    if jobs:
        observed["drawing_jobs"] = len(jobs)
        # A rounded 16.7 ms could be on either side of the 60 Hz limit.
        observed.update(_percentiles("drawing", jobs, places=None))
        observed["drawing_ms_max"] = round(max(jobs), 1)
    pictures, gaps = _pictures(rec, a, b)
    if pictures:
        observed["captured_frames"] = pictures
        if gaps:
            observed.update(_percentiles("capture_gap", gaps))
    memory = [row for row in rec.get("mem", ()) if a <= row[0] < b]
    if memory:
        observed["memory_samples"] = len(memory)
        for column, field in ((1, "js_heap"), (2, "drawing_heap")):
            peak = max(row[column] for row in memory)
            if peak:
                observed[field + "_peak_bytes"] = peak
    return observed


def measure(rec, moments):
    rows = []
    for m in moments:
        row = {"name": m["name"], "kind": m["kind"], **window(rec, m["t0"], m["t1"])}
        for k in (
            "content_ms",
            "answer_expected",
            "trigger_done_ms",
            "answer_ms",
            "first_change_ms",
            "steps",
            "tap",
            "note",
            "gave_up",
        ):
            if k in m:
                row[k] = m[k]
        if m["kind"] == "drag":
            row["drag_ms"] = round(m["note"]["lift"] - m["t0"])
        if m.get("tap") and count_action(m["name"]):
            # Old films only checked the whole button. Don't pool those
            # matches with samples checked for the seal and count.
            tap = row["tap"] = dict(m["tap"])
            if tap.get("count_checked") is not True:
                tap["answer_ms"] = None
            if tap.get("answer_ms") is not None:
                a = m["t0"]
                jobs = (rec.get("owed") or {}).get("jobs", ())
                # A submitted picture can still be in the worker when
                # Chrome takes the screenshot. It cannot prove a count.
                tap["completed_draw_start_ms"] = max(
                    (
                        round(start - a)
                        for start, end in jobs
                        if a <= start <= end and round(end - a) <= tap["answer_ms"]
                    ),
                    default=None,
                )
        row.update(drawing(rec, m["t0"], m["t1"]))
        rows.append(row)
    return rows


def _summary(runs, rows):
    """Pool selected gameplay moments on their own page clocks. Keep opening
    content apart. Memory covers each page's whole lifetime, including startup
    and setup for selected moments. Pages run in sequence so heaps never add.
    """
    play = [r for r in rows if not _opening(r)]
    drags = [r["drag_ms"] for r in play if r["kind"] == "drag"]
    taps = [r["tap"] for r in play if r.get("tap")]
    presses = [t for t in taps if not _hold(t)]
    first = [t["first_ms"] for t in taps if t.get("first_ms") is not None]
    answers = [t["answer_ms"] for t in presses if t.get("answer_ms") is not None]
    last = [t["final_ms"] for t in presses if t.get("final_ms") is not None]
    callbacks = sum(r["frames"] for r in play)
    draws, gaps, memory, retained = [], [], [], []
    for run in runs:
        rec = run["rec"]
        memory.extend(rec.get("mem", ()))
        used = (rec.get("after_gc") or {}).get("heap", {}).get("usedSize")
        if used:
            retained.append(used)
        for m in run["moments"]:
            if not _opening(m):
                a, b = m["t0"], m["t1"]
                draws.extend(_draws(rec, a, b))
                gaps.extend(_pictures(rec, a, b)[1])
    return {
        "pages": len(runs),
        **(
            {"lab_vitals_by_page": lab_vitals.pages(runs)}
            if any("lab_vitals" in r["rec"] for r in runs)
            else {}
        ),
        "event_timing_by_page": [
            event_timing.by_moment(run["rec"].get("event_timing"), run["moments"])
            for run in runs
        ],
        "moments": len(rows),
        "opening_content_ms": [r["content_ms"] for r in rows if _opening(r)] or None,
        **({"drags": len(drags), **_percentiles("drag", drags)} if drags else {}),
        "taps": len(taps) or None,
        "tap_first_samples": len(first) or None,
        **_percentiles("tap_first", first),
        "taps_excluding_holds": len(presses) or None,
        "tap_answer_samples": len(answers) or None,
        **_percentiles("tap_answer", answers),
        "tap_last_visual_change_samples": len(last) or None,
        **_percentiles("tap_last_visual_change", last),
        "callbacks": callbacks or None,
        "over16": sum(r["over16"] for r in play) if callbacks else None,
        "over50": sum(r["over50"] for r in play) if callbacks else None,
        "drawing_jobs": len(draws) or None,
        **_percentiles("drawing", draws, 2),
        "capture_gaps": len(gaps) or None,
        **_percentiles("capture_gap", gaps),
        "memory_samples": len(memory) or None,
        "js_heap_peak_bytes": max((m[1] for m in memory if m[1]), default=None),
        "drawing_heap_peak_bytes": max((m[2] for m in memory if m[2]), default=None),
        "after_gc_pages": len(retained) or None,
        "js_heap_after_gc_bytes": max(retained, default=None),
    }


def _unmeasured(recording, profile, rows):
    if recording.get("lost"):
        return "a step was lost"
    if recording.get("gave_up") or any(r.get("gave_up") for r in rows):
        return "a wait gave up"
    if not rows or any(not run["moments"] for run in recording["runs"]):
        return "no measured moments on a page"
    expected = profile.get("expected") or profile.get("asked") or ()
    if set(expected) - {r["name"] for r in rows}:
        return "missing moments"
    if any(r.get("content_ms") is None for r in rows if r["kind"] == "transition"):
        return "missing content"
    if profile.get("trace") or profile.get("slow_at"):
        return "Chrome tracing or slowed motion was enabled"
    return None


def results(recording, profile):
    """The same report on a fresh run and on --analyse of its saved recording."""
    runs = recording["runs"]
    rows = [row for run in runs for row in measure(run["rec"], run["moments"])]
    events = None
    if runs and (
        runtime_events.expected(profile)
        or any("runtime_events" in run["rec"] for run in runs)
    ):
        events = runtime_events.checked(
            [run["rec"].get("runtime_events") for run in runs], len(runs)
        )
    proof = {}
    if "link_counters" in recording:
        proof["link_counters"] = api_link.checked(recording["link_counters"])
    reason = (
        runtime_events.problem(events)
        or api_link.problem({**profile, **proof, "rows": rows})
        or _unmeasured(recording, profile, rows)
    )
    result = {
        **profile,
        **proof,
        "profile_recorded": "profile" in recording,
        "gpu": recording["gpu"],
        "ran": recording.get("ran"),
        "gave_up": recording.get("gave_up", []),
        "budgets": BUDGETS,
        "rows": rows,
        **({"runtime_by_page": events} if events is not None else {}),
        "lost": recording.get("lost"),
        "checked": recording.get("checked", {}),
        "summary": None if reason else _summary(runs, rows),
        "summary_unavailable": reason,
    }
    rating = bar.evaluate(result)
    return {"bar": rating, **result, "over": over_budget(rows, rating["checks"])}


def overview(result):
    """A short shared introduction for the terminal and Markdown reports."""
    s = result["summary"]
    intro = bar.render(result["bar"]) + "\n\n"
    intro += (
        ""
        if result["profile_recorded"]
        else "Original settings unknown. Profile supplied at replay.\n\n"
    )
    if result.get("tap_ms") is not None:
        intro += f"Requested tap duration {result['tap_ms']} ms. Scripted holds are unchanged.\n\n"
    if not s:
        return (
            intro
            + f"Run summary unavailable ({result['summary_unavailable']}). Rows are diagnostic only."
        )

    def pair(key, count, total=None):
        if not s[count]:
            return "n/a"
        n = f"{s[count]}/{s[total]}" if total else s[count]
        return f"{s[key + '_ms_p50']:g} / {s[key + '_ms_p95']:g} ms ({n})"

    def mib(field):
        return f"{s[field] / 2**20:.2f} MiB" if s[field] else "n/a"

    def count(n, word):
        return f"{n} {word}" if n == 1 else f"{n} {word}s"

    lines = [
        f"Run summary for {count(s['moments'], 'moment')} on {count(s['pages'], 'page')}. "
        "Time pairs show p50 / p95."
    ]
    if s["opening_content_ms"]:
        lines.append(
            "- Opening content in page order "
            + ", ".join(f"{ms} ms" for ms in s["opening_content_ms"])
        )
    if s.get("drags"):
        lines.append(
            f"- Deck drag through release {pair('drag', 'drags')}. "
            "Drawing and capture measurements include settling after release."
        )
    if s["taps"]:
        lines.extend(
            [
                f"- First visual feedback on the control {pair('tap_first', 'tap_first_samples', 'taps')}",
                "- Mapped answer excluding holds "
                f"{pair('tap_answer', 'tap_answer_samples', 'taps_excluding_holds')}",
                "- Last substantial visual change excluding holds "
                f"{pair('tap_last_visual_change', 'tap_last_visual_change_samples', 'taps_excluding_holds')}. "
                "An animation can cause this. Server acknowledgement is separate.",
            ]
        )
    lines.extend(
        [
            "- Gameplay callbacks excluding opening "
            + (
                f"{s['callbacks']} ({s['over16']} over 16.7 ms, {s['over50']} over 50 ms)"
                if s["callbacks"]
                else "n/a"
            ),
            f"- Gameplay skwasm round trips {pair('drawing', 'drawing_jobs')}"
            f", capture gaps including pauses {pair('capture_gap', 'capture_gaps')}",
            "- Whole-page peaks "
            + (
                f"({count(s['memory_samples'], 'sample')}) JS heap {mib('js_heap_peak_bytes')}, "
                f"drawing capacity {mib('drawing_heap_peak_bytes')}"
                if s["memory_samples"]
                else "n/a (use --memory)"
            ),
            f"- Largest page JS heap after GC {mib('js_heap_after_gc_bytes')}"
            + (
                f" ({s['after_gc_pages']}/{s['pages']} measured)"
                if s["after_gc_pages"]
                else ""
            ),
        ]
    )
    lines.extend(event_timing.describe(s["event_timing_by_page"]))
    lines.extend(lab_vitals.describe(s.get("lab_vitals_by_page")))
    return intro + "\n".join(lines)


def over_budget(rows, checks=None):
    """The existing chronological list, using the same thresholds as the panel."""
    if checks is None:
        checks = bar.evaluate({"rows": rows})["checks"]
    # Keep the established callback-first order within each moment.
    keys = dict.fromkeys(("worst_frame_ms", "over16_share", *checks))
    over = []
    for r in rows:
        name = r["name"]
        for key in keys:
            c = checks[key]
            value = c["misses"].get(name)
            if value is None:
                continue
            detail = (
                f"{r['over16']} of {r['frames']} callbacks over 16.7 ms"
                if key == "over16_share"
                else f"{c['label'].lower()} {value:g} {c['unit']}"
            )
            over.append(f"{r['kind']} {name}: {detail}")
    return over


def table(rows):
    head = (
        f"{'moment':44} {'s':>5} {'callbacks':>9} {'>16.7':>5} {'>50':>4} {'worst':>6} "
        f"{'LT':>3} {'LTms':>5} {'draws':>5} {'max ms':>6} {'settle':>7} "
        f"{'tap1st':>6} {'answer':>6} {'last visual':>11} "
        f"{'reply':>5} {'action 2xx':>10}"
    )
    lines = [head]
    for r in rows:
        tap = r.get("tap") or {}

        def n(v):
            return "-" if v is None else str(round(v))

        lines.append(
            f"{(r['kind'][0] + ' ' + r['name'])[:44]:44} {r['seconds']:>5} "
            f"{r['frames']:>9} {r['over16']:>5} {r['over50']:>4} {r['worst_ms']:>6} "
            f"{r['longtasks']:>3} {r['longtask_ms']:>5} "
            f"{r.get('drawing_jobs', 0):>5} {n(r.get('drawing_ms_max')):>6} "
            f"{n(r.get('content_ms')):>7} "
            f"{n(tap.get('first_ms')) if tap else '':>6} "
            f"{n((tap or r).get('answer_ms')):>6} "
            f"{n(tap.get('final_ms')) if tap else '':>11} "
            f"{n(tap.get('server_ms')) if tap else '':>5} "
            f"{n(tap.get('action_2xx_ms')) if tap else '':>10}"
            + (f"  <- {GAVE_UP}" if r.get("gave_up") else "")
        )
    return "\n".join(lines)


def markdown(rows):
    out = [
        "| moment | s | callbacks | >16.7 ms | >50 ms | worst callback ms | long tasks | LT ms "
        "| draws | longest draw ms | transition settle ms | first control change ms "
        "| mapped answer ms | last visual change ms | reply ms "
        "| action 2xx ms | feedback before reply? |",
        "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|",
    ]
    for r in rows:
        tap = r.get("tap") or {}
        cells = [
            f"{r['kind']} {r['name']}" + (f" ({GAVE_UP})" if r.get("gave_up") else ""),
            r["seconds"],
            r["frames"],
            r["over16"],
            r["over50"],
            r["worst_ms"],
            r["longtasks"],
            r["longtask_ms"],
            r.get("drawing_jobs", 0),
            r.get("drawing_ms_max", ""),
            r.get("content_ms", ""),
            tap.get("first_ms", ""),
            (tap or r).get("answer_ms", ""),
            tap.get("final_ms", ""),
            tap.get("server_ms", ""),
            tap.get("action_2xx_ms", ""),
            tap.get("before_server", ""),
        ]
        out.append(
            "| " + " | ".join("-" if c is None else str(c) for c in cells) + " |"
        )
    return "\n".join(out)


def save(path, result):
    with open(path, "w") as f:
        json.dump(result, f, indent=1)
