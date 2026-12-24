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
PICKED = 0.1  # Skip picked or not is 0.06; the smallest card held up is 0.138
MINE = (
    "() => {"
    + WORDS
    + """
  const mine = nodes.filter(e => /^You(,|$)/.test(words(e))).map(e => e.getBoundingClientRect());
  mine.sort((a, b) => b.width * b.height - a.width * a.height);
  return mine.length ? {x: mine[0].x, y: mine[0].y, w: mine[0].width, h: mine[0].height} : null;
}"""
)


# Every stretch the page's one thread was busy, as [from, to] in the bench's own clock:
# meanwhile the phone draws nothing and hears no finger.
BUSY = """window.__busy = []; new PerformanceObserver(l => l.getEntries().forEach(e => {
  const from = (performance.timeOrigin + e.startTime) / 1000;
  window.__busy.push([from, from + e.duration / 1000]);
})).observe({type: "longtask", buffered: true});
window.__touches = [];
for (const kind of ["pointerdown", "pointerup", "pointercancel"])
  addEventListener(kind, e => window.__touches.push(
    [kind, Date.now() / 1000, e.target.tagName]), {capture: true});"""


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
    hold that showed nothing and for a card still up after the finger left. One player
    at a time: five at once, and a machine that draws without a graphics chip shows each
    screen seconds late, which looks like missed holds and cards that stay up."""
    box = await p.page.evaluate(MINE)
    if not box:
        t.fault(f"{p.name}: no card of their own to hold, sees {(await p.text())[:8]}")
        return
    x, y = box["x"] + box["w"] / 2, box["y"] + box["h"] / 2
    board = await look(p.page)
    if t.at_once:
        async with t.one_holds:
            await at_once(t, p, board, x, y)
        await p.page.bring_to_front()
        return
    page = await p.ctx.new_page()
    await page.add_init_script(BUSY)
    await page.goto(p.app, wait_until="commit")
    for _ in range(60):  # the same board as in the first tab, not the title before it
        await asyncio.sleep(1)
        if changed(board, await look(page)) < SHOWN:
            break
    else:
        t.fault(f"{p.name}: a second tab does not show the night after 60 s")
        await page.close()
        await p.page.bring_to_front()
        return
    touch = (await p.ctx.new_cdp_session(page)).send
    point = [{"x": x, "y": y, "radiusX": 6, "radiusY": 6, "force": 1}]
    name = f"{p.folder}/{p.name}-g{p.round}"
    async with t.one_holds:
        await touches(t, p, count, page, touch, point, name)
    await page.close()
    await p.page.bring_to_front()


WAITS = (0, 0.5, 1, 2, 4)  # seconds between the board's first picture and the finger


async def at_once(t, p, board, x, y):
    """A fresh tab each time, and a finger for 1 s so soon after its board is there: does
    the card open, and did the browser hand the touch over?"""
    for _ in range(2):
        wait = WAITS[t.tries % len(WAITS)]
        t.tries += 1
        page = await p.ctx.new_page()
        await page.add_init_script(BUSY)
        await page.goto(p.app, wait_until="commit")
        end = time.time() + 60
        while changed(board, rest := await look(page)) >= SHOWN and time.time() < end:
            await asyncio.sleep(0.05)
        there = time.time()
        touch = (await p.ctx.new_cdp_session(page)).send
        point = [{"x": x, "y": y, "radiusX": 6, "radiusY": 6, "force": 1}]
        await asyncio.sleep(wait)
        down = time.time()
        await touch(
            "Input.dispatchTouchEvent", {"type": "touchStart", "touchPoints": point}
        )
        await asyncio.sleep(1)
        held = await look(page)
        await touch("Input.dispatchTouchEvent", {"type": "touchEnd", "touchPoints": []})
        got = [
            (k, round(at - down, 2), e) for k, at, e in await page.evaluate("__touches")
        ]
        busy = [round(b - a, 2) for a, b in await page.evaluate("__busy") if b > there]
        opened = changed(rest, held) >= SHOWN
        t.verdicts.append(
            f"{p.name}: touched {down - there:.1f} s after the board was there: "
            f"{'opens' if opened else 'NOTHING'}; the browser: {got}; busy {busy}"
        )
        if not opened:
            held.save(f"{p.folder}/{p.name}-g{p.round}-at-once-{t.tries}.png")
            t.fault(f"{p.name}: a hold {down - there:.1f} s after the board: nothing")
        await page.close()


async def touches(t, p, count, page, touch, point, name):
    froze = []  # the longest stretch the phone stood still in each touch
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
        busy = await page.evaluate("window.__busy")
        froze.append(
            max((b - a for a, b in busy if b > down and a < down + up), default=0)
        )
        shown, left = changed(rest, held), changed(rest, after)
        if i == 1:
            held.save(f"{name}-hold-01.png")
        tap = length < 0.1  # shorter than the app's own delay: must open nothing
        if (
            tap and left < PICKED
        ):  # a tap on the own card picks Skip, the next undoes it
            rest, left = after, 0
        if (shown < SHOWN) != tap or left > SHOWN:
            missed += 1
            held.save(f"{name}-hold-{i:02d}-held.png")
            after.save(f"{name}-hold-{i:02d}-after.png")
            t.fault(
                f"{p.name}: hold {i}, {down - began:.0f} s in, {up:.1f} s long: "
                f"{shown:.3f} of the screen changed, {left:.3f} still after it, "
                f"the phone stood still for {froze[-1]:.1f} s"
            )
        rest = after if left < SHOWN else rest
    t.verdicts.append(
        f"{p.name}'s card: {count - missed} of {count} touches did right; stood still "
        f"{froze[0]:.2f} s in the first, at most {max(froze[1:]):.2f} s later"
    )
