"""A role face or My night report seen before the finger leaves.

The map pass keeps two agreeing pictures as one reference in its existing
local boxes file. The measured pass uses the existing screencast. Only time
and frame counts go to the report. A covered card, a pressed note or a
picture which comes up after the lift cannot stand in for the revelation.
"""

import asyncio
import base64
import io
import math
import re
import time
from typing import TypeGuard

import checks


def kind(name):
    return {
        "04 hold the card": "card",
        "08 hold My night": "story",
    }.get(name.rpartition(": ")[-1])


async def _shown(phone, name, control):
    from app_words import say, starts
    from page_probe import FIND, FIND_ANY

    if kind(name) == "card":
        # HoldToReveal's in-place face excludes the words from semantics
        # for a finger. The button changes from "hidden" to its own name.
        box = await phone.page.evaluate(FIND, [starts("CardCopy.headline"), 0])
        hidden = say("SpokenCopy.hidden", target=say("CardCopy.headline"))
        if (
            not box
            or box["role"] != "button"
            or box["label"].startswith(hidden)
            or box["h"] < control["h"] / 2
        ):
            return None
        # YourCardScreen lends the face room below the old touch area
        # while Ready is hidden (ScreenFrame.overActions plus Space.xs).
        # Include the last line of the normal face.
        box = {**control, "h": control["h"] + 24}
    else:
        # NightStoryView speaks the whole report, including the dealt
        # role. The dawn note and the button for My night do not.
        role = name.partition(": ")[0].split()[-1]
        label = say("NightStoryCopy.cardUp", who=say("NightCopy.you"), role=role)
        box = await phone.page.evaluate(FIND_ANY, [re.escape(label), 0])
        if not box or box["h"] < control["h"] or box["y"] >= control["y"]:
            return None
    return {k: box[k] for k in ("x", "y", "w", "h")}


async def _screen(phone):
    return checks.png(await phone.page.screenshot(type="png", scale="css")).convert("L")


async def _reference(phone, name, control, before, end):
    from page_probe import OWED

    # The unslowed pass may take longer to turn the card on a busy machine.
    # Wait for its label and a stable picture, never merely a fixed delay.
    prior = None
    await asyncio.sleep(0.5)
    while time.monotonic() < end:
        box = await _shown(phone, name, control)
        if box and not await phone.page.evaluate(OWED):
            box["h"] = min(box["h"], before.height - box["y"])
            image = checks.cut(await _screen(phone), box)
            if not await phone.page.evaluate(OWED):
                if (
                    prior
                    and prior[0] == box
                    and checks.differs(prior[1], image, shift=0) <= 0.01
                ):
                    minimum = checks.HOLD_FACE if kind(name) == "card" else 0.08
                    if checks.differs(checks.cut(before, box), image) >= minimum:
                        data = io.BytesIO()
                        image.save(data, format="PNG", compress_level=1)
                        return {
                            "box": box,
                            "png": base64.b64encode(data.getvalue()).decode(),
                        }
                prior = box, image
        await asyncio.sleep(0.12)
    return {"missing": "no changed and stable held reference"}


async def map_touch(phone, name, box, at, hold):
    point = box["x"] + box["w"] * at[0], box["y"] + box["h"] * at[1]
    if not kind(name):
        await phone.touch(*point, hold)
        return None
    before = await _screen(phone)
    start = time.monotonic()
    await phone.press(*point)
    try:
        ref = await _reference(phone, name, box, before, start + 5)
        await asyncio.sleep(max(0, start + hold - time.monotonic()))
    finally:
        await phone.lift()
    return {"kind": kind(name), **ref}


def _matches(reference, crop):
    # Account for the CSS crop against a JPEG scaled by Chrome. Also compare
    # local patches so that a missing name on an otherwise correct card
    # cannot hide among thousands of identical pixels.
    from PIL import ImageFilter

    for delta in checks._deltas(reference, crop, blur=1, shift=1):
        if sum(delta.histogram()[25:]) > delta.width * delta.height * 0.025:
            continue
        if delta.filter(ImageFilter.BoxBlur(3)).getextrema()[1] <= 40:
            return True
    return False


def measure(expect, phone, baseline, down, touches):
    ref = expect.get("held")
    if ref is None:
        return {}
    if "missing" in ref:
        return {"held": {"missing": ref["missing"]}}
    match touches:
        case [("pointerdown", start), ("pointerup", end)] if end > start:
            up = down + (end - start) / 1000
        case _:
            return {"held": {"missing": "no unique down and up"}}
    if baseline is None or not baseline[0] < down < up:
        return {"held": {"missing": "no settled before picture"}}
    image = checks.png(base64.b64decode(ref["png"]))

    def matches(frame):
        screen = checks.png(frame)
        return _matches(
            image, checks.cut(screen, ref["box"], screen.width / phone.width)
        )

    shots = sorted(phone.shots, key=lambda s: s[0])
    if matches(baseline[1]) or any(
        matches(frame)
        for at, frame in shots
        if baseline[0] <= at <= down and frame is not baseline[1]
    ):
        return {"held": {"missing": "face already visible before the hold"}}
    # Count only the final uninterrupted run strictly before the actual lift.
    # A still picture may generate just one frame. Report its time left to
    # release separately from the span between observed matching frames.
    seen = []
    for at, frame in reversed(shots):
        if at >= up:
            continue
        if at <= down:
            break
        if not matches(frame):
            if seen and at == seen[-1]:
                return {"held": {"missing": "conflicting held frames"}}
            break
        seen.append(at)
    if not seen:
        return {"held": {"missing": "no sustained match before lift"}}
    if shots[-1][0] < up or matches(shots[-1][1]):
        return {"held": {"missing": "no evidence the held picture closed"}}
    return {
        "held": {
            "kind": ref["kind"],
            "first_ms": round((seen[-1] - down) * 1000, 1),
            "span_ms": round((seen[0] - seen[-1]) * 1000, 1),
            "left_ms": round((up - seen[-1]) * 1000, 1),
            "frames": len(seen),
        }
    }


def _time(value: object) -> TypeGuard[float]:
    return (
        isinstance(value, (float, int))
        and not isinstance(value, bool)
        and 0 <= value < math.inf
    )


def reading(name, tap):
    """Older boxes or recordings lack this proof. Never use the tap's
    answer, which on a card is the Ready button after the finger lifted.
    """
    held = tap.get("held") or {}
    if held.get("missing") or held.get("kind") != kind(name):
        return None, held.get("missing") or "no held reference, map the game again"
    start, span, left = (held.get(k) for k in ("first_ms", "span_ms", "left_ms"))
    contact = tap.get("contact_ms")
    frames = held.get("frames")
    if (
        not _time(start)
        or not _time(span)
        or not _time(left)
        or not _time(contact)
        or type(frames) is not int
        or frames < 1
        or (frames == 1 and span > 0)
        or left <= 0
        or span > left
        or abs(start + left - contact) > 0.61
    ):
        return None, "missing or inconsistent held timing"
    return start, ""
