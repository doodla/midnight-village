"""Is the game smoother since a version, on which phone, on which screen?

`just field-report --smoother-since <commit>` prints it. It reads the server's late frames
(over 50 ms, in every 1,000; `backend/apps/observe/smooth.py`): one number per summary and
screen, of every build kept. Builds from the version on are set beside those before it,
as git's main orders them, per kind of phone.

"smoother" and "worse" need ENOUGH summaries on both sides, middles at least APART apart,
and a difference that chance alone gives about once in 400 screens (SURE: the rank test's
standard errors). One phone sends several summaries: with the same friends on both sides an
unchanged game reads as changed under 1 in 100 times, with other friends' phones about 1
in 12 (10 phones, 4 games each) to 1 in 4 (5 phones, 10 games each). So the text says so.
"""

from __future__ import annotations

import math
from collections import defaultdict
from collections.abc import Callable
from statistics import median
from typing import Any

import field_since_release

ENOUGH = 10
APART = 5
SURE = 3.0
WHOLE = "whole"


def verdict(before: list[int], since: list[int]) -> str:
    """ "smoother", "worse", "no clear change" or "too few"."""
    a, b = len(before), len(since)
    if min(a, b) < ENOUGH:
        return "too few"
    fewer = sum((x > y) + (x == y) / 2 for x in before for y in since) / (a * b)
    errors = (fewer - 0.5) / math.sqrt((a + b + 1) / (12 * a * b))
    if abs(errors) < SURE or abs(median(before) - median(since)) < APART:
        return "no clear change"
    return "smoother" if errors > 0 else "worse"


def _middles(before: list[int], since: list[int]) -> str:
    return f"{median(before):.0f}, now {median(since):.0f}"


def _phone(device: str, before: dict[str, list[int]], since: dict[str, Any]) -> list:
    whole = before.get(WHOLE, []), since.get(WHOLE, [])
    sent = f"({len(whole[0])} reports before, {len(whole[1])} since)"
    said = verdict(*whole)
    if said == "too few":
        return [f"  {device}: too few to say {sent}, {ENOUGH} of each are needed"]
    out = [f"  {device}: {said}, {_middles(*whole)} {sent}"]
    screens: dict[str, list[str]] = defaultdict(list)
    for name in sorted({*before, *since} - {WHOLE}):
        pair = before.get(name, []), since.get(name, [])
        what = verdict(*pair)
        shown = f"{name} {_middles(*pair)}" if what in ("smoother", "worse") else name
        screens[what].append(shown)
    for what in ("smoother", "worse", "no clear change", "too few"):
        if screens[what]:
            out.append(f"    {what}: {'; '.join(screens[what])}")
    return out


def lines(
    late: list[dict[str, Any]],
    version: str,
    released: Callable[[], list[str]] = field_since_release.released,
) -> list[str]:
    main = released()
    at = next((n for n, c in enumerate(main) if c.startswith(version)), None)
    if at is None:
        return [f"Smoother since {version}? git's main here does not hold it."]
    known = {build[:7] for build in main}
    newer = {build[:7] for build in main[: at + 1]}
    before: dict[str, Any] = defaultdict(lambda: defaultdict(list))
    since: dict[str, Any] = defaultdict(lambda: defaultdict(list))
    for one in late:
        if one["commit"] in known:
            side = since if one["commit"] in newer else before
            for name, numbers in one["late"].items():
                side[one["device"]][name].extend(numbers)
    out = [
        f"Smoother since {version}? Late frames (over 50 ms) in every 1,000, the middle "
        "report's:"
    ]
    for device in sorted({*before, *since}):
        out.extend(_phone(device or "?", before[device], since[device]))
    if len(out) == 1:
        out.append("  no reports yet")
    elif any(": smoother" in line or ": worse" in line for line in out):
        out.append("  Other friends' phones before and since can do this too: a hint.")
    if left := sorted({one["commit"] or "?" for one in late} - known):
        out.append(f"  Left out, not in git's main here: {', '.join(left)}")
    return out
