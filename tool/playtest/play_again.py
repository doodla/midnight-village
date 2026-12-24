"""Play again from What happened: tapped once the host has gone on, in the same moment as
the host, and the story opened just after.
"""

import asyncio
import random
import re
import time

from evenings import EVENINGS, FIVE, g, small
from own_taps import ACTS


async def still_watching(t):
    """The host plays again while two guests watch What happened, one marked to go again
    and one not. What are they offered, and does each tap on it do something?"""
    host, (marked, plain) = t.host, t.phones[-2:]
    await marked.tap("^Play again")
    for p in (marked, plain):
        await p.tap("^What happened")
    await asyncio.sleep(1.5)
    await host.tap("^Play again")
    await asyncio.sleep(2)
    for p in (marked, plain):
        await p.shot("host went on")
        for i in range(1, 4):
            before, since = await p.text(), time.time()
            box = await p.says("^Play again|^Go again")
            if not box or box["off"]:
                t.verdicts.append(
                    f"{p.name}, tap {i}: no live Play again; {before[:6]}"
                )
                break
            await p.touch(box["x"] + box["w"] / 2, box["y"] + box["h"] / 2)
            await asyncio.sleep(2)
            answers = [
                (k, words[:80])
                for at, k, words in p.heard
                if at > since and re.match("POST .*/again/", k)
            ]
            same = await p.text() == before
            t.verdicts.append(
                f"{p.name}, tap {i} on Play again: {answers}, "
                f"{'nothing changes' if same else 'the screen changes'}"
            )
            if any(" 409" in k for k, _ in answers):
                t.fault(f"{p.name}: Play again was offered and refused, {answers}")
        await p.shot("after the taps")
        t.note(f"{p.name} sees {await p.text()}")
    for p in (marked, plain):
        way = await p.says("^The result|^Go on")
        if way:
            await p.touch(way["x"] + way["w"] / 2, way["y"] + way["h"] / 2)
    await asyncio.sleep(3)
    for p in (marked, plain):
        await p.shot("at the end")
        t.note(f"{p.name} at the end sees {(await p.text())[:8]}")


async def late_story(t):
    """The host plays again, and each guest taps What happened a moment later: does it
    open, or has the end board gone from under the finger?"""
    guests, after = t.phones[1:], (0.0, 0.4, 1.0, 2.0)
    spot = {p.name: await p.wait("^What happened", 60) for p in guests}
    await t.host.tap("^Play again")
    went = time.time()

    async def one(p, wait):
        await asyncio.sleep(max(0, went + wait - time.time()))
        there, box = await p.says("^What happened"), spot[p.name]
        at = time.time() - went
        await p.touch(box["x"] + box["w"] / 2, box["y"] + box["h"] / 2)
        await asyncio.sleep(0.3)
        soon = (await p.text())[:4]
        await asyncio.sleep(3)
        await p.shot("after the tap")
        t.verdicts.append(
            f"{p.name} taps What happened {at:.2f} s after Play again (still there: "
            f"{bool(there)}): 0.3 s later {soon}, then {(await p.text())[:6]}"
        )

    await asyncio.gather(*(one(p, after[i % 4]) for i, p in enumerate(guests)))


async def again_together(t):
    """Guests in What happened tap Play again just before or after the host does: does
    each come to the table by that tap, or by the next one at the latest?"""
    guests = t.phones[1:]
    for p in guests:
        await p.tap("^What happened")
    spot = {p.name: await p.wait("^Play again", 20) for p in t.phones}
    went = time.time() + 3
    after = random.sample(
        (-2.0, -0.5, -0.3, -0.1, 0.0, 0.1, 0.2, 0.3, 0.5), len(guests)
    )

    async def tap(p, wait):
        box = spot[p.name]
        await asyncio.sleep(max(0, went + wait - time.time()))
        at = time.time() - went
        await p.touch(box["x"] + box["w"] / 2, box["y"] + box["h"] / 2)
        return at

    async def one(p, wait):
        at, way = await tap(p, wait), "by that tap"
        await asyncio.sleep(max(0, went + 5 - time.time()))
        if not await p.says("^Scan to join"):
            await p.shot("not at the table")
            way = f"not by that tap, sees {(await p.text())[:5]}"
            await tap(p, 0)
            await asyncio.sleep(4)
            if not await p.says("^Scan to join"):
                way += f"; nor by the next: {(await p.text())[:5]}"
                t.fault(f"{p.name}, tap {at:+.2f} s: {way}")
        await p.shot("in the end")
        sent = [
            f"{k.split('/lobbies/')[-1]} at {when - went:+.2f}"
            for when, k, words in p.heard
            if when > went - 1
            and ("/again/" in k or "game_reset" in words or "lobby" in words[:30])
        ]
        t.verdicts.append(f"{p.name} taps {at:+.2f} s from the host: {way}; {sent[:5]}")

    await asyncio.gather(tap(t.host, 0), *map(one, guests, after, strict=True))


ACTS |= {
    "again_together": again_together,
    "late_story": late_story,
    "still_watching": still_watching,
}
EVENINGS["still_watching"] = {
    "players": FIVE,
    "games": [g(*small(FIVE, "Bea", "Cal"))],
    "tables": ("still_watching",),
}
EVENINGS["again_together"] = EVENINGS["still_watching"] | {
    "tables": ("again_together",)
}
EVENINGS["late_story"] = EVENINGS["still_watching"] | {"tables": ("late_story",)}
