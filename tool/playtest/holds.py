"""Real holds of a player's own card at night, judged by pictures.

The table's own tabs speak (semantics), and to an app that speaks a hold is a tap. So the
player's game opens in a second tab that never speaks, and a finger holds "You" there.
"""

import asyncio
import io
import time

from PIL import Image, ImageChops
from seats import WORDS

LENGTHS = (4.0, 1.0, 0.08)  # seconds a finger stays down, in turn; the last is a tap
SHOWN = (
    0.03  # of the screen changed at least: a card is up (a clock's digits are 0.002)
)
MINE = (
    "() => {"
    + WORDS
    + """
  const mine = nodes.filter(e => /^You(,|$)/.test(words(e))).map(e => e.getBoundingClientRect());
  mine.sort((a, b) => b.width * b.height - a.width * a.height);
  return mine.length ? {x: mine[0].x, y: mine[0].y, w: mine[0].width, h: mine[0].height} : null;
}"""
)


def changed(a, b):
    """The part of the screen that differs clearly between two pictures."""
    diff = (
        ImageChops.difference(a, b).convert("L").point(lambda v: 255 if v > 40 else 0)
    )
    return diff.histogram()[255] / (a.width * a.height)


async def look(page):
    return Image.open(io.BytesIO(await page.screenshot())).convert("RGB")


async def play(t, p, count):
    """`p` holds "You" `count` times; a line on how many did right, and a fault for each
    hold that showed nothing and for a card still up after the finger left."""
    box = await p.page.evaluate(MINE)
    if not box:
        t.fault(f"{p.name}: no card of their own to hold, sees {(await p.text())[:8]}")
        return
    x, y = box["x"] + box["w"] / 2, box["y"] + box["h"] / 2
    page = await p.ctx.new_page()
    await page.goto(p.app, wait_until="commit")
    await asyncio.sleep(10)
    touch = (await p.ctx.new_cdp_session(page)).send
    point = [{"x": x, "y": y, "radiusX": 6, "radiusY": 6, "force": 1}]
    name = f"{p.folder}/{p.name}-g{p.round}"
    rest, missed, began = await look(page), 0, time.time()
    rest.save(f"{name}-hold-00-rest.png")
    for i in range(1, count + 1):
        length = LENGTHS[i % len(LENGTHS)]
        down = time.time()
        await touch(
            "Input.dispatchTouchEvent", {"type": "touchStart", "touchPoints": point}
        )
        await asyncio.sleep(length)
        held = rest if length < 0.1 else await look(page)
        await touch("Input.dispatchTouchEvent", {"type": "touchEnd", "touchPoints": []})
        up = time.time() - down
        await asyncio.sleep(0.9)
        after = await look(page)
        shown, left = changed(rest, held), changed(rest, after)
        if i == 1:
            held.save(f"{name}-hold-01.png")
        tap = length < 0.1  # shorter than the app's own delay: must open nothing
        if (shown < SHOWN) != tap or left > SHOWN:
            missed += 1
            held.save(f"{name}-hold-{i:02d}-held.png")
            after.save(f"{name}-hold-{i:02d}-after.png")
            t.fault(
                f"{p.name}: hold {i}, {down - began:.0f} s in, {up:.1f} s long: "
                f"{shown:.3f} of the screen changed, {left:.3f} still after it"
            )
        rest = after if left < SHOWN else rest
    t.verdicts.append(f"{p.name}'s card: {count - missed} of {count} touches did right")
    await page.close()
    await p.page.bring_to_front()
