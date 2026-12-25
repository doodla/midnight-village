"""What happened, read to its end by a real finger, in two games of one evening: pressed only
where "Go on" hangs, also at the last step, where its paper is gone. And the change from
the vote to the end board, filmed in a tab that never speaks."""

import asyncio
import time

from evenings import EVENINGS, FIVE, g, small
from glass import Reel
from holds import BUSY, changed
from own_taps import ACTS
from PIL import Image
from seats import Fault

LAST_GO_ON = 5  # the press that leads to the last step of `small`'s story
QUIET = {}  # each reader's tab that never speaks: it lives on into the next game


async def film_the_change(t, p, page):
    """From the vote until the end board has settled."""
    while (await t.me(p))["phase"] != "voting":
        await asyncio.sleep(1)
    await page.bring_to_front()
    reel = Reel(page, f"{p.folder}/{p.name}-change-film", time.time())
    await reel.roll()
    while (await t.me(p))["phase"] == "voting":
        await asyncio.sleep(0.5)
    await asyncio.sleep(12)
    await reel.stop()


async def read_on_to_the_end(t, where):
    """`where`: each reader's height on the paper, 0 its upper edge and 1 its lower;
    below 0, the last "Go on" is pressed twice quickly."""

    async def read(p, height):
        twice, height = height < 0, abs(height)
        spot = await p.tap("^What happened")
        try:
            paper = await p.wait("^Go on", 8, on=True)
        except Fault:  # an older build: any place on the board goes on
            t.verdicts.append(f"{p.name}: no Go on to press, so the board is pressed")
            paper = {"x": spot["x"] + 80, "y": spot["y"] - 110, "w": 60, "h": 20}
        await p.shot("story")
        if await p.says("^The result"):
            await p.tap("^The result")
        else:
            await p.page.keyboard.press("Escape")
        await p.wait("^What happened", 20, on=True)
        first = p.name not in QUIET
        if first:
            page = QUIET[p.name] = await p.ctx.new_page()
            await page.add_init_script(BUSY)
            await page.goto(p.app, wait_until="commit")
            await asyncio.sleep(14)
        page = QUIET[p.name]
        send = (await p.ctx.new_cdp_session(page)).send

        async def press(x, y, times=1):
            at = [{"x": x, "y": y, "radiusX": 6, "radiusY": 6, "force": 1}]
            for kind, points in (("touchStart", at), ("touchEnd", [])) * times:
                event = {"type": kind, "touchPoints": points}
                await send("Input.dispatchTouchEvent", event)
                await asyncio.sleep(0.05)
            await asyncio.sleep(3)

        async def shot(what):
            file = f"{p.folder}/{p.name}-g{p.round}-story-{what}.png"
            await page.screenshot(path=file)
            return Image.open(file).convert("RGB")

        settled = await shot("00-before")
        await press(spot["x"] + spot["w"] / 2, spot["y"] + spot["h"] / 2)
        seen = [await shot("01")]
        x, y = paper["x"] + paper["w"] / 2, paper["y"] + paper["h"] * height
        for n in range(2, 16):
            await press(x, y, 2 if twice and n == LAST_GO_ON else 1)
            seen.append(await shot(f"{n:02d}"))
            if changed(seen[-1], settled) < 0.03:
                break
            if changed(seen[-1], seen[-2]) < 0.002:
                t.fault(f"{p.name}: press {n - 1} on Go on's place changed nothing")
        back = changed(seen[-1], settled) < 0.03
        if twice and back and len(seen) <= LAST_GO_ON:
            t.fault(f"{p.name}: a quick second press closed the story unseen")
        t.verdicts.append(
            f"game {p.round}: {p.name} pressed at {height} of the paper ({y:.0f}): "
            f"{len(seen) - 1} presses, back at the result {back}"
        )
        if not back:
            t.fault(f"{p.name} never came back from What happened")
        if first:
            t.films = [
                *getattr(t, "films", []),
                asyncio.create_task(film_the_change(t, p, page)),
            ]
        await p.page.bring_to_front()

    readers = t.phones[:2]
    await asyncio.gather(*(read(p, h) for p, h in zip(readers, where, strict=True)))
    if t.phones[0].round == 2:
        await asyncio.gather(*t.films)
        QUIET.clear()


ACTS["read_on"] = read_on_to_the_end
FOUR = FIVE[:4]
for name, first, second in (
    ("go_on", (0.5, 0.85), (-0.85, 0.2)),
    ("go_on_twice", (0.85, -0.5), (0.2, -0.85)),
):
    EVENINGS[name] = {
        "players": FOUR,
        "games": [
            g(*small(FOUR, "Bea", "Cal")) | {"then": ("read_on", where)}
            for where in (first, second)
        ],
    }
