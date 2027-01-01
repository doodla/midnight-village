"""The live game's newest evenings, told by their own plain events
(`just field-report --evenings N`), for a fresh reader to say what the game should do
better: it gets these lines and no hint of what to look for. What may be in them:
`backend/apps/observe/diary.py`."""

from __future__ import annotations

import json
import urllib.request
from typing import Any

ABOUT = """\
Do not guess why. These lines say who waited and when, never the reason, and a guessed
reason is mostly wrong. Answer with moments (the time, and what is seen there) and with
questions for the table, not with conclusions.

Friends at one table play One Night Ultimate Werewolf, each on a phone. Letters are
people and mean nothing beyond their evening. Times are h:mm:ss since it began; the
clock stands still during a night, and nothing is told of it, so a phone that was
gone before a night may be back with no line saying so; after a night with a phone away it
stands still until that phone is back or the next deal. "Still out" is who has not yet
tapped ready, phones that are gone among them. The clock stands still during a vote too:
only that it began and that the votes were shown is told."""


def fetch(api: str, last: int, headers: dict[str, str]) -> dict[str, Any]:
    url = f"{api.rstrip('/')}/api/observe/diary/?last={last}"
    asked = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(asked, timeout=30) as answer:
        return json.load(answer)


def clock(line: str) -> str:
    """ "3725 cards dealt" as "1:02:05 cards dealt"."""
    seconds, _, what = line.partition(" ")
    s = int(seconds)
    return f"{s // 3600}:{s // 60 % 60:02d}:{s % 60:02d} {what}"


def text(diary: dict[str, Any]) -> str:
    if not diary["evenings"]:
        return "No evening is kept."
    parts = [ABOUT]
    for evening in diary["evenings"]:
        began = evening["began"].replace("T", " ").replace(":00Z", "h UTC")
        lines = [f"Evening of {began}", *map(clock, evening["lines"])]
        parts.append("\n".join(lines))
    return "\n\n".join(parts)
