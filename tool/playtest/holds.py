"""Real holds of a player's own card at night, judged by pictures.

The table's own tabs speak (semantics), and to an app that speaks a hold is a tap. So the
player's game opens in a second tab that never speaks, and a finger holds "You" there.
"""

import asyncio
import io
import random
import time
from datetime import datetime

from evenings import EVENINGS, FIVE
from evenings import LENGTHS as STAGES
from own_taps import ACTS, TURN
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
DEAF = """for (const kind of ["pointerup", "pointercancel", "pointerout", "pointerleave",
    "touchend", "touchcancel"])
  addEventListener(kind, e => window.__deaf && e.stopImmediatePropagation(), {capture: true});
"""  # while `__deaf`, the app is never told that a finger lifted
BUSY = """window.__busy = []; new PerformanceObserver(l => l.getEntries().forEach(e => {
  const from = (performance.timeOrigin + e.startTime) / 1000;
  window.__busy.push([from, from + e.duration / 1000]);
})).observe({type: "longtask", buffered: true});
window.__touches = []; window.__landed = []; window.__first = null;
addEventListener("pointerdown", e => window.__landed.push(
  (performance.timeOrigin + e.timeStamp) / 1000), {capture: true});
addEventListener("flutter-first-frame", () => { window.__first = Date.now() / 1000; });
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
            act = {"lost": lost_finger, "again": again_and_again}.get(
                t.at_once, at_once
            )
            await act(t, p, board, x, y)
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
        wait = WAITS[t.tries % len(WAITS)] if t.at_once == "spread" else 0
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
        opened = changed(rest, held) >= SHOWN
        late = None
        while (
            not opened and late is None and time.time() - down < 4
        ):  # does it come yet?
            await asyncio.sleep(0.2)
            if changed(rest, await look(page)) >= SHOWN:
                late = round(time.time() - down, 1)
        await touch("Input.dispatchTouchEvent", {"type": "touchEnd", "touchPoints": []})
        first = await page.evaluate("window.__first")
        since = f"{down - first:.2f} s after the app's first frame" if first else "?"
        got = [
            (k, round(at - down, 2), e) for k, at, e in await page.evaluate("__touches")
        ]
        busy = [round(b - a, 2) for a, b in await page.evaluate("__busy") if b > there]
        t.verdicts.append(
            f"{p.name}: touched {down - there:.1f} s after the board was there: "
            f"{'opens' if opened else f'NOTHING in 1 s, late: {late}'}; {since}; "
            f"at {x:.0f}, {y:.0f}; the browser: {got}; busy {busy}"
        )
        if not opened:
            name = f"{p.folder}/{p.name}-g{p.round}-at-once-{t.tries}"
            rest.save(f"{name}-rest.png")
            held.save(f"{name}.png")
            t.fault(f"{p.name}: a hold {down - there:.1f} s after the board: nothing")
        await page.close()


async def lost_finger(t, p, board, x, y):
    """The card is held as the page goes to the back, or loses its focus, and the app never
    hears of the lift. Back again: is the card shut, and does the next hold open it?"""
    ways = {
        "put away": [(TURN, "hidden"), (TURN, "visible")],
        "out of focus": [
            ("k => dispatchEvent(new Event(k))", k) for k in ("blur", "focus")
        ],
    }
    page = await p.ctx.new_page()
    await page.add_init_script(DEAF + BUSY)
    await page.goto(p.app, wait_until="commit")
    end = time.time() + 60
    while changed(board, await look(page)) >= SHOWN and time.time() < end:
        await asyncio.sleep(0.1)
    await asyncio.sleep(2)
    touch = (await p.ctx.new_cdp_session(page)).send

    def finger(kind):
        at = [{"x": x, "y": y, "radiusX": 6, "radiusY": 6, "force": 1}]
        points = at if kind == "touchStart" else []
        return touch("Input.dispatchTouchEvent", {"type": kind, "touchPoints": points})

    async def held(rest):
        """The finger goes down: the card's picture and the seconds it took, 5 at most."""
        began = time.time()
        await finger("touchStart")
        while changed(rest, seen := await look(page)) < PICKED:
            if time.time() > began + 5:
                break
        return seen, time.time() - began

    for way, (away, back) in ways.items():
        rest = await look(page)
        seen, took = await held(rest)
        first = changed(rest, seen) >= PICKED
        await page.evaluate(*away)
        await page.evaluate("window.__deaf = true")
        await finger("touchEnd")
        await asyncio.sleep(2)
        await page.evaluate("window.__deaf = false")
        await page.evaluate(*back)
        await asyncio.sleep(1.5)
        after = await look(page)
        shut = changed(rest, after) < PICKED
        again, late = await held(rest)
        await finger("touchEnd")
        await asyncio.sleep(1)
        opens = changed(rest, again) >= PICKED
        # The night ends once all who act have chosen.
        if (await t.oracle())["phase"] != "night":
            t.verdicts.append(f"{p.name}, the page {way}: the night was over, no word")
            break
        t.verdicts.append(
            f"{p.name}, the page {way} under the finger: the card opened first {first} ({took:.1f} s), "
            f"shut on coming back {shut}, opens on the next hold {opens} ({late:.1f} s)"
        )
        if not (first and shut and opens):
            name = f"{p.folder}/{p.name}-g{p.round}-lost-{way.replace(' ', '-')}"
            after.save(f"{name}-back.png")
            again.save(f"{name}-again.png")
            t.fault(
                f"{p.name}, {way}: opened {first}, shut {shut}, opens again {opens}"
            )
    await page.close()


async def again_and_again(t, p, board, x, y):
    """How long until the held card is on the screen, four times in one fresh tab: is
    the first drawing slower than the next ones?"""
    page = await p.ctx.new_page()
    await page.add_init_script(BUSY)
    await page.goto(p.app, wait_until="commit")
    end = time.time() + 60
    while changed(board, await look(page)) >= SHOWN and time.time() < end:
        await asyncio.sleep(0.1)
    await asyncio.sleep(3)  # the page has settled: only the card is new
    touch = (await p.ctx.new_cdp_session(page)).send
    point = [{"x": x, "y": y, "radiusX": 6, "radiusY": 6, "force": 1}]
    took, looks = [], []
    for _ in range(4):
        rest = await look(page)
        down, shown = time.time(), None
        await touch(
            "Input.dispatchTouchEvent", {"type": "touchStart", "touchPoints": point}
        )
        while shown is None and time.time() - down < 5:
            asked = time.time()
            if changed(rest, await look(page)) >= PICKED:
                shown = round(time.time() - down, 2)
            looks.append(time.time() - asked)
        if shown is None:
            if (await t.oracle())["phase"] != "night":  # over under the finger
                t.verdicts.append(f"{p.name}: the night ended after {took} s, no word")
                break
            name = f"{p.folder}/{p.name}-g{p.round}-again-{len(took) + 1}"
            rest.save(f"{name}-rest.png")
            (await look(page)).save(f"{name}-held.png")
        await touch("Input.dispatchTouchEvent", {"type": "touchEnd", "touchPoints": []})
        took.append(shown)
        await asyncio.sleep(2)
    t.verdicts.append(
        f"{p.name}: the held card on the screen after {took} s, first to fourth hold; "
        f"one look takes {sum(looks) / len(looks):.2f} s"
    )
    if None in took:
        t.fault(f"{p.name}: a hold of 5 s showed no card: {took}")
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
        if left >= SHOWN:  # one late card is one fault: the next touch starts from now
            await asyncio.sleep(1)
            after = await look(page)
        rest = after
    t.verdicts.append(
        f"{p.name}'s card: {count - missed} of {count} touches did right; stood still "
        f"{froze[0]:.2f} s in the first, at most {max(froze[1:]):.2f} s later"
    )


WORK = """() => {
  const began = performance.now();
  let x = 0;
  for (let i = 0; i < 3e7; i++) x += i % 7;
  return performance.now() - began + x * 0;
}"""  # how long the same sum takes: is this tab slowed at all?


async def into_the_night(t, watched=True, down_for=2, lifts=(0.2, 1, 3, 5.5, 8, 12)):
    """Two players hold their card on 04 as the look runs out, and let go only in the
    night: does anything break, and does the night show? Two, and their pictures long
    before: with five the machine drew so late that the finger came after the look.
    Not `watched`: no picture under the finger, which a slowed phone takes 10 s for."""
    names = [p.name for p in t.phones]
    kinds = ["Seer", "Robber", "Villager", "Werewolf", "Villager"]
    seed = random.Random(t.host.code)  # the table's code: in its log
    seed.shuffle(kinds)
    roles = dict(zip(names, kinds, strict=True))
    lengths = STAGES | {"card_look_seconds": 120, "night_wave_seconds": 60}
    await t.deal(roles, ["Werewolf", "Drunk", "Troublemaker"], lengths)

    async def one(p, after):
        box = await p.wait("^Your card, hidden", 60)
        page, broke = await p.ctx.new_page(), []
        page.on("pageerror", lambda e: broke.append(f"{e.message} {e.stack}"[:900]))
        await page.goto(p.app, wait_until="commit")
        before = await page.evaluate(WORK)
        cdp = await p.ctx.new_cdp_session(page)
        await cdp.send("Emulation.setCPUThrottlingRate", {"rate": p.cpu})
        slowed = await page.evaluate(WORK)
        ends = datetime.fromisoformat((await t.me(p))["deadline"]).timestamp()
        touch = (await p.ctx.new_cdp_session(page)).send
        at = {"x": box["x"] + box["w"] / 2, "y": box["y"] + box["h"] / 2}
        point = [at | {"radiusX": 6, "radiusY": 6, "force": 1}]

        async def still():
            """A picture at full speed: one of a phone 8 times slowed took over 30 s."""
            await cdp.send("Emulation.setCPUThrottlingRate", {"rate": 1})
            picture = await look(page)
            await cdp.send("Emulation.setCPUThrottlingRate", {"rate": p.cpu})
            return picture

        await asyncio.sleep(max(0, ends - 50 - time.time()))
        rest, drawn = await still(), ends - time.time()
        await asyncio.sleep(max(0, ends - down_for - time.time()))
        down = ends - time.time()
        await touch(
            "Input.dispatchTouchEvent", {"type": "touchStart", "touchPoints": point}
        )
        await asyncio.sleep(0.7)
        seen = await look(page) if watched else rest
        held = ends - time.time()
        name = f"{p.folder}/{p.name}-into-the-night"
        rest.save(f"{name}-0-rest.png")
        seen.save(f"{name}-1-held.png")
        await asyncio.sleep(max(0, ends + after - time.time()))
        up = time.time() - ends
        await touch("Input.dispatchTouchEvent", {"type": "touchEnd", "touchPoints": []})
        await asyncio.sleep(5)
        (await still()).save(f"{name}-2-let-go-after-{after}.png")
        t.verdicts.append(
            f"{p.name} ({roles[p.name]}): finger down {down:.1f} s before the end, up "
            f"{up:.1f} s after; pictures {drawn:.1f} and {held:.1f} s before it, "
            f"moved {changed(rest, seen):.3f} (open from {SHOWN}); "
            f"work {before:.0f}, slowed {slowed:.0f} ms; errors {broke}"
        )
        if down < 0.5:
            t.fault(f"BENCH: {p.name}'s finger came too late to say anything")
        if broke:
            t.fault(f"{p.name}, held into the night, let go after {after} s: {broke}")
        await page.close()

    holding = seed.sample(t.phones, 2)
    after = seed.sample(lifts, 2)
    await asyncio.gather(*(one(p, s) for p, s in zip(holding, after, strict=True)))


ACTS["into_the_night"] = into_the_night
EVENINGS["held_into_night"] = {
    "players": FIVE,
    "games": [],
    "tables": ("into_the_night",),
}
EVENINGS["held_into_night_unseen"] = EVENINGS["held_into_night"] | {
    "tables": ("into_the_night", False, 2, (0.2, 0.6, 1, 2, 4))
}
# As the fun lane's three: 3 s down, up in the moment the night begins, a crawling phone.
EVENINGS["held_to_the_night"] = EVENINGS["held_into_night"] | {
    "tables": ("into_the_night", False, 3, (-0.5, -0.2, 0, 0.3, 0.8))
}
ONCE = {
    "held_at_once": "spread",
    "held_at_zero": "zero",
    "held_lost": "lost",
    "held_again": "again",
}
for word, how in ONCE.items():
    EVENINGS[word] = EVENINGS["held"] | {"at_once": how}
