"""The evenings the playtester plays: who sits down, what each is dealt and does.

`acts` is what a player picks at night (reckon.py), `votes` whom they vote for (None: no one).
"""

LENGTHS = {
    "card_look_seconds": 120,
    "night_wave_seconds": 60,
    "night_min_window_seconds": 0,
    "night_doppelganger_window_seconds": 0,
    "discussion_seconds": 300,
    "voting_seconds": 120,
}


def g(roles, centre, acts, votes, **more):
    return {"roles": roles, "centre": centre, "acts": acts, "votes": votes, **more}


EVENINGS = {
    # The movers on each other's cards: Robber takes the Troublemaker's, she swaps the
    # Robber with the Drunk, the Drunk takes the center. Then the Insomniac robbed.
    "movers": {
        "players": ["Ada", "Bea", "Cal", "Dan", "Eve"],
        "games": [
            g(
                {
                    "Ada": "Robber",
                    "Bea": "Troublemaker",
                    "Cal": "Drunk",
                    "Dan": "Insomniac",
                    "Eve": "Werewolf",
                },
                ["Werewolf", "Seer", "Villager"],
                {"Ada": "Bea", "Bea": ["Ada", "Cal"], "Cal": 0, "Eve": 2},
                {"Ada": "Eve", "Bea": "Eve", "Cal": "Bea", "Dan": "Eve", "Eve": "Bea"},
            ),
            g(
                {
                    "Ada": "Seer",
                    "Bea": "Robber",
                    "Cal": "Insomniac",
                    "Dan": "Troublemaker",
                    "Eve": "Drunk",
                },
                ["Werewolf", "Werewolf", "Villager"],
                {"Ada": [0, 1], "Bea": "Cal", "Dan": ["Bea", "Cal"], "Eve": 2},
                {"Ada": None, "Bea": None, "Cal": None, "Dan": None, "Eve": None},
            ),
        ],
    },
    # Minion with no Werewolf, Tanner hanged, Hunter's pick dying with them.
    "odd_endings": {
        "players": ["Ada", "Bea", "Cal", "Dan"],
        "games": [
            g(
                {"Ada": "Minion", "Bea": "Tanner", "Cal": "Hunter", "Dan": "Villager"},
                ["Werewolf", "Werewolf", "Seer"],
                {},
                {"Ada": "Dan", "Bea": "Dan", "Cal": "Dan", "Dan": "Ada"},
            ),
            g(
                {"Ada": "Minion", "Bea": "Tanner", "Cal": "Hunter", "Dan": "Werewolf"},
                ["Werewolf", "Villager", "Seer"],
                {"Dan": 0},
                {"Ada": "Cal", "Bea": "Cal", "Cal": "Bea", "Dan": "Cal"},
            ),
        ],
    },
}
