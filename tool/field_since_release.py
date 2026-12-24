"""Did the newest release make it worse for real phones? (`just field-report` prints it.)

Reads the report's groups (`by`: a build on one kind of phone) and sets the newest build
beside the one released before it, on the same kind of phone. A hint, never an alarm:

* "look at": something is clearly slower, or failed clearly more. With ENOUGH_SENT summaries on both sides a tap
  or request is named when its median and its slowest tenth are both twice as slow, over
  ENOUGH_TIMED times. The report does not say which phone a time came from, so a few bad
  phones or a slow evening can do it too: the test holds that under 1 in 20 releases that
  changed nothing; with phones more unlike each other than it assumes, about 1 in 10.
  Long frames and failures have no such guard: one phone, or one evening, alone can
  fill them, and the line says so.
* "nothing stands out": of what it says was compared, and at least one tap or request was.
* "too few to tell".

A summary is not a phone: five friends over two games send ten or more.
Which build is newer is asked of git's main, never of when phones were heard: a tab left
open sends an old build's numbers last.
"""

from __future__ import annotations

import subprocess
from collections.abc import Callable
from pathlib import Path
from typing import Any

from change_base import MAIN

HERE = Path(__file__).resolve().parent
ENOUGH_SENT = 10
ENOUGH_TIMED = 40
ENOUGH_FRAMES = 1000
SLOWER = 2.0
AT_LEAST_MS = 100
LONG_SHARE = 0.005  # of the frames: half of one in a hundred more over 100 ms
MORE_TENTHS = 4  # of ten summaries: four more that froze for a second, or had a failure


def released(repo: Path = HERE) -> list[str]:
    """Main's commits as this clone knows them, newest first; none without git."""
    try:
        done = subprocess.run(
            ["git", "rev-list", MAIN], cwd=repo, capture_output=True, text=True
        )
    except OSError:
        return []
    return done.stdout.split() if done.returncode == 0 else []


def _kind(group: dict[str, Any]) -> tuple[Any, ...]:
    return tuple(group.get(k) for k in ("device", "renderer", "isolated", "fallback"))


def _name(group: dict[str, Any]) -> str:
    thread = {True: " (own thread)", False: " (same thread)"}
    said = (
        f"{group['device']}, {group['renderer']}{thread.get(group.get('isolated'), '')}"
    )
    return said + (", WebAssembly did not start" if group.get("fallback") else "")


def _timed(was: dict[str, Any], now: dict[str, Any]) -> list[tuple[str, Any, Any]]:
    """Every tap and request of the newest build: (its name, before, now)."""
    taps = {t["kind"]: t["legs"].get("total") for t in was["taps"]}
    asked = {r["path"]: r.get("round") for r in was["requests"]}
    return [
        *(
            (t["kind"], taps.get(t["kind"]), t["legs"].get("total"))
            for t in now["taps"]
        ),
        *((r["path"], asked.get(r["path"]), r.get("round")) for r in now["requests"]),
    ]


def _many_more(a: int, of_a: int, b: int, of_b: int) -> bool:
    """MORE_TENTHS more of the newest build's summaries than of the build's before it."""
    enough = min(of_a, of_b) >= ENOUGH_SENT
    return enough and (b * of_a - a * of_b) * 10 >= MORE_TENTHS * of_a * of_b


def compare(was: dict[str, Any], now: dict[str, Any]) -> tuple[str, list[str]]:
    """(what could be compared, "" when no tap or request could; what got worse)."""
    timed = screens = thin = 0
    worse = []
    for name, a, b in _timed(was, now):
        if not a or not b or min(a["values"], b["values"]) < ENOUGH_TIMED:
            thin += 1
            continue
        timed += 1
        if (
            b["p50"] >= a["p50"] * SLOWER
            and b["p90"] >= a["p90"] * SLOWER
            and b["p90"] - a["p90"] >= AT_LEAST_MS
        ):
            worse.append(
                f"{name}: median {a['p50']:.0f} ms, now {b['p50']:.0f}; "
                f"slowest tenth {a['p90']:.0f} ms, now {b['p90']:.0f}"
            )
    before = {s["screen"]: s for s in was["screens"]}
    for s in now["screens"]:
        old = before.get(s["screen"])
        if not old or min(old["frames"], s["frames"]) < ENOUGH_FRAMES:
            thin += 1
            continue
        screens += 1
        a, b = (x["over_100"] / x["frames"] for x in (old, s))
        if b >= a * SLOWER and b - a >= LONG_SHARE:
            worse.append(
                f"{s['screen']}: frames over 100 ms {a:.1%}, now {b:.1%} "
                "(one phone alone can do this)"
            )
    a, b = (g.get("failed", {}).get("summaries_with_any", 0) for g in (was, now))
    if _many_more(a, was["summaries"], b, now["summaries"]):
        said = (
            f"a request failed: in {a} of {was['summaries']} summaries, "
            f"now in {b} of {now['summaries']} (one evening's bad wifi can do this)"
        )
        # a build from before the app counted them sends none, as one without any does
        worse.append(
            said if a else f"{said} (unless the build before did not count them)"
        )
    a, b = was.get("stalls") or {}, now.get("stalls") or {}
    of_a, of_b = a.get("measured", 0), b.get("measured", 0)
    if _many_more(a.get("with_any", 0), of_a, b.get("with_any", 0), of_b):
        worse.append(
            f"froze for a second or more: {a['with_any']} of {of_a}, "
            f"now {b['with_any']} of {of_b}"
        )
    said = f"{timed} taps and requests, {screens} screens; {thin} had too few"
    return said if timed else "", worse


def lines(
    report: dict[str, Any], released: Callable[[], list[str]] = released
) -> list[str]:
    groups = report.get("by") or []
    builds = {*report.get("commits", {}), *(g["commit"] for g in groups)}
    if len(builds) < 2:
        return []
    main = released()
    back = {
        b: next((n for n, c in enumerate(main) if c.startswith(b)), -1) for b in builds
    }
    if unknown := sorted(b for b, n in back.items() if n < 0):
        return [
            "",
            "Since the newest release: cannot say, git's main here does not hold "
            f"{', '.join(unknown)} (git fetch may help).",
        ]
    build = min(back, key=lambda b: back[b])
    out = ["", f"Since the newest release (build {build}), on the same kind of phone:"]
    if all(g["commit"] != build for g in groups):
        return [*out, "  its phones are not among the groups read (--groups 12)"]
    for now in (g for g in groups if g["commit"] == build):
        older = [g for g in groups if g["commit"] != build and _kind(g) == _kind(now)]
        was = min(older, key=lambda g: back[g["commit"]], default=None)
        if was is None:
            left = " shown (--groups 12)" if report.get("groups_left_out") else ""
            out.append(f"  {_name(now)}: no build before it{left}")
            continue
        sent = (
            f"{now['summaries']} summaries beside {was['summaries']} of {was['commit']}"
        )
        compared, worse = "", []
        if min(now["summaries"], was["summaries"]) >= ENOUGH_SENT:
            compared, worse = compare(was, now)
        if worse:
            out.append(f"  {_name(now)}: look at ({sent})")
            out.extend(f"    {x}" for x in worse)
        elif compared:
            out.append(f"  {_name(now)}: nothing stands out in {compared} ({sent})")
        else:
            out.append(f"  {_name(now)}: too few to tell ({sent})")
    return out
