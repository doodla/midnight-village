"""Ten quick taps as one step (`Run.quick`): a host putting roles in and out on 03 faster
than a slow phone answers.

The map pass taps one at a time, to find each control by its words. The measured pass
sends the fingers by the clock, APART s from one to the next, and never waits for an
answer in between: a page too busy to take a finger gets it late, as on a phone.
"""

import asyncio
import time

import checks

APART = 0.15  # s from one finger to the next
HOLD = 0.07  # s a finger stays down, as Run.tap's


async def quick(run, name, presses, same):
    """`presses`: (control, what it shows after) in turn. `same`: does the table
    hold the deck it began with? Kept beside the numbers, never a lost game: a
    build that drops a quick tap would lose its slowest games, and look faster."""
    if run.measuring:
        await _by_the_clock(run, name, same)
    else:
        await _one_by_one(run, name, presses, same)
    run._done(name)


async def _one_by_one(run, name, presses, same):
    P, boxes, wall = run.P, [], None
    for pattern, shows in presses:
        box = await P.find(pattern)
        await P.want([shows])
        wall = wall or time.time()
        await P.touch(*middle(box), HOLD)
        if await P.seen(20) is None:
            raise LookupError(
                f"{name}: {shows} never came after /{pattern}/: {await P.text()}"
            )
        await run.quiet(name=name)
        boxes.append(box)
    if not await same():
        raise LookupError(f"{name}: the deck did not end as it began")
    run.boxes[name] = boxes
    await run.record(name, wall, ["~"])
    await run.note(name)


async def _by_the_clock(run, name, same):
    P, boxes = run.P, run.boxes.get(name)
    if boxes is None:
        raise LookupError(f"{name}: the map pass never reached it")
    await run.films(name)
    await P.screencast(True)
    await asyncio.sleep(0.4)
    await P.base()
    before = await P.now()
    await fingers(P.cdp, [middle(box) for box in boxes])
    await run.quiet(gap=0.6, name=name)
    t1 = await P.now()
    await P.screencast(False)
    await run.filmed(name)
    downs = await P.page.evaluate(
        "t => window.__pf.touches.filter(e => e[0] == 'pointerdown' && e[1] >= t)"
        ".map(e => e[1])",
        before,
    )
    if len(downs) != len(boxes):
        raise checks.Lost(name, f"the page got {len(downs)} of {len(boxes)} fingers")
    since = (await P.origin() + downs[0]) / 1000
    await run.check(name, since)
    steps = [(round(t * 1000), share) for t, share in run._steps(since)]
    if not steps:
        raise checks.Lost(name, "the screen never changed")
    if run.plan.wants(name):
        run.moments.append(
            {
                "name": name,
                "kind": "transition",
                "t0": downs[0],
                "t1": t1,
                "content_ms": steps[-1][0],
                "first_change_ms": steps[0][0],
                "steps": steps[:12],
                "downs": downs,
                "same_deck": await same(),
            }
        )


def middle(box):
    return box["x"] + box["w"] / 2, box["y"] + box["h"] / 2


async def fingers(cdp, places):
    """A finger down and up at each of `places`, by the clock."""
    touch, start, sent = "Input.dispatchTouchEvent", time.monotonic(), []
    for i, (x, y) in enumerate(places):
        point = [{"x": x, "y": y, "radiusX": 6, "radiusY": 6, "force": 1}]
        for at, kind, points in ((0, "touchStart", point), (HOLD, "touchEnd", [])):
            await asyncio.sleep(max(0, start + i * APART + at - time.monotonic()))
            what = {"type": kind, "touchPoints": points}
            sent.append(asyncio.ensure_future(cdp.send(touch, what)))
    await asyncio.gather(*sent)
