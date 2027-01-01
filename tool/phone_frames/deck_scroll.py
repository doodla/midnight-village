"""Six real drags through the host's deck and back, with the map pass's controls."""

import asyncio
import time

import checks
from moment_plan import Lost

CARD = "03 add a Minion"
DONE = "Done -> 02"
DRAGS = {
    f"03 deck scroll {n} {way}": way for n in range(1, 4) for way in ("down", "up")
}
SECONDS = 0.75
MOVES = round(60 * SECONDS)


async def drag(phone, x, start, end):
    """Aim for 60 moves per second, without adding CDP latency to each delay."""
    began = time.monotonic()
    await phone.press(x, start)
    try:
        for step in range(1, MOVES + 1):
            fraction = step / MOVES
            await asyncio.sleep(max(0, began + SECONDS * fraction - time.monotonic()))
            await phone.move(x, start + fraction * (end - start))
        await asyncio.sleep(0.125)  # stop the finger before lifting to avoid a fling
    finally:
        await phone.lift()


async def play(run, done):
    phone = run.P
    if not run.measuring:
        # The short map pass stops after CARD, before it would normally map Done.
        run.boxes[DONE] = await phone.find(done)
        return
    card, footer = run.boxes.get(CARD), run.boxes.get(DONE)
    if not card or not footer:
        raise Lost(CARD, "map the deck again to locate its first row and Done")
    # Stay a card width clear of the fixed footer. The return travels a little
    # farther to reach the top despite the drag threshold in each direction.
    x = card["x"] + card["w"] / 2
    bottom = footer["y"] - card["w"]
    middle = card["y"] + card["h"] / 2
    upper = card["y"] + card["h"] / 4
    if not (0 < x < phone.width and 0 < upper < middle < bottom):
        raise Lost(CARD, "the mapped deck has no room for the drag")
    await run.quiet(gap=0.6, most=8, name="before scrolling the deck")
    await phone.screencast(True)
    try:
        await phone.base()
        top = before = checks.png(phone.shots[-1][1])
        for name, way in DRAGS.items():
            start, end = (bottom, middle) if way == "down" else (upper, bottom)
            t0 = await phone.now()
            await drag(phone, x, start, end)
            lift = await phone.now()
            await run.quiet(most=10, name=name)
            t1 = await phone.now()
            since = (phone.origin_ms + t0) / 1000
            if checks.actions(phone.sent, since):
                raise Lost(name, "dragging the deck sent a change")
            shots = [
                s for s in phone.shots if since <= s[0] < (phone.origin_ms + t1) / 1000
            ]
            if not shots:
                raise Lost(name, "no picture arrived during the drag")
            after = checks.png(max(shots, key=lambda s: s[0])[1])
            shifted = checks.differs(before, after, blur=0, shift=0)
            at_top = checks.differs(top, after, blur=0, shift=0)
            if shifted <= checks.ANSWER_DIFF or (at_top <= checks.ANSWER_DIFF) != (
                way == "up"
            ):
                raise Lost(
                    name, "the deck did not move or return to its starting position"
                )
            run.moments.append(
                {
                    "name": name,
                    "kind": "drag",
                    "t0": t0,
                    "t1": t1,
                    "note": {
                        "lift": lift,
                        "changed": shifted,
                        "vs_top": at_top,
                        "from_y": start,
                        "to_y": end,
                        "x": x,
                    },
                }
            )
            before = after
    finally:
        await phone.screencast(False)
