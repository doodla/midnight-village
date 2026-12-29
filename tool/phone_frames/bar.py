"""Absolute project targets for a release Chrome lab run.

    python tool/phone_frames/bar.py result.json

Re-evaluate saved rows against today's targets without Chrome. Exit 0 for a
pass in the named scope, 1 for missed targets or partial evidence, 2 for an
invalid recording or no data. Normal phone-frames exits still mean completion.
"""

import argparse
import json
import math
import sys
from pathlib import Path

import api_link
import held_content
import lab_vitals
import runtime_events
from checks import ANSWER_DIFF, HOLD_CHECKED, count_action, vote_pick

FRAME = 1000 / 60
SUSTAINED = 10

# Each limit applies per eligible moment. A pooled percentile would hide a
# slow vote or one bad deal among many unrelated quick interactions.
_TARGETS = {
    **lab_vitals.TARGETS,
    "tap_first_ms": ("First visual feedback (RAIL)", 100, "ms"),
    "hold_content_ms": ("Held role or night report before lift", 1000, "ms"),
    "tap_answer_ms": ("Mapped answer, excluding holds", 1000, "ms"),
    "ready_ms": ("Ready reply and visible confirmation", 1000, "ms"),
    "vote_ms": ("Vote reply and visible confirmation", 1000, "ms"),
    "tap_final_ms": ("Last substantial visual change, excluding holds", 1000, "ms"),
    "drawing_ms_max": ("Longest gameplay drawing round trip", 100, "ms"),
    "drawing_ms_p95": ("Sustained drawing round trip p95", FRAME, "ms"),
    "over16_share": ("Callbacks over 16.67 ms", 0.10, "share"),
    "worst_frame_ms": ("Worst callback", 100, "ms"),
    "rest_longtask_ms_per_s": ("Long tasks at rest", 100, "ms/s"),
    "transition_answer_ms": ("Mapped transition answer", 1500, "ms"),
    "content_ms": ("Last substantial change in a transition", 1500, "ms"),
    "opening_answer_ms": ("Mapped opening control", 4000, "ms"),
    "first_content_ms": ("Last substantial change on opening", 4000, "ms"),
}
BUDGETS = {key: limit for key, (_, limit, _) in _TARGETS.items()}


def opening(row):
    return "first_frame" in (row.get("note") or {})


def hold(tap):
    return tap.get("held_ms", 0) >= HOLD_CHECKED * 1000


def _valid(value):
    return type(value) in (int, float) and math.isfinite(value) and value >= 0


def _possible_write(action):
    status, reply = action.get("status"), action.get("reply_ms")
    if status is None:
        return reply is None and action.get("round_trip_ms") is None
    return (
        type(status) is int
        and (200 <= status < 300 or 500 <= status < 600)
        and _valid(reply)
        and action["sent_ms"] <= reply
    )


def _confirmation(tap, kind, answer, why, own_thread, min_rtt):
    # A delayed pick can arrive during the lock tap. It cannot prove submission.
    # A 4xx refusal stored nothing. With no reply or a 5xx, the write may
    # have landed and pushed a new count before a successful HTTP replay.
    attempts = [
        a
        for a in tap.get("actions") or ()
        if a.get("kind") == kind
        and (kind != "vote" or a.get("lock") is True)
        and _valid(a.get("sent_ms"))
        and _possible_write(a)
    ]
    replies = [
        a["reply_ms"]
        for a in attempts
        if a.get("status") is not None and 200 <= a["status"] < 300
    ]
    if not replies:
        what = "vote lock" if kind == "vote" else "Ready"
        return None, f"no successful {what} reply"
    if answer is None:
        return None, why
    if tap.get("stored_checked") is not True:
        return None, "no proof the server stored the intended action"
    # A private push may beat the reply, but a draw begun before the first
    # possible write cannot show it. Never shift a premature match forward.
    sent = min(a["sent_ms"] for a in attempts)
    if sent > answer:
        return None, "count matched before send"
    # Even a private push must cross the controlled API link both ways.
    earliest = sent + min_rtt
    if earliest > answer:
        return None, "count matched before the controlled link could return"
    if own_thread:
        start = tap.get("completed_draw_start_ms")
        if not _valid(start) or not earliest <= start <= answer:
            return (
                None,
                "no completed draw after a possible write and before visible count",
            )
    return max(answer, min(replies)), ""


def _verified(name, checked):
    share = checked.get(name)
    return _valid(share) and share <= ANSWER_DIFF


def _answer(name, tap, checked):
    if not _verified(name, checked):
        return None, "no checked answer picture"
    answer = tap.get("answer_ms")
    if not _valid(answer):
        return None, "no sustained answer match"
    if count_action(name) and tap.get("count_checked") is not True:
        return None, "count and check mark not verified"
    return answer, ""


def _samples(row, checked, own_thread, min_rtt):
    """Yield (target, reading, missing reason). Zero is a reading."""
    name, kind = row["name"], row["kind"]
    frames = row.get("frames", 0)
    # A still screen may have nothing to redraw. A tap, transition or drag
    # with no recorded callbacks cannot count as meeting the stall limit.
    # Idle scenes need no cadence. But even one submitted picture may stall.
    if not opening(row) and row.get("drawing_jobs"):
        yield "drawing_ms_max", row.get("drawing_ms_max"), "no drawing maximum"
    if frames or kind != "screen":
        worst = row.get("worst_ms") if frames else None
        yield "worst_frame_ms", worst, "missing callback timing"
    if kind in ("transition", "tap", "drag") and frames >= SUSTAINED:
        over = row.get("over16")
        share = over / frames if _valid(over) and over <= frames else None
        yield "over16_share", share, "missing callback count"
    if kind == "screen" and row.get("seconds", 0) > 1:
        total = row.get("longtask_ms")
        rate = total / row["seconds"] if _valid(total) else None
        yield "rest_longtask_ms_per_s", rate, "missing long tasks"
    if kind == "transition":
        key = "first_content_ms" if opening(row) else "content_ms"
        if row.get("answer_expected"):
            target = "opening_answer_ms" if opening(row) else "transition_answer_ms"
            yield target, *_answer(name, row, checked)
        if row.get("answer_expected") and not _verified(name, checked):
            yield key, None, "no checked answer picture"
        else:
            yield key, row.get("content_ms"), "its content never showed"
    if kind == "tap":
        tap = row.get("tap") or {}
        yield "tap_first_ms", tap.get("first_ms"), "no visual feedback on the control"
        if held_content.kind(name):
            yield "hold_content_ms", *held_content.reading(name, tap)
        action = count_action(name)
        if action or not hold(tap):
            yield "tap_final_ms", tap.get("final_ms"), "no substantial visual change"
            # A disappearance (e.g. taking a card out) has no new word to
            # map. The script always expects a confirmation picture on Vote.
            if name != "03 take it out" or name in checked:
                answer, why = _answer(name, tap, checked)
                if vote_pick(name) and tap.get("stored_checked") is not True:
                    answer, why = None, "draft vote not verified on the server"
                yield "tap_answer_ms", answer, why
                if action:
                    yield (
                        f"{action}_ms",
                        *_confirmation(tap, action, answer, why, own_thread, min_rtt),
                    )


# A count action has one comparable endpoint. The checked picture alone
# cannot identify the stored choice, so use its stricter confirmation.
_PAIRED = {
    "vote_ms": "confirmations",
    "ready_ms": "confirmations",
    "tap_answer_ms": "answers",
    "hold_content_ms": "answers",
    "transition_answer_ms": "answers",
    "opening_answer_ms": "answers",
    "drawing_ms_max": "draws",
}


def paired_readings(checks):
    """Retain eligible names with missing readings on either or both sides."""
    readings = {group: {} for group in _PAIRED.values()}
    for key, group in _PAIRED.items():
        check = checks.get(key, {})
        values = check.get("by_moment", {})
        for name in (*values, *check.get("missing", {})):
            if group != "answers" or not count_action(name):
                readings[group][name] = values.get(name)
    return readings


def _new_checks():
    return {
        key: {
            "label": label,
            "limit": limit,
            "unit": unit,
            "eligible": 0,
            "measured": 0,
            "worst": None,
            "misses": {},
            "missing": {},
        }
        for key, (label, limit, unit) in _TARGETS.items()
    }


def _record(check, name, value, why):
    check["eligible"] += 1
    if not _valid(value):
        check["missing"][name] = why
        return
    check["measured"] += 1
    check["worst"] = max(value, check["worst"] or 0)
    if value > check["limit"]:
        check["misses"][name] = value


def _status(result, rows, checks):
    if (
        result.get("lost")
        or result.get("gave_up")
        or any(r.get("gave_up") for r in rows)
    ):
        return "invalid", "A step was lost or a wait expired."
    if result.get("trace") or result.get("slow_at"):
        return "invalid", "Tracing or slowed motion was enabled."
    if not rows:
        return "no_data", "No recorded moments."
    if result.get("summary_unavailable") or not result.get("summary"):
        return "invalid", result.get("summary_unavailable") or "No run summary."
    planned = result.get("expected") or result.get("asked")
    names = [r["name"] for r in rows]
    if (
        result["summary"].get("moments") != len(rows)
        or len(set(names)) != len(names)
        or (planned and (len(planned) != len(names) or set(planned) != set(names)))
    ):
        return "invalid", "Missing, extra or duplicate moments."
    build = (result.get("ran") or {}).get("build")
    if not result.get("profile_recorded") or build not in ("wasm", "js"):
        return "invalid", "Original profile or build unknown."
    if not any(c["measured"] for c in checks.values()):
        return "no_data", "No eligible measurements."
    windows = checks["hold_content_ms"].get("windows", {})
    uncovered = any("cover_missing" in w for w in windows.values())
    reason = ""
    if uncovered:
        reason = "A held picture lacked a verified cover after lift."
    elif any(
        vote_pick(r["name"]) and (r.get("tap") or {}).get("stored_checked") is not True
        for r in rows
    ):
        reason = "The draft vote was never verified on the server."
    elif any(c["missing"] for c in checks.values()):
        reason = "Required measurements are missing."
    elif not planned or (result.get("asked") and not result.get("deck_scroll")):
        reason = "Coverage is limited to selected or unverified moments."
    elif not checks["drawing_ms_p95"]["measured"]:
        reason = "No sustained drawing measurement."
    elif not checks["worst_frame_ms"]["measured"]:
        reason = "No callback measurement."
    if any(c["misses"] for c in checks.values()):
        return "miss", reason
    return ("partial" if reason else "pass"), reason


def evaluate(result):
    """Use the recorded moments, never a previous score or edited limits."""
    rows, checked = result.get("rows") or [], result.get("checked") or {}
    checks = _new_checks()
    draws = checks["drawing_ms_p95"]
    sparse = draws["sparse"] = {}
    own_thread = (result.get("ran") or {}).get("own_thread")
    min_rtt = api_link.MIN_RTT_MS if result.get("api_link") == api_link.MODE else 0
    for row in rows:
        name = row["name"]
        for key, value, why in _samples(row, checked, own_thread, min_rtt):
            _record(checks[key], name, value, why)
            if key in _PAIRED and _valid(value):
                checks[key].setdefault("by_moment", {})[name] = value
            if key == "hold_content_ms" and value is not None:
                held = row["tap"]["held"]
                windows = checks[key].setdefault("windows", {})
                windows[name] = {
                    k: held[k] for k in ("first_ms", "span_ms", "left_ms", "frames")
                }
                cover = held.get("cover_ms")
                if _valid(cover) and "cover_missing" not in held:
                    windows[name]["cover_ms"] = cover
                elif (
                    "cover_missing" in held
                    or "cover_ms" in held
                    or "runtime_by_page" in result
                ):
                    # New captures need both measurements, even using an old map.
                    windows[name]["cover_missing"] = (
                        held.get("cover_missing") or "no covered reference or timing"
                    )
        if row["kind"] not in ("tap", "transition", "drag") or opening(row):
            continue
        # A short tap can legitimately draw just once. Every scripted drag
        # must sustain drawing, including its settling period after release.
        jobs = row.get("drawing_jobs", 0)
        if jobs >= SUSTAINED:
            _record(draws, name, row.get("drawing_ms_p95"), "no draw p95")
        else:
            sparse[name] = jobs
            if row["kind"] == "drag":
                _record(draws, name, None, f"only {jobs} completed draws")
    if result.get("lab_vitals"):
        for key, label, value in lab_vitals.readings(result.get("summary") or {}):
            _record(checks[key], label, value, "no valid page metric")
    events = None
    if "runtime_by_page" in result or (rows and runtime_events.expected(result)):
        # A runtime failure suppresses the summary. Keep its observed counts.
        summary = result.get("summary")
        pages = summary.get("pages", 0) if summary else None
        events = runtime_events.checked(result.get("runtime_by_page"), pages)
    status, reason = _status(result, rows, checks)
    if issue := runtime_events.problem(events) or api_link.problem(result):
        status, reason = "invalid", issue
    scope = "guest game" if result.get("guest") else "scripted game"
    if result.get("deck_scroll"):
        scope = "deck drags"
    elif result.get("asked"):
        scope = "selected moments"
    if not result.get("profile_recorded"):
        scope = "unknown profile"
    return {
        "status": status,
        "scope": scope,
        "reason": reason,
        "checks": checks,
        "runtime": runtime_events.describe(events),
        "network": api_link.describe(result),
    }


def _show(value, unit, limit=math.inf):
    if value is None:
        return "—"
    # A miss just over the limit must not print as equal to it.
    if unit == "ms" and value > limit >= round(value, 2):
        return f"{value} ms"
    if unit == "share":
        return f"{value:.1%}"
    if not unit:
        return f"{value:.5g}"
    return f"{value:.2f}".rstrip("0").rstrip(".") + " " + unit


def render(bar):
    """The same target-first panel in the terminal, Markdown and offline CLI."""
    title = (
        f"**Chrome lab targets — {bar['status'].replace('_', ' ').upper()} "
        f"({bar['scope']})** {bar['reason']}"
    ).rstrip()
    title += "\n\n" + bar.get("runtime", runtime_events.describe(None))
    if "network" in bar:
        title += "\n\n" + bar["network"]
    if bar["status"] == "invalid" or not any(
        c["eligible"] for c in bar["checks"].values()
    ):
        return title
    lines = [
        title,
        "",
        "| Project target | Limit | Worst | Measured / eligible | Misses |",
        "| --- | ---: | ---: | ---: | ---: |",
    ]
    details = []
    for key, c in bar["checks"].items():
        if not c["eligible"]:
            continue
        unit = c["unit"]
        limit = "1000/60 ms" if key == "drawing_ms_p95" else _show(c["limit"], unit)
        lines.append(
            f"| {c['label']} | ≤ {limit} | {_show(c['worst'], unit, c['limit'])} "
            f"| {c['measured']} / {c['eligible']} | {len(c['misses'])} |"
        )
        if c["misses"]:
            items = (
                f"{name} ({_show(v, unit, c['limit'])})"
                for name, v in c["misses"].items()
            )
            details.append(f"- {c['label']} missed on " + ", ".join(items))
        if c["missing"]:
            items = (f"{name} ({why})" for name, why in c["missing"].items())
            details.append(f"- {c['label']} unmeasured on " + ", ".join(items))
        windows = c.get("windows", {})
        if key == "hold_content_ms":
            covered = sum(_valid(w.get("cover_ms")) for w in windows.values())
            details.append(
                f"Covered area after lift measured on {covered} / {c['eligible']} holds. "
                "This times the first photo of the final matching sequence. "
                "The secret may become unreadable earlier."
            )
        for name, window in windows.items():
            details.append(
                f"- {name} matched at {window['first_ms']:g} ms, "
                f"{window['left_ms']:g} ms before lift. "
                f"{window['frames']} observed frame(s) span {window['span_ms']:g} ms."
            )
            cover = window.get("cover_ms")
            detail = (
                _show(cover, "ms")
                if _valid(cover)
                else f"unmeasured ({window.get('cover_missing', 'no timing')})"
            )
            details.append(
                f"- {name} · Covered image after lift · {detail} (no time limit)."
            )
    sparse = bar["checks"]["drawing_ms_p95"]["sparse"]
    lines += [
        "",
        "The 100 ms feedback goal follows RAIL. Flutter has 16.67 ms per frame at "
        "60 Hz. Callback and drawing times are lab proxies. Display FPS and field "
        "INP need separate measurements.",
        f"Gameplay drawing p95 needs {SUSTAINED} complete jobs in a tap, transition or drag. "
        f"{len(sparse)} windows had fewer. Every drag requires a measurement.",
        "",
        *details,
    ]
    return "\n".join(lines).rstrip()


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("result", type=Path)
    args = parser.parse_args(argv)
    try:
        bar = evaluate(json.loads(args.result.read_text()))
        print(render(bar))
    except (
        OSError,
        ValueError,
        TypeError,
        AttributeError,
        KeyError,
        OverflowError,
    ) as exc:
        print(f"Invalid phone-frames report ({exc})", file=sys.stderr)
        return 2
    return {"pass": 0, "miss": 1, "partial": 1}.get(bar["status"], 2)


if __name__ == "__main__":
    sys.exit(main())
