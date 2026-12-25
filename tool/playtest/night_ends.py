"""The last second of a night: a pick not confirmed or confirmed too late, and a finger on
its way to a button that is another one by then.
"""

import asyncio
import random
import re
import time
from datetime import datetime

from evenings import EVENINGS, FIVE, LENGTHS
from holds import BUSY
from own_taps import ACTS
from seats import Fault


async def to_the_night(t, roles, centre, seconds=30):
    """Deals, everyone ready; the time the window everyone acts in ends."""
    await t.deal(roles, centre, LENGTHS | {"night_wave_seconds": seconds})

    async def ready(p):
        await p.tap("Your card, hidden", 60)
        await p.tap("^Ready", 30)

    await t.every(ready)
    await t.phase("night")
    while (await t.me(t.host))["current_wave"] < 2:
        await asyncio.sleep(0.3)
    await asyncio.sleep(2)
    return datetime.fromisoformat((await t.me(t.host))["deadline"]).timestamp()


async def at_dawn(t):
    """The night runs out on picks not confirmed, and a finger is on its way to the
    button: does it land on "Ready to vote", which stands in the same place?"""
    names = [p.name for p in t.phones]
    ada, bea, cal, dan, eve = names
    kinds = ["Seer", "Robber", "Troublemaker", "Villager", "Werewolf"]
    roles = dict(zip(names, kinds, strict=True))
    ends = await to_the_night(t, roles, ["Werewolf", "Villager", "Drunk"])
    picked = {ada: [bea], bea: [eve], cal: [ada, dan], eve: ["Left"]}
    late_by = (0.1, 0.3, 0.45, 0.6, 1.2, None)  # None: the finger is down before
    after = dict(zip(names, random.sample(late_by, len(names)), strict=True))
    spot = {}
    for name, cards in picked.items():
        for card in cards:
            await t.by[name].pick(card)
        box = await t.by[name].wait(rf"^\w[\w ]* {', '.join(cards)}$", 10)
        spot[name] = (box["x"] + box["w"] / 2, box["y"] + box["h"] / 2)
        await t.by[name].shot("picked")
    spot[dan] = spot[ada]

    async def finger(p):
        x, y = spot[p.name]
        late = after[p.name]
        if late is None:
            await asyncio.sleep(max(0, ends - 0.5 - time.time()))
            down = time.time()
            await p.touch(x, y, hold=1.5)
            how = f"down {ends - down:.1f} s before the end, up 1 s after it"
        else:
            await asyncio.sleep(max(0, ends - 1 - time.time()))
            while time.time() < ends + 15 and not await p.says("^Ready to vote"):
                await asyncio.sleep(0.02)
            told = time.time()
            await asyncio.sleep(late)
            down = time.time()
            await p.touch(x, y)
            how = f"{down - told:.2f} s after the button was there"
        await asyncio.sleep(3)
        await p.shot("morning")
        sent = [
            k for at, k, _ in p.heard if at > down and re.match("POST .*/ready/", k)
        ]
        t.verdicts.append(
            f"{p.name} ({roles[p.name]}), a finger {how}: Ready to vote sent {sent}, "
            f"sees {(await p.text())[-4:]}"
        )
        await p.tap("^My night")
        await asyncio.sleep(1.5)
        await p.shot("my night")
        t.verdicts.append(f"{p.name}: My night says {(await p.text())[-8:]}")

    await t.every(finger)


async def too_late(t):
    """Each picker confirms as the night runs out: is a pick the server refused ever
    called chosen, and does My night then tell the truth?"""
    names = [p.name for p in t.phones]
    kinds = ["Seer", "Robber", "Troublemaker", "Drunk", "Werewolf"]
    roles = dict(zip(names, kinds, strict=True))
    ada, bea, cal, dan, eve = names
    ends = await to_the_night(t, roles, ["Werewolf", "Villager", "Villager"])
    picked = {ada: [bea], bea: [eve], cal: [ada, dan], dan: ["Left"], eve: ["Left"]}
    before = {ada: 0.6, bea: 0.3, cal: 0.1, dan: 0.0, eve: 1.0}

    async def one(p):
        for card in picked[p.name]:
            await p.pick(card)
        cards = ", ".join(picked[p.name])
        box = await p.wait(rf"^\w[\w ]* {cards}$", 10)
        await asyncio.sleep(max(0, ends - before[p.name] - time.time()))
        at = time.time()
        await p.touch(box["x"] + box["w"] / 2, box["y"] + box["h"] / 2)
        said = []
        while time.time() < at + 5:
            if (words := (await p.text())[-3:]) not in said:
                said.append(words)
            await asyncio.sleep(0.05)
        sent = [
            f"{k} at {when - ends:+.2f}"
            for when, k, _ in p.heard
            if when > at and ("/action/" in k or "/ready/" in k)
        ]
        await p.shot("morning")
        if await p.says("^Close$"):  # a result stays up, the clock at 0, until a touch
            await p.tap("^Close$")
        await p.tap("^My night")
        await asyncio.sleep(1.5)
        await p.shot("my night")
        t.verdicts.append(
            f"{p.name} ({roles[p.name]}) confirms {ends - at:.2f} s before the end: "
            f"{sent}; the screen said {said}; My night {(await p.text())[-6:]}"
        )

    await t.every(one)


# When each picture the app drew was done, in the bench's own clock.
FRAMES = """window.__frames = []; const ask = window.requestAnimationFrame.bind(window);
window.requestAnimationFrame = then => ask(at => {
  then(at); window.__frames.push(Date.now() / 1000);
});"""


async def dawn_finger(t):
    """`at_dawn` with a real finger: to the table's own tabs, which speak, a tap is a
    screen reader's, and the app lets that through where it holds a finger back. So each
    picks and presses in a second tab that never speaks. The times count from the word of
    the morning on that tab's socket; its first picture comes a little after it."""
    names = [p.name for p in t.phones]
    ada, bea, cal, dan, eve = names
    kinds = ["Seer", "Robber", "Troublemaker", "Villager", "Werewolf"]
    roles = dict(zip(names, kinds, strict=True))
    # 60 s: five second tabs of the JavaScript build are not all ready in 30
    ends = await to_the_night(t, roles, ["Werewolf", "Villager", "Drunk"], 60)
    picked = {ada: [bea], bea: [eve], cal: [ada, dan], eve: ["Left"]}
    late_by = dict(
        zip(names, random.sample((0.1, 0.3, 0.45, 0.7, 1.2), 5), strict=True)
    )
    foot = {}

    async def finger(p):
        spots = []
        for card in picked.get(p.name, []):
            box = await p.wait(rf"^{card}(,|$)", on=True)
            spots.append((box["x"] + box["w"] / 2, box["y"] + box["h"] / 2))
            await p.pick(card)
        if spots:
            box = await p.wait(rf"^\w[\w ]* {', '.join(picked[p.name])}$", 10)
            foot[p.name] = (box["x"] + box["w"] / 2, box["y"] + box["h"] / 2)
        page = await p.ctx.new_page()
        word, sent = [], []

        def frame(f):
            if '"phase": "discussion"' in str(f) and not word:
                word.append(time.time())

        page.on("websocket", lambda ws: ws.on("framereceived", frame))
        page.on(
            "request",
            lambda r: (
                "/ready/" in r.url and r.method == "POST" and sent.append(time.time())
            ),
        )
        await page.add_init_script(BUSY + FRAMES)
        await page.goto(p.app, wait_until="commit")
        await asyncio.sleep(8)
        touch = (await p.ctx.new_cdp_session(page)).send

        async def press(x, y):
            at = [{"x": x, "y": y, "radiusX": 6, "radiusY": 6, "force": 1}]
            for kind, points in (("touchStart", at), ("touchEnd", [])):
                await touch(
                    "Input.dispatchTouchEvent", {"type": kind, "touchPoints": points}
                )
                await asyncio.sleep(0.06)

        name = f"{p.folder}/{p.name}-g{p.round}-finger"
        for x, y in spots:
            await press(x, y)
            await asyncio.sleep(1)
        await page.screenshot(path=f"{name}-picked.png")
        if time.time() > ends - 1:
            raise Fault(f"BENCH: {p.name}'s second tab was not ready before the end")
        while not word:
            if time.time() > ends + 20:
                raise Fault(f"BENCH: no word of the morning on {p.name}'s second tab")
            await asyncio.sleep(0.01)
        await asyncio.sleep(max(0, word[0] + late_by[p.name] - time.time()))
        x, y = foot.get(p.name) or foot[ada]
        await press(x, y)
        await asyncio.sleep(3)
        await page.screenshot(path=f"{name}-morning.png")
        downs = [
            at for k, at, _ in await page.evaluate("__touches") if k == "pointerdown"
        ]
        landed = (await page.evaluate("__landed"))[-1]  # on the glass; `downs`: heard
        drawn = [f for f in await page.evaluate("__frames") if f > word[0]][:4]
        busy = [(a, b) for a, b in await page.evaluate("__busy") if b > word[0]][:3]
        first = bool(sent)
        if not first:  # and the same press, later, is heard?
            await press(x, y)
            await asyncio.sleep(2)
        t.verdicts.append(
            f"{p.name} ({roles[p.name]}), a real finger on the glass "
            f"{landed - word[0]:.2f} s after the word, heard at "
            f"{downs[-1] - word[0]:.2f} s: ready sent {first}; pictures drawn at "
            f"{[round(f - word[0], 2) for f in drawn]}, busy "
            f"{[(round(a - word[0], 2), round(b - word[0], 2)) for a, b in busy]}"
            + ("" if first else f"; the same press 3 s later: ready sent {bool(sent)}")
        )
        if first and drawn and landed < drawn[0] + 0.45:
            t.fault(
                f"{p.name}: a finger {landed - drawn[0]:.2f} s after the morning's first "
                f"picture, heard at {downs[-1] - drawn[0]:.2f} s, sent ready"
            )
        await page.close()

    await t.every(finger)


for word, act in (
    ("at_dawn", at_dawn),
    ("too_late", too_late),
    ("dawn_finger", dawn_finger),
):
    ACTS[word] = act
    EVENINGS[word] = {"players": FIVE, "games": [], "tables": (word,)}
