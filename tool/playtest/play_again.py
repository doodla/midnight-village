"""Play again from What happened: tapped once the host has gone on, in the same moment as
the host, and the story opened just after.
"""

import asyncio
import random
import re
import time

from evenings import EVENINGS, FIVE, g, small
from own_taps import ACTS, back, gone
from seats import Fault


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


async def follow(p, went, most):
    """What `p`'s phone shows until `most` s after `went`, as [seconds, screen]."""
    seen = []
    while time.time() < went + most:
        words = await p.text()
        where = "the table" if "Scan to join" in words else " / ".join(words[:2])
        where = re.sub(r"[0-9]+:[0-9]+|[0-9]+ s$", "clock", where)
        if not seen or seen[-1][1] != where:
            seen.append((round(time.time() - went, 1), where))
        await asyncio.sleep(0.2)
    return seen


async def goes_along(t):
    """The host goes on with six at the end: those who said Play again in What happened
    come along by themselves, one who said nothing stays there and may come later, and
    so does one who said it on the board and opened the story after it."""
    *inside, board, opened, silent = t.phones[1:]
    await board.tap("^Play again")
    await opened.tap("^Play again")
    for p in (*inside, opened, silent):
        await p.tap("^What happened")
    for p in inside:
        await p.tap("^Play again")
    await asyncio.sleep(3)
    await t.host.tap("^Play again")
    went = time.time()
    guests = t.phones[1:]
    ways = await asyncio.gather(*(follow(p, went, 15) for p in guests))
    for p, seen in zip(guests, ways, strict=True):
        said = {board.name: "said it on the board", silent.name: "said nothing"}
        said |= {opened.name: "said it, then opened the story"}
        there = seen[-1][1] == "the table"
        t.verdicts.append(f"{p.name}, {said.get(p.name, 'said it inside')}: {seen}")
        if (p in inside or p is board) and not there:
            t.fault(f"{p.name} said Play again and was not taken along: {seen}")
        if p in (opened, silent) and any(w == "the table" for _, w in seen):
            t.fault(f"{p.name} was taken to the table unasked: {seen}")
        await p.shot("15 s on")
        if not there:
            await p.tap("^Play again|^Go again")
            await asyncio.sleep(4)
            if not await p.says("^Scan to join"):
                t.fault(f"{p.name}: one tap later does not lead to the table")


async def mind_changed(t, line_first, deal):
    """In What happened two guests say Play again, then on a dead line one taps Leave and
    one takes it back; the host goes on. Neither may be taken to the table: the first
    ends at the door, the second stays, and one more tap leads them there. With `deal`
    the host starts at once: the server still counts both, so both belong in the game.
    `line_first`: their lines are back just before the host's tap, or 3 s after it (with
    `deal`: 3 s after the start)."""
    leaver, stayer = t.phones[-2:]
    for p in t.phones[1:-2]:
        await p.tap("^Play again")
    for p in (leaver, stayer):
        await p.tap("^What happened")
        await p.tap("^Play again")
    await asyncio.sleep(3)
    for p in t.phones[1:]:
        if not any(re.match("POST .*/again/ 200", k) for _, k, _ in p.heard):
            raise Fault(f"BENCH: {p.name}'s Play again did not arrive")
    await asyncio.gather(gone(leaver), gone(stayer))
    await leaver.tap("^Leave$")
    button = await stayer.wait("^Play again|^Go again", 10)
    await stayer.touch(button["x"] + button["w"] / 2, button["y"] + button["h"] / 2)
    await asyncio.sleep(2)
    for p in (leaver, stayer):
        await p.shot("on the dead line")
        t.verdicts.append(f"{p.name}, line dead: {(await p.text())[-5:]}")
    if line_first:
        await asyncio.gather(back(leaver), back(stayer))
    await t.host.tap("^Play again")
    went = time.time()
    watching = [asyncio.ensure_future(follow(p, went, 45)) for p in (leaver, stayer)]
    if deal:
        await t.host.tap("^Start")
        t.verdicts.append(f"the start: {time.time() - went:.1f} s after Play again")
    if not line_first:
        await asyncio.sleep(3)
        await asyncio.gather(back(leaver), back(stayer))
        t.verdicts.append(
            f"the lines: back {time.time() - went:.1f} s after Play again"
        )
    ways = await asyncio.gather(*watching)
    for p, seen in zip((leaver, stayer), ways, strict=True):
        await p.shot("45 s on")
        t.verdicts.append(f"{p.name}, from the host's tap: {seen}")
        if not deal and any(where == "the table" for _, where in seen):
            t.fault(f"{p.name} was taken to the table: {seen}")
    sees = await t.host.text()
    await t.host.shot("45 s on")
    t.verdicts.append(f"{t.host.name} sees {sees}")
    if deal:
        return
    if leaver.name in sees:
        t.fault(f"{leaver.name} is still on the host's list after a lost Leave")
    if await stayer.says("^Play again|^Go again"):
        await stayer.tap("^Play again|^Go again")
        await asyncio.sleep(4)
    if not await stayer.says("^Scan to join"):
        t.fault(f"{stayer.name}: one more tap does not lead to the table")
    await stayer.shot("after one more tap")


ACTS |= {
    "again_together": again_together,
    "goes_along": goes_along,
    "late_story": late_story,
    "mind_changed": mind_changed,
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
SIX = [*FIVE, "Fay"]
ROLES, _, *REST = small(SIX, "Bea", "Cal")
CENTRE = ["Werewolf", "Troublemaker", "Drunk"]  # a deck has three Villagers at most
AT_SIX = {"players": SIX, "games": [g(ROLES, CENTRE, *REST)]}
EVENINGS["goes_along"] = AT_SIX | {"tables": ("goes_along",)}
for deal in (False, True):
    for word, line_first in (("line_first", True), ("news_first", False)):
        EVENINGS[f"mind_changed_{word}{'_deal' * deal}"] = AT_SIX | {
            "tables": ("mind_changed", line_first, deal)
        }
