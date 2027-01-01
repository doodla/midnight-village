"""Quick taps and real holds on every part that has a hold, judged by pictures and the server.

One phone, no screen reader: the speaking tab only says where things are, then leaves. Three
friends play through the server. Each touch carries the finger's own times. Three conditions:
quiet; `move`, a friend comes, goes or is ready around the touch; `busy`, the page's thread is
held for 100 to 500 ms from 0 to 200 ms after the landing, as a long frame does.
Start serve.sh with PLAYTEST_H2=8014, then
usage: PLAYTEST_TOOL=quick_taps tool/playtest/run.sh --tag x [--js] [--cpu 4] [--dpr 2.625]
On main before #693 the fault shows with `--js --dpr 2.625 --only role` and `--js --only night`.
"Your card" and My night stay up after any touch under 300 ms: a wrong guess is not seen there.
"""

import argparse
import asyncio
import base64
import io
import json
import os
import random
import statistics as st
import time

import httpx
import play
from PIL import Image, ImageChops
from playwright.async_api import async_playwright
from seats import Fault

SPELL = """window.__spell = null; window.__got = [];
addEventListener('pointerdown', e => { window.__got.push(['down', e.timeStamp, performance.now()]);
  const s = window.__spell; if (!s) return; window.__spell = null;
  setTimeout(() => { const end = performance.now() + s[1]; while (performance.now() < end) {} }, s[0]); }, true);
addEventListener('pointerup', e => window.__got.push(['up', e.timeStamp, performance.now()]), true);"""
LENGTHS = {
    "card_look_seconds": 120,
    "night_wave_seconds": 3600,
    "night_min_window_seconds": 6,
    "night_doppelganger_window_seconds": 0,
    "discussion_seconds": 3600,
    "voting_seconds": 120,
    "disconnect_grace_seconds": 0,
}
DECK = {
    "Werewolf": 2,
    "Seer": 1,
    "Drunk": 1,
    "Villager": 1,
    "Troublemaker": 1,
    "Insomniac": 1,
}


def far(a, b):
    d = ImageChops.difference(a, b).convert("L").point(lambda v: 255 if v > 40 else 0)
    return d.histogram()[255] / (a.width * a.height)


class Enough(Exception):
    """The one part asked for has been played."""


class Bench:
    def __init__(self, a, p):
        self.a, self.p, self.rng, self.rows, self.c = (
            a,
            p,
            random.Random(a.seed),
            [],
            httpx.AsyncClient(timeout=20, trust_env=False),
        )

    async def call(self, how, path, who, body=None, ok=True):
        r = await self.c.request(
            how,
            self.a.api + "/api" + path,
            headers={"Authorization": who},
            json=body if how != "GET" else None,
        )
        if ok and r.status_code >= 400:
            raise Fault(f"BENCH {how} {path}: {r.status_code} {r.text[:200]}")
        return r.json() if r.content else {}

    async def friend(self, name):
        r = (
            await self.c.post(
                self.a.api + "/api/auth/guest/", json={"display_name": name}
            )
        ).json()
        return {"name": name, "id": r["user"]["id"], "auth": "Bearer " + r["access"]}

    async def quiet_tab(self):
        """The phone as its player has it: a tab that never speaks."""
        self.page = await self.p.ctx.new_page()
        if self.a.js:
            await self.page.route("**/main.dart.mjs", lambda r: r.abort())
        self.engine = []
        self.page.on(
            "request",
            lambda r: (
                self.engine.append(r.url.rsplit("/", 1)[1])
                if "main.dart." in r.url
                else None
            ),
        )
        await self.page.add_init_script(SPELL)
        self.cdp = await self.p.ctx.new_cdp_session(self.page)
        await self.cdp.send("Emulation.setCPUThrottlingRate", {"rate": self.a.cpu})
        self.cdp.on("Page.screencastFrame", self.frame)
        self.film = []
        await self.page.goto(self.p.app, wait_until="commit")

    def frame(self, f):
        self.ack = asyncio.ensure_future(
            self.cdp.send("Page.screencastFrameAck", {"sessionId": f["sessionId"]})
        )
        self.film.append((f["metadata"]["timestamp"], f["data"]))

    async def look(self):
        return Image.open(io.BytesIO(await self.page.screenshot())).convert("RGB")

    async def still(self, most=25):
        """The screen once two pictures 0.4 s apart are the same but for a clock."""
        a, end = await self.look(), time.time() + most
        while time.time() < end:
            await asyncio.sleep(0.4)
            b = await self.look()
            if far(a, b) < 0.003:
                return b
            a = b
        return a

    async def touch(self, x, y, ms):
        pt = [{"x": x, "y": y, "radiusX": 6, "radiusY": 6, "force": 1}]
        down = time.time()
        await self.cdp.send(
            "Input.dispatchTouchEvent",
            {"type": "touchStart", "touchPoints": pt, "timestamp": down},
        )
        await asyncio.sleep(max(0, down + ms / 1000 - time.time()))
        await self.cdp.send(
            "Input.dispatchTouchEvent",
            {"type": "touchEnd", "touchPoints": [], "timestamp": down + ms / 1000},
        )
        return down

    async def one(self, part, x, y, ms, how, big, move=None):
        """A touch and all that showed: big change seen when, gone when, and what is left at the end."""
        rest = await self.still()
        small = rest.resize((206, 458))
        self.film = []
        await self.page.evaluate(
            "w => { window.__got = []; window.__spell = w; }",
            [self.rng.randint(0, 200), self.rng.randint(100, 500)]
            if how == "busy"
            else None,
        )
        await self.cdp.send(
            "Page.startScreencast",
            {"format": "jpeg", "quality": 60, "maxWidth": 206, "maxHeight": 458},
        )
        mover = None
        if how == "move" and move:
            lead = self.rng.uniform(-0.1, 0.25)

            async def go():
                await asyncio.sleep(max(0, lead))
                await move()

            mover = asyncio.ensure_future(go())
            if lead < 0:
                await asyncio.sleep(-lead)
        down = await self.touch(x, y, ms)
        lift = down + ms / 1000
        await asyncio.sleep(1.2 if self.a.cpu == 1 else 2.5)
        if mover:
            await mover
        end = await self.still()
        await self.cdp.send("Page.stopScreencast")
        pics = [
            (
                at,
                far(
                    small,
                    Image.open(io.BytesIO(base64.b64decode(d)))
                    .convert("RGB")
                    .resize((206, 458)),
                ),
            )
            for at, d in self.film
            if at > down
        ]
        full = max([f for _, f in pics] or [0])
        ups = [at for at, f in pics if f >= max(big, full / 2)]
        left = far(rest, end)
        shut = next(
            (at for at, f in pics if ups and at > ups[-1] and f < max(big, full / 2)),
            None,
        )
        got = await self.page.evaluate("__got")
        d = [g for g in got if g[0] == "down"]
        u = [g for g in got if g[0] == "up"]
        row = {
            "part": part,
            "ms": ms,
            "how": how,
            "real": round(u[0][1] - d[0][1]) if d and u else None,
            "showed": bool(ups) or left >= big,
            "opened": round((ups[0] - down) * 1000) if ups else None,
            "shut": round((shut - lift) * 1000) if shut else None,
            "stays": left >= big,
            "left": round(left, 4),
            "late": round(u[0][2] - u[0][1]) if u else None,
            "most": round(max([f for _, f in pics] or [0]), 3),
        }
        self.rows.append(row)
        self.end = end
        return row


async def main():
    a = argparse.ArgumentParser()
    a.add_argument("--tag", required=True)
    a.add_argument("--js", action="store_true")
    a.add_argument("--cpu", type=float, default=1)
    a.add_argument("--seed", type=int, default=1)
    a.add_argument("--short", action="store_true")
    a.add_argument("--dpr", type=float, default=1)
    a.add_argument(
        "--only",
        default="",
        help="role: many taps on role cards, nothing else; night: on the own night card",
    )
    a.add_argument(
        "--plain",
        action="store_true",
        help="no isolation: the picture is drawn on the page's own thread",
    )
    a.add_argument("--most", type=int, default=0)
    a.add_argument("--holds", type=int, default=6, help="with --only night")
    a.add_argument("--chrome", default="")
    a = a.parse_args()
    a.api, a.app, a.h2 = "http://127.0.0.1:8011", "http://127.0.0.1:8012", 8014
    a.http1, a.width, a.height, a.calm, a.text = False, 411, 915, False, 1
    cpu, a.cpu = a.cpu, 1
    if a.plain:
        a.app = "http://127.0.0.1:8013"
    out = f"frontend/build/quick_taps/{a.tag}"
    os.makedirs(out, exist_ok=True)
    async with async_playwright() as pw:
        p = await play.phone(pw.chromium, "Host", a, out)
        a.cpu = cpu
        s = Bench(a, p)
        n = 1 if a.short else 2
        try:
            await p.open()
            await p.type_name()
            await p.tap("^Start a table$")
            await p.wait("^Scan to join", 60)
            code, host = p.code, p.token
            pals = [await s.friend(x) for x in ("Bea", "Cal", "Dan")]
            eve = await s.friend("Eve")
            for f in pals:
                await s.call("POST", f"/lobbies/{code}/join/", f["auth"], {})
            spots, real = [], p.touch

            async def noted(x, y, hold=0.06):
                spots.append((x, y))
                await real(x, y, hold)

            p.touch = noted
            await p.wait("^Dan$", 20)
            await asyncio.sleep(4)
            row = await p.wait("^Simple", 20)
            print("the deck's row", row, flush=True)
            await p.touch(a.width - 60, row["y"] + row["h"] / 2)
            await asyncio.sleep(2)  # the deck's own Edit, at its row's right end
            await p.wait("^Lower$", 15)
            edit = spots[-1]
            await asyncio.sleep(2)
            where = {}
            for role in (
                "Minion",
                "Troublemaker",
                "Tanner",
                "Hunter",
                "Insomniac",
                "Drunk",
                "Robber",
                "Seer",
            ):
                b = await p.says(f"^{role}$")
                if b and not b["off"] and b["y"] + b["h"] < 820:
                    where[role] = (b["x"] + b["w"] / 2, b["y"] + b["h"] / 2)
            low = await p.says("^Lower$")
            await p.page.screenshot(path=f"{out}/deck-speaking.png")
            print(
                "deck:",
                list(where),
                "players",
                low and (round(low["x"]), round(low["y"])),
                flush=True,
            )
            await p.page.goto("about:blank")
            await s.quiet_tab()
            await asyncio.sleep(8)
            await s.still()
            await s.touch(*edit, 60)
            await asyncio.sleep(3)
            (await s.still()).save(f"{out}/deck.png")

            async def deck():
                return (await s.call("GET", f"/lobbies/{code}/", host))["settings"][
                    "roles"
                ]

            base = {"Werewolf": 2, "Villager": 3}
            here = [False]

            async def comes():
                here[0] = not here[0]
                await s.call(
                    "POST",
                    f"/lobbies/{code}/{'join' if here[0] else 'leave'}/",
                    eve["auth"],
                    {},
                    ok=False,
                )

            jobs = [
                (ms, h)
                for ms in (80, 100, 120, 150)
                for h in ("quiet", "quiet", "move", "busy")
                for _ in range(n)
            ]
            jobs += [
                (ms, h)
                for ms in (500, 700)
                for h in ("quiet", "move", "busy")
                for _ in range(n)
            ]
            if a.only == "role":
                jobs = [
                    (ms, "quiet")
                    for ms in (80, 100, 120, 150)
                    for _ in range(a.most or 6)
                ] + [(500, "quiet")] * 4
            if a.only == "night":
                jobs = []
            s.rng.shuffle(jobs)
            for ms, h in jobs:
                role = s.rng.choice(list(where))
                await s.call(
                    "PATCH",
                    f"/lobbies/{code}/",
                    host,
                    {"settings": {"deck": "custom", "roles": base}},
                )
                await asyncio.sleep(0.5)
                r = await s.one("role card", *where[role], ms, h, 0.25, comes)
                r["role"] = role
                had = (await deck()).get(role, 0)
                r["added"] = had > 0
                bad = (ms < 300 and (r["showed"] or not r["added"])) or (
                    ms >= 300 and (not r["showed"] or r["added"])
                )
                if bad:
                    s.end.save(f"{out}/role-{len(s.rows)}-{ms}-{h}.png")
                    print("  WRONG", r, flush=True)
                if r["stays"]:
                    await s.touch(206, 30, 60)
                    await asyncio.sleep(1)
            if a.only == "role":
                raise Enough
            if low and not a.only:
                x, y = low["x"] - 4 * low["w"], low["y"] + low["h"] / 2
                for ms, h in [
                    (80, "quiet"),
                    (150, "quiet"),
                    (150, "busy"),
                    (100, "move"),
                    (700, "quiet"),
                    (80, "busy"),
                    (700, "busy"),
                    (150, "move"),
                    (700, "move"),
                    (700, "quiet"),
                ]:
                    r = await s.one("players label", x, y, ms, h, 0.02, comes)
                    if (ms >= 500) != r["showed"]:
                        s.end.save(f"{out}/label-{len(s.rows)}-{ms}-{h}.png")
                        print("  WRONG", r, flush=True)
            if here[0]:
                await comes()
            await s.page.goto("about:blank")
            await s.call(
                "PATCH",
                f"/lobbies/{code}/",
                host,
                {"settings": {"deck": "custom", "roles": DECK, **LENGTHS}},
            )
            force = {
                "player_roles": {
                    str(p.user): "Drunk",
                    **{
                        str(f["id"]): r
                        for f, r in zip(
                            pals, ["Werewolf", "Seer", "Villager"], strict=True
                        )
                    },
                },
                "center": ["Werewolf", "Troublemaker", "Insomniac"],
            }
            game = (
                await s.call(
                    "POST",
                    f"/onuw/lobbies/{code}/start/",
                    host,
                    {"debug": {"seed": 5, "forced_assignment": force}},
                )
            )["game_id"]
            for f in pals:
                await s.call("GET", f"/onuw/games/{game}/me/", f["auth"])

            async def me(who):
                return await s.call("GET", f"/onuw/games/{game}/me/", who)

            async def ready(who, yes):
                return await s.call(
                    "POST",
                    f"/onuw/games/{game}/ready/",
                    who,
                    {"ready": yes, "stage": (await me(who)).get("stage")},
                    ok=False,
                )

            await s.page.goto(p.app, wait_until="commit")

            async def place(words, most=60):
                await p.page.goto(p.app, wait_until="commit")
                await p.read_on()
                b = await p.wait(words, most, on=True)
                await p.page.screenshot(path=f"{out}/{words[1:5].strip()}-speaking.png")
                await p.page.goto("about:blank")
                await s.page.bring_to_front()
                return b["x"] + b["w"] / 2, b["y"] + b["h"] / 2

            xy = await place("^Your card, hidden")
            await asyncio.sleep(2)
            (await s.still()).save(f"{out}/card.png")
            left = list(pals[:2])

            async def one_ready():
                if left:
                    await ready(left.pop()["auth"], True)

            began = time.time()

            async def cards(part, xy, plan, big, move):
                for ms, h in plan:
                    if part == "your card" and time.time() - began > 85:
                        print("  the look's time was up", flush=True)
                        break
                    r = await s.one(part, *xy, ms, h, big, move)
                    # let go of within 300 ms it stays up (a tap); held longer it goes with the finger
                    if not r["showed"] or (ms >= 300 and r["stays"]):
                        s.end.save(f"{out}/{part[:4]}-{len(s.rows)}-{ms}-{h}.png")
                        print("  WRONG", r, flush=True)
                    if r["stays"]:
                        await s.touch(*xy, 60)
                        await asyncio.sleep(1)

            await cards(
                "your card",
                xy,
                []
                if a.only
                else [
                    (80, "quiet"),
                    (600, "quiet"),
                    (100, "busy"),
                    (600, "busy"),
                    (150, "quiet"),
                    (600, "move"),
                    (80, "move"),
                    (600, "quiet"),
                ],
                0.03,
                one_ready,
            )
            for who in [host, *[f["auth"] for f in pals]]:
                await ready(who, True)
            for _ in range(60):
                if (await me(host)).get("current_wave"):
                    break
                await asyncio.sleep(0.5)
            xy = await place("^You(,|$)")
            await asyncio.sleep(2)
            (await s.still()).save(f"{out}/night.png")
            night = [
                (80, "quiet"),
                (600, "quiet"),
                (100, "quiet"),
                (100, "busy"),
                (600, "busy"),
                (80, "busy"),
                (600, "quiet"),
                (600, "busy"),
            ]
            if a.only:
                night = [
                    (ms, h)
                    for ms in (80, 100)
                    for h in ("quiet", "busy")
                    for _ in range(a.most or 6)
                ] + [(600, "quiet")] * a.holds
                s.rng.shuffle(night)
            for ms, h in night:
                r = await s.one("night card", *xy, ms, h, 0.1)
                if (ms >= 300) != r["showed"] or r["stays"]:
                    s.end.save(f"{out}/night-{len(s.rows)}-{ms}-{h}.png")
                    print("  WRONG?", r, flush=True)
            if a.only:
                raise Enough
            for _ in range(20):
                if (await me(host))["phase"] != "night":
                    break
                await s.call(
                    "POST",
                    f"/onuw/games/{game}/debug-fire-timer/",
                    host,
                    {"key": "current"},
                    ok=False,
                )
                await asyncio.sleep(1)
            await asyncio.sleep(3)
            await s.touch(206, 200, 60)
            await asyncio.sleep(1)
            await p.page.goto(p.app, wait_until="commit")
            await p.read_on()
            await asyncio.sleep(3)
            if await p.says("^Close$"):
                await p.tap("^Close$")
            await p.page.goto("about:blank")
            xy = await place("^My night, hidden")
            await asyncio.sleep(1)
            (await s.still()).save(f"{out}/talk.png")
            on = [False]

            async def toggles():
                on[0] = not on[0]
                await ready(pals[0]["auth"], on[0])

            await cards(
                "My night",
                xy,
                [
                    (ms, h)
                    for ms, h in [
                        (80, "quiet"),
                        (600, "quiet"),
                        (100, "move"),
                        (600, "move"),
                        (150, "busy"),
                        (600, "busy"),
                        (100, "busy"),
                        (150, "quiet"),
                        (80, "move"),
                        (600, "move"),
                        (150, "move"),
                        (600, "quiet"),
                    ]
                ],
                0.1,
                toggles,
            )
        except Enough:
            pass
        except Fault as f:
            print("NOT PLAYED TO THE END:", f, flush=True)
            await s.page.screenshot(path=f"{out}/stuck.png") if hasattr(
                s, "page"
            ) else None
        print("engine:", sorted(set(getattr(s, "engine", []))))
        json.dump(s.rows, open(f"{out}/rows.json", "w"))
        await p.ctx.browser.close()
        p.line.close()
    for part in dict.fromkeys(r["part"] for r in s.rows):
        for kind in ("quick", "hold"):
            rs = [
                r
                for r in s.rows
                if r["part"] == part and (r["ms"] < 300) == (kind == "quick")
            ]
            if rs:
                print(
                    f"{part:14s}{kind:6s} {len(rs):3d}: showed {sum(r['showed'] for r in rs)}, stays {sum(r['stays'] for r in rs)}, added {sum(r.get('added', False) for r in rs)}; opened {st.median([r['opened'] for r in rs if r['opened']] or [0]):.0f} ms, shut {st.median([r['shut'] for r in rs if r['shut']] or [0]):.0f} ms; lift late up to {max([r['late'] or 0 for r in rs])} ms"
                )


asyncio.run(main())
