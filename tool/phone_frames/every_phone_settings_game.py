"""The settings sheet inside a game, in WebKitGTK or Chromium (made for #625)."""

import asyncio
import json
import os
import re
import time

import phone_frames as pf
import script
from every_phone_base import CH, A, Chrome, Phone, api, drv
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
    """The phone is a guest: the settings open while the table moves on."""
    tag = "g-" + tag
    seeded = Seeded(9, False)
    bots = pf.Bots(api, seeded)
    names = [
        script.HOST_BOT,
        *[n for n in script.TABLES["four"].bots() if n != script.HOST_BOT][:2],
    ]
    for n in names:
        await bots.guest(n)
    seen, me, tokens = {}, {}, {}
    t = pf.Table(bots, api, seen, me, tokens, seeded.forced, names)
    P = await (Chrome if CH else Phone)().start(w, h, text, tag)

    async def press(x, y):
        if CH:
            await P.p.touchscreen.tap(x, y)
        else:
            P.c(
                "POST",
                "/actions",
                {
                    "actions": [
                        {
                            "type": "pointer",
                            "id": "m",
                            "parameters": {"pointerType": "mouse"},
                            "actions": [
                                {
                                    "type": "pointerMove",
                                    "x": int(x),
                                    "y": int(y),
                                    "duration": 0,
                                },
                                {"type": "pointerDown", "button": 0},
                                {"type": "pause", "duration": 50},
                                {"type": "pointerUp", "button": 0},
                            ],
                        }
                    ]
                },
            )

    async def words():
        return [n["t"] for n in await P.nodes()]

    async def cog(times=1, gap=0.1):
        c = await P.find("^Settings$")
        c = next(
            (n for n in await P.nodes() if n["t"] == "Settings" and n["w"] < 120), c
        )
        x, y = c["x"] + c["w"] / 2, c["y"] + c["h"] / 2
        for _ in range(times):
            await press(x, y)
            await asyncio.sleep(gap)
        await asyncio.sleep(1.2)
        return x, y

    async def sheet():
        return "Less movement" in " ".join(await words())

    async def loud(sec=2.0):
        """The loudest the page's sound was in these seconds (what goes to the speaker)."""
        top, end = 0, time.time() + sec
        while time.time() < end:
            top = max(
                top,
                await P.js(
                    "let m=0;for(const a of window.__an||[]){const d=new Float32Array(a.fftSize);a.getFloatTimeDomainData(d);for(const v of d)m=Math.max(m,Math.abs(v))}return m"
                ),
            )
            await asyncio.sleep(0.04)
        return round(top, 4)

    HEAR = "window.__an=[];window.__cx=[];for(const k of ['AudioContext','webkitAudioContext'])if(window[k]){const C=window[k];window[k]=class extends C{constructor(...a){super(...a);window.__cx.push(this)}}};const o=AudioNode.prototype.connect;AudioNode.prototype.connect=function(d,...r){if(d instanceof AudioDestinationNode&&!(this instanceof AnalyserNode)){const a=this.context.createAnalyser();a.fftSize=2048;o.call(this,a);window.__an.push(a)}return o.call(this,d,...r)}"

    async def step(name, wait_for=None):
        await P.shot(name)
        print(tag, name, "sheet", await sheet(), (await words())[:14])

    try:
        code = await t.new_table()
        for n in names[1:]:
            await t.join(n)
        if CH:
            await P.p.add_init_script(HEAR)
        await P.open("/join/" + code)
        if not CH:
            await P.js(HEAR)
        await asyncio.sleep(8)
        await P.semantics()
        await asyncio.sleep(1.5)
        await P.tap(script.starts("JoinCopy.nameHint"))
        await asyncio.sleep(1)
        await P.type("Rosalind Fairweather")
        await asyncio.sleep(0.5)
        await P.tap("^" + script.say("JoinCopy.join") + "$")
        await asyncio.sleep(3)
        await step("lobby")
        lob = (await bots.call("GET", f"/lobbies/{code}/", names[0])).json()
        me["id"] = next(
            int(m)
            for m in re.findall(
                r'"(?:id|user_id|player_id)": (\d+)[^{}]*"display_name": "Rosalind Fairweather"',
                json.dumps(lob),
            )
        )
        await cog(2, 0.08)
        await step("lobby-cog-twice")
        if await sheet():
            await P.tap("^Close$")
            await asyncio.sleep(1)
        await cog()
        before = await P.js("return [location.pathname, history.length]")
        if CH:
            await P.p.go_back(wait_until="commit")
        else:
            await P.js("history.back()")
        await asyncio.sleep(2)
        print(
            tag,
            "BACK",
            before,
            await P.js("return [location.pathname, history.length]"),
        )
        await step("lobby-after-back")
        if await sheet():
            await P.tap("^Close$")
            await asyncio.sleep(1)
        await t.host_settings(
            {
                "deck": "custom",
                "roles": script.TABLES["four"].deck,
                **script.LENGTHS,
                "card_look_seconds": int(os.environ.get("LOOK", "30")),
                "night_wave_seconds": 20,
                "discussion_seconds": 60,
                "voting_seconds": 60,
            }
        )
        t.force(
            "Villager",
            dict(zip(names, ["Werewolf", "Troublemaker", "Drunk"], strict=False)),
            ["Werewolf", "Seer", "Insomniac"],
        )
        await cog()
        await step("lobby-open")
        await t.host_start()
        await asyncio.sleep(5)
        await step("start-under-sheet")
        await P.tap("^Close$")
        await asyncio.sleep(1.5)
        await step("04-after-close")
        await t.all_open()
        await asyncio.sleep(1)
        own = script.starts("SpokenCopy.hidden", target=script.say("CardCopy.headline"))
        await P.tap(own, 3000, "04-held")
        await asyncio.sleep(1)
        await cog()
        await step("04-open")
        await t.all_ready(look=True)
        for _ in range(80):
            if (await bots.me(seen["game"], names[0])).get("phase") == "night":
                break
            await asyncio.sleep(0.5)
        await asyncio.sleep(5)
        await step("night-under-sheet")
        going = t.night()
        await P.tap("^Close$")
        await asyncio.sleep(1.5)
        await step("night-after-close")
        await cog()
        await step("night-open")
        for _ in range(140):
            m = await bots.me(seen["game"], names[0])
            if m.get("phase") == "discussion":
                break
            await asyncio.sleep(0.5)
        T0 = time.time()
        await asyncio.sleep(3)
        await step("dawn-under-sheet")

        async def on():
            return await P.js(
                "const e=[...document.querySelectorAll('[role=switch]')].find(e=>/^Sound/.test(e.getAttribute('aria-label')||e.textContent));return e&&e.getAttribute('aria-checked')"
            )

        async def turn(to):
            if await on() != to:
                await P.tap("^Sound")
                await asyncio.sleep(0.3)
            return await on()

        async def hear(what, sec):
            print(
                tag,
                "SOUND",
                what,
                "switch",
                await on(),
                "loudest",
                await loud(sec),
                "at",
                round(time.time() - T0, 1),
                await P.js(
                    "return [(window.__an||[]).length, (window.__cx||[]).map(c=>c.state)]"
                ),
                flush=True,
            )

        await hear("as it stands", 1.5)
        await turn("true")
        await hear("on, in the talk", 4)
        await asyncio.sleep(max(0, 60 - 14 - (time.time() - T0)))
        await hear("on, last seconds", 3)
        await turn("false")
        await hear("off", 2.2)
        await turn("true")
        await hear("on again", 3)
        await step("talk-last")
        for _ in range(80):
            if (await bots.me(seen["game"], names[0])).get("phase") == "voting":
                break
            await asyncio.sleep(0.5)
        await asyncio.sleep(5)
        await step("vote-under-sheet")
        print(tag, "SOUND at the vote", await loud(1.5))
        await P.tap("^Close$")
        await asyncio.sleep(1.5)
        await step("vote-after-close")
        await cog()
        await t.all_lock()
        await P.tap("^Close$")
        await asyncio.sleep(1)
        await P.tap("^" + names[0])
        await asyncio.sleep(0.6)
        await P.tap(script.starts("VoteCopy.voteFor"))
        await cog()
        await asyncio.sleep(9)
        await step("end-under-sheet")
        await P.tap("^Close$")
        await asyncio.sleep(1.5)
        await step("end")
        print("GUEST DONE", tag)
        going.cancel()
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
