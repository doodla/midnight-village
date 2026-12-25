"""The settings sheet by hand in WebKitGTK or Chromium (made for #625)."""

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
    """The phone hosts: set-up by quick taps, a game, and the next one."""
    seeded = Seeded(9, False)
    bots = pf.Bots(api, seeded)
    names = script.TABLES["four"].bots()
    for n in names:
        await bots.guest(n)
    seen, me, tokens = {}, {}, {}
    t = pf.Table(bots, api, seen, me, tokens, seeded.forced, names)
    P = await (Chrome if CH else Phone)().start(w, h, text, tag)
    if CH:
        await seeded.watch(P.p)
        pf.watched(P.p, me, seen, tokens)

    async def learn():
        """Safari's engine: the table's code and the phone's token, from the page itself."""
        if CH:
            return
        tok = [(await P.js("return window.__tok||''")).replace("Bearer ", "")]
        for k in tok:
            r = await bots.c.get(
                api + "/me/table/", headers={"Authorization": "Bearer " + k}
            )
            if r.status_code == 200:
                tokens["h"] = "Bearer " + k
                got = json.dumps(r.json())
                print("ME", got[:300])
                m = re.search(r'"lobby_code": "([A-Z0-9]{6})"', got)
                seen["code"] = m and m.group(1)
                return
        raise RuntimeError(f"no token of {len(tok)} opens /me/table/")

    async def deck():
        return (await bots.call("GET", f"/lobbies/{seen['code']}/", names[0])).json()

    async def quick(rxs, gap=0.12):
        bs = [await P.find(r, 6) for r in rxs]
        if not CH:
            acts = []
            for b in bs:
                acts += [
                    {
                        "type": "pointerMove",
                        "x": int(b["x"] + b["w"] / 2),
                        "y": int(b["y"] + b["h"] / 2),
                        "duration": 0,
                    },
                    {"type": "pointerDown", "button": 0},
                    {"type": "pause", "duration": 40},
                    {"type": "pointerUp", "button": 0},
                    {"type": "pause", "duration": int(gap * 1000)},
                ]
            P.c(
                "POST",
                "/actions",
                {
                    "actions": [
                        {
                            "type": "pointer",
                            "id": "m",
                            "parameters": {"pointerType": "mouse"},
                            "actions": acts,
                        }
                    ]
                },
            )
            return
        for b in bs:
            p = {"x": b["x"] + b["w"] / 2, "y": b["y"] + b["h"] / 2}
            await P.cdp.send(
                "Input.dispatchTouchEvent", {"type": "touchStart", "touchPoints": [p]}
            )
            await asyncio.sleep(0.04)
            await P.cdp.send(
                "Input.dispatchTouchEvent", {"type": "touchEnd", "touchPoints": []}
            )
            await asyncio.sleep(gap)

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
    ways = iter(["close", "beside", "cog"] * 9)

    async def boxes():
        return [n for n in await P.nodes() if n["w"] < P.w * 0.98 or n["h"] < P.h * 0.5]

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
                                {"type": "pause", "duration": 60},
                                {"type": "pointerUp", "button": 0},
                            ],
                        }
                    ]
                },
            )

    async def cog(stage, turn=()):
        before = await boxes()
        c = [n for n in before if n["t"] == "Settings"]
        if not c:
            print("COG", stage, "NOT THERE", [n["t"] for n in before])
            await P.shot(stage + "-nocog")
            return
        c = c[0]
        print(
            "COG",
            stage,
            [round(c[k]) for k in "xywh"],
            "over",
            [
                (n["t"][:40], [round(n[k]) for k in "xywh"])
                for n in before
                if n is not c
                and n["role"]
                and min(n["x"] + n["w"], c["x"] + c["w"]) - max(n["x"], c["x"]) > 1
                and min(n["y"] + n["h"], c["y"] + c["h"]) - max(n["y"], c["y"]) > 1
                and n["h"] < P.h * 0.5
            ],
        )
        await press(c["x"] + c["w"] / 2, c["y"] + c["h"] / 2)
        await asyncio.sleep(1.2)
        await P.shot(stage + "-open")
        opened = await P.nodes()
        print("  open", [(n["t"], n["role"]) for n in opened])
        for t in turn:
            if any(n["t"].startswith(t) for n in opened):
                await P.tap("^" + t)
                await asyncio.sleep(0.8)
        if turn:
            await P.shot(stage + "-turned")
            print(
                "  turned",
                [(n["t"], n["role"]) for n in await P.nodes()],
                "KEPT",
                await P.js(
                    "return JSON.stringify(Object.entries(localStorage).filter(e=>/sound|vibr|move|motion|sett/i.test(e[0])))"
                ),
            )
        way = next(ways)
        if way == "close":
            await P.tap("^Close$")
        elif way == "beside":
            await press(P.w / 2, P.h * 0.3)
        else:
            await press(c["x"] + c["w"] / 2, c["y"] + c["h"] / 2)
        await asyncio.sleep(1.2)
        after = await boxes()

        def clock(t):
            return re.sub(r"\d+(:\d+)?( s)?|\d+ (minutes?|seconds?)", "#", t)

        lost = [
            n["t"]
            for n in before
            if clock(n["t"]) not in {clock(m["t"]) for m in after}
        ]
        new = [
            n["t"]
            for n in after
            if clock(n["t"]) not in {clock(m["t"]) for m in before}
        ]
        print(
            "  closed by",
            way,
            "SAME" if not lost and not new else f"DIFFERENT lost {lost} new {new}",
        )
        await P.shot(stage + "-closed")

    try:
        if CH:
            await P.p.add_init_script(HEAR)
        await P.open("/")
        if not CH:
            await P.js(HEAR)
        if not CH:
            await P.js(
                "const o=XMLHttpRequest.prototype.setRequestHeader;XMLHttpRequest.prototype.setRequestHeader=function(k,v){if(/^authorization$/i.test(k))window.__tok=v;return o.call(this,k,v)};const f=window.fetch;window.fetch=function(u,i){try{const h=new Headers((i&&i.headers)||(u&&u.headers));const a=h.get('authorization');if(a)window.__tok=a}catch(e){}return f.apply(this,arguments)}"
            )
        await asyncio.sleep(8)
        await P.shot("first")
        await P.type("Rosalind Fairweather") if not CH else None
        await asyncio.sleep(0.8)
        await P.semantics()
        await asyncio.sleep(1.5)
        if CH:
            await P.tap(script.starts("JoinCopy.nameHint"))
            await asyncio.sleep(1)
            await P.type("Rosalind Fairweather")
            await asyncio.sleep(0.5)
        await P.shot("first-typed")
        await cog("first", ["Less movement"])
        print([n["t"] for n in await P.nodes()])
        await P.tap("^" + script.say("JoinCopy.startTable") + "$")
        await asyncio.sleep(3)
        await P.shot("table-alone")
        await learn()
        if os.environ.get("SOUND") == "table":
            T0 = time.time()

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

            await hear("table, as it stands", 3)
            c = await P.find("^Settings$", 40)
            await press(c["x"] + c["w"] / 2, c["y"] + c["h"] / 2)
            await asyncio.sleep(1)
            await hear("sheet open", 2)
            await P.tap("^Sound")
            await hear("tapped off, at once", 0.5)
            await hear("off", 3)
            await P.tap("^Sound")
            await hear("tapped on, at once", 0.8)
            await hear("on", 3)
            for _ in range(5):
                await P.tap("^Sound")
                await asyncio.sleep(0.12)
            await asyncio.sleep(1)
            await hear("after five quick taps", 3)
            await P.tap("^Close$")
            await asyncio.sleep(1)
            print("DONE", tag)
            return
        for n in names:
            await t.join(n)
        await asyncio.sleep(2)
        await P.shot("table-four")
        await cog("table", ["Sound", "Vibration", "Less movement"])
        print([n["t"] for n in await P.nodes()])
        if not CH:
            me["id"] = next(
                int(m)
                for m in re.findall(
                    r'"(?:id|user_id|player_id)": (\d+)[^{}]*"display_name": "Rosalind Fairweather"',
                    json.dumps(await deck()),
                )
            )
        if text > 100:
            for _ in range(6):
                await P.p.mouse.move(w / 2, h * 0.4)
                await P.p.mouse.wheel(0, 200)
                await asyncio.sleep(0.3)
            await P.shot("table-scrolled")
        b = await P.find(script.starts("TableCopy.editDeck") + "\\s")
        x, y = b["x"] + b["w"] * 0.92, b["y"] + b["h"] * 0.15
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
                                {"type": "pause", "duration": 60},
                                {"type": "pointerUp", "button": 0},
                            ],
                        }
                    ]
                },
            )
        await asyncio.sleep(2)
        await P.shot("setup")
        await cog("setup")
        print("SETUP", [n["t"] for n in await P.nodes()])
        await P.tap(script.starts("DeckCopy.done"))
        await asyncio.sleep(2)
        await P.shot("table-done")
        await t.settings(
            {
                "deck": "custom",
                "roles": script.TABLES["four"].deck,
                **script.LENGTHS,
                **({"discussion_seconds": 60} if os.environ.get("SOUND") else {}),
            }
        )
        await asyncio.sleep(2)
        t.force(
            "Seer",
            dict(zip(names, ["Werewolf", "Troublemaker", "Drunk"], strict=False)),
            ["Werewolf", "Villager", "Insomniac"],
        )
        await P.tap(script.starts("TableCopy.start"))
        await P.find(
            script.starts("SpokenCopy.hidden", target=script.say("CardCopy.headline"))
        )
        if not CH:
            got = json.dumps((await bots.call("GET", "/me/table/", names[0])).json())
            print("TABLE", got[:300])
            m = re.search(r'"game_id": "?([\w-]+)', got)
            assert m, "the table has no game"
            seen["game"] = m.group(1)
        await t.all_open()
        await asyncio.sleep(1)
        await P.shot("04")
        await cog("04", ["Sound"])
        await P.tap(
            script.starts("SpokenCopy.hidden", target=script.say("CardCopy.headline")),
            3500,
            "04-held",
        )
        await P.tap(script.starts("CardCopy.ready"))
        await t.all_ready(look=True)
        await asyncio.sleep(4)
        await P.shot("night")
        await cog("night")
        role = "Seer"
        for _step, control, _ in script.turns().get(role, []):
            try:
                await P.tap(control, most=25 if CH else 3)
                await asyncio.sleep(1.2)
            except LookupError:
                if CH:
                    raise
                break
        await P.shot("night-seen")
        await t.night()
        await asyncio.sleep(3)
        await P.shot("night-over")
        if os.environ.get("SOUND"):
            while (await bots.me(seen["game"], names[0])).get("phase") == "night":
                await asyncio.sleep(0.3)
            T0 = time.time()
            await asyncio.sleep(4)
            c = await P.find("^Settings$", 40)
            await press(c["x"] + c["w"] / 2, c["y"] + c["h"] / 2)
            await asyncio.sleep(1)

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
            await P.shot("talk-last")
            raise LookupError("the sound part is done")
        try:
            await P.tap("^" + script.say("RoleSheetCopy.close") + "$", most=4)
        except LookupError:
            pass
        await asyncio.sleep(5)
        await P.shot("talk")
        await cog("talk", ["Sound"])
        await cog("talk2", ["Sound"])
        await P.tap(script.starts("TalkCopy.readyToVote"), most=40)
        await t.all_ready("discussion")
        await asyncio.sleep(3)
        await P.shot("vote")
        await P.tap("^Bea")
        await asyncio.sleep(0.8)
        await P.shot("vote-picked")
        await cog("vote")
        await P.tap(script.starts("VoteCopy.voteFor"))
        await t.all_lock()
        await asyncio.sleep(9)
        await P.shot("end")
        await cog("end")
        print("END", [n["t"] for n in await P.nodes()])
        await P.tap("^Play again")
        await asyncio.sleep(3)
        await P.shot("again")
        print("HOST DONE", tag)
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
