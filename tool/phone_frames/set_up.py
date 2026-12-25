"""The set-up page (03) played: a part of script.py's host leg."""

from app_words import say, starts


async def set_up(run):
    """03 and back: a role put in and taken out, Done."""
    # The deck panel is one button; its "Edit" is at the top right.
    await run.tap(
        "Edit -> 03 set-up",
        starts("TableCopy.editDeck") + "\\s",
        [say("DeckCopy.chips[1]")],
        at=(0.92, 0.15),
        screen=True,
    )
    await run.rest("03 set-up")
    take_out = say("SpokenCopy.takeOut", role="Minion")
    await run.tap("03 add a Minion", "^Minion$", [take_out])
    await run.tap(
        "03 take it out",
        starts("SpokenCopy.takeOut", role="Minion"),
        ["!" + take_out],
    )
    await run.tap(
        "Done -> 02",
        starts("DeckCopy.done"),
        [say("TableCopy.start"), say("TableCopy.needMore")],
        screen=True,
    )
