"""Is the game smoother since a version, on which phone, on which screen?

`just field-report --smoother-since <commit>` prints it. It reads the server's late frames
(over 50 ms; `backend/apps/observe/smooth.py`): per summary and screen the share in every
1,000 and the count, of every build kept. Builds from the version on are set beside those
before it, as git's main orders them, per kind of phone.

"smoother" and "worse" need ENOUGH summaries on both sides, the shares' middles at least
APART apart, and both the share and the count moved that way by more than chance alone
gives (SURE: the rank test's standard errors). The share alone would call a screen smoother
for drawing more quick frames; the count alone, for a shorter game. A phone as a whole gets
no word: it would read as smoother when a heavy screen is only opened less often.

A hint, not a proof: one phone sends several summaries, some many more than others, and an
evening can be bad for all. And it is slow to say anything: with 20 summaries on each side
a real halving is often still "no clear change".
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
CHANGED = ("smoother", "worse")
Late = list[int]  # one summary: its share in every 1,000, its count


def _moved(before: list[int], since: list[int]) -> float:
    """By how many standard errors ``since`` ranks lower than ``before``."""
    a, b = len(before), len(since)
    fewer = sum((x > y) + (x == y) / 2 for x in before for y in since) / (a * b)
    return (fewer - 0.5) / math.sqrt((a + b + 1) / (12 * a * b))


def verdict(before: list[Late], since: list[Late]) -> str:
    """ "smoother", "worse", "no clear change" or "too few"."""
    if min(len(before), len(since)) < ENOUGH:
        return "too few"
    share, count = (
        _moved([one[i] for one in before], [one[i] for one in since]) for i in (0, 1)
    )
    if abs(_middle(before) - _middle(since)) < APART:
        return "no clear change"
    if min(share, count) >= SURE:
        return "smoother"
    return "worse" if max(share, count) <= -SURE else "no clear change"


def _middle(side: list[Late]) -> float:
    return median(share for share, _ in side)


def _middles(before: list[Late], since: list[Late]) -> str:
    return f"{_middle(before):.0f}, now {_middle(since):.0f}"


def _phone(device: str, before: dict[str, list[Late]], since: dict[str, Any]) -> list:
    said: dict[str, list[str]] = defaultdict(list)
    for name in sorted({*before, *since}):
        pair = before.get(name, []), since.get(name, [])
        what = verdict(*pair)
        sent = f" ({len(pair[0])} reports before, {len(pair[1])} since)"
        said[what].append(
            f"{name} {_middles(*pair)}{sent}" if what in CHANGED else name
        )
    if set(said) <= {"too few"}:
        return [
            f"  {device}: too few reports, {ENOUGH} before and {ENOUGH} since needed"
        ]
    return [
        f"  {device}:",
        *(
            f"    {what}: {'; '.join(said[what])}"
            for what in (*CHANGED, "no clear change", "too few")
            if said[what]
        ),
    ]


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
        f"Smoother since {version}? Pictures that took over 50 ms to draw, in every "
        "1,000, the middle report's:"
    ]
    for device in sorted({*before, *since}):
        out.extend(_phone(device or "?", before[device], since[device]))
    if len(out) == 1:
        out.append("  no reports yet")
    elif any(f"    {what}: " in line for line in out for what in CHANGED):
        out.append(
            "  A hint: other friends' phones, another evening, or one phone that sent "
            "many reports can do this too."
        )
    if any("no clear change" in line for line in out):
        out.append("  No clear change does not mean that nothing got better.")
    if left := sorted({one["commit"] or "?" for one in late} - known):
        out.append(f"  Left out, not in git's main here: {', '.join(left)}")
    return out
