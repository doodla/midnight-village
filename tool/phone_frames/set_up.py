"""The set-up page (03) played: a part of script.py's host leg."""

from app_words import say, starts


async def opened(run):
    # The deck panel is one button; its "Edit" is at the top right.
    await run.tap(
        "Edit -> 03 set-up",
        starts("TableCopy.editDeck") + "\\s",
        [say("DeckCopy.chips[1]")],
        at=(0.92, 0.15),
        screen=True,
    )
    await run.rest("03 set-up")


async def done(run):
    await run.tap(
        "Done -> 02",
        starts("DeckCopy.done"),
        [say("TableCopy.start"), say("TableCopy.needMore")],
        screen=True,
    )


async def set_up(run):
    """03 and back: a role put in and taken out, Done."""
    await opened(run)
    take_out = say("SpokenCopy.takeOut", role="Minion")
    await run.tap("03 add a Minion", "^Minion$", [take_out])
    await run.tap(
        "03 take it out",
        starts("SpokenCopy.takeOut", role="Minion"),
        ["!" + take_out],
    )
    await done(run)


async def quick_set_up(run, t, table):
    """03 and back: the table's five `quick` roles in and out again, ten taps by the
    clock. The table holds its game's deck before them, and is given it again after."""

    async def same():
        code = t.seen["code"]
        r = await t.bots.call("GET", f"/lobbies/{code}/", table.bots()[0])
        return r.json()["settings"]["roles"] == table.deck

    outs = [say("SpokenCopy.takeOut", role=r) for r in table.quick]
    await opened(run)
    await run.quick(
        "03 ten quick taps",
        [(f"^{r}$", out) for r, out in zip(table.quick, outs, strict=True)]
        + [
            (starts("SpokenCopy.takeOut", role=r), "!" + out)
            for r, out in zip(table.quick, outs, strict=True)
        ],
        same,
    )
    await t.settings({"deck": "custom", "roles": table.deck})
    await done(run)
