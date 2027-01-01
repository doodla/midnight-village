"""A finger that rests on a card while the screen changes, let go at every point of the change.

One phone with no screen reader, three friends through the server, a fresh game for each round.
Four places: the deck's role card as the game is dealt, your card as the night falls, the own
night card as the talk comes, My night as the vote opens. Judged by pictures against the same
screen of a round nobody touched. `back`: the finger is lifted and put back 40 ms later.
usage: PLAYTEST_TOOL=held_change tool/playtest/run.sh --tag x [--js] [--cpu 4] [--rounds 12]
"""

import argparse
import asyncio
import base64
import io
import itertools
import json
import os
import random
import time

import play
from PIL import Image
from playwright.async_api import async_playwright
from quick_taps import LENGTHS, Bench, far
from seats import Fault

DECK = {"Werewolf": 2, "Seer": 1, "Drunk": 1, "Villager": 1, "Troublemaker": 1}
DECK |= {"Insomniac": 1}
LEADS = (
    0.06,
    0.1,
    0.16,
    0.5,
    1.2,
)  # the finger lands so long before the change is asked
LIFTS = (
    -0.03,
    0.05,
    0.12,
    0.2,
    0.3,
    0.45,
    0.7,
    1.0,
    1.6,
    3.0,
)  # and lifts so long after
SAME = (
    0.025  # of the picture at most differs on the same screen: a clock, a friend's tick
)
UP = 0.05  # at least, with a card up


def back_of(game):
    """The card back the app draws for a game (`CardBack.forGame`)."""
    n = 5381
    for c in game:
        n = (n * 33 + ord(c)) & 0x7FFFFFFF
    return n % 5


def small(data):
    picture = Image.open(io.BytesIO(base64.b64decode(data)))
    return picture.convert("RGB").resize((206, 458))


class Held(Bench):
    """A phone, its friends, and what each screen looks like untouched."""

    async def setup(self, out):
        self.out, self.calm, self.found, self.changes = out, {}, [], []
        self.backs = set()
        p = self.p
        await p.open()
        await p.type_name()
        await p.tap("^Start a table$")
        await p.wait("^Scan to join", 60)
        self.code, self.host = p.code, p.token
        self.pals = [await self.friend(x) for x in ("Bea", "Cal", "Dan")]
        for f in self.pals:
            await self.call("POST", f"/lobbies/{self.code}/join/", f["auth"], {})
        await p.wait("^Dan$", 20)
        await asyncio.sleep(4)
        row = await p.wait("^Simple|^Custom", 20)
        self.edit = (p.page.viewport_size["width"] - 60, row["y"] + row["h"] / 2)
        await self.deck()
        await p.page.goto("about:blank")
        await self.quiet_tab()
        await asyncio.sleep(6)
        self.spots = {"deck": (205, 440), "look": (205, 430)}

    async def me(self, who=None):
        return await self.call("GET", f"/onuw/games/{self.game}/me/", who or self.host)

    async def deck(self):
        """The deck as it was: a short touch on a role card is a tap, and changes it."""
        set_to = {"settings": {"deck": "custom", "roles": DECK, **LENGTHS}}
        await self.call("PATCH", f"/lobbies/{self.code}/", self.host, set_to)

    async def until(self, phase):
        for _ in range(80):
            me = await self.me()
            if me["phase"] == phase and (phase != "night" or me["current_wave"]):
                return
            await asyncio.sleep(0.25)
        raise Fault(f"BENCH: never {phase}: {me['phase']}")

    async def deal(self):
        ids = [self.p.user, *(f["id"] for f in self.pals)]
        roles = ["Villager", "Werewolf", "Seer", "Drunk"]
        force = {
            "player_roles": {str(i): r for i, r in zip(ids, roles, strict=True)},
            "center": ["Werewolf", "Troublemaker", "Insomniac"],
        }
        body = {"debug": {"seed": 5, "forced_assignment": force}}
        path = f"/onuw/lobbies/{self.code}/start/"
        self.game = (await self.call("POST", path, self.host, body))["game_id"]
        for f in self.pals:
            await self.me(f["auth"])

    async def ready(self, who):
        body = {"ready": True, "stage": (await self.me(who)).get("stage")}
        await self.call("POST", f"/onuw/games/{self.game}/ready/", who, body)

    async def fire(self):
        path = f"/onuw/games/{self.game}/debug-fire-timer/"
        await self.call("POST", path, self.host, {"key": "current"}, ok=False)

    async def finger(self, kind, xy=None):
        at = []
        if xy:
            at = [{"x": xy[0], "y": xy[1], "radiusX": 6, "radiusY": 6, "force": 1}]
        event = {"type": kind, "touchPoints": at}
        await self.cdp.send("Input.dispatchTouchEvent", event)

    async def change(self, name, go, lead=None, lift=None, back=False):
        """`go` asks for the change `name` leads to, with a finger down meanwhile."""
        await self.still()
        self.film = []
        size = {"format": "jpeg", "quality": 60, "maxWidth": 206, "maxHeight": 458}
        await self.cdp.send("Page.startScreencast", size)
        up, down = None, 0.0
        if lead is None or lift is None:
            asked = time.time()
            await go()
        else:
            xy, down = self.spots[name], time.time()
            await self.finger("touchStart", xy)
            await asyncio.sleep(max(0, down + lead + min(lift, 0) - time.time()))
            if lift < 0:
                await self.finger("touchEnd")
                up = time.time()
                await asyncio.sleep(-lift)
            asked = time.time()
            asking = asyncio.ensure_future(go())
            if up is None:
                await asyncio.sleep(max(0, asked + lift - time.time()))
                await self.finger("touchEnd")
                up = time.time()
            if back:
                await asyncio.sleep(0.04)
                down = time.time()
                await self.finger("touchStart", xy)
                await asyncio.sleep(0.5)
                await self.finger("touchEnd")
                up = time.time()
            await asking
        await asyncio.sleep(2.2 if self.a.cpu == 1 else 4)
        end = await self.still()
        await self.cdp.send("Page.stopScreencast")
        pictures = [(at, small(d)) for at, d in self.film]
        row = {"change": name, "lead": lead, "lift": lift, "back": back}
        screen = "look" if name == "table" else name + " done"
        screen = (screen if name != "deck" else "look", back_of(self.game))
        alone = lead is not None and screen not in self.calm
        if lead is None:
            self.calm.setdefault(screen, end)
            self.changes.append((name, self.steps(pictures, asked, end)))
        if alone:  # the first deal with this card back: nothing to compare it with
            self.strip(f"alone-{len(self.found)}-{name}", pictures, asked, end)
            return end
        row["off"] = round(far(self.calm[screen], end), 4)
        slow = lead is not None and up is not None and up - down < 0.35
        if row["off"] > SAME and lead is not None and up is not None:
            row["read"] = row["off"]  # a slow tap leaves a card to be read, for a while
            while row["off"] > SAME and time.time() < up + 14:
                await asyncio.sleep(0.4)
                end = await self.look()
                row["off"] = round(far(self.calm[screen], end), 4)
            row["open for"] = round(time.time() - up, 1)
        long = 2.5 if name == "deck" else 1.4  # the deal has the moon rise first
        rest = [s for at, s in pictures if up and asked + long < at < up]
        if rest:  # the new screen has long been there, and the finger still lies on it
            calm = self.calm[screen].resize((206, 458))
            row["under"] = round(far(calm, rest[-1]), 3)
        wrong = row["off"] > SAME or ("read" in row and not slow)
        row["wrong"] = wrong
        self.found.append(row)
        n = len(self.found)
        if lead or wrong:
            self.strip(f"{n:03d}-{name}-{lead}-{lift}", pictures, asked, end)
        if wrong or "read" in row or row.get("under", 0) > 0.05:
            print("  WRONG" if wrong else "  look", n, row, flush=True)
        return end

    def steps(self, pictures, asked, end):
        """How many different pictures the change was seen in, and how long it took."""
        last = end.resize((206, 458))
        seen = [(at, s) for at, s in pictures if at > asked]
        moving = [
            at
            for (_, a), (at, b) in itertools.pairwise(seen)
            if far(a, b) > 0.004 and far(a, last) > 0.01
        ]
        if not moving:
            return 0, 0, 0
        gaps = [round(b - a, 2) for a, b in itertools.pairwise(moving)]
        return len(moving), round(moving[-1] - moving[0], 2), max(gaps or [0])

    def strip(self, name, pictures, asked, end):
        seen = [(at, s) for at, s in pictures if at > asked - 0.3]
        seen = seen[:: max(1, len(seen) // 14)][:15]
        sheet = Image.new("RGB", (210 * (len(seen) + 1), 458), "white")
        for i, s in enumerate([s for _, s in seen] + [end.resize((206, 458))]):
            sheet.paste(s, (i * 210, 0))
        sheet.save(f"{self.out}/{name}.png")

    async def opens(self):
        """My night opens under a hold and goes with the finger."""
        x, y = self.spots["talk"]
        row = await self.one("My night", x, y, 800, "quiet", UP)
        if not row["showed"] or row["stays"]:
            self.found.append({"change": "My night after", "wrong": True, **row})
            self.end.save(f"{self.out}/{len(self.found):03d}-my-night.png")
            print("  WRONG My night after the change", row, flush=True)

    async def round(self, n, plan):
        """One game; `plan` {change: (lead, lift, back)}, none of it for a calm round.

        The first game with a card back is calm too, to compare the others with: False."""
        deck = n % 2 == 0
        await self.deck()
        if deck:
            await self.touch(*self.edit, 60)
            await asyncio.sleep(2)
        await self.change("deck" if deck else "table", self.deal, *plan.get("deck", ()))
        known = back_of(self.game) in self.backs
        self.backs.add(back_of(self.game))
        if not known:
            plan = {}

        for who in [self.host, *(f["auth"] for f in self.pals[:2])]:
            await self.ready(who)

        async def night():
            await self.ready(self.pals[2]["auth"])

        await self.change("look", night, *plan.get("look", ()))
        await self.until("night")
        if "night" not in self.spots:
            self.spots |= await self.places(night="^You(,|$)")
        await self.change("night", self.fire, *plan.get("night", ()))
        for _ in range(8):  # each wave's timer, until it is day
            if (await self.me())["phase"] != "night":
                break
            await self.fire()
            await asyncio.sleep(0.5)
        await self.until("discussion")
        if "talk" not in self.spots:
            self.spots |= await self.places(talk="^My night, hidden")
        await self.opens()
        await self.change("talk", self.fire, *plan.get("talk", ()))
        await self.until("voting")
        await self.fire()
        await self.until("results")
        path = f"/onuw/lobbies/{self.code}/play-again/"
        await self.call("POST", path, self.host, {})
        await asyncio.sleep(3)
        await self.still()
        return known or n < 0

    async def places(self, **what):
        """Where a part lies, read by a tab that speaks and then leaves."""
        p = self.p
        await p.page.goto(p.app, wait_until="commit")
        await p.read_on()
        found = {}
        for name, words in what.items():
            b = await p.wait(words, 60, on=True)
            found[name] = (b["x"] + b["w"] / 2, b["y"] + b["h"] / 2)
        await p.page.goto("about:blank")
        await self.page.bring_to_front()
        return found


async def main():
    a = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    a.add_argument("--tag", required=True)
    a.add_argument("--js", action="store_true")
    a.add_argument("--calm", action="store_true")
    a.add_argument("--cpu", type=float, default=1)
    a.add_argument("--dpr", type=float, default=1)
    a.add_argument("--seed", type=int, default=1)
    a.add_argument("--rounds", type=int, default=12)
    a.add_argument("--again", action="store_true", help="only back on the night card")
    a.add_argument("--chrome", default="")
    a = a.parse_args()
    a.api, a.app, a.h2 = "http://127.0.0.1:8011", "http://127.0.0.1:8012", 8014
    a.http1, a.width, a.height, a.text = False, 411, 915, 1
    cpu, a.cpu = a.cpu, 1  # the slowing is the quiet tab's own
    out = f"frontend/build/held_change/{a.tag}"
    os.makedirs(out, exist_ok=True)
    rng = random.Random(a.seed)
    async with async_playwright() as pw:
        p = await play.phone(pw.chromium, "Host", a, out)
        a.cpu = cpu
        t = Held(a, p)
        try:
            await t.setup(out)
            lifts = [rng.sample(LIFTS, len(LIFTS)) for _ in range(4)]
            n = -1
            while n < a.rounds:
                plan = {}
                for i, name in enumerate(("deck", "look", "night", "talk")):
                    lift = lifts[i][n % len(LIFTS)]
                    again = name == "night" and n % 3 == 2
                    plan[name] = (rng.choice(LEADS), lift, again)
                    tap = lift < 0.1 and name == "deck"  # it would change the deck
                    if plan[name][0] + lift < (0.35 if tap else 0.03):
                        plan[name] = (0.5, lift, again)
                if a.again:
                    back = (rng.choice((0.1, 0.5)), rng.choice((0.02, 0.06, 0.12, 0.2)))
                    plan = {"night": (*back, True)}
                elif n >= 0 and n % 2:
                    del plan["deck"]  # on the table itself: nothing to hold there
                if await t.round(n, plan if n >= 0 else {}):
                    n += 1
        except Fault as f:
            print("NOT PLAYED TO THE END:", f, flush=True)
            await t.page.screenshot(path=f"{out}/stuck.png")
        with open(f"{out}/rows.json", "w") as f:
            json.dump([t.found, t.changes], f)
        await p.ctx.browser.close()
        p.line.close()
    touched = [r for r in t.found if r.get("lead") is not None]
    for name in dict.fromkeys(r["change"] for r in touched):
        rs = [r for r in touched if r["change"] == name]
        under = [r["under"] for r in rs if "under" in r]
        bad = sum(r["wrong"] for r in rs)
        print(f"{name}: {bad} of {len(rs)} wrong; still under a finger: {under}")
    print("untouched: change, (pictures, seconds, longest gap):", t.changes)


if __name__ == "__main__":
    asyncio.run(main())
