"""What happened, where the whole page goes on by a tap: the bare stones, the middle cards
and the gaps beside the buttons, then the buttons themselves, each by one real finger in a
tab that never speaks. Its pictures are read by eye: no tap may count twice."""

import asyncio

from evenings import EVENINGS, FIVE, g, small
from holds import BUSY
from own_taps import ACTS


async def tap_the_page(t, buttons):
    """`buttons`: only the buttons, twice each, and nobody plays again."""

    async def read(p):
        spot = await p.tap("^What happened")
        go_on = await p.wait("^Go on", 20, on=True)
        leave = await p.wait("^Leave$", 20, on=True)
        again = await p.wait("^Play again", 20, on=True)
        result = await p.wait("^The result", 20, on=True)
        await p.tap("^The result")
        page = await p.ctx.new_page()
        await page.add_init_script(BUSY)
        await page.goto(p.app, wait_until="commit")
        await asyncio.sleep(14)
        send = (await p.ctx.new_cdp_session(page)).send
        n = 0

        def middle(b):
            return b["x"] + b["w"] / 2, b["y"] + b["h"] / 2

        async def tap(what, at, times=1):
            nonlocal n
            point = {"x": at[0], "y": at[1], "radiusX": 6, "radiusY": 6, "force": 1}
            for kind, points in (("touchStart", [point]), ("touchEnd", [])) * times:
                event = {"type": kind, "touchPoints": points}
                await send("Input.dispatchTouchEvent", event)
                await asyncio.sleep(0.05)
            await asyncio.sleep(3)
            n += 1
            await page.screenshot(path=f"{p.folder}/{p.name}-tap-{n:02d}-{what}.png")
            t.note(f"{p.name} tap {n}: {what} at {at[0]:.0f},{at[1]:.0f}")

        width = p.page.viewport_size["width"]
        stones = 24, go_on["y"] + go_on["h"] - 4
        gap = (leave["x"] + leave["w"] + again["x"]) / 2, middle(leave)[1]
        cards = width - 30, middle(result)[1]
        above = again["x"] + 12, again["y"] - 6
        await tap("open", middle(spot))
        await tap("go-on", middle(go_on))
        if buttons:
            if p is not t.host:
                await tap("play-again-twice", middle(again), 2)  # 0.1 s apart
            await tap("leave-twice", middle(leave), 2)
            return
        await tap("stones", stones)
        await tap("middle-card", cards)
        await tap("gap-by-leave", gap)
        await tap("above-play-again", above)
        await tap("open-again", middle(spot))
        await tap("go-on-again", middle(go_on))
        await tap("play-again-twice", middle(again), 2)

    await asyncio.gather(*(read(p) for p in t.phones[:2]))


ACTS["tap_the_page"] = tap_the_page
FOUR = FIVE[:4]
for name, buttons in (("stones", False), ("stones_twice", True)):
    EVENINGS[name] = {
        "players": FOUR,
        "games": [g(*small(FOUR, "Bea", "Cal"))],
        "tables": ("tap_the_page", buttons),
    }
