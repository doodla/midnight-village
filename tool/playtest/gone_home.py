"""A player goes home between two games without Leave, and is dealt in all the same: what
does the list say of them, and how long does each stage of the next game wait?
"""

import asyncio
import time

from evenings import EVENINGS, FIVE, LENGTHS, g, small
from own_taps import ACTS, TURN, gone


async def gone_home(t, way):
    """`way`: "open" (the phone lies there, the page in sight), "shut" (the page closed) or
    "locked" (put away, its line dead 5 s later). They hold a choice in the night."""
    home, here = t.phones[-1], t.phones[:-1]
    if way == "shut":
        await home.shut()
    if way == "locked":
        await home.page.evaluate(TURN, "hidden")
        await asyncio.sleep(5)
        await gone(home)
    left = time.time()
    await t.host.tap("^Play again")
    for p in here[1:]:
        if await p.says("^Play again"):
            await p.tap("^Play again")
    await t.every(lambda p: p.wait("^Scan to join", 60), here)
    await asyncio.sleep(max(0, left + 40 - time.time()))
    await t.host.shot("the list")
    t.verdicts.append(f"{way}: 40 s on, the host's list: {(await t.host.text())[:18]}")
    kinds = ["Villager", "Villager", "Hunter", "Tanner", "Seer"]
    roles = {p.name: kind for p, kind in zip(t.phones, kinds, strict=True)}
    await t.deal(roles, ["Werewolf", "Werewolf", "Drunk"], LENGTHS)

    async def stage(name, act, after):
        """All who are here do their part; the seconds until the table goes on."""
        await t.every(act, here)
        done = time.time()
        await t.host.shot(f"{name} waits")
        await t.phase(after, 330)
        t.verdicts.append(f"{way}: {name} goes on {time.time() - done:.1f} s after all")

    async def look(p):
        await p.tap("^Your card, hidden", 60)
        await p.tap("^Ready", 30)

    async def talk(p):
        await p.tap("^Ready to vote", 60)

    async def vote(p):
        await p.wait("^Pick a name", 40)
        await p.tap(rf"^{home.shown}\b")
        await p.tap("^Vote for")

    await stage("the look", look, "night")
    began = time.time()
    await t.phase("discussion", 330)
    t.verdicts.append(f"{way}: the night takes {time.time() - began:.1f} s")
    await stage("the talk", talk, "voting")
    await stage("the vote", vote, "results")
    await asyncio.sleep(3)
    await t.host.shot("the end")
    t.verdicts.append(f"{way}: the end says {(await t.host.text())[:6]}")


ACTS |= {"gone_home": gone_home}
for way in ("open", "shut", "locked"):
    EVENINGS[f"gone_home_{way}"] = {
        "players": FIVE,
        "games": [g(*small(FIVE, "Bea", "Cal"))],
        "tables": ("gone_home", way),
    }
