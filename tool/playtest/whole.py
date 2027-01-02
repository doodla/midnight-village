"""The checklist's whole evenings (docs/specs/checklist.md, part A): two games in a row at a
table of 3, of 6 and of 10. Between them every one of the 12 roles is dealt and does its part."""

from evenings import EVENINGS, g

TEN = ["Ada", "Bea", "Cal", "Dan", "Eve", "Fay", "Gil", "Hal", "Ivy", "Jon"]


def dealt(kinds):
    return dict(zip(TEN, kinds.split(), strict=False))


def votes(said):
    """Ada's vote first; `-` is for no one."""
    return {n: None if v == "-" else v for n, v in dealt(said).items()}


EVENINGS["whole_3"] = {
    "players": TEN[:3],
    "games": [
        g(  # the Robber takes the Werewolf, and is hanged
            dealt("Werewolf Seer Robber"),
            ["Werewolf", "Villager", "Troublemaker"],
            {"Ada": 1, "Bea": [0, 2], "Cal": "Ada"},
            votes("Cal Cal Ada"),
        ),
        g(  # one vote each: nobody hangs, and there is no Werewolf
            dealt("Troublemaker Drunk Insomniac"),
            ["Villager", "Werewolf", "Seer"],
            {"Ada": ["Bea", "Cal"], "Bea": 0},
            votes("Bea Cal Ada"),
        ),
    ],
}
EVENINGS["whole_6"] = {
    "players": TEN[:6],
    "games": [
        g(  # a tie: the Tanner and the Hunter, whose pick dies too
            dealt("Doppelganger Werewolf Minion Tanner Hunter Seer"),
            ["Werewolf", "Villager", "Robber"],
            {"Ada": {"copy": "Fay", "then": "Bea"}, "Bea": 1, "Fay": "Bea"},
            votes("Dan Dan Eve Eve Bea Cal"),
        ),
        g(  # no one is chosen by half the table
            dealt("Mason Mason Werewolf Robber Troublemaker Villager"),
            ["Werewolf", "Drunk", "Seer"],
            {"Cal": 0, "Dan": "Cal", "Eve": ["Ada", "Fay"]},
            votes("Dan Dan - Cal - -"),
        ),
    ],
}
EVENINGS["whole_10"] = {
    "players": TEN,
    "games": [
        g(
            dealt(
                "Doppelganger Werewolf Werewolf Minion Mason"
                " Seer Robber Troublemaker Drunk Insomniac"
            ),
            ["Mason", "Tanner", "Hunter"],
            {
                "Ada": {"copy": "Gil", "then": "Bea"},
                "Fay": "Jon",
                "Gil": "Cal",
                "Hal": ["Jon", "Dan"],
                "Ivy": 1,
            },
            votes("Gil Ada Gil Ada Ada Gil Ada Gil Gil Ada"),
        ),
        g(
            dealt(
                "Villager Villager Werewolf Werewolf Mason Mason Seer Robber Tanner Hunter"
            ),
            ["Drunk", "Insomniac", "Minion"],
            {"Gil": "Cal", "Hal": "Ivy"},
            votes("Cal Cal Ivy Ivy Cal Cal Cal Cal Ada Cal"),
        ),
    ],
}
