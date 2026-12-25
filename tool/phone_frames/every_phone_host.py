"""A host evening in WebKitGTK or Chromium, with a name changed at the table."""

import asyncio
import json
import re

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

    try:
        await P.open("/")
        if not CH:
            await P.js(
                "if(window.__hooked)return;window.__hooked=1;const o=XMLHttpRequest.prototype.setRequestHeader;XMLHttpRequest.prototype.setRequestHeader=function(k,v){if(/^authorization$/i.test(k))window.__tok=v;return o.call(this,k,v)};const f=window.fetch;window.fetch=function(u,i){try{const h=new Headers((i&&i.headers)||(u&&u.headers));const a=h.get('authorization');if(a)window.__tok=a}catch(e){}return f.apply(this,arguments)}"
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
        print([n["t"] for n in await P.nodes()])
        if not CH:
            await P.js(
                "if(window.__hooked)return;window.__hooked=1;const o=XMLHttpRequest.prototype.setRequestHeader;XMLHttpRequest.prototype.setRequestHeader=function(k,v){if(/^authorization$/i.test(k))window.__tok=v;return o.call(this,k,v)};const f=window.fetch;window.fetch=function(u,i){try{const h=new Headers((i&&i.headers)||(u&&u.headers));const a=h.get('authorization');if(a)window.__tok=a}catch(e){}return f.apply(this,arguments)}"
            )
        await P.tap("^" + script.say("JoinCopy.startTable") + "$")
        await asyncio.sleep(3)
        await P.shot("table-alone")
        await learn()
        for n in names:
            await t.join(n)
        await asyncio.sleep(2)
        await P.shot("table-four")
        print([n["t"] for n in await P.nodes()])
        if not CH:
            me["id"] = next(
                int(m)
                for m in re.findall(
                    r'"(?:id|user_id|player_id)": (\d+)[^{}]*"display_name": "Rosalind Fairweather"',
                    json.dumps(await deck()),
                )
            )
        try:
            names_now = [n for n in await P.nodes() if "Rosalind" in n["t"]]
            print("OWN SIGN", names_now)
            await P.tap("Rosalind", most=6)
            await asyncio.sleep(1.5)
            await P.shot("rename-open")
            print("RENAME", await P.nodes())
            [
                await P.p.keyboard.press("Backspace") for _ in range(6)
            ] if CH else await P.type(chr(0xE003) * 6)
            await P.type("ax")
            await asyncio.sleep(0.6)
            await P.shot("rename-typed")
            await P.tap(script.starts("DeckCopy.done"))
            await asyncio.sleep(2.5)
            await P.shot("rename-done")
            print("RENAMED", [n["t"] for n in await P.nodes()][:12])
            print(
                "ON SERVER",
                re.findall(r'"display_name": "([^"]+)"', json.dumps(await deck())),
            )
        except (LookupError, RuntimeError, AssertionError, ValueError, OSError) as e:
            print("RENAME STOPPED", repr(e)[:600])
            await P.shot("rename-stopped")
        b = await P.find("^Edit\\n")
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
        print("SETUP", [n["t"] for n in await P.nodes()])
        await quick(["^Minion$"])
        await asyncio.sleep(1.5)
        await quick([script.starts("SpokenCopy.takeOut", role="Minion")])
        await asyncio.sleep(1.5)
        await quick(["^Minion$", "^Mason$"])
        await asyncio.sleep(0.15)
        await P.shot("setup-at-once")
        await asyncio.sleep(2)
        await P.shot("setup-after")
        print("AFTER", [n["t"] for n in await P.nodes()])
        print("SERVER", json.dumps(await deck())[:1500])
        await quick(
            [
                script.starts("SpokenCopy.takeOut", role="Minion"),
                script.starts("SpokenCopy.takeOut", role="Mason"),
            ]
        )
        await asyncio.sleep(2)
        await P.shot("setup-back")
        print("BACK", [n["t"] for n in await P.nodes()])
        await P.tap(script.starts("DeckCopy.done"))
        await asyncio.sleep(2)
        await P.shot("table-done")
        await t.settings(
            {"deck": "custom", "roles": script.TABLES["four"].deck, **script.LENGTHS}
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
        await P.tap(
            script.starts("SpokenCopy.hidden", target=script.say("CardCopy.headline")),
            3500,
            "04-held",
        )
        await P.tap(script.starts("CardCopy.ready"))
        await t.all_ready(look=True)
        await asyncio.sleep(4)
        await P.shot("night")
        texts = [n["t"] for n in await P.nodes()]
        role = "Seer" if CH or "2 center cards" in texts else None
        print("NIGHT AS", role)
        if not CH and not role:
            for who in ("^Bea$", "^Cal$", "^Left$", "^Middle$"):
                now = [n["t"] for n in await P.nodes()]
                if any(re.match("(See|Swap|Look|Copy|Who)", x) for x in now):
                    break
                try:
                    await P.tap(who, most=3)
                except LookupError:
                    break
                await asyncio.sleep(1)
            print("PICKED", [n["t"] for n in await P.nodes()])
            try:
                await P.tap("^(See|Swap|Look|Copy|Who)", most=3)
                await asyncio.sleep(1.5)
            except LookupError:
                print("NOTHING TO PRESS")
        for _step, control, _ in script.turns().get(role, []):
            await P.tap(control)
            await asyncio.sleep(1.2)
        await P.shot("night-seen")
        await t.night()
        await asyncio.sleep(3)
        await P.shot("night-over")
        try:
            await P.tap("^" + script.say("RoleSheetCopy.close") + "$", most=4)
        except LookupError:
            pass
        await asyncio.sleep(5)
        await P.shot("talk")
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
        await P.shot("vote")
        await P.tap("^Bea")
        await P.tap(script.starts("VoteCopy.voteFor"))
        await t.all_lock()
        await asyncio.sleep(9)
        await P.shot("end")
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
