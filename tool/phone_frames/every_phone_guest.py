"""A guest evening in WebKitGTK or Chromium, beside the bots of phone_frames."""

import asyncio
import json
import re

import phone_frames as pf
import script
from every_phone_base import CH, NAME, A, Chrome, Phone, api, drv
from seeded import Seeded

GAMES = [
    (
        "Werewolf",
        ["Werewolf", "Seer", "Troublemaker"],
        ["Drunk", "Villager", "Insomniac"],
    ),
    (
        "Seer",
        ["Werewolf", "Troublemaker", "Villager"],
        ["Werewolf", "Drunk", "Insomniac"],
    ),
    (
        "Drunk",
        ["Werewolf", "Seer", "Villager"],
        ["Werewolf", "Troublemaker", "Insomniac"],
    ),
]


async def evening(w, h, text, tag):
    seeded = Seeded(7, False)
    bots = pf.Bots(api, seeded)
    names = script.TABLES["four"].bots(True)
    for n in names:
        await bots.guest(n)
    seen, me = {}, {}
    t = pf.Table(bots, api, seen, me, {}, seeded.forced, names)
    code = await t.new_table()
    P = await (Chrome if CH else Phone)().start(w, h, text, tag)
    try:
        await P.open(f"/join/{code}")
        await asyncio.sleep(3)
        await P.shot("name-page")
        print("page", await P.js("return [innerWidth,innerHeight,!!window.mvNamePage]"))
        await P.type(NAME)
        await asyncio.sleep(0.5)
        await P.shot("name-typed")
        r = await P.js(
            "const r=document.querySelector('#mv-name button')?.getBoundingClientRect();return r?[r.x+r.width/2,r.y+r.height/2]:null"
        )
        print("join at", r)
        await P.js("document.querySelector('#mv-name form')?.requestSubmit()")
        await asyncio.sleep(10)
        await P.semantics()
        await asyncio.sleep(1)
        await P.find(script.say("CommonCopy.leave"))
        await P.shot("table")
        for n in names[1:]:
            await t.join(n)
        await t.host_settings(
            {"deck": "custom", "roles": script.TABLES["four"].deck, **script.LENGTHS}
        )
        await asyncio.sleep(2)
        await P.shot("table-full")
        lob = (await bots.call("GET", f"/lobbies/{code}/", script.HOST_BOT)).json()
        me["id"] = next(
            int(m)
            for m in re.findall(
                rf'"(?:id|user_id|player_id)": (\d+)[^{{}}]*"display_name": "{NAME}"',
                json.dumps(lob),
            )
        )
        for g, (mine, theirs, centre) in enumerate(GAMES, 1):
            t.force(mine, dict(zip(names, theirs, strict=False)), centre)
            await t.host_start()
            await t.all_open()
            k = f"g{g}{mine}-"
            await P.find(
                script.starts(
                    "SpokenCopy.hidden", target=script.say("CardCopy.headline")
                )
            )
            await asyncio.sleep(1)
            await P.shot(k + "04")
            await P.tap(
                script.starts(
                    "SpokenCopy.hidden", target=script.say("CardCopy.headline")
                ),
                3500,
                k + "04-held",
            )
            await P.tap(script.starts("CardCopy.ready"))
            await t.all_ready(look=True)
            await asyncio.sleep(4)
            await P.shot(k + "night")
            print([n["t"] for n in await P.nodes()])
            for step, control, _ in script.turns().get(mine, []):
                await P.tap(control)
                await asyncio.sleep(1.2)
                await P.shot(k + "night-" + re.sub(r"\W+", "_", step))
            if mine == "Werewolf":
                await P.tap("^" + script.say("TalkCopy.myNight") + "$")
                await asyncio.sleep(1)
                await P.shot(k + "with-you")
            nt = t.night()
            for i in range(4):
                await asyncio.sleep(1.2)
                await P.shot(k + f"dawn{i}")
            await nt
            await asyncio.sleep(3)
            await P.shot(k + "talk")
            print([n["t"] for n in await P.nodes()])
            await P.tap(script.starts("TalkCopy.readyToVote"), most=40)
            await asyncio.sleep(1.5)
            await P.shot("ready-in")
            print("READY IN", [n["t"] for n in await P.nodes()][-6:])
            await P.tap(
                script.starts("TalkCopy.readyToVote").replace(
                    "Ready\\ to\\ vote", "(Ready|Take)"
                ),
                most=4,
            )
            await asyncio.sleep(1.5)
            await P.shot("ready-out")
            print("READY OUT", [n["t"] for n in await P.nodes()][-6:])
            await P.tap(script.starts("TalkCopy.readyToVote"), most=6)
            await asyncio.sleep(1)
            await t.all_ready("discussion")
            await asyncio.sleep(3)
            await P.shot(k + "vote")
            await P.tap("^Bea")
            await asyncio.sleep(1)
            await P.shot(k + "vote-picked")
            await P.tap(script.starts("VoteCopy.voteFor"))
            await t.all_lock()
            await asyncio.sleep(9)
            await P.shot(k + "end")
            await t.host_play_again()
            await asyncio.sleep(3)
            await P.shot(k + "again")
        print("EVENING DONE", tag)
    except (LookupError, RuntimeError, AssertionError, ValueError, OSError) as e:
        print("STOPPED", tag, repr(e)[:900])
        await P.shot("STOPPED")
    finally:
        await P.close()


async def main():
    for s in A.sizes.split():
        w, h, text = map(int, s.split("x"))
        await evening(w, h, text, f"{'ch' if CH else 'wk'}{w}x{h}t{text}")


try:
    asyncio.run(main())
finally:
    drv and drv.terminate()
