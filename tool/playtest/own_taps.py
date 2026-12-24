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


def gone(p, kept=False):
    """`p`'s line goes until `back`; `kept`: the connections open then go on afterwards,
    else they stay dead, and what is asked down them hangs."""
    p.line.lose(kept)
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


async def edit(p):
    """The host's way to the deck. To a screen reader the whole strip is "Edit", and its
    middle is a card: a finger goes to the right end of the row the deck's name is on."""
    strip = await p.wait("^Edit", 60, on=True)
    row = await p.wait("^Simple", 10)
    await p.touch(strip["x"] + strip["w"] - 36, row["y"] + row["h"] / 2)
    await asyncio.sleep(2)
    if await p.says("^Dialog$|^Scan to join"):
        await p.shot("not on the deck")
        raise Fault(f"BENCH: {p.name} is not on the deck, sees {(await p.text())[:6]}")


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
        await (edit(who) if instead == "Edit" else who.tap(instead))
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


async def hosts(t, p, most):
    """Waits until the server says `p` hosts, asked as a third player."""
    end = time.time() + most
    while (await table_of(t, t.phones[2]))["host"]["id"] != p.user:
        if time.time() > end:
            raise Fault(f"BENCH: {p.name} does not host after {most} s")
        await asyncio.sleep(1)


async def host_back(t, then_leave):
    """The host's line goes, the next player hosts and opens the deck, the host is back:
    does the deck close under the former host, and what do their taps on it do?
    `then_leave`: their lost Leave must end at their tap to stay, as anyone's."""
    host, former = t.host, t.phones[1]

    await gone(host)
    await hosts(t, former, 120)
    await edit(former)
    await former.shot("the deck, as host")
    await back(host)
    await hosts(t, host, 60)
    since = time.time()
    while time.time() < since + 20 and not await former.says("^Scan to join"):
        await asyncio.sleep(0.2)
    if not await former.says("^Scan to join"):
        t.fault(
            f"{former.name} still has the host's deck 20 s after {host.name} is back"
        )
        await former.shot("the deck, no longer host")
        if not then_leave:
            await former.tap("^Classic", 10)
            await asyncio.sleep(3)
            said = [k for at, k, _ in former.heard if at > since and "PATCH" in k]
            t.note(f"{former.name} taps Classic: {said}, sees {await former.text()}")
            await former.shot("after a tap on Classic")
            if await former.says("^Done$"):
                await former.tap("^Done$")
                await asyncio.sleep(3)
            t.note(f"{former.name} after Done sees {await former.text()}")
            await former.shot("after Done")
    if then_leave:
        # A phone put away and taken up again reads the table: 02, the deck never closed.
        if await former.says("^Done$"):
            await former.page.evaluate(TURN, "hidden")
            await asyncio.sleep(3)
            await former.page.evaluate(TURN, "visible")
        await former.wait("^Scan to join", 60)
        t.note(f"{former.name}, no longer host, sees {(await former.text())[:8]}")
        await stays(t, [(former.name, "^Share")])


async def deck_closes(t, learns):
    """The stand-in host is on the deck and the first host is back: it closes at once,
    however her phone learns it: `learns` "told", "cut" (her line gone meanwhile) or
    "refused" (no socket, and a tap on the deck the server refuses)."""
    host, stand_in = t.host, t.phones[1]
    await gone(host)
    await hosts(t, stand_in, 120)
    await edit(stand_in)
    await stand_in.shot("the deck, as host")
    if learns != "told":
        await gone(stand_in)
        await asyncio.sleep(2)
    if learns == "refused":
        stand_in.line.socket_wait = 100
        await back(stand_in)
        await asyncio.sleep(12)  # what hung on the dead line has given up
    await back(host)
    await hosts(t, host, 60)
    since = time.time()
    if learns == "cut":
        await back(stand_in)
    if learns == "refused":
        if box := await stand_in.says("^Classic"):
            await stand_in.touch(box["x"] + box["w"] / 2, box["y"] + box["h"] / 2)
        else:
            t.note(f"{stand_in.name} was off the deck before a tap")
    while time.time() < since + 40 and not await stand_in.says("^Scan to join"):
        await asyncio.sleep(0.05)
    took, there = time.time() - since, bool(await stand_in.says("^Scan to join"))
    said = [
        f"{k} at {at - since:.1f}"
        for at, k, w in stand_in.heard
        if at > since - 2 and ("host_changed" in w or re.match("(PATCH|GET /me/)", k))
    ]
    first = await stand_in.text()  # what stands there in the change itself
    await asyncio.sleep(2)
    words = await stand_in.text()
    if first != words:
        said.append(f"at first {first}")
    t.verdicts.append(
        f"{stand_in.name}, {learns}: off the deck {there} after {took:.1f} s; {said}; "
        f"sees {words}"
    )
    if not there:
        t.fault(f"{stand_in.name} ({learns}) still has the host's deck after 40 s")
    if there and any(re.match("^Edit|^Start the game", w) for w in words):
        t.fault(f"{stand_in.name} is on the table with a host's button: {words}")
    await stand_in.shot("the host is back")
    stand_in.line.socket_wait = 0
    if learns == "told":
        await edit(host)
        await asyncio.sleep(15)
        if not await host.says("^Done$"):
            t.fault(f"{host.name}'s own deck did not stay open: {await host.text()}")
        await host.shot("own deck")
        await host.tap("^Done$")
        await gone(host)
        await hosts(t, stand_in, 120)
        await stand_in.wait("^Start the game|^Need|^Edit", 30)
        await asyncio.sleep(5)
        if not await stand_in.says("^Scan to join"):
            t.fault(f"the deck opened by itself: {await stand_in.text()}")
        await stand_in.shot("host a second time")
        t.verdicts.append(
            f"{stand_in.name}, host again, sees {(await stand_in.text())[:14]}"
        )
        await back(host)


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
    await asyncio.sleep(1)  # its timer runs once more: only then has it seen the gap
    slept = await host.page.evaluate("window.__slept") / 1000
    t.note(f"the host's phone stood still for {slept:.0f} s")
    if slept < seconds - 5:
        raise Fault(f"BENCH: the phone slept {slept:.0f} s, not {seconds}")
    await no_deal(t, tapped, f"The phone slept {seconds} s")


async def leave_dealt(t, end_board, kept, socket_wait=0):
    """A guest's Leave is not sent and their phone goes into a pocket; the host deals with
    them in the game; the line is back. The old Leave must not take them out of it."""
    host, guest = t.host, t.phones[-1]
    await deck_for(t, len(t.phones))
    await guest.wait("^Leave$", 60, on=True)
    await gone(guest, kept)
    guest.line.socket_wait = socket_wait
    await guest.tap("^Leave$")
    await confirm(guest)
    await guest.wait("^Not sent|^Try again", 40)
    await guest.shot("leave not sent")
    await guest.page.evaluate(TURN, "hidden")
    if end_board:
        await host.tap("^Play again")
    await host.wait("^Start the game", 60, on=True)
    here = [m["user"]["id"] for m in (await table_of(t, host))["players"]]
    if guest.user not in here:
        raise Fault("BENCH: the guest was off the table before the deal")
    began = time.time()
    await host.tap("^Start the game")
    for _ in range(40):
        if (await table_of(t, host))["status"] == "in_game":
            break
        await asyncio.sleep(0.5)
    else:
        raise Fault("the host's Start did not deal in 20 s")
    await asyncio.sleep(5)
    await back(guest)
    await guest.page.evaluate(TURN, "visible")
    await asyncio.sleep(QUIET)
    sent = asked(guest, "leave", began)
    at_table = [
        round(at - guest.back_at, 1)
        for at, k, _ in guest.heard
        if at > guest.back_at and re.match("(asked |gave up )?GET /me/table/", k)
    ]
    table = (await t.call(guest, "GET", "/me/table/"))["table"]
    inside = bool(table and table.get("game"))
    t.verdicts.append(
        f"{guest.name}, Leave not sent, then dealt in: Leave sent {sent} s after the deal, "
        f"{'in' if inside else 'OUT OF'} the game; sees {(await guest.text())[:5]}; "
        f"asked where it sits {at_table} s after the line was back"
    )
    await t.every(lambda p: p.shot("line back"))
    if sent or not inside:
        t.fault(f"{guest.name} was dealt in, and the old Leave went out {sent}")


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


ACTS = {
    "deck_closes": deck_closes,
    "late_story": late_story,
    "host_back": host_back,
    "still_watching": still_watching,
    "leave_dealt": leave_dealt,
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
    "tables": ("stays", [("Dan", "^Share"), ("Ada", "Edit")]),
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
for word, kept in (("", False), ("_kept", True)):
    EVENINGS[f"leave_dealt_table{word}"] = {
        "players": FOUR,
        "games": [],
        "tables": ("leave_dealt", False, kept),
    }
    EVENINGS[f"leave_dealt_end{word}"] = {
        "players": FOUR,
        "games": [g(*small(FOUR, "Bea", "Cal"))],
        "tables": ("leave_dealt", True, kept),
    }
EVENINGS["still_watching"] = {
    "players": FIVE,
    "games": [g(*small(FIVE, "Bea", "Cal"))],
    "tables": ("still_watching",),
}
for word, end_board in (
    ("table", False),
    ("end", True),
):  # reads hang, sockets come late
    EVENINGS[f"leave_dealt_{word}_late"] = EVENINGS[f"leave_dealt_{word}"] | {
        "tables": ("leave_dealt", end_board, False, 8)
    }
EVENINGS["leave_stays_former"] = {
    "players": FOUR,
    "games": [],
    "tables": ("host_back", True),
}
EVENINGS["deck_host_back"] = EVENINGS["leave_stays_former"] | {
    "tables": ("host_back", False)
}
EVENINGS["late_story"] = EVENINGS["still_watching"] | {"tables": ("late_story",)}
EIGHT = [*FIVE, "Fay", "Gil", "Hal"]
roles, _, acts, votes = small(EIGHT, "Bea", "Cal")
roles |= {"Dan": "Hunter", "Gil": "Tanner"}  # no more than three Villagers in a deck
EVENINGS["eight"] = {
    "players": EIGHT,
    "games": [g(roles, ["Werewolf", "Drunk", "Troublemaker"], acts, votes)],
}
for how in ("told", "cut", "refused"):
    EVENINGS[f"deck_closes_{how}"] = EVENINGS["leave_stays_former"] | {
        "tables": ("deck_closes", how)
    }
