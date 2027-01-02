"""A phone's speed summary, cut to what may be kept.

The app sends one (``frontend/lib/core/perf/field_summary.dart``) at the end of a game,
and one on disconnect or tab hide. This keeps only:

* the keys named here, at the depth named here; anything else is dropped;
* labels made only of the closed lists' words (``vocabulary.py``): a label with any
  other word (a join code, a name, an id, anything made up) is dropped with its entry;
* ``cause_within_ms``: how close before a screen change its cause must be (a summary
  without it is from a build that took any last input as the cause, however old);
* numbers that are finite, 0 or more and at most an hour;
* at most ``MOST_ENTRIES`` labels per part and ``MOST_VALUES`` values per leg;
* of what the phone says about itself, the kind of phone and browser (``device``,
  derived from the browser's name for itself, which is then dropped) and a few coarse
  numbers, the renderer and whether the page was cross-origin isolated (``isolated``, a
  boolean), and ``fallback`` (the one word ``wasm_start_failed``). No
  graphics chip, no screen size, no full browser name: nothing that could
  tell one phone from the next;
* ``stalls``: in a game with the page visible, how many main-thread ``tasks`` and
  ``frames`` lasted a second or more (whole numbers, at most ``MOST_STALLS``) and the
  ``worst`` (a time); ``restart``: one word of ``RESTARTS``, the last time this page
  was in a game it did not end normally.
* ``failed``: per request, how many got ``no_answer`` and how many a ``server_error``
  (5xx); ``lost_taps``: per kind of tap (``vocabulary.LOST_TAPS``), how many were
  ``lost`` and how many of those ``landed`` later, by themselves or by Try again (one
  lost in the summary before may land in this one). A pick is a ``vote``, given or not;
  the same name again while the first is unanswered is one loss, another name is a
  second. An ``ack`` counts only for a player with night results. ``vote_transport``
  counts pick and lock messages by transport and outcome. A late vote acknowledgement
  or a lost tap can be the only measurement since the previous report. Never what was
  picked.
* ``pace``: per screen and per declared change of screen (``vocabulary.CHANGES``), the
  gaps between pictures while something moved: how many (``pictures``), their sum
  (``ms``), the ``worst``, how many were ``late`` (over 25 ms), ``over_50`` and
  ``over_100``, and of the late ones how many had a slow ``page`` or a slow
  ``drawing``; and the 60-a-second slots that passed (``due``) and that no picture came
  in (``missed``), which the first builds did not send. An entry that cannot be true is dropped whole;
* ``errors``: per screen, how often the app broke there, by ``<where> <what>``
  (``vocabulary.ERROR_WHERE``, ``ERROR_WHAT``). Never the error's text. A summary of
  errors alone is kept: an app that breaks as it opens is tapped by nobody.

``clean`` returns ``(summary, device)``, or None when what came is not a summary.
"""

from __future__ import annotations

import re
from collections.abc import Callable
from typing import Any

from . import vocabulary

VERSION = 1
MOST_ENTRIES = 16
MOST_VALUES = 16
MOST_COLD = 8
MOST_MS = 3_600_000.0
# An hour of stalls of one second each.
MOST_STALLS = 3_600
MOST_FAILED = 1_000

_COMMIT = re.compile(r"[0-9a-f]{7,40}")

TAP_LEGS = ("heard", "screen", "left", "answer", "applied", "shown", "total")
# A tap that started nothing (no request, screen change or frame): counted, not timed.
TAP_COUNTS = ("idle",)
CHANGE_LEGS = ("first", "content")
# setup: a new connection (DNS, TCP, TLS; 0 reused); before: the app sending it to the
# request going, less setup (a CORS preflight, the queue); wait: to the first byte.
REQUEST_LEGS = ("round", "server", "connect", "outside", "setup", "before", "wait")
ENDS = ("end_board", "hidden", "disconnect")
COLD_KINDS = ("boot", "db_wake")
RENDERERS = ("canvaskit", "skwasm")
FALLBACKS = ("wasm_start_failed",)
RESTARTS = ("died", "reloaded", "discarded")
STALL_COUNTS = ("tasks", "frames")
FAILED_COUNTS = ("no_answer", "server_error")
# The app sends the gaps to a tenth of a ms.
PACE_ROUNDING = 0.05
PACE_SLOTS = ("due", "missed")
PACE_COUNTS = (
    "pictures",
    "late",
    "over_50",
    "over_100",
    "page",
    "drawing",
    "due",
    "missed",
)
VOTE_COUNTS = ("socket", "accepted", "fallback", "http")
LOST_COUNTS = ("lost", "landed")
ENV_NUMBERS = (
    "pixel_ratio",
    "cores",
    "memory_gb",
    "first_frame_ms",
    "main_bundle_ms",
    "engine_ms",
)


def _number(value: Any) -> float | None:
    if isinstance(value, bool) or not isinstance(value, int | float):
        return None
    if not 0 <= value <= MOST_MS:  # no NaN, no infinity; a whole number of any size
        return None
    return round(float(value), 3)


def _count(value: Any) -> int | None:
    number = _number(value)
    return None if number is None else int(number)


def _values(value: Any) -> list[float]:
    if not isinstance(value, list):
        return []
    return [n for n in (_number(v) for v in value[:MOST_VALUES]) if n is not None]


def _map(raw: Any, allowed: Callable[[str], bool], entry: Any) -> dict[str, Any]:
    """A map of label to ``entry(value)``, each label in the closed vocabulary."""
    if not isinstance(raw, dict):
        return {}
    out: dict[str, Any] = {}
    for label, value in list(raw.items())[:MOST_ENTRIES]:
        if not isinstance(label, str) or not allowed(label):
            continue
        kept = entry(value)
        if kept:
            out[label] = kept
    return out


def _legs(names: tuple[str, ...], counts: tuple[str, ...] = ()) -> Any:
    def entry(value: Any) -> dict[str, Any] | None:
        if not isinstance(value, dict):
            return None
        n = _count(value.get("n"))
        if not n:
            return None
        kept: dict[str, Any] = {"n": n}
        for name in counts:
            count = _count(value.get(name))
            if count:
                kept[name] = min(count, n)
        for name in names:
            values = _values(value.get(name))
            if values:
                kept[name] = values
        return kept

    return entry


def _tally(names: tuple[str, ...]) -> Any:
    def entry(value: Any) -> dict[str, int] | None:
        if not isinstance(value, dict):
            return None
        counts = {name: _count(value.get(name)) for name in names}
        return {name: min(n, MOST_FAILED) for name, n in counts.items() if n}

    return entry


def _errors(value: Any) -> dict[str, int]:
    """One screen's errors: a kind and how often, at most ``MOST_FAILED``."""
    return _map(
        value, vocabulary.error, lambda v: min(_count(v) or 0, MOST_FAILED) or None
    )


def valid_frames(value: Any) -> bool:
    """A missing counter cannot establish that all frames were fast."""
    if not isinstance(value, dict):
        return False
    frames, slow, severe = (value.get(k) for k in ("frames", "over_50", "over_100"))
    if any(type(count) is not int for count in (frames, slow, severe)):
        return False
    return 0 < frames <= MOST_MS and 0 <= severe <= slow <= frames


def _frames(value: Any) -> dict[str, Any] | None:
    if not valid_frames(value):
        return None
    kept = {name: value[name] for name in ("frames", "over_50", "over_100")}
    for name in ("worst", "median"):
        number = _number(value.get(name))
        if number is not None:
            kept[name] = number
    return kept


def _pace_entry(value: Any) -> dict[str, Any] | None:
    """One screen's or change's gaps, or None when a count is missing or impossible."""
    if not isinstance(value, dict):
        return None
    # The first builds to send gaps counted no slots: neither name, never one alone.
    slots = any(name in value for name in PACE_SLOTS)
    names = [name for name in PACE_COUNTS if slots or name not in PACE_SLOTS]
    counts = {name: value.get(name) for name in names}
    if any(type(n) is not int or not 0 <= n <= MOST_MS for n in counts.values()):
        return None
    ms, worst = _number(value.get("ms")), _number(value.get("worst"))
    if not ms or not worst or worst > ms:
        return None
    late = counts["late"]
    longest = worst + PACE_ROUNDING
    if not (
        0 < counts["pictures"]
        and counts["over_100"] <= counts["over_50"] <= late <= counts["pictures"]
        and counts["page"] <= late
        and counts["drawing"] <= late
        and (not slots or 0 <= counts["due"] - counts["missed"] <= counts["pictures"])
        and (longest > 25 or not late)
        and (longest > 50 or not counts["over_50"])
        and (longest > 100 or not counts["over_100"])
        and ms <= counts["pictures"] * longest + PACE_ROUNDING
    ):
        return None
    return {**counts, "ms": ms, "worst": worst}


def _pace(raw: Any) -> dict[str, Any]:
    if not isinstance(raw, dict):
        return {}
    parts = {
        "screens": _map(raw.get("screens"), vocabulary.screen, _pace_entry),
        "changes": _map(raw.get("changes"), vocabulary.change, _pace_entry),
    }
    return {name: part for name, part in parts.items() if part}


def _cold(raw: Any) -> list[dict[str, Any]]:
    if not isinstance(raw, list):
        return []
    out = []
    for value in raw[:MOST_COLD]:
        if not isinstance(value, dict) or value.get("kind") not in COLD_KINDS:
            continue
        path = value.get("path")
        if not isinstance(path, str) or not vocabulary.request(path):
            continue
        kept: dict[str, Any] = {"kind": value["kind"], "path": path}
        for name in ("round", "server", "connect", "outside", "gap_s"):
            number = _number(value.get(name))
            if number is not None:
                kept[name] = number
        out.append(kept)
    return out


def _env(raw: dict[str, Any]) -> dict[str, Any]:
    env: dict[str, Any] = {}
    for name in ENV_NUMBERS:
        number = _number(raw.get(name))
        if number is not None:
            env[name] = number
    if raw.get("renderer") in RENDERERS:
        env["renderer"] = raw["renderer"]
    if isinstance(raw.get("isolated"), bool):
        env["isolated"] = raw["isolated"]
    if raw.get("fallback") in FALLBACKS:
        env["fallback"] = raw["fallback"]
    return env


def _stalls(raw: Any) -> dict[str, Any]:
    if not isinstance(raw, dict):
        return {}
    kept: dict[str, Any] = {}
    for name in STALL_COUNTS:
        number = _number(raw.get(name))
        if number is not None and number.is_integer() and number <= MOST_STALLS:
            kept[name] = int(number)
    if (worst := _number(raw.get("worst"))) is not None:
        kept["worst"] = worst
    return kept


def clean(raw: Any) -> tuple[dict[str, Any], str] | None:
    """What may be kept of ``raw`` and the kind of phone, or None."""
    if not isinstance(raw, dict) or raw.get("v") != VERSION:
        return None
    env = raw.get("env") if isinstance(raw.get("env"), dict) else {}
    socket = raw.get("socket") if isinstance(raw.get("socket"), dict) else {}
    commit = raw.get("commit")
    summary = {
        "v": VERSION,
        **(
            {"cause_within_ms": within}
            if (within := _number(raw.get("cause_within_ms"))) is not None
            else {}
        ),
        "commit": commit
        if isinstance(commit, str) and _COMMIT.fullmatch(commit)
        else "",
        "end": raw.get("end") if raw.get("end") in ENDS else "hidden",
        "env": _env(env),
        "taps": _map(raw.get("taps"), vocabulary.tap_kind, _legs(TAP_LEGS, TAP_COUNTS)),
        "frames": _map(raw.get("frames"), vocabulary.screen, _frames),
        "screens": _map(
            raw.get("screens"), vocabulary.screen_change, _legs(CHANGE_LEGS)
        ),
        "requests": _map(raw.get("requests"), vocabulary.request, _legs(REQUEST_LEGS)),
        "cold": _cold(raw.get("cold")),
        "socket": {
            name: _count(socket.get(name)) or 0
            for name in ("events", "opened", "dropped")
        },
    }
    if failed := _map(raw.get("failed"), vocabulary.request, _tally(FAILED_COUNTS)):
        summary["failed"] = failed
    if routes := _map(
        raw.get("vote_transport"),
        lambda name: name in ("pick", "lock"),
        _tally(VOTE_COUNTS),
    ):
        summary["vote_transport"] = routes
    if lost := _map(raw.get("lost_taps"), vocabulary.lost_tap, _tally(LOST_COUNTS)):
        summary["lost_taps"] = lost
    if errors := _map(raw.get("errors"), vocabulary.screen, _errors):
        summary["errors"] = errors
    if pace := _pace(raw.get("pace")):
        summary["pace"] = pace
    if stalls := _stalls(raw.get("stalls")):
        summary["stalls"] = stalls
    if raw.get("restart") in RESTARTS:
        summary["restart"] = raw["restart"]
    # A vote acknowledgement or a late landing can follow the tab hiding
    # and sending the interaction that started it.
    if not (
        summary["taps"]
        or summary["requests"]
        or errors
        or routes
        or lost
        or summary["socket"]["dropped"]
    ):
        return None
    agent = env.get("agent")
    return summary, device(agent if isinstance(agent, str) else "")


def device(agent: str) -> str:
    """The kind of phone and browser, from the browser's own name for itself."""
    a = agent.lower()
    system = next(
        (
            name
            for key, name in (
                ("android", "android"),
                ("iphone", "iphone"),
                ("ipad", "ipad"),
                ("windows", "windows"),
                ("mac os", "mac"),
                ("cros", "chromebook"),
                ("linux", "linux"),
            )
            if key in a
        ),
        "other",
    )
    browser = next(
        (
            name
            for key, name in (
                ("samsungbrowser", "samsung"),
                ("edg/", "edge"),
                ("firefox", "firefox"),
                ("fxios", "firefox"),
                ("crios", "chrome"),
                ("chrome", "chrome"),
                ("safari", "safari"),
            )
            if key in a
        ),
        "other",
    )
    return f"{system} {browser}"
