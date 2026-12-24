"""04's rows over the deals. The longest look a table may set (LOOK_S) holds the rows of
one speed, and on a slow machine not those of two. So each speed has a deal of its own:
the game before is closed by the debug backend's timers and the host plays again, on the
same cards. The last deal's game goes on to 06 and 08.
"""

import asyncio
import time

LOOK_S = 120


def deals(cpus, wanted):
    """The speeds 04 is touched at in each deal, in order (`wanted`: 04 is played)."""
    return [[c] for c in cpus] if wanted else [[]]


async def looking(bots, game):
    return ((await bots.me(game, "Bea")).get("stage") or "").startswith("look")


def ran_out(cpus, dealt):
    """Why a look is over that the check still needed (`dealt`: when the deal was
    tapped, on the monotonic clock, so never later than the look began)."""
    at = f"04 at {cpus[0]:g}x" if cpus else "04"
    took = time.monotonic() - dealt
    if took < LOOK_S:
        return (
            f"{at}: the look ended after {int(took)} s, before its {LOOK_S} s: the game"
            " closed it (a fault of the game, not of the machine)"
        )
    return (
        f"{at} outlasted its look ({LOOK_S} s, the longest a table may set): the"
        " machine is too slow or too busy, or a touch settles too late (Toucher.settle)"
    )


async def played(rows, bots, game, cpus, dealt, kept):
    """04's rows of one deal, and how much of its look they took. A look that is over
    before they are leaves its touches unjudged: some fell on another screen."""
    before = len(kept.results)
    error = None
    try:
        await rows
    except LookupError as e:
        error = e
    took = time.monotonic() - dealt
    if not await looking(bots, game):
        kept.judged = before
        why = error or f"Its rows took {took:.0f} s"
        raise LookupError(
            f"{ran_out(cpus, dealt)}. Its touches are not judged. {why}"
        ) from error
    if error:
        raise error
    print(
        f"[tap-hold] 04 at {cpus[0]:g}x: {took:.0f} s of its look's {LOOK_S} s",
        flush=True,
    )


async def again(run, bots, game):
    """The game closed at whatever stage it is, and the table back at its deal."""
    for _ in range(40):
        if (await bots.me(game, "Bea")).get("phase") == "results":
            break
        r = await bots.call(
            "POST",
            f"/onuw/games/{game}/debug-fire-timer/",
            "Bea",
            json={"key": "current"},
        )
        if r.status_code >= 400 or not r.json()["fired"]:
            await asyncio.sleep(0.5)
    else:
        raise RuntimeError(f"04's game never closed: {r.status_code} {r.text[:200]}")
    await run.P.want(["Play again"])
    if await run.P.seen(60) is None:
        raise LookupError("04's game closed, but its end board never showed")
    await run.quiet()
    await run.tap("play again", "^Play again$", ["Start the game"])
