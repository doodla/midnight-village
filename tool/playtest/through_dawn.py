"""A finger on the own card as the night ends: held, lifted, tapped, locked away."""

import asyncio
import re
import time
from datetime import datetime

from evenings import EVENINGS, FIVE, LENGTHS
from glass import Reel
from holds import BUSY, DEAF
from night_ends import ready_up
from own_taps import ACTS, TURN
from seats import Fault

# What a finger does with its own card as the night ends: when it lands and lifts, s from
# the morning's word (a finger that lands before it: s before the night's clock is out).
DAWNS: dict[str, dict] = {
    "holds on": {"down": 5, "up": 4},
    "lets go as it comes": {"down": 5, "up": 0.1},
    "slow morning": {"down": 5, "up": 0.6, "slow": 4},  # /me/ takes 4 s more
    "locked": {"down": 5, "up": 3, "locks": True},  # its lift is never told
    "two fingers": {
        "down": 5,
        "up": 5,
        "beside": 2.5,
    },  # one beside the card lifts first
    "quick tap": {"down": 0.45, "tap": True},
    "quick tap, calm": {"down": 0.45, "tap": True, "calm": True},  # reduced motion
    "chooses, then holds": {"down": 1.2, "up": 2.5, "choose": 1.8},
    # The finger is there first: the answer to the choice comes under it.
    "chooses under a finger": {"down": 1.7, "up": 2.5, "choose": 1.9, "answer": 0.5},
    "My night": {"down": 5, "up": 4, "card": "My night"},
}
DAWN_TABLES = [
    ("holds on", "chooses, then holds", "lets go as it comes", "locked", "My night"),
    ("two fingers", "quick tap", "quick tap, calm", "slow morning", "locked"),
    ("quick tap", "lets go as it comes", "two fingers", "quick tap", "slow morning"),
]


async def through_dawn(t, ways):
    """Everyone's finger is on a card as the night ends (`DAWNS`): is the card up while a
    finger is on it, shut once it is gone, and does My night then open and shut?"""
    names = [p.name for p in t.phones]
    kinds = ["Villager", "Seer", "Insomniac", "Werewolf", "Villager"]
    roles = dict(zip(names, kinds[: len(names)], strict=True))
    lengths = LENGTHS | {"night_min_window_seconds": 60, "night_wave_seconds": 60}
    await t.deal(roles, ["Werewolf", "Drunk", "Troublemaker"], lengths)

    await t.every(lambda p: ready_up(t, p))
    while (await t.me(t.host))["current_wave"] < 2:  # the look is "night" too
        await asyncio.sleep(0.3)
    await asyncio.sleep(2)
    picked = {"Seer": names[0], "Werewolf": "Left"}

    async def one(p, how):
        plan = DAWNS[how]
        act, spots = picked.get(roles[p.name]), {}

        def middle(box):
            return box["x"] + box["w"] / 2, box["y"] + box["h"] / 2

        if act:
            await p.wait(f"^{act}(,|$)", 20, on=True)
            spots["act"] = middle(await p.says(f"^{act}(,|$)"))
            if "choose" not in plan:
                await p.pick(act)
                await p.tap(rf"^\w[\w ]* {act}$", 10)
                await asyncio.sleep(3)
                if await p.says("^Close$"):
                    await p.tap("^Close$")
        card = plan.get("card", "You")
        spots["card"] = middle(await p.wait(f"^{card}(,|$)", 20, on=True))
        ends = datetime.fromisoformat((await t.me(p))["deadline"]).timestamp()
        page, word, broke = await p.ctx.new_page(), [], []

        state = []  # when this tab had the talk's own state, and by which way

        def frame(f):
            if '"phase": "discussion"' in str(f):
                word[:] = word or [time.time()]
                if '"me"' in str(f):
                    state.append((round(time.time() - ends, 2), "socket"))

        async def told(r):
            if r.url.endswith("/me/") and r.request.method == "GET":
                if '"phase":"discussion"' in (await r.text()).replace(" ", ""):
                    state.append((round(time.time() - ends, 2), "/me/"))

        page.on("websocket", lambda ws: ws.on("framereceived", frame))
        page.on("response", told)
        page.on("pageerror", lambda e: broke.append(f"{e.message}"[:300]))
        if plan.get("calm"):
            await page.emulate_media(reduced_motion="reduce")
        await page.add_init_script(DEAF + BUSY)
        await page.goto(p.app, wait_until="commit")
        await p.page.goto("about:blank")  # one page a phone: this machine is small
        send = (await p.ctx.new_cdp_session(page)).send
        file = f"{p.folder}/{p.name}-dawn-{re.sub('[^a-z]+', '-', how.lower())}"
        on = {}  # the fingers on the glass

        async def finger(who, spot=None):
            kind = "touchStart" if spot else "touchEnd"
            if spot:
                on[who] = {"x": spot[0], "y": spot[1], "id": who, "force": 1}
            else:
                on.pop(who)
            points = [*on.values()]
            await send(
                "Input.dispatchTouchEvent", {"type": kind, "touchPoints": points}
            )

        async def shot(what):
            await page.screenshot(path=f"{file}-{what}.png")

        async def until(at):
            await asyncio.sleep(max(0, at - time.time()))

        reel = Reel(page, f"{file}-film", ends)

        async def late(route):
            await asyncio.sleep(plan["slow"] if word else 0)
            await route.continue_()

        async def answered(route):
            got = await route.fetch()
            await asyncio.sleep(plan["answer"])
            await route.fulfill(response=got)

        if "answer" in plan:
            await page.route("**/action/", answered)
        if "slow" in plan:
            await page.route("**/me/", late)
        await until(ends - 7)
        await shot("0-night")
        await reel.roll()
        if "choose" in plan:
            await until(ends - 5)
            await finger(1, spots["act"])
            await finger(1)
            await until(ends - plan["choose"])
            await finger(1, (page.viewport_size["width"] / 2, 863))
            await finger(1)
        await until(ends - plan["down"])
        if "beside" in plan:
            await finger(2, (page.viewport_size["width"] / 2, 600))
        await finger(1, spots["card"])
        down = ends - time.time()
        if "tap" in plan:
            await asyncio.sleep(0.07)
            await finger(1)
        elif plan["down"] > 3:
            await asyncio.sleep(1)
            await shot("1-held")
        while not word:
            if time.time() > ends + 25:
                raise Fault(f"BENCH: no word of the morning on {p.name}'s second tab")
            await asyncio.sleep(0.01)
        up = 0.0
        if "tap" in plan:
            for after in (0.7, 2.5, 6, 10):
                await until(word[0] + after)
                await shot(f"2-morning-{after}")
        else:
            if "locks" in plan:
                await page.evaluate("window.__deaf = true")
                await page.evaluate(TURN, "hidden")
            if "beside" in plan:
                await until(word[0] + plan["beside"])
                await finger(2)
                await asyncio.sleep(0.5)
            await until(word[0] + plan["up"] - (0.5 if plan["up"] > 1 else 0))
            if plan["up"] > 1 and "locks" not in plan:
                await shot("2-morning-held")
            up = time.time() - word[0]
            await finger(1)
            if "locks" in plan:
                await asyncio.sleep(1)
                await page.evaluate("window.__deaf = false")
                await page.evaluate(TURN, "visible")
            for after in (1.5, 6):
                await until(word[0] + up + after)
                await shot(f"3-let-go-{after}")
        await reel.stop()
        await p.open()
        spots["mine"] = middle(await p.wait("^My night", 60, on=True))
        await finger(1, spots["mine"])
        await asyncio.sleep(1.5)
        await shot("4-my-night-held")
        await finger(1)
        await asyncio.sleep(2)
        await shot("5-shut")
        t.verdicts.append(
            f"{p.name} ({roles[p.name]}) {how}: down {down:.2f} s before the night's "
            f"end, up {up:.2f} s after the morning's word, which came "
            f"{word[0] - ends:+.2f} s; the talk's state {state[:3]} s; errors {broke}"
        )
        if down < 0.1:
            t.note(f"BENCH: {p.name}'s finger came only {down:.2f} s before the end")
        if broke:
            t.fault(f"{p.name}, {how}: {broke}")
        await page.close()

    await asyncio.gather(*(one(p, h) for p, h in zip(t.phones, ways, strict=True)))


ACTS["through_dawn"] = through_dawn
DAWN_THREES = [
    ("holds on", "chooses, then holds", "lets go as it comes"),
    ("quick tap", "chooses, then holds", "two fingers"),
    ("slow morning", "chooses, then holds", "quick tap, calm"),
    ("holds on", "chooses under a finger", "two fingers"),
    ("quick tap", "chooses under a finger", "slow morning"),
]
for i, ways in enumerate(DAWN_THREES):
    EVENINGS[f"dawn_film_{i}"] = {
        "players": FIVE[:3],
        "games": [],
        "tables": ("through_dawn", ways),
    }
for i, ways in enumerate(DAWN_TABLES):
    EVENINGS[f"through_dawn_{i}"] = {
        "players": FIVE,
        "games": [],
        "tables": ("through_dawn", ways),
    }
