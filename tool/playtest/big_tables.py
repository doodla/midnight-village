"""The end board with many players: does it open with everyone in view, and what is not in
view, can a finger bring it there?
"""

import asyncio

from evenings import EVENINGS, FIVE, g, small
from own_taps import ACTS


async def end_board(t):
    """Each phone's board as it opens and after a drag down over it by a third of the
    screen: `opened` and `dragged` pictures, and how many pixels the board moved by."""
    for wait in (0, 2, 6):  # what stood clear at first may be covered later
        await asyncio.sleep(wait)
        await t.every(lambda p: p.shot("stands"))

    async def one(p):
        await p.shot("opened")
        size = p.page.viewport_size
        x, y = size["width"] / 2, size["height"] * 0.35
        send = p.cdp.send
        for i in range(16):
            at = [{"x": x, "y": y + i * size["height"] / 45, "force": 1}]
            kind = "touchMove" if i else "touchStart"
            await send("Input.dispatchTouchEvent", {"type": kind, "touchPoints": at})
            await asyncio.sleep(0.03)
        await send("Input.dispatchTouchEvent", {"type": "touchEnd", "touchPoints": []})
        await asyncio.sleep(2)
        await p.shot("dragged")
        t.verdicts.append(f"{p.name}: {(await p.text())[:2]}")

    for p in t.phones:  # one at a time, or a busy machine draws the drag late
        await one(p)
    await t.host.tap("^Play again")
    await asyncio.sleep(3)
    await t.every(lambda p: p.shot("host went on"), t.phones[1:])


ACTS |= {"end_board": end_board}
EIGHT = [*FIVE, "Fay", "Gil", "Hal"]
TEN = [*EIGHT, "Ivy", "Jon"]


def table_of(n, none):
    """`n` at the table; `none` of them vote for no one, the rest hang the Robber."""
    names = TEN[:n]
    roles, _, acts, votes = small(names, "Bea", "Cal")
    roles |= {"Dan": "Hunter"} | ({"Gil": "Tanner"} if n >= 8 else {})
    roles |= dict.fromkeys(names[8:], "Mason")
    votes |= dict.fromkeys(["Bea", "Fay", "Gil"][:none])
    centre = ["Werewolf", "Drunk", "Troublemaker"]
    return {
        "players": names,
        "games": [g(roles, centre, acts, votes)],
        "tables": ("end_board",),
    }


EVENINGS["six"] = table_of(6, 2)
EVENINGS["seven"] = table_of(7, 3)  # 4 votes and 3: as the fun lane's first sight of it
EVENINGS["seven_one"] = table_of(7, 0)
EVENINGS["eight"] = table_of(8, 0)
EVENINGS["ten"] = table_of(10, 3)
# Everyone but Ada for no one: the fun lane saw the lower tags slide behind the foot.
EVENINGS["seven_none"] = table_of(7, 0)
EVENINGS["seven_none"]["games"][0]["votes"] |= dict.fromkeys(EIGHT[1:7])

# What the banner says when the vote ties: two hanged, three, a tied Hunter who shoots
# Cal, one with no tie, and one tied with no one.
SIX = ["Ada", "Bea", "Cal", "Idris", "Henk", "Eve"]


def tied(votes, idris="Villager"):
    kinds = ["Seer", "Villager", "Werewolf", idris, "Villager", "Insomniac"]
    acts = {"Ada": "Bea", "Cal": 1}
    centre = ["Werewolf", "Drunk", "Robber"]
    said = dict(zip(SIX, votes, strict=True))
    return g(dict(zip(SIX, kinds, strict=True)), centre, acts, said)


EVENINGS["ties"] = {
    "players": SIX,
    "games": [
        tied(["Idris", "Idris", "Henk", "Henk", "Ada", None]),
        tied(["Idris", "Idris", "Henk", "Henk", "Ada", "Ada"]),
        tied(["Idris", "Idris", "Henk", "Cal", "Ada", "Henk"], "Hunter"),
        tied(["Idris", "Idris", "Idris", "Henk", "Idris", "Ada"]),
        tied(["Idris", "Idris", None, None, "Ada", "Bea"]),
    ],
}
