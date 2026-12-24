"""How many frames came late, per build, kind of phone and screen, over every summary kept:
what ``just field-report --smoother-since`` sets side by side (``tool/field_smoother.py``).

A frame is late when it took over 50 ms to draw; a freeze between two frames is not in it.
Each summary gives one pair per screen: its late frames in every 1,000, and how many they
were (the share alone also moves when a screen draws more or fewer quick frames, as a
clock does), so a long evening or one bad phone weighs no more than another. A summary's screen with under ``ENOUGH_FRAMES`` frames gives none. Which build is
newer the server does not know: the tool asks git.
"""

from __future__ import annotations

from collections import defaultdict
from typing import Any

from .models import FieldSummary

ENOUGH_FRAMES = 100
WHOLE = "whole"  # all the summary's screens together; no screen has this name


def late_frames() -> list[dict[str, Any]]:
    found: dict[tuple[str, str], dict[str, list[list[int]]]] = defaultdict(
        lambda: defaultdict(list)
    )
    sent = FieldSummary.objects.filter(body__has_key="frames").order_by()
    for commit, device, screens in sent.values_list("commit", "device", "body__frames"):
        counted = {
            name: (f.get("frames", 0), f.get("over_50", 0))
            for name, f in screens.items()
        }
        counted[WHOLE] = (
            sum(frames for frames, _ in counted.values()),
            sum(late for _, late in counted.values()),
        )
        for name, (frames, late) in counted.items():
            if frames >= ENOUGH_FRAMES:
                found[(commit[:7], device)][name].append(
                    [round(1000 * late / frames), late]
                )
    return [
        {
            "commit": commit,
            "device": device,
            "late": {name: sorted(by[name]) for name in sorted(by)},
        }
        for (commit, device), by in sorted(found.items())
    ]
