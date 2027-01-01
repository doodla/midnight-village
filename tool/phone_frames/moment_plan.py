"""Which moments to time and how to name them in a comparison."""

from tables import NAMES


def named(words, name):
    """Does `words` (comma-separated, each a case-insensitive part of a name, as
    `--moments` takes them) name this moment?"""
    parts = [w.strip().lower() for w in (words or "").split(",") if w.strip()]
    return any(w in name.lower() for w in parts)


class Enough(Exception):
    """Every moment the plan asked for is measured."""


class Lost(Exception):
    """The measured pass did not do what the map pass did at this step."""

    def __init__(self, name, why):
        super().__init__(f"{name}: {why}")
        self.name, self.why = name, why


class Plan:
    """The moments to measure (None: all) and the last of them, where the run ends."""

    def __init__(self, names=None, last=None):
        self.names = None if names is None else set(names)
        self.last = last

    def wants(self, name):
        return self.names is None or name in self.names


# Each moment in the owner's words (`just speed-verdict`'s sentence), by its name
# without the game ("g1 Drunk: ") or the leg ("guest: ").
PLAIN = {
    "first screen by a link (join)": "opening a table's link",
    "first screen by a link": "opening a table's link",
    "first screen 01 (cold)": "opening the app",
    "Start a table -> 02": "Start a table",
    "Join -> 02": "Join",
    "02 the number of seats is set (socket)": "the number of seats arriving",
    **{f"02 {n} joins (socket)": "a friend joining" for n in NAMES},
    "02 the host sets the deck (socket)": "the host's deck arriving",
    "Edit -> 03 set-up": "opening the set-up",
    "03 add a Minion": "adding a role",
    "03 take it out": "taking a role out",
    "Done -> 02": "Done on the set-up",
    "Start the game -> deal -> 04": "Start the game",
    "the host deals -> 04": "the deal arriving",
    "04 hold the card": "holding your card",
    "04 Ready": "Ready on your card",
    "04 -> night (others ready)": "the night arriving",
    "night pick Left": "picking a card at night",
    "night pick Bea": "picking a player at night",
    "night pick Cal": "picking a player at night",
    "night Swap": "Swap at night",
    "night See": "See at night",
    "night Copy": "Copy at night",
    "night -> talk (window closes)": "the talk arriving",
    "08 hold My night": "holding My night",
    "08 Ready to vote": "Ready to vote",
    "08 -> 09 vote (others ready)": "the vote arriving",
    "09 pick Bea": "picking a name to vote",
    "09 Vote for": "Vote for",
    "09 -> end board reveal": "the end board arriving",
    "Play again -> 02": "Play again",
    "the host plays again -> 02": "the next game arriving",
}


def plain(name):
    """The owner's words for a moment (its name when it has none yet)."""
    return PLAIN.get(name.split(": ", 1)[-1], name)
