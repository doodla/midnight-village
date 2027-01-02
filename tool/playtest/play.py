"""Plays the evenings of evenings.py at a table of real browsers and says what went wrong.

usage: tool/playtest/run.sh <evening>[,<evening>] [--times N] [--cpu 4] [--js] [--width 411]
Every player's screens (PNG and words) go to frontend/build/playtest_table/<evening>/<n>/.
Exit 0 played with nothing wrong, 1 something was wrong, 2 not played.
"""

import argparse
import asyncio
import copy
import glob
import json
import os
import re
import sys
import time
import traceback

import alone  # noqa: F401 (its evenings)
import big_tables  # noqa: F401 (its evenings)
import evenings
import gone_home  # noqa: F401 (its evenings)
import holds
import night_ends  # noqa: F401 (its evenings)
import own_taps
import play_again  # noqa: F401 (its evenings)
import reckon
import socket_line
import stones  # noqa: F401 (its evening)
import stories  # noqa: F401 (its evenings)
import through_dawn  # noqa: F401 (its evenings)
import whole  # noqa: F401 (its evenings)
from line import Line
from lost import all_gone, gone, just_before, landed, last, still_open, table_taps
from playwright.async_api import async_playwright
from seats import Fault, Phone, Table

# The end board's line on a player's own card: only builds that have it are asked for it.
OWN_LINE = "frontend/lib/features/game/presentation/end/end_own_line.dart"
OWN_WORDS = r"^Your card stayed|: you are now the |^You were .*, now "
READY = r"^Ready( \d+ of \d+ ready)?$"  # the count is read out with the button

UA = (
    "Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) "
    "Chrome/131.0.0.0 Mobile Safari/537.36"
)
ROW = 4  # screens to a row of a sheet
CENTRE = ["Left", "Middle", "Right"]


async def phone(chromium, name, args, folder):
    """A browser of its own: phones sharing one were photographed seconds behind."""
    ports = [int(u.rsplit(":", 1)[1]) for u in (args.api, args.app)]
    ports += [args.h2] if args.h2 else []
    line = await Line(ports, {args.h2: args.h2 + 1} if args.http1 else None).start()
    browser = await chromium.launch(
        executable_path=args.chrome or None,
        args=[
            "--no-sandbox",
            line.rules(),
            "--enable-unsafe-swiftshader",
            "--ignore-gpu-blocklist",
            "--disable-renderer-backgrounding",
            "--disable-backgrounding-occluded-windows",
        ],
    )
    ctx = await browser.new_context(
        viewport={"width": args.width, "height": args.height},
        device_scale_factor=args.dpr,
        reduced_motion="reduce" if args.calm else None,
        is_mobile=True,
        has_touch=True,
        user_agent=UA,
        ignore_https_errors=bool(args.h2),
    )
    if args.text != 1:  # large text, as the app reads it: the page's own font size
        size = f"document.documentElement.style.fontSize = '{args.text * 100:.0f}%'"
        # Not at once: what is set before the page is read in is thrown away with it.
        await ctx.add_init_script(
            f"addEventListener('DOMContentLoaded', () => {{{size}}})"
        )
    page = await ctx.new_page()
    if args.js:
        await page.route("**/main.dart.mjs", lambda r: r.abort())
    cdp = await ctx.new_cdp_session(page)
    if args.cpu > 1:
        await cdp.send("Emulation.setCPUThrottlingRate", {"rate": args.cpu})
    p = Phone(name, ctx, page, cdp, folder, args.app, line)
    p.cpu = args.cpu  # for a second tab: the slowing is each tab's own
    return p


def picks(act, shown=None):
    """The board's own names for an act's picks; `shown` {player: the name they typed}."""
    if act is None:
        return ["You"]
    many = act if isinstance(act, (list, tuple)) else [act]
    return [CENTRE[a] if isinstance(a, int) else (shown or {}).get(a, a) for a in many]


async def choose(t, p, act):
    """The picks of one turn, then the board's own button, then its result put away."""
    if (p.name, "deal") not in t.plan:
        await asyncio.sleep(t.pace)
    words = left = picks(act, {q.name: q.shown for q in t.phones})
    if act is not None and (p.name, "half picked") in t.plan:
        await p.pick(left[0])
        await t.at(p, "half picked")
        if not await p.says("^Choose (a card|2 cards)"):  # the pick was kept
            left = left[1:]
    for word in left:
        for _ in range(3):
            if await p.pick(word):
                break
            t.note(f"{p.name}: a tap on {word} did nothing in 4 s")
    await p.shot("night picked")
    await just_before(t, p, "choice")
    named = ", ".join(words)
    button = "Skip|Keep my card|Choose for me" if act is None else f"\\w[\\w ]* {named}"
    await p.tap(f"^({button})$")
    if t.plan.get((p.name, "choice")) == ("hold_choose", False):
        await p.wait("^Try again$", 30)  # offered while the app's own copy is out
        await p.tap("^Try again$")
        p.heard.append((time.time(), "bench", "Try again tapped"))
        await asyncio.sleep(1)
        t.note(f"{p.name}: Try again tapped, sees {(await p.text())[-3:]}")
        await p.shot("tried again")
    if refused := getattr(p, "refused", None):
        await asyncio.wait_for(refused.wait(), 90)
        p.refused = None
        await asyncio.sleep(3)
        t.note(f"{p.name}: refused after it was lost, sees {(await p.text())[:12]}")
        await p.shot("refused")
        if not await p.says(f"^({button})$"):  # their picks were put down
            for word in words:
                await p.pick(word)
        await p.tap(f"^({button})$")


async def night_of(t, p, dealt, act):
    """One phone's night, as its own screen allows it."""
    # The look stage is "night" to the server too, at window 0.
    while not (me := await t.me(p))["current_wave"] and me["phase"] == "night":
        await asyncio.sleep(0.2)
    if dealt[p.name] == "Doppelganger" and me["current_wave"] == 1:
        if (left := act.get("left")) is not None:  # taps with this many seconds left
            await p.pick(act["copy"])
            await p.wait(f"^{left} s$", 90)
            await p.tap(f"^\\w[\\w ]* {act['copy']}$")
        elif not act.get("by_server"):
            await choose(t, p, act["copy"])
            if (p.name, "choice") in t.plan:
                await landed(t, p, "copy")
                now = {q["user_id"]: q for q in (await t.oracle())["players"]}
                if now[p.user]["doppelganger_copied_role"] != dealt[act["copy"]]:
                    act["by_server"] = True
                    t.fault(f"{p.name}: the copy she chose never reached the server")
        # Out of time, the server copies for her and the card opens the same way.
        # Its words are for the eye: a card that opens by itself is never read aloud.
        try:
            await p.wait("^Close$", 90)
        except Fault:  # what the screen says instead is the finding
            t.fault(f"{p.name}: never told who she became, sees {(await p.text())[:6]}")
        await asyncio.sleep(1)
        await p.shot("copied")
        await t.at(p, "became")
        if ((await t.me(p))["action_prompt"] or {}).get("chooses_left"):
            if await p.says("^Close$"):
                await p.tap("^Close$")
            await choose(t, p, act.get("then"))
        elif act.get("then") is not None:
            t.missed.add((p.name, "then"))
            t.note(f"{p.name}: no turn left for the role she copied")
        if (await t.me(p))["current_wave"] == 1:
            await p.shot("window one done")
    while (await t.me(p))["phase"] == "night" and (await t.me(p))["current_wave"] < 2:
        await asyncio.sleep(0.3)
    if p.back:  # cut off, a phone still shows the look: they choose once it does not
        await p.back
        for _ in range(100):
            if not await p.says("^Your card"):
                break
            await asyncio.sleep(0.2)
    me = await t.me(p)
    if me["phase"] != "night":
        if act is not None:
            t.missed.add(p.name)
            t.note(f"{p.name}: the night was over, no choice made")
        return
    await asyncio.sleep(1)
    await p.shot("night")
    await t.at(p, "night")
    if count := t.plan.get((p.name, "hold my card")):
        await holds.play(t, p, count)
    if (me["action_prompt"] or {}).get("chooses_left"):
        mine = act.get("then") if isinstance(act, dict) else act
        await last(t, p, "night")
        await choose(t, p, mine)
        await asyncio.sleep(3)
        await p.shot("night result")
        if not isinstance(act, dict) and not await landed(t, p, "night"):
            t.unsure.add(p.name)  # the night ended as it landed, or without it
        await t.at(p, "chosen")
        await gone(t, p, "night over")


async def look(t, p):
    dealt = (p.name, "deal") in t.plan
    if dealt:  # may come back to a night already begun
        await asyncio.sleep(1)
        await p.shot("cut off")
        await p.wait("Your card, hidden|^You, hidden|^The village", 90)
        t.note(f"{p.name}: first sees {(await p.text())[:3]}{t.since_back(p)}")
        if not await p.says("Your card, hidden"):
            await p.shot("came back")
            t.note(f"{p.name}: the look at the card was over")
            return
    await p.wait("Your card, hidden", 60)
    await t.at(p, "card down")
    await p.shot("card down")
    await p.tap("Your card, hidden")
    await p.wait(READY, 20, on=True)
    await p.shot("card up")
    if (p.name, "card up") in t.plan:
        await t.at(p, "card up")
        if await p.says("Your card, hidden"):
            await p.tap("Your card, hidden")
    if not dealt:
        await asyncio.sleep(t.pace)
    await last(t, p, "look")
    await just_before(t, p, "ready")
    await p.tap(READY)
    await asyncio.sleep(2)
    await p.shot("waiting")
    if (p.name, "ready") in t.plan:
        await landed(t, p, "look")
    await t.at(p, "card seen")
    await gone(t, p, "look over")


async def talk(t, p):
    if await p.says("^Close$"):
        await p.tap("^Close$")
    await p.wait("^Ready to vote", 40)
    await p.shot("talk")
    await t.at(p, "talk")
    await p.tap("^My night")
    await asyncio.sleep(1)
    await p.shot("my night")
    await p.tap("My night|^You ")
    await last(t, p, "talk")
    if (t.plan.get((p.name, "ready to vote")) or [""])[0] == "cut":
        await just_before(t, p, "ready to vote")  # after it, a quick tap is through
        await p.tap("^Ready to vote")
    else:
        await p.tap("^Ready to vote")
        await t.at(p, "ready to vote")
    await landed(t, p, "talk")
    await gone(t, p, "talk over")


async def vote(t, p, target):
    await p.wait("^Pick a name", 40)
    await p.shot("vote")
    await p.tap_name(target or "No one")
    if (p.name, "name picked") in t.plan:
        await t.at(p, "name picked")
        if await p.says("^Pick a name"):  # the pick was not kept
            await p.tap_name(target or "No one")
    if (p.name, "vote") in t.plan:
        await asyncio.sleep(
            3
        )  # the pick is stored first: a vote waits behind a lost one
        if not (await t.me(p))["my_vote"]:
            raise Fault(f"{p.name}: the pick was not stored before the cut")
    await last(t, p, "vote")
    await just_before(t, p, "vote")
    await p.tap("^Vote for")
    await asyncio.sleep(0.5)
    if p.back or {(p.name, "vote"), (p.name, "name picked")} & set(t.plan):
        await landed(t, p, "vote")
    await t.at(p, "voted")
    await gone(t, p, "vote over")


async def counted_votes(t):
    """The votes in the count as the phones were told them: voter to target, by user id."""
    end = time.time() + 10  # they come a moment after the stage they belong to
    while time.time() < end:
        for p in t.phones:
            for _, kind, body in reversed(p.heard[p.dealt :]):
                if kind == "ws" and '"type": "vote_reveal"' in body:
                    return {int(k): v for k, v in json.loads(body)["votes"].items()}
        await asyncio.sleep(0.2)
    raise Fault("no phone was told the votes")


async def ended(t, game):
    """The end by the referee and on every phone against reckon.py."""
    truth = await t.oracle()
    who = {p.user: p.name for p in t.phones}
    cards = {who[p["user_id"]]: p["current_role"] for p in truth["players"]}
    chosen = reckon.night(game["roles"], game["centre"], game["acts"])
    for name in t.unsure:
        if (cards, truth["center_cards"]) != (chosen[0], chosen[1]):
            t.missed.add(name)
            t.fault(f"{name}: the night's choice never reached the server")
    acts = {n: a for n, a in game["acts"].items() if n not in t.missed}
    for p in truth["players"]:
        name, copy = who[p["user_id"]], p["doppelganger_copied_role"]
        if isinstance(act := acts.get(name), dict):
            acts[name] = dict(act)
            if (name, "then") in t.missed:
                acts[name]["then"] = None
            if act.get("by_server"):  # whom it picked is its own; the rest is checked
                acts[name]["copy"] = next(
                    n for n, r in game["roles"].items() if r == copy
                )
    want, centre, copied = reckon.night(game["roles"], game["centre"], acts)
    for name in t.missed & {n for n, role in game["roles"].items() if role == "Drunk"}:
        for card in range(3):  # a Drunk who did not choose may be swapped by the server
            got = reckon.night(game["roles"], game["centre"], acts | {name: card})
            if got[0] == cards:
                want, centre, copied = got
                acts[name] = card
                t.note(f"{name}: the server took center card {card} for them")
    if cards != want:
        t.fault(f"final cards {cards}, by the rules {want}")
    if truth["center_cards"] != centre:
        t.fault(f"center {truth['center_cards']}, by the rules {centre}")
    away = {p.name for p in t.phones if p.absent}
    count = await counted_votes(t)  # the server's own, not what a phone was answered
    for p in t.phones:
        if game["votes"].get(p.name) and p.name not in away and not count.get(p.user):
            t.fault(f"{p.name}: the vote was not in the count")
            away.add(p.name)
    votes = {n: v for n, v in game["votes"].items() if n not in away}
    dead = reckon.deaths(votes, want, copied)
    teams, won = reckon.winners(want, copied, dead)

    async def see(p):
        await p.wait("^What happened", 60)
        await asyncio.sleep(5)  # the dawn plays first
        await p.shot("end")
        banner = " / ".join(
            x for x in await p.text() if "hanged" in x or "win" in x or "lose" in x
        )
        t.note(f"{p.name}'s banner: {banner}")
        said = "You win" in banner or "You and" in banner
        if said != (p.name in won) or not banner:
            t.fault(
                f"{p.name}'s banner {banner!r}; by the rules dead {sorted(dead)}, "
                f"teams {sorted(teams)}, won {p.name in won}"
            )

        if not os.path.exists(OWN_LINE):
            return
        line = reckon.own_line(p.name, game["roles"], want, copied, acts)
        ours = [x for x in await p.text() if re.search(OWN_WORDS, x)]
        t.note(f"{p.name}'s own card: {ours}")
        if len(ours) != 1 or not re.search(line, ours[0]):
            t.fault(f"{p.name}'s own card: the board says {ours}, by the rules {line}")

    await t.every(see)
    for p in t.phones:
        if (p.name, "end") in t.plan:
            await t.at(p, "end")
            await see(p)
    results = await t.call(t.host, "GET", f"/onuw/games/{t.game}/results/")
    if set(results["winning_teams"]) != teams:
        t.fault(
            f"winning teams {results['winning_teams']}, by the rules {sorted(teams)}"
        )


async def game(t, g):
    """One whole game, deal to end board, every player by their own screen."""
    t.plan, t.pace, t.missed = g.get("plan", {}), g.get("pace", 0), set()
    t.fired, t.unsure = set(), set()
    t.taps_again = g.get("taps_again", True)
    for p in t.phones:
        p.dealt = len(p.heard)
        await t.at(p, "lobby")
        if (p.name, "deal") in t.plan:
            await t.do(p, t.plan[p.name, "deal"])
    await t.deal(g["roles"], g["centre"], {**evenings.LENGTHS, **g.get("lengths", {})})
    watching = asyncio.ensure_future(t.watch()) if g.get("watched") else None
    try:
        await stages(t, g)
        await asyncio.gather(*t.returning)
    finally:
        for one in t.returning:
            one.cancel()
        t.returning = []
        if watching:
            watching.cancel()


async def stages(t, g):
    if "sock" in g:
        return await socket_line.stages(t, g)
    for p in t.phones:
        if p.absent:
            t.missed.add(p.name)
            if p.name in g["roles"]:  # dealt a card, and not there
                for other in t.phones:
                    other.patience = 90
    await t.every(lambda p: look(t, p))
    await t.phase("night")
    await t.every(lambda p: night_of(t, p, g["roles"], g["acts"].get(p.name)))
    await t.phase("discussion", 160)  # a night may be set to 150 s
    for name in g.get("knocks", []):
        told = await t.by[name].knock(t.host.code)
        t.note(f"{name} tries the table mid-game, and sees {told[:8]}")
    if away := g.get("all_gone"):
        return await all_gone(t, away)
    if dead := g.get("reads_and_dies"):
        return await still_open(t, dead, g["lengths"]["disconnect_grace_seconds"])
    await t.every(lambda p: talk(t, p))
    await t.phase("voting")
    await t.every(lambda p: vote(t, p, g["votes"][p.name]))
    await t.phase("results")
    await ended(t, g)


def sheets(folder, phones):
    """Each phone's game on one sheet, its screens in order, for someone to look at."""
    from PIL import Image

    for p in phones:
        for g in range(1, p.round + 1):
            shots = [
                Image.open(f)
                for f in sorted(glob.glob(f"{folder}/{p.name}-g{g}-*.png"))
            ]
            if not shots:
                continue
            w, h = shots[0].size
            rows = -(-len(shots) // ROW)
            sheet = Image.new("RGB", (ROW * (w + 8), rows * (h + 8)), "white")
            for i, shot in enumerate(shots):
                sheet.paste(shot, (i % ROW * (w + 8), i // ROW * (h + 8)))
            sheet.save(f"{folder}/sheet-{p.name}-g{g}.png")


async def evening(chromium, name, n, args):
    e = copy.deepcopy(evenings.EVENINGS[name])  # a game may note on its own acts
    folder = f"{args.out}/{name}/{n}"
    os.makedirs(folder, exist_ok=True)
    for old in glob.glob(f"{folder}/*.png") + glob.glob(f"{folder}/*.txt"):
        os.remove(old)  # an earlier run's, or its screens would mix with these
    phones = [await phone(chromium, who, args, folder) for who in e["players"]]
    shown: dict = e.get("shown", {})
    if e.get("sock"):
        for p in phones:
            await socket_line.install(p)
    for p in phones:
        p.shown = shown.get(p.name, p.name)
        p.absent = p.name in e.get("later", [])
    t, began = Table(args.api, phones), time.time()
    t.at_once = e.get("at_once", False)
    try:
        await t.sit()
        for p in phones:
            px = await p.page.evaluate(
                "parseFloat(getComputedStyle(document.documentElement).fontSize)"
            )
            if not p.absent and abs(px - 16 * args.text) > 0.5:
                raise Fault(f"{p.name}: text at {px} px, not {args.text} times 16")
        for i, g in enumerate(e["games"]):
            if i:
                await t.come_and_go(g.get("at_end", []))
                await t.host.tap("^Play again")
                await t.every(lambda p: p.wait("^Leave$|^Start the game", 60))
                await t.come_and_go(g.get("at_table", []))
            for p in phones:
                p.round = i + 1
            await game(t, g)
            if act := g.get("then"):
                await own_taps.ACTS[act[0]](t, *act[1:])
        if (again := e.get("table_taps")) is not None:
            await table_taps(t, again)
        if act := e.get("tables"):
            await own_taps.ACTS[act[0]](t, *act[1:])
    except Fault as f:
        t.fault(str(f))
    except Exception:  # noqa: BLE001 (the bench's own, said as such)
        t.fault("BENCH " + traceback.format_exc())
    for p in phones:
        with open(f"{folder}/{p.name}.heard.jsonl", "w") as f:
            f.writelines(json.dumps(h) + "\n" for h in p.heard)
        for x in dict.fromkeys(p.errors):
            print(f"  {p.name} console: {x}")
        await p.ctx.browser.close()
        p.line.close()
    sheets(folder, phones)
    print(
        f"{name} #{n}: {'FAULTS ' + str(len(t.faults)) if t.faults else 'ok'}, "
        f"{time.time() - began:.0f} s, screens in {folder}",
        flush=True,
    )
    return t


async def main():
    a = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    a.add_argument("evenings")
    a.add_argument("--times", type=int, default=1)
    a.add_argument("--cpu", type=float, default=1)
    a.add_argument("--js", action="store_true")
    a.add_argument("--width", type=int, default=411)
    a.add_argument("--height", type=int, default=915)
    a.add_argument("--dpr", type=float, default=1, help="a phone has 1.5 to 3.5")
    a.add_argument("--calm", action="store_true", help="less movement asked for")
    a.add_argument("--text", type=float, default=1, help="the phone's text size")
    a.add_argument("--api", default="http://127.0.0.1:8011")
    a.add_argument("--app", default="http://127.0.0.1:8012")
    a.add_argument("--h2", type=int, default=0, help="the port of h2_front.mjs")
    a.add_argument("--http1", action="store_true", help="with --h2: without HTTP/2")
    a.add_argument("--chrome", default="", help="the browser (Playwright's own)")
    a.add_argument("--out", default="frontend/build/playtest_table")
    args = a.parse_args()
    names = (
        list(evenings.EVENINGS)
        if args.evenings == "all"
        else evenings.SETS.get(args.evenings, args.evenings.split(","))
    )
    bad, said = 0, []
    async with async_playwright() as p:
        for name in names:
            for n in range(1, args.times + 1):
                t = await evening(p.chromium, name, n, args)
                bad += bool(t.faults)
                said += [f"{name} #{n}: {v}" for v in t.verdicts]
    if said:
        print("Lost taps:\n  " + "\n  ".join(said))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
