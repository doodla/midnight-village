"""The phones' numbers over the last summaries, merged: what ``just field-report`` prints
(``GET /api/observe/report/``, the owner's only). A summary is a game's end
(``end_board``) or the play before a tab was hidden: the report counts both and says
how many were a game's end.

Every summary holds, per kind of tap and per leg, up to 16 of its values spread over
their range (``field_summary.dart``); merging them gives the median and the 90th
percentile of each leg without keeping every tap.

Frames and screen changes are per kind of phone. A screen change is timed only when its
summary bounds the cause (``cause_within_ms``) and it had one; the rest are counted in
``uncaused``: ``none`` (nothing within the bound before it) or ``older build`` (a build
that took any last input as the cause, however old). A tap's ``idle`` counts the ones that
started nothing, which have no times.

``by`` splits the same window per build (``commit``), renderer (``env.renderer``, or
``unknown`` for a build that sent none), phone, and, when a summary sent them, ``isolated`` and ``fallback``:
each group holds the blocks of ``taps``, ``screens``, ``changes``,
``uncaused``, ``requests``, ``failed``, ``lost_taps``, ``cold``, ``stalls`` and ``restarts`` over its own summaries.
The totals above it are unchanged.

``stalls``: of the summaries that sent stalls (``measured``), how many had a task or a
frame of a second or more (``with_any``), their totals and the ``worst`` (ms; None when
none measured). ``restarts``: how many summaries came after a page that died, was
reloaded or was discarded mid-game. Neither splits a group.

``line``: per phone, in how many summaries its live connection was ``lost`` at least
once (not how often: each failed try to open it again is one more). A game on an
unbroken line has none, unless the host ended a connection open for long; ``opened``
says nothing, since a guest's end board opens the table's again.

``lost_taps_by_phone``: ``lost_taps`` again, per kind of phone, those that lost any.

``opening``, per phone (all builds) and per group: ms from the page's opening until the
app's main file and the drawing engine had come, and the app's own first frame, after
the launch mark (a tab in the background waits for it). Each opening counts once, though
every summary of that page repeats its three times; a return and a first visit are not
told apart.
"""

from __future__ import annotations

import math
from collections import defaultdict
from collections.abc import Iterable
from typing import Any

from apps.core.wire import wire_time

from .summary import (
    CHANGE_LEGS,
    FAILED_COUNTS,
    FALLBACKS,
    LOST_COUNTS,
    REQUEST_LEGS,
    RESTARTS,
    STALL_COUNTS,
    TAP_COUNTS,
    TAP_LEGS,
)

MOST_ROWS = 30
MOST_LATEST_COLD = 10
MOST_GROUPS = 6
MOST_GROUP_ROWS = 10
MOST_GROUP_COLD = 3
UNKNOWN = "unknown"
OPENING = ("main_bundle_ms", "engine_ms", "first_frame_ms")


def percentile(values: list[float], p: float) -> float | None:
    """The nearest-rank ``p``th percentile (None for none)."""
    if not values:
        return None
    ordered = sorted(values)
    return ordered[max(0, math.ceil(p / 100 * len(ordered)) - 1)]


def spread(values: list[float]) -> dict[str, Any] | None:
    if not values:
        return None
    return {
        "p50": percentile(values, 50),
        "p90": percentile(values, 90),
        "worst": max(values),
        "values": len(values),
    }


def _legs(merged: dict[str, list[float]], names: Iterable[str]) -> dict[str, Any]:
    return {name: s for name in names if (s := spread(merged.get(name, [])))}


def _renderer(row: Any) -> str:
    env = row.body.get("env")
    renderer = env.get("renderer") if isinstance(env, dict) else None
    return renderer if isinstance(renderer, str) and renderer else UNKNOWN


def _group_key(row: Any) -> tuple[str, str, str, bool | None, str | None]:
    env = row.body.get("env")
    env = env if isinstance(env, dict) else {}
    isolated = env.get("isolated")
    fallback = env.get("fallback")
    return (
        row.commit[:7] or "?",
        _renderer(row),
        row.device or "?",
        isolated if isinstance(isolated, bool) else None,
        fallback if fallback in FALLBACKS else None,
    )


def _stalls(rows: list[Any]) -> dict[str, Any]:
    out: dict[str, Any] = {"measured": 0, "with_any": 0, "tasks": 0, "frames": 0}
    worst: float | None = None
    for row in rows:
        stalls = row.body.get("stalls")
        if not isinstance(stalls, dict):
            continue
        out["measured"] += 1
        out["with_any"] += 1 if any(stalls.get(n) for n in STALL_COUNTS) else 0
        for name in STALL_COUNTS:
            out[name] += stalls.get(name, 0)
        if "worst" in stalls:
            worst = max(worst or 0.0, stalls["worst"])
    return {**out, "worst": worst}


def _restarts(rows: list[Any]) -> dict[str, int]:
    out = dict.fromkeys(RESTARTS, 0)
    for row in rows:
        if row.body.get("restart") in out:
            out[row.body["restart"]] += 1
    return out


def _tallies(rows: list[Any], part: str, names: Iterable[str]) -> dict[str, Any]:
    """``part``'s counts added up per label, the largest first, and how many
    summaries had any (a phone sends several, so not a number of phones)."""
    totals: dict[str, dict[str, int]] = {}
    with_any = 0
    for row in rows:
        entries = row.body.get(part) or {}
        with_any += 1 if entries else 0
        for label, counts in entries.items():
            into = totals.setdefault(label, dict.fromkeys(names, 0))
            for name in into:
                into[name] += counts.get(name, 0)
    ordered = sorted(totals.items(), key=lambda kv: (-sum(kv[1].values()), kv[0]))
    return {"summaries_with_any": with_any, "by": dict(ordered)}


def _parts(rows: list[Any], most: int, latest: int) -> dict[str, Any]:
    """The tap, screen, change, request and cold blocks over ``rows`` alone."""
    taps: dict[tuple[str, str], dict[str, Any]] = {}
    frames: dict[tuple[str, str], dict[str, float]] = {}
    changes: dict[tuple[str, str], dict[str, Any]] = {}
    uncaused: dict[tuple[str, str, str], int] = defaultdict(int)
    requests: dict[str, dict[str, Any]] = {}
    cold_counts = {"boot": 0, "db_wake": 0, "summaries_with_any": 0}
    cold_latest: list[dict[str, Any]] = []

    def merge(
        into: dict[str, Any], entry: dict[str, Any], names: Iterable[str]
    ) -> None:
        into["n"] = into.get("n", 0) + entry.get("n", 0)
        for name in TAP_COUNTS:
            if entry.get(name):
                into[name] = into.get(name, 0) + entry[name]
        for name in names:
            into.setdefault(name, []).extend(entry.get(name, []))

    for row in rows:
        body = row.body
        for kind, entry in body.get("taps", {}).items():
            merge(taps.setdefault((kind, row.device), {}), entry, TAP_LEGS)
        for screen, entry in body.get("frames", {}).items():
            into = frames.setdefault(
                (screen, row.device),
                {"frames": 0, "over_50": 0, "over_100": 0, "worst": 0.0},
            )
            for name in ("frames", "over_50", "over_100"):
                into[name] += entry.get(name, 0)
            into["worst"] = max(into["worst"], entry.get("worst", 0.0))
        bounded = "cause_within_ms" in body
        for change, entry in body.get("screens", {}).items():
            if change.endswith("(none)") or not bounded:
                why = "none" if change.endswith("(none)") else "older build"
                uncaused[(change, row.device, why)] += entry.get("n", 0)
            else:
                merge(changes.setdefault((change, row.device), {}), entry, CHANGE_LEGS)
        for path, entry in body.get("requests", {}).items():
            merge(requests.setdefault(path, {}), entry, REQUEST_LEGS)
        seen = body.get("cold", [])
        cold_counts["summaries_with_any"] += 1 if seen else 0
        for one in seen:
            cold_counts[one["kind"]] += 1
            if len(cold_latest) < latest:
                cold_latest.append(
                    {
                        "received_at": wire_time(row.received_at),
                        "device": row.device,
                        **one,
                    }
                )

    tap_rows: list[dict[str, Any]] = [
        {
            "kind": kind,
            "device": dev,
            "taps": e["n"],
            **{name: e[name] for name in TAP_COUNTS if e.get(name)},
            "legs": _legs(e, TAP_LEGS),
        }
        for (kind, dev), e in taps.items()
    ]
    tap_rows.sort(key=lambda r: (-r["taps"], r["kind"], r["device"]))
    screen_rows: list[dict[str, Any]] = [
        {
            "screen": screen,
            "device": dev,
            **f,
            "share_over_50": round(f["over_50"] / f["frames"], 3) if f["frames"] else 0,
        }
        for (screen, dev), f in frames.items()
    ]
    screen_rows.sort(
        key=lambda r: (-r["over_100"], -r["over_50"], r["screen"], r["device"])
    )
    change_rows: list[dict[str, Any]] = [
        {"change": change, "device": dev, "n": e["n"], **_legs(e, CHANGE_LEGS)}
        for (change, dev), e in changes.items()
    ]
    uncaused_rows: list[dict[str, Any]] = [
        {"change": change, "device": dev, "n": n, "why": why}
        for (change, dev, why), n in uncaused.items()
    ]
    uncaused_rows.sort(key=lambda r: (-r["n"], r["change"], r["device"]))
    change_rows.sort(key=lambda r: -((r.get("content") or {}).get("p90") or 0))
    request_rows: list[dict[str, Any]] = [
        {"path": path, "n": e["n"], **_legs(e, REQUEST_LEGS)}
        for path, e in requests.items()
    ]
    request_rows.sort(key=lambda r: (-r["n"], r["path"]))
    return {
        "taps": tap_rows[:most],
        "screens": screen_rows[:most],
        "changes": change_rows[:most],
        "uncaused": uncaused_rows[:most],
        "requests": request_rows[:most],
        "cold": {**cold_counts, "latest": cold_latest},
        "failed": _tallies(rows, "failed", FAILED_COUNTS),
        "lost_taps": _tallies(rows, "lost_taps", LOST_COUNTS),
        "stalls": _stalls(rows),
        "restarts": _restarts(rows),
    }


def _opening(rows: list[Any]) -> dict[str, Any]:
    """``rows``: one kind of phone's."""
    pages = {
        (row.commit, *((row.body.get("env") or {}).get(name) for name in OPENING))
        for row in rows
    }
    measured = [ms for _, *ms in pages if any(one is not None for one in ms)]
    legs = {
        name: [ms for ms in values if ms is not None]
        for name, *values in zip(OPENING, *measured, strict=True)
    }
    return {"openings": len(measured), **_legs(legs, OPENING)}


def _lost_by_phone(rows: list[Any]) -> list[dict[str, Any]]:
    phones: dict[str, list[Any]] = defaultdict(list)
    for row in rows:
        phones[row.device].append(row)
    lost = [
        {
            "device": device,
            "summaries": len(sent),
            **_tallies(sent, "lost_taps", LOST_COUNTS),
        }
        for device, sent in phones.items()
    ]
    return sorted(
        (one for one in lost if one["by"]),
        key=lambda one: (-one["summaries_with_any"], one["device"]),
    )


def _line(rows: list[Any]) -> list[dict[str, Any]]:
    by: dict[str, dict[str, int]] = {}
    for row in rows:
        socket = row.body.get("socket")
        if not isinstance(socket, dict):
            continue
        into = by.setdefault(row.device, {"summaries": 0, "lost": 0})
        into["summaries"] += 1
        into["lost"] += 1 if socket.get("dropped") else 0
    counted = [{"device": device, **n} for device, n in by.items()]
    return sorted(counted, key=lambda r: (-r["summaries"], r["device"]))


def _ends(rows: list[Any]) -> int:
    return sum(1 for row in rows if row.body.get("end") == "end_board")


def _group(key: tuple[Any, ...], rows: list[Any]) -> dict[str, Any]:
    commit, renderer, device, isolated, fallback = key
    return {
        "commit": commit,
        "renderer": renderer,
        "device": device,
        **({"isolated": isolated} if isolated is not None else {}),
        **({"fallback": fallback} if fallback is not None else {}),
        "summaries": len(rows),
        "at_game_end": _ends(rows),
        "first": wire_time(rows[-1].received_at),
        "last": wire_time(rows[0].received_at),
        **_parts(rows, MOST_GROUP_ROWS, MOST_GROUP_COLD),
        "opening": _opening(rows),
    }


def build(rows: Iterable[Any], groups: int = MOST_GROUPS) -> dict[str, Any]:
    """``rows``: ``FieldSummary`` rows, newest first. ``by``: one group per build,
    renderer and phone (and ``isolated`` and ``fallback`` when sent), the one that
    sent last first, at most ``groups`` of them (``groups_left_out`` says how many
    more there were)."""
    rows = list(rows)
    commits: dict[str, int] = defaultdict(int)
    devices: dict[str, int] = defaultdict(int)
    grouped: dict[tuple[Any, ...], list[Any]] = {}
    for row in rows:
        commits[row.commit[:7] or "?"] += 1
        devices[row.device or "?"] += 1
        grouped.setdefault(_group_key(row), []).append(row)
    return {
        "summaries": len(rows),
        "at_game_end": _ends(rows),
        "first": wire_time(rows[-1].received_at) if rows else None,
        "last": wire_time(rows[0].received_at) if rows else None,
        "commits": dict(sorted(commits.items(), key=lambda kv: -kv[1])),
        "devices": dict(sorted(devices.items(), key=lambda kv: -kv[1])),
        **_parts(rows, MOST_ROWS, MOST_LATEST_COLD),
        "lost_taps_by_phone": _lost_by_phone(rows),
        "line": _line(rows),
        "opening": [
            {"device": device, **_opening([r for r in rows if r.device == device])}
            for device in sorted(devices, key=lambda d: (-devices[d], d))
        ],
        "groups": len(grouped),
        "groups_left_out": max(0, len(grouped) - groups),
        "by": [_group(k, g) for k, g in list(grouped.items())[:groups]],
    }
