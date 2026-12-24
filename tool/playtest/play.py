"""Plays the evenings of evenings.py at a table of real browsers and says what went wrong.

usage: tool/playtest/run.sh <evening>[,<evening>] [--times N] [--cpu 4] [--js] [--width 411]
Every player's screens (PNG and words) go to frontend/build/playtest_table/<evening>/<n>/.
Exit 0 played with nothing wrong, 1 something was wrong, 2 not played.
"""

import argparse
import asyncio
import json
import os
import sys
import time
import traceback

import evenings
import reckon
from playwright.async_api import async_playwright
from seats import Fault, Phone, Table

UA = (
    "Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) "
    "Chrome/131.0.0.0 Mobile Safari/537.36"
)
CENTRE = ["Left", "Middle", "Right"]


async def phone(browser, name, args, folder):
    ctx = await browser.new_context(
        viewport={"width": args.width, "height": args.height},
        device_scale_factor=1,
        is_mobile=True,
        has_touch=True,
        user_agent=UA,
    )
    page = await ctx.new_page()
    if args.js:
        await page.route("**/main.dart.mjs", lambda r: r.abort())
    cdp = await ctx.new_cdp_session(page)
    if args.cpu > 1:
        await cdp.send("Emulation.setCPUThrottlingRate", {"rate": args.cpu})
    return Phone(name, ctx, page, cdp, folder, args.app)


def picks(act):
    """The board's own names for an act's picks."""
    if act is None:
        return ["You"]
    many = act if isinstance(act, (list, tuple)) else [act]
    return [CENTRE[a] if isinstance(a, int) else a for a in many]


async def choose(t, p, act):
    """The picks of one turn, then the board's own button, then its result put away."""
    for word in picks(act):
        await p.tap(f"^{word}\\b")
    await p.shot("night picked")
    await p.tap("^(See|Swap|Copy|Skip|Keep my card|Choose)\\b(?! a card| 1 more)")


async def night_of(t, p, dealt, act):
    """One phone's night, as its own screen allows it."""
    me = await t.me(p)
    if dealt[p.name] == "Doppelganger" and me["current_wave"] == 1:
        await choose(t, p, act["copy"])
        await p.wait("You copied|^Close$|Choose|Swap|See|sleeps", 20)
        await asyncio.sleep(1)
        await p.shot("copied")
        if (await t.me(p))["action_prompt"].get("chooses_left"):
            if await p.says("^Close$"):
                await p.tap("^Close$")
            await choose(t, p, act.get("then"))
        if (await t.me(p))["current_wave"] == 1:
            await p.shot("window one done")
    while (await t.me(p))["phase"] == "night" and (await t.me(p))["current_wave"] < 2:
        await asyncio.sleep(0.3)
    me = await t.me(p)
    if me["phase"] != "night":
        return
    await asyncio.sleep(1)
    await p.shot("night")
    if (me["action_prompt"] or {}).get("chooses_left"):
        mine = act.get("then") if isinstance(act, dict) else act
        await choose(t, p, mine)
        await asyncio.sleep(1)
        await p.shot("night result")


async def look(p):
    await p.wait("Your card, hidden", 60)
    await p.shot("card down")
    await p.tap("Your card, hidden")
    await p.wait("^Ready$", 20, on=True)
    await p.shot("card up")
    await p.tap("^Ready$")


async def talk(p):
    if await p.says("^Close$"):
        await p.tap("^Close$")
    await p.wait("^Ready to vote", 40)
    await p.shot("talk")
    await p.tap("^My night")
    await asyncio.sleep(1)
    await p.shot("my night")
    await p.tap("My night|^You ")
    await p.tap("^Ready to vote")


async def vote(p, target):
    await p.wait("Who dies today", 40)
    await p.shot("vote")
    await p.tap(f"^{target or 'No one'}\\b")
    await p.tap("^Vote for")
    await asyncio.sleep(0.5)


async def ended(t, game):
    """The end by the referee and on every phone against reckon.py."""
    truth = await t.oracle()
    cards = {p["display_name"]: p["current_role"] for p in truth["players"]}
    want, centre, copied = reckon.night(game["roles"], game["centre"], game["acts"])
    if cards != want:
        t.fault(f"final cards {cards}, by the rules {want}")
    if truth["center_cards"] != centre:
        t.fault(f"center {truth['center_cards']}, by the rules {centre}")
    dead = reckon.deaths(game["votes"], want, copied)
    teams, won = reckon.winners(want, copied, dead)

    async def see(p):
        await p.wait("^What happened", 60)
        await asyncio.sleep(1.5)
        await p.shot("end")
        banner = " / ".join(
            x for x in await p.text() if "hanged" in x or "win" in x or "lose" in x
        )
        said = "You win" in banner or "You and" in banner
        if said != (p.name in won) or not banner:
            t.fault(
                f"{p.name}'s banner {banner!r}; by the rules dead {sorted(dead)}, "
                f"teams {sorted(teams)}, won {p.name in won}"
            )

    await t.every(see)
    results = await t.call(t.host, "GET", f"/onuw/games/{t.game}/results/")
    if set(results["winning_teams"]) != teams:
        t.fault(
            f"winning teams {results['winning_teams']}, by the rules {sorted(teams)}"
        )


async def game(t, g):
    """One whole game, deal to end board, every player by their own screen."""
    await t.deal(g["roles"], g["centre"], {**evenings.LENGTHS, **g.get("lengths", {})})
    await t.every(look)
    await t.phase("night")
    await t.every(lambda p: night_of(t, p, g["roles"], g["acts"].get(p.name)))
    await t.phase("discussion", 60)
    await t.every(talk)
    await t.phase("voting")
    await t.every(lambda p: vote(p, g["votes"][p.name]))
    await t.phase("results")
    await ended(t, g)


async def evening(browser, name, n, args):
    e = evenings.EVENINGS[name]
    folder = f"{args.out}/{name}/{n}"
    os.makedirs(folder, exist_ok=True)
    phones = [await phone(browser, who, args, folder) for who in e["players"]]
    t, began = Table(args.api, phones), time.time()
    try:
        await t.sit()
        for i, g in enumerate(e["games"]):
            if i:
                await t.host.tap("^Play again")
                await t.every(lambda p: p.wait("^Leave$|^Start the game", 60))
            await game(t, g)
    except Fault as f:
        t.fault(str(f))
    except Exception:  # noqa: BLE001 (the bench's own, said as such)
        t.fault("BENCH " + traceback.format_exc())
    for p in phones:
        with open(f"{folder}/{p.name}.heard.jsonl", "w") as f:
            f.writelines(json.dumps(h) + "\n" for h in p.heard)
        for x in dict.fromkeys(p.errors):
            print(f"  {p.name} console: {x}")
        await p.ctx.close()
    print(
        f"{name} #{n}: {'FAULTS ' + str(len(t.faults)) if t.faults else 'ok'}, "
        f"{time.time() - began:.0f} s, screens in {folder}",
        flush=True,
    )
    return t.faults


async def main():
    a = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    a.add_argument("evenings")
    a.add_argument("--times", type=int, default=1)
    a.add_argument("--cpu", type=float, default=1)
    a.add_argument("--js", action="store_true")
    a.add_argument("--width", type=int, default=411)
    a.add_argument("--height", type=int, default=915)
    a.add_argument("--api", default="http://127.0.0.1:8011")
    a.add_argument("--app", default="http://127.0.0.1:8012")
    a.add_argument("--out", default="frontend/build/playtest_table")
    args = a.parse_args()
    names = (
        list(evenings.EVENINGS) if args.evenings == "all" else args.evenings.split(",")
    )
    bad = 0
    async with async_playwright() as p:
        browser = await p.chromium.launch(
            args=[
                "--no-sandbox",
                "--enable-unsafe-swiftshader",
                "--ignore-gpu-blocklist",
            ]
        )
        for name in names:
            for n in range(1, args.times + 1):
                bad += bool(await evening(browser, name, n, args))
        await browser.close()
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
