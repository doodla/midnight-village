"""Did the newest release make it worse for real phones? (`just field-report` prints it.)

Reads the report's groups (`by`: a build on one kind of phone) and sets the newest build
beside the one before it on the same kind of phone. It says `worse` only for a clear
change, `no worse` when enough was measured, and otherwise that it cannot tell.

The limits: ENOUGH_SENT summaries on both sides (a table's worth), ENOUGH_TIMED times of
the same tap or request, and twice as slow. With times spread as phones' are, a release
that changed nothing reads as twice as slow under 1 time in 100 per kind; one that made
a thing three times slower is seen 9 times in 10 (drawn 3,000 times, seeded).
"""

from __future__ import annotations

from typing import Any

ENOUGH_SENT = 5
ENOUGH_TIMED = 40
ENOUGH_FRAMES = 1000
SLOWER = 2.0
AT_LEAST_MS = 100
LONG_SHARE = 0.005  # of the frames: half of one in a hundred more over 100 ms
FROZE_SHARE = 0.4  # of the phones: two more in five that froze for a second


def _kind(group: dict[str, Any]) -> tuple[Any, ...]:
    return tuple(group.get(k) for k in ("device", "renderer", "isolated", "fallback"))


def newest(groups: list[dict[str, Any]]) -> str | None:
    """The build heard for the first time last. (The one heard last can be an old one:
    a tab left open.)"""
    first: dict[str, str] = {}
    for g in groups:
        first[g["commit"]] = min(first.get(g["commit"], g["first"]), g["first"])
    return max(first, key=lambda c: first[c]) if len(first) > 1 else None


def _slower(name: str, was: Any, now: Any) -> tuple[bool, str | None]:
    """(were both measured enough, what to say when it got worse)."""
    if not was or not now or min(was["values"], now["values"]) < ENOUGH_TIMED:
        return False, None
    a, b = was["p90"], now["p90"]
    worse = b >= a * SLOWER and b - a >= AT_LEAST_MS
    return True, f"{name}: slowest tenth {a:.0f} ms, now {b:.0f} ms" if worse else None


def compare(was: dict[str, Any], now: dict[str, Any]) -> tuple[int, list[str]]:
    """(how many things could be compared, the ones that got worse)."""
    found: list[tuple[bool, str | None]] = []
    before = {t["kind"]: t["legs"].get("total") for t in was["taps"]}
    for t in now["taps"]:
        found.append(_slower(t["kind"], before.get(t["kind"]), t["legs"].get("total")))
    before = {r["path"]: r.get("round") for r in was["requests"]}
    for r in now["requests"]:
        found.append(_slower(r["path"], before.get(r["path"]), r.get("round")))
    screens = {s["screen"]: s for s in was["screens"]}
    for s in now["screens"]:
        old = screens.get(s["screen"])
        if not old or min(old["frames"], s["frames"]) < ENOUGH_FRAMES:
            continue
        a, b = (x["over_100"] / x["frames"] for x in (old, s))
        worse = b >= a * SLOWER and b - a >= LONG_SHARE
        said = f"{s['screen']}: frames over 100 ms {a:.1%}, now {b:.1%}"
        found.append((True, said if worse else None))
    a, b = was.get("stalls") or {}, now.get("stalls") or {}
    if min(a.get("measured", 0), b.get("measured", 0)) >= ENOUGH_SENT:
        if b["with_any"] / b["measured"] - a["with_any"] / a["measured"] >= FROZE_SHARE:
            said = (
                f"froze for a second or more: {a['with_any']} of {a['measured']}, "
                f"now {b['with_any']} of {b['measured']}"
            )
            found.append((True, said))
        else:
            found.append((True, None))
    return sum(measured for measured, _ in found), [x for _, x in found if x]


def lines(report: dict[str, Any]) -> list[str]:
    groups = report.get("by") or []
    build = newest(groups)
    if build is None:
        return []
    out = ["", f"Since the newest release (build {build}), on the same kind of phone:"]
    for now in (g for g in groups if g["commit"] == build):
        what = f"  {now['device']}, {now['renderer']}"
        older = [g for g in groups if g["commit"] != build and _kind(g) == _kind(now)]
        was = max(older, key=lambda g: g["first"], default=None)
        if was is None:
            out.append(f"{what}: no build before it in this window")
            continue
        sent = (
            f"{now['summaries']} summaries beside {was['summaries']} of {was['commit']}"
        )
        enough = min(now["summaries"], was["summaries"]) >= ENOUGH_SENT
        compared, worse = compare(was, now) if enough else (0, [])
        if not compared:
            out.append(f"{what}: too few phones to tell ({sent})")
        elif not worse:
            out.append(f"{what}: no worse in {compared} things compared ({sent})")
        else:
            out.append(f"{what}: WORSE ({sent})")
            out.extend(f"    {x}" for x in worse)
    return out
