"""The last second of a night: a pick not confirmed or confirmed too late, and a finger on
its way to a button that is another one by then.
"""

import asyncio
import random
import re
import time
from datetime import datetime

from evenings import EVENINGS, FIVE, LENGTHS
from own_taps import ACTS


async def to_the_night(t, roles, centre):
    """Deals, everyone ready; the time the window everyone acts in ends, 30 s long."""
    await t.deal(roles, centre, LENGTHS | {"night_wave_seconds": 30})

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
    picked = {ada: [bea], bea: [eve], cal: [ada, dan], dan: ["Middle"], eve: ["Left"]}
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


for word, act in (("at_dawn", at_dawn), ("too_late", too_late)):
    ACTS[word] = act
    EVENINGS[word] = {"players": FIVE, "games": [], "tables": (word,)}
