"""The table's own taps (Leave, Play again, Start the game) on a line that is gone: each must
land by itself once the line is back, unless the player went on to something else, the
table changed or the phone slept meanwhile.
"""

import asyncio
import re
import time

from evenings import EVENINGS, FIVE, g, small
from lost import confirm, table_tap
from seats import Fault

QUIET = 75  # s to watch that nothing goes by itself: the app sends for 60 s


def gone(p):
    """`p`'s line goes until `back`."""
    p.line.lose()
    p.heard.append((time.time(), "bench", "network gone until told"))
    return p.ctx.set_offline(True)


async def back(p):
    p.line.find()
    await p.ctx.set_offline(False)
    p.back_at = time.time()
    p.heard.append((p.back_at, "bench", "network back"))


def asked(p, what, since):
    """When `p`'s phone sent `what` after `since`, counted from there."""
    return [
        round(at - since, 1)
        for at, k, _ in p.heard
        if at > since and re.match(f"asked POST .*/{what}/", k)
    ]


async def deck_for(t, n):
    """The host sets a deck that fits `n` players, so that a Start could be dealt."""
    roles = {"Werewolf": 2, "Seer": 1, "Robber": 1, "Drunk": 1, "Villager": n - 2}
    settings = {"settings": {"deck": "custom", "roles": roles}}
    await t.call(t.host, "PATCH", f"/lobbies/{t.host.code}/", settings)


def table_of(t, witness):
    return t.call(witness, "GET", f"/lobbies/{t.host.code}/")


def games_seen(t, since):
    """The games any phone read or was told of after `since`."""
    found = set()
    for p in t.phones:
        for at, k, words in p.heard:
            if at > since:
                found |= set(re.findall(r"/onuw/games/([0-9a-f-]{36})/", k))
                if "game_started" in words[:40]:
                    found |= set(re.findall(r"[0-9a-f-]{36}", words))
    return found


async def land(t, cut):
    """Nobody taps twice: a guest leaves the end board, the host plays again, a guest
    leaves the waiting table, the host starts; one game is dealt."""
    host, witness, leaves_end, leaves_table = t.host, *t.phones[1:2], *t.phones[-2:]

    def out(who):
        async def left():
            here = (await table_of(t, witness))["players"]
            return who.user not in [m["user"]["id"] for m in here]

        return left

    async def reopened():
        return (await table_of(t, witness))["status"] == "waiting"

    async def started():
        return (await table_of(t, witness))["status"] == "in_game"

    await table_tap(t, leaves_end, "^Leave$", out(leaves_end), False, cut)
    leaves_end.absent = True
    await table_tap(t, host, "^Play again", reopened, False, cut)
    await leaves_table.wait("^Leave$", 60, on=True)
    await witness.wait("^Scan to join", 60)
    await table_tap(t, leaves_table, "^Leave$", out(leaves_table), False, cut)
    leaves_table.absent = True
    await deck_for(t, 3)
    await host.wait("^Start the game", 60, on=True)
    began = time.time()
    await table_tap(t, host, "^Start the game", started, False, cut)
    await asyncio.sleep(25)
    dealt = {
        (await t.call(p, "GET", "/me/table/"))["table"]["game"]["game_id"]
        for p in t.phones
        if not p.absent
    }
    seen = games_seen(t, began) - {t.game}
    t.verdicts.append(f"games dealt by one Start: {len(dealt | seen)}")
    if len(dealt | seen) != 1:
        t.fault(f"one Start, and these games: {dealt | seen}")
    await t.every(lambda p: p.shot("dealt"))


async def stays(t, steps):
    """Each of `steps` [(who, what they tap instead)]: Leave with no network, "Not sent",
    then the other control, then the line is back. No Leave may be sent after that."""
    for name, instead in steps:
        who, witness = t.by[name], next(p for p in t.phones if p.name != name)
        await who.wait("^Leave$", 60, on=True)
        await gone(who)
        await who.tap("^Leave$")
        await confirm(who)
        await who.wait("^Not sent|^Try again", 40)
        await who.shot("leave not sent")
        await who.tap(instead)
        turned = time.time()
        await asyncio.sleep(2)
        await who.shot("went on")
        t.note(f"{name}: after {instead} sees {(await who.text())[:8]}")
        await asyncio.sleep(6)
        await back(who)
        await asyncio.sleep(QUIET)
        sent = asked(who, "leave", turned)
        here = [m["user"]["id"] for m in (await table_of(t, witness))["players"]]
        t.verdicts.append(
            f"{name}, Leave then {instead}: Leave sent after it {sent}, "
            f"{'still at' if who.user in here else 'OUT OF'} the table"
        )
        if sent or who.user not in here:
            t.fault(f"{name} went on to {instead}, and the old Leave went out {sent}")
        await who.shot("line back")
        if await who.says("^Done$|^Back$"):
            await who.tap("^Done$|^Back$")


async def no_deal(t, tapped, why):
    """For a while nothing is dealt by itself; then what the host sees, and their own new
    tap deals."""
    end = time.time() + QUIET
    while time.time() < end:
        if (await table_of(t, t.phones[1]))["status"] != "waiting":
            sent = asked(t.host, "start", tapped)
            t.fault(f"{why}, and the old Start dealt by itself, sent at {sent}")
            await t.every(lambda p: p.shot("dealt by itself"))
            return
        await asyncio.sleep(0.5)
    t.verdicts.append(
        f"{why}: no deal by itself; Start sent at {asked(t.host, 'start', tapped)} s "
        f"after the tap; the host sees {(await t.host.text())[-4:]}"
    )
    await t.host.shot("no deal")
    await t.host.tap("^Start the game")
    for _ in range(40):
        if (await table_of(t, t.phones[1]))["status"] == "in_game":
            return
        await asyncio.sleep(0.5)
    raise Fault("a new Start on a good line did not deal in 20 s")


async def start_changed(t):
    """The host's Start is lost; before their line is back one player leaves and another
    sits down, so the count is the same and only the people are not."""
    leaves, comes = t.phones[-2:]
    await deck_for(t, 4)
    await t.host.wait("^Start the game", 60, on=True)
    await gone(t.host)
    tapped = time.time()
    await t.host.tap("^Start the game")
    await leaves.leave()
    await comes.join(t.host.code)
    comes.absent = False
    t.note(f"changed {time.time() - tapped:.0f} s after the tap")
    await back(t.host)
    await no_deal(t, tapped, "One left and another came")


TURN = """how => {
  Object.defineProperty(document, "visibilityState", {value: how, configurable: true});
  Object.defineProperty(document, "hidden", {value: how === "hidden", configurable: true});
  document.dispatchEvent(new Event("visibilitychange"));
}"""


async def start_slept(t, seconds, seen):
    """The host's Start is lost and the phone sleeps: its page runs nothing meanwhile.
    `seen`: the page is told that it is hidden, and that it shows again."""
    host = t.host
    await deck_for(t, len(t.phones))
    await host.wait("^Start the game", 60, on=True)
    await host.page.evaluate(
        "() => { let last = Date.now(); window.__slept = 0; setInterval(() => {"
        "const now = Date.now(); window.__slept = Math.max(window.__slept, now - last);"
        "last = now; }, 200); }"
    )
    await gone(host)
    tapped = time.time()
    await host.tap("^Start the game")
    await asyncio.sleep(2)
    if seen:
        await host.page.evaluate(TURN, "hidden")
        await asyncio.sleep(0.5)
    await host.cdp.send("Debugger.enable")
    await host.cdp.send("Debugger.pause")
    await asyncio.sleep(seconds)
    await back(host)
    await host.cdp.send("Debugger.disable")
    if seen:
        await host.page.evaluate(TURN, "visible")
    slept = await host.page.evaluate("window.__slept") / 1000
    t.note(f"the host's phone stood still for {slept:.0f} s")
    if slept < seconds - 5:
        raise Fault(f"BENCH: the phone slept {slept:.0f} s, not {seconds}")
    await no_deal(t, tapped, f"The phone slept {seconds} s")


ACTS = {
    "land": land,
    "stays": stays,
    "start_changed": start_changed,
    "start_slept": start_slept,
}
FOUR = FIVE[:4]
EVENINGS.update(
    {
        f"tap_lands_{cut}": {
            "players": FIVE,
            "games": [g(*small(FIVE, "Bea", "Cal"))],
            "tables": ("land", cut),
        }
        for cut in (5, 40)
    }
)
EVENINGS["leave_stays_end"] = {
    "players": FOUR,
    "games": [g(*small(FOUR, "Bea", "Cal"))],
    "tables": ("stays", [("Dan", "^Play again")]),
}
EVENINGS["leave_stays_table"] = {
    "players": FOUR,
    "games": [],
    "tables": ("stays", [("Dan", "^Share"), ("Ada", "^Edit|^Talk 5 min")]),
}
EVENINGS["start_changed"] = {
    "players": FIVE,
    "later": ["Eve"],
    "games": [],
    "tables": ("start_changed",),
}
for word, seen in (("start_slept", False), ("start_slept_hidden", True)):
    EVENINGS[word] = {
        "players": FOUR,
        "games": [],
        "tables": ("start_slept", 75, seen),
    }
