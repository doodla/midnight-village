"""A tap into a dead line, and a phone that is gone: what the player is shown, whether the
server has the tap, how soon the phone is on the table's own screen again.
"""

import asyncio
import re
import time
from datetime import datetime

from seats import FIND_LAST, Fault

RIGHT = {  # a word of each stage's own screen, by the server's phase
    "discussion": "^The village wakes",
    "voting": "^Who dies today",
    "results": "^What happened",
}


async def right_screen(t, p, stage):
    """How long after its line is back a phone that missed a stage shows the table's own."""

    async def where():
        now = await t.me(p)
        return now["phase"], now["current_wave"]

    was = await where()
    await p.back
    if await where() == was:
        t.note(f"{p.name}: the table did not move on while the line was gone")
    while time.time() - p.back_at < 60:
        phase = (await t.me(p))["phase"]
        if phase == "night":
            right = not await p.says("Your card, hidden|^Ready|^The village wakes")
        else:
            right = await p.says(RIGHT[phase])
        if right:
            took = f"{time.time() - p.back_at:.1f} s after the line was back"
            t.verdicts.append(f"{p.name}, gone since {stage}: at the {phase} {took}")
            return
        await asyncio.sleep(0.2)
    await p.shot("wrong screen")
    t.fault(f"{p.name}: 60 s after its line was back still not at the {phase}")
    t.verdicts.append(f"{p.name}, gone since {stage}: STUCK, sees {await p.text()}")


async def gone(t, p, stage):
    """A cut once this phone has done its part of `stage`: the table moves on without it."""
    if act := t.plan.get((p.name, stage)):
        await asyncio.sleep(1.5)
        await t.do(p, act)
        t.note(f"{p.name}: {act} at {stage}")
        t.returning.append(asyncio.ensure_future(right_screen(t, p, stage)))


# Between a phone's last tap of a stage and its line going there are its pictures: the
# last of the others waits past that, and not past a 5 s cut.
LATER = {"look": 9, "night": 11, "talk": 4, "vote": 4}


async def last(t, p, stage):
    """Someone's line goes once they are done with `stage`: the last of the others takes
    longer, so the table moves on while it is gone and they do miss it."""
    cut = [name for name, at in t.plan if at == f"{stage} over"]
    if cut and p is [q for q in t.phones if q.name not in cut and not q.absent][-1]:
        await asyncio.sleep(LATER[stage])


async def just_before(t, p, stage):
    """A planned cut the moment before a tap, so the tap itself goes into the dead line."""
    act = t.plan.get((p.name, stage))
    if act and (p.name, stage) not in t.fired:  # once: a Doppelganger may choose twice
        t.fired.add((p.name, stage))
        await t.do(p, act)
        t.note(f"{p.name}: {act} just before {stage}")


def counted(me, stage):
    """Whether the server has this phone's Ready, Ready to vote or vote, or is past it."""
    if stage == "look":
        return me["phase"] != "night" or me["current_wave"] or me["ready"]
    if stage in ("copy", "night"):
        over = me["phase"] != "night" or (stage == "copy" and me["current_wave"] != 1)
        return over or not (me["action_prompt"] or {}).get("chooses_left")
    if stage == "talk":
        return me["phase"] != "discussion" or me["ready"]
    return me["phase"] != "voting" or (me["my_vote"] or {}).get("locked")


CUT_BEFORE = {  # the cuts of a plan that send a stage's last tap into a dead line
    "look": ["ready"],
    "copy": ["choice"],
    "night": ["choice"],
    "talk": ["ready to vote"],
    "vote": ["vote", "name picked"],
}


def sends(p):
    """How often the app sent a tap since the line went, and what it was answered."""
    gone = max(
        i
        for i, (_, k, _) in enumerate(p.heard)
        if k == "bench" and "gone" in p.heard[i][2]
    )
    since = [k for _, k, _ in p.heard[gone:]]
    asked = [
        k for k in since if re.match(r"asked (POST|PUT|PATCH) /(onuw|lobbies)/", k)
    ]
    got = [
        k.split()[-1]
        for k in since
        if re.match(r"(POST|PUT|PATCH) /(onuw|lobbies)/", k)
    ]
    return f"sent {len(asked)} times, answers {got}"


def verdict(t, p, stage, ends, tapped):
    """One line for the table at the end of a run: what became of a tap that was lost."""
    acts = [t.plan.get((p.name, moment), "") for moment in CUT_BEFORE[stage]]
    if not any(act and act[0] in ("cut", "hold_choose") for act in acts):
        return  # another tap than the one sent into a dead line
    now, how = time.time(), " after a second tap" if tapped else " by itself"
    if ends and now > datetime.fromisoformat(ends).timestamp() - 1:
        t.fault(f"{p.name}'s {stage}: only the clock moved the table on")
        t.verdicts.append(f"{p.name}'s {stage}: LOST, the clock ran out")
    else:
        back = p.back and p.back.done()
        since = (
            f"{now - p.back_at:.1f} s after the line was back" if back else "line gone"
        )
        t.verdicts.append(f"{p.name}'s {stage}: in{how}, {since}, {sends(p)}")


async def landed(t, p, stage):
    """Whether the tap that ends `stage` reached the server; if not, what the player is
    shown at each change, and their second tap on what the screen offers then (never, in
    a game with `taps_again` False). False when the stage ended without it."""
    began, shown, tapped = time.time(), None, False
    ends = (await t.me(p))["deadline"]
    offers = ("Try again", "Ready", "Vote", "Change", "Chosen")
    during = {"talk": "discussion", "vote": "voting"}.get(stage, "night")
    while time.time() - began < 200:
        me = await t.me(p)
        if counted(me, stage):
            if shown:
                t.note(
                    f"{p.name}: {stage} over or counted, {time.time() - began:.0f} s"
                )
            verdict(t, p, stage, ends, tapped)
            return shown is None or me["phase"] == during
        seen = await p.text()
        # The count once the button is a check, and what is said at the player's own name.
        more = r"\d+ of \d+ |.*\bYou\b.*(Still to go|Voted|Your vote)"
        said = [
            w for w in seen if w.startswith((*offers, "Not sent")) or re.match(more, w)
        ]
        if said != shown:
            clock = next((w for w in seen if re.fullmatch(r"\d+ s|\d+:\d\d", w)), "?")
            t.note(f"{p.name}: {time.time() - began:.0f} s, clock {clock}, sees {said}")
            shown = said
            await p.shot(f"{stage} not counted")
        word = next((w for r in offers for w in said if w.startswith(r)), "✓")
        if t.taps_again and not tapped and not re.search("✓|off]$", word):
            await asyncio.sleep(2)
            if await p.says(button := f"^{re.escape(word)}$"):
                await p.tap(button)
                tapped = True
                t.note(f"{p.name}: taps {word!r} at {time.time() - began:.0f} s")
        await asyncio.sleep(0.5)
    t.fault(f"{p.name}: {stage} never counted in 200 s, sees {shown}")
    t.verdicts.append(f"{p.name}'s {stage}: the table stood still for 200 s")
    await t.every(lambda q: q.shot(f"{stage} still waiting"))
    for q in t.phones:
        t.note(f"{q.name} then sees {(await q.text())[:14]}")
    if await p.says("^Try again$"):  # does a late tap still free the table?
        await p.tap("^Try again$")
        for tick in range(60):
            if counted(await t.me(p), stage):
                t.verdicts.append(f"{p.name}'s {stage}: a late tap lands in {tick} s")
                return True
            await asyncio.sleep(1)
    return False


async def tap_ready(t, p):
    if await p.says("^Close$"):
        await p.tap("^Close$")
    await p.wait("^Ready to vote", 40, on=True)
    await p.tap("^Ready to vote")
    for _ in range(100):
        if counted(await t.me(p), "talk"):
            return
        await asyncio.sleep(0.2)
    raise Fault(f"{p.name}: ready to vote was not taken")


async def all_gone(t, away):
    """A talk with no clock: all but the last of `away` are ready, then every line goes,
    {name: (gone at, back at)} in seconds, back None for never. When does the talk end,
    and what is each shown then?"""
    *ready, last = (t.by[name] for name in away)
    await t.every(lambda p: tap_ready(t, p), ready)
    began = time.time()

    async def lose(p):
        at, back = away[p.name]
        await asyncio.sleep(at)
        if back is None:
            p.absent = True
            p.line.lose()
        else:
            await p.cut((back - at,))

    await t.every(lose)
    here = [t.by[n] for n, (_, back) in away.items() if back is not None]

    async def over(until):
        while time.time() - began < until:
            if (await t.oracle())["phase"] != "discussion":
                back = [p.name for p in here if p.back.done()]
                t.verdicts.append(
                    f"the talk ended {time.time() - began:.0f} s in, {back} back"
                )
                return True
            await asyncio.sleep(0.3)
        return False

    ended = await over(max(back or 0 for _, back in away.values()) + 60)
    await asyncio.gather(*(p.back for p in here))
    await asyncio.sleep(12)
    for p in here:
        t.verdicts.append(f"{p.name} is shown {(await p.text())[:4]}")
        await p.shot("back")
    if ended:
        return
    count = (await t.me(here[0]))["progress"]
    t.verdicts.append(f"60 s after the last is back the talk is still open: {count}")
    if last in here:  # here and not ready: the table is right to wait
        await tap_ready(t, last)
    else:  # can those who are back free the table themselves?
        t.fault(
            f"{last.name} is gone for good, the others ready, and the talk stays open"
        )
        await here[0].tap(r"^Ready ✓|^\d+ of \d+ ready")
        await tap_ready(t, here[0])
    word = "ended it" if await over(time.time() - began + 20) else "did not end it"
    t.verdicts.append(
        f"{(last if last in here else here[0]).name}'s tap on Ready {word}"
    )


async def still_open(t, dead, grace):
    """`dead` read the game after the deal and died before its socket opened; everyone
    else is ready at a talk with no clock. Does the table stop waiting for it?"""
    await t.every(lambda p: tap_ready(t, p))
    began = time.time()
    while time.time() - began < 2 * grace + 80:
        if (await t.oracle())["phase"] != "discussion":
            t.verdicts.append(
                f"on without {dead} {time.time() - began:.0f} s after ready"
            )
            return
        await asyncio.sleep(0.3)
    count = (await t.me(t.host))["progress"]
    t.verdicts.append(
        f"still waiting for {dead} after {time.time() - began:.0f} s: {count}"
    )
    await t.every(lambda p: p.shot("talk still open"))
    t.fault(f"{dead} read the game and died, and the table waits for good")


async def confirm(p):
    """A host who leaves the table is asked first: Leave again, on the question."""
    await asyncio.sleep(0.8)
    if await p.says("^Stay$"):
        box = await p.page.evaluate(FIND_LAST, "^Leave$")
        await p.touch(box["x"] + box["w"] / 2, box["y"] + box["h"] / 2)


async def table_tap(t, p, button, done, again, cut=5):
    """`p`'s line goes for `cut` s and they tap `button` at once. When has the server got it,
    what does the phone say meanwhile, how long is the button busy? With `again` they tap
    again 3 s after each offer to, or after 15 s; without, only from 55 s after the line is back."""
    name, shown, taps, began = button.strip("^$"), None, 1, time.time()
    offer = None  # since when "Try again" stands there
    await p.cut((cut,))
    await p.tap(button)
    await confirm(p)
    while time.time() - began < cut + 95:
        took = time.time() - began
        if await done():
            how = f"at tap {taps}" if taps > 1 else "by itself"
            when = f"{time.time() - p.back_at:.1f} s after the line was back"
            t.verdicts.append(f"{p.name}'s {name}: in {how}, {when}, {sends(p)}")
            return
        words = "Not |Try again|^Leav|^Stay|^Play again|^Start"
        seen = [w for w in await p.text() if re.search(words, w)]
        if seen != shown:
            t.note(f"{p.name}: {name}, {took:.0f} s, sees {seen}")
            await p.shot(f"{name} not done")
            shown = seen
        offered = await p.says("^Try again$")
        offer = (offer or time.time()) if offered else None
        waited = offer is not None and time.time() - offer > 3
        working = any("Working" in w for w in seen)  # nobody taps a button at work
        if (again or took > cut + 55) and (
            waited or (taps == 1 and took > 15 and not working)
        ):
            if taps == 1 and not again:
                t.verdicts.append(
                    f"{p.name}'s {name}: LOST, {took:.0f} s and nothing, {sends(p)}"
                )
                t.fault(f"{p.name}'s {name} was lost, and never sent again")
            box = await p.says("^Try again$" if offered else button)
            if not box or box["off"]:
                continue  # it went just now: the tap before may have landed
            await p.touch(box["x"] + box["w"] / 2, box["y"] + box["h"] / 2)
            taps, offer = taps + 1, None
        await asyncio.sleep(0.3)
    raise Fault(f"{p.name}: {name} tapped {taps} times, not done after {cut + 95} s")


async def table_taps(t, again):
    """The table's own taps, each on a line that has just gone: a guest leaves the end
    board, the host plays again, the host starts the game."""
    host, guest, other = t.host, t.phones[-1], t.phones[1]

    async def table():
        return await t.call(other, "GET", f"/lobbies/{host.code}/")

    async def left():
        return guest.user not in [m["user"]["id"] for m in (await table())["players"]]

    async def reopened():
        return (await table())["status"] == "waiting"

    async def started():
        return (await table())["status"] == "in_game"

    await table_tap(t, guest, "^Leave$", left, again)
    guest.absent = True
    await table_tap(t, host, "^Play again", reopened, again)
    await host.shot("the table again")
    deck = {"Werewolf": 2, "Seer": 1, "Robber": 1, "Drunk": 1, "Villager": 1}
    settings = {"settings": {"deck": "custom", "roles": deck}}  # for the three who stay
    await t.call(host, "PATCH", f"/lobbies/{host.code}/", settings)
    await host.wait("^Start the game", 60, on=True)
    await table_tap(t, host, "^Start the game", started, again)
    await asyncio.sleep(8)
    await t.every(lambda p: p.shot("dealt"))
