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


def _encode(image):
    data = io.BytesIO()
    image.save(data, format="PNG", compress_level=1)
    return base64.b64encode(data.getvalue()).decode()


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
                        return {"box": box, "png": _encode(image)}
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


def _distinct(kind, shown, cover):
    # A blank canvas can also differ substantially from the secret.
    low, high = cover.convert("L").getextrema()
    return high - low > 40 and checks.differs(shown, cover) >= (
        checks.HOLD_FACE if kind == "card" else 0.08
    )


def _control_problem(returned, control, hidden):
    if not isinstance(returned, dict):
        return "hidden control absent"
    if not returned.get("label", "").startswith(hidden):
        return "hidden control label missing"
    if returned.get("role") != "button":
        return "hidden control is not a button"
    if any(
        not _time(returned.get(k)) or abs(returned[k] - control[k]) > 1
        for k in ("x", "y", "w", "h")
    ):
        return "hidden control moved"
    return ""


async def _board_map(phone, ref, control, first, last):
    """TalkView centres the note under the board. Reflect the left edge of
    NightStoryView about the note's centre to include NightRail's 'You' tag.
    The deck above the first name tag is independent of lobby-code badges.
    """
    from page_probe import FIND_ANY
    from tables import GUEST, HOST_BOT, NAMES

    names = "|".join(map(re.escape, [*NAMES, HOST_BOT, GUEST, "Host"]))
    tag = await phone.page.evaluate(FIND_ANY, [rf"^(?:{names})\b", 0])
    if not isinstance(tag, dict) or not _time(tag.get("y")):
        ref["cover_missing"] = "no public name tag"
        return
    box = ref["box"]
    width = math.ceil(2 * (control["x"] - box["x"]) + control["w"])
    height = int(tag["y"]) - int(box["y"])
    if not (
        int(box["w"]) <= width <= last.width - int(box["x"])
        and 0 < height < int(box["h"])
    ):
        ref["cover_missing"] = "inconsistent board geometry"
        return
    board = {**box, "w": width}
    if not _matches(checks.cut(first, board), checks.cut(last, board)):
        ref["cover_missing"] = "public board still changing"
        return
    ref["deck_height"] = height
    ref["cover_png"] = _encode(checks.cut(last, board))


async def map_cover(phone, ref, control, returned):
    """After put_down and settling, save the actual restored area. On 04
    Ready and the teaching ring can differ from the picture before the hold.
    Never use the measured run's last picture as its own proof.
    """
    from app_words import say
    from page_probe import FIND, OWED

    if not ref or "png" not in ref:
        return
    card = ref["kind"] == "card"
    target = say("CardCopy.headline" if card else "TalkCopy.myNight")
    hidden = say("SpokenCopy.hidden", target=target)
    # The generic "My night" pattern also finds the still-open button.
    # Wait for the actual hidden button at its original position. Never tap.
    problem = _control_problem(returned, control, hidden)
    for _ in range(10):
        if not problem:
            break
        await asyncio.sleep(0.12)
        result = await phone.page.evaluate(FIND, ["^" + re.escape(hidden), 0])
        if result:
            problem = _control_problem(result, control, hidden)
    if problem:
        ref["cover_missing"] = problem
        return
    box = ref["box"]
    shown = checks.png(base64.b64decode(ref["png"]))
    # The accessibility label may already be back while the last turn
    # is still drawing. Only the map pass waits for this evidence.
    prior = await _screen(phone)
    for attempt in range(8):
        await asyncio.sleep(0.12)
        after = await _screen(phone)
        last = checks.cut(after, box)
        if (
            not await phone.page.evaluate(OWED)
            and _matches(checks.cut(prior, box), last)
            and _distinct(ref["kind"], shown, last)
        ):
            if attempt:
                returned = await phone.page.evaluate(FIND, ["^" + re.escape(hidden), 0])
                if problem := _control_problem(returned, control, hidden):
                    ref["cover_missing"] = problem
                    return
            if card:
                ref["cover_png"] = _encode(last)
            else:
                await _board_map(phone, ref, control, prior, after)
            return
        prior = after
    ref["cover_missing"] = "no stable, distinct covered reference"


def _cover(ref, shown, shots, baseline, down, up, width):
    """First of the final matching photos strictly after actual pointerup.
    The secret may have become unreadable before this picture arrived.
    """
    if reason := ref.get("cover_missing"):
        return {"cover_missing": reason}
    if "cover_png" not in ref:
        return {}  # An older map can still time the reveal.
    try:
        image = checks.png(base64.b64decode(ref["cover_png"], validate=True))
        image.load()
    except (TypeError, ValueError, OSError) as error:
        return {"cover_missing": f"invalid covered reference ({type(error).__name__})"}
    box = ref["box"]
    story = ref["kind"] == "story"
    if not (
        image.height == shown.height
        and shown.width <= image.width <= width - int(box["x"])
        and (story or image.width == shown.width)
        and _distinct(ref["kind"], shown, image.crop((0, 0, *shown.size)))
    ):
        return {"cover_missing": "covered reference not comparable"}
    box = {**box, "w": image.width}

    def crop(frame):
        screen = checks.png(frame)
        return checks.cut(screen, box, screen.width / width)

    if story:
        # Lobby codes change public badges. Verify the public deck against
        # the map, then require this room's whole board and rail to return.
        height = ref.get("deck_height")
        if type(height) is not int or not 0 < height < image.height:
            return {"cover_missing": "no public deck reference"}
        visible = (0, 0, image.width, height)
        deck = image.crop(visible)
        low, high = deck.convert("L").getextrema()
        before = crop(baseline[1])
        if (
            high - low <= 40
            or before.size != image.size
            or not _matches(deck, before.crop(visible))
            or not _distinct("story", shown, before.crop((0, 0, *shown.size)))
            or any(
                not _matches(before, crop(frame))
                for at, frame in shots
                if baseline[0] <= at <= down and frame is not baseline[1]
            )
        ):
            return {"cover_missing": "no settled public board before hold"}
        image = before

    first = None
    for at, frame in reversed(shots):
        if at <= up:
            break
        if not _matches(image, crop(frame)):
            if first == at:
                return {"cover_missing": "conflicting cover photos"}
            break
        first = at
    if first is None:
        return {"cover_missing": "no settled cover match after lift"}
    return {"cover_ms": round((first - up) * 1000, 1)}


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
            **_cover(ref, image, shots, baseline, down, up, phone.width),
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
