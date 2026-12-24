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


EVENINGS: dict = {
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


def copies(role, then=None, how=None, **more):
    """Ada the Doppelganger copies Bea's `role`; Cal robs Dan when there is a Robber left.
    `how` she copies: "by_server" leaves it to the clock, "left" taps that late."""
    third = "Troublemaker" if role == "Robber" else "Robber"
    roles = {"Ada": "Doppelganger", "Bea": role, "Cal": third, "Dan": "Villager"}
    centre = ["Insomniac" if role == "Seer" else "Seer", "Villager", "Werewolf"]
    if role == "Mason":  # Masons come in pairs
        centre[1] = "Mason"
    acts: dict = {"Ada": {"copy": "Bea", "then": then, **(how or {})}}
    acts["Cal"] = ["Bea", "Dan"] if third == "Troublemaker" else "Dan"
    acts |= {"Bea": 1} if role == "Drunk" else {}
    said = {"Ada": "Bea", "Bea": "Ada", "Cal": "Ada", "Dan": "Ada"}
    return g(roles, centre, acts, said, **more)


# Every role she can copy, three to an evening, four at the table. She is hanged in most,
# so the end says what the card she copied counts as.
FOUR = ["Ada", "Bea", "Cal", "Dan"]
EVENINGS["copies_seer"] = {
    "players": FOUR,
    "games": [copies("Seer", "Dan"), copies("Seer", [0, 2]), copies("Insomniac")],
}
EVENINGS["copies_movers"] = {
    "players": FOUR,
    "games": [
        copies("Drunk", 2),
        copies("Troublemaker", ["Bea", "Dan"]),
        copies("Mason"),
    ],
}
EVENINGS["copies_quiet"] = {
    "players": FOUR,
    "games": [copies("Hunter"), copies("Tanner"), copies("Villager")],
}
EVENINGS["copies_wolves"] = {
    "players": FOUR,
    "games": [copies("Werewolf"), copies("Minion"), copies("Robber", "Dan")],
}

# Two on her team have typed the same name; she copies one of them.
EVENINGS["one_name"] = {
    "players": FOUR,
    "shown": {"Cal": "Sam", "Dan": "Sam"},
    "games": [
        g(
            {"Ada": "Doppelganger", "Bea": "Seer", "Cal": role, "Dan": role},
            ["Villager", other, "Villager"],
            {"Ada": {"copy": "Cal", "then": None}, "Bea": [0, 1]},
            {"Ada": "Bea", "Bea": "Ada", "Cal": "Ada", "Dan": "Ada"},
        )
        for role, other in (("Werewolf", "Robber"), ("Mason", "Werewolf"))
    ],
}

# The card that tells her who she became: the server copying for her, her own tap with
# 3 and with 1 s left, a reload while the card is up.
BRIEF = {"night_wave_seconds": 30}
EVENINGS["became"] = {
    "players": FOUR,
    "games": [
        copies("Villager", how={"by_server": True}, lengths=BRIEF),
        copies("Robber", "Dan", how={"left": 3}, lengths=BRIEF),
        copies("Minion", how={"left": 1}, lengths=BRIEF),
        copies("Troublemaker", ["Bea", "Dan"], plan={("Ada", "became"): "reload"}),
    ],
}

# A phone reloaded, or the game opened in a second tab, at each moment of a game.
MOMENTS = [
    ("Bea", "lobby"),
    ("Ada", "card down"),
    ("Bea", "card up"),
    ("Cal", "card seen"),
    ("Dan", "night"),
    ("Bea", "half picked"),
    ("Cal", "chosen"),
    ("Ada", "talk"),
    ("Dan", "ready to vote"),
    ("Cal", "name picked"),
    ("Bea", "voted"),
    ("Ada", "end"),
]
SAT = (
    {"Ada": "Seer", "Bea": "Troublemaker", "Cal": "Robber", "Dan": "Werewolf"},
    ["Werewolf", "Villager", "Drunk"],
    {"Ada": "Dan", "Bea": ["Ada", "Dan"], "Cal": "Bea", "Dan": 1},
    {"Ada": "Dan", "Bea": "Ada", "Cal": "Ada", "Dan": "Cal"},
)
for word, act in (("reloads", "reload"), ("tabs", "second_tab")):
    EVENINGS[word] = {
        "players": FOUR,
        "games": [
            g(
                *SAT,
                plan=dict.fromkeys(MOMENTS, act),
                lengths={"night_wave_seconds": 180},
            )
        ],
    }

# The network gone while the player goes on tapping: 5 s at every moment, 40 s at one
# moment each.
EVENINGS["cuts_short"] = {
    "players": FOUR,
    "games": [
        g(
            *SAT,
            plan=dict.fromkeys(MOMENTS, ("cut", (5,))),
            lengths={"night_wave_seconds": 180},
        )
    ],
}
LONG = [
    [("Ada", "card down"), ("Bea", "night"), ("Cal", "talk"), ("Dan", "voted")],
    [
        ("Bea", "card seen"),
        ("Cal", "half picked"),
        ("Dan", "chosen"),
        ("Ada", "name picked"),
    ],
]
EVENINGS["cuts_long"] = {
    "players": FOUR,
    "games": [
        g(
            *SAT,
            plan=dict.fromkeys(moments, ("cut", (40,))),
            lengths={"night_wave_seconds": 180},
        )
        for moments in LONG
    ],
}

# The network gone as the host deals. The others take 10 s over their card and 10 s over
# their choice, as people do. Does the one who dropped get their card and their choice?
# `deal_quiet_`: the browser is never told that the line went or came back.
CUTS: dict = {f"deal_cut_{n}": ("cut", (n,)) for n in (5, 20, 40)}
CUTS |= {f"deal_quiet_{n}": ("cut", (n,), False) for n in (5, 20, 40)}
# `deal_kept_`: the same network again, so what was open goes on, late.
CUTS |= {f"deal_kept_{n}": ("cut", (n,), False, True) for n in (5, 20, 40)}
# `deal_moved_`: Wi-Fi to mobile data; the browser is told and drops its old requests.
CUTS |= {f"deal_moved_{n}": ("cut", (n,), True, False, True) for n in (5, 20, 40)}
CUTS["deal_flicker"] = ("cut", (4, 4, 4))
# Someone who never opens the game: their phone gone before the deal, or as it is dealt.
CUTS |= {"never_shut": ("shut",), "never_dark": ("go_dark",)}
for word, cut in CUTS.items():
    EVENINGS[word] = {
        "players": FOUR,
        "games": [
            g(
                *SAT,
                plan={("Bea", "deal"): cut},
                pace=10,
                watched=True,
                lengths={"disconnect_grace_seconds": 25, "night_wave_seconds": 120},
            )
        ],
    }

# The network gone 5 s just as "Ready to vote" is tapped, and tapped while it is gone:
# does the table still go on to the vote? By `cut`'s three ways of coming back.
for word, how in (
    ("told", ()),
    ("kept", (False, True)),
    ("moved", (True, False, True)),
):
    EVENINGS[f"ready_{word}"] = {
        "players": FOUR,
        "games": [
            g(
                *SAT,
                plan={
                    ("Dan", "ready to vote"): ("cut", (5,), *how),
                    ("Ada", "talk"): ("cut", (5,), *how),
                },
            )
        ],
    }


def small(names, wolf, robber):
    """A plain game for whoever is there: `robber` robs `wolf`, who is hanged as a Robber."""
    rest = [n for n in names if n not in (wolf, robber)]
    roles = {wolf: "Werewolf", robber: "Robber", rest[0]: "Seer"}
    roles |= dict.fromkeys(rest[1:], "Villager")
    acts = {wolf: 1, robber: wolf, rest[0]: robber}
    votes = dict.fromkeys(names, wolf) | {wolf: robber}
    return roles, ["Werewolf", "Villager", "Drunk"], acts, votes


# People come and go: Eve tries a table that is playing, then joins it; a guest leaves the
# end board; the host leaves the end board; the next host leaves the table.
EVENINGS["come_and_go"] = {
    "players": [*FOUR, "Eve"],
    "later": ["Eve"],
    "games": [
        g(*small(FOUR, "Bea", "Cal"), knocks=["Eve"]),
        g(
            *small(["Ada", "Bea", "Dan", "Eve"], "Eve", "Dan"),
            at_end=[("Cal", "leave")],
            at_table=[("Eve", "join")],
        ),
        g(
            *small(["Bea", "Cal", "Dan", "Eve"], "Dan", "Eve"),
            at_end=[("Ada", "leave")],
            at_table=[("Cal", "join")],
        ),
        g(
            *small(["Cal", "Dan", "Eve"], "Cal", "Dan"),
            at_table=[("Bea", "leave")],
        ),
    ],
}

# The line lost for 5 s the moment before "Ready" on Your card (Bea) and before the vote
# is given (Cal), by the same three ways of coming back.
for word, how in (
    ("told", ()),
    ("kept", (False, True)),
    ("moved", (True, False, True)),
):
    EVENINGS[f"given_{word}"] = {
        "players": FOUR,
        "games": [
            g(
                *SAT,
                plan={
                    ("Bea", "ready"): ("cut", (5,), *how),
                    ("Cal", "vote"): ("cut", (5,), *how),
                },
            )
        ],
    }

# The vote lost the same way, and nobody taps "Try again": is it there at the count?
for word, how in (("told", ()), ("moved", (True, False, True))):
    EVENINGS[f"vote_left_{word}"] = {
        "players": FOUR,
        "games": [
            g(
                *SAT,
                plan={("Cal", "vote"): ("cut", (5,), *how)},
                taps_again=False,
                lengths={"voting_seconds": 60},
            )
        ],
    }

# The line lost as a name is picked, so the pick and then the vote go into it; and as the
# Troublemaker swaps, for 5 s and 40 s, with a second tap when offered and without.
for left in ("", "_left"):
    for name, plan in {
        "pick": {("Cal", "name picked"): ("cut", (5,))},
        "swap_5": {("Bea", "choice"): ("cut", (5,))},
        "swap_40": {("Bea", "choice"): ("cut", (40,))},
    }.items():
        EVENINGS[f"lost_{name}{left}"] = {
            "players": FOUR,
            "games": [
                g(
                    *SAT,
                    plan=plan,
                    taps_again=not left,
                    lengths={
                        "voting_seconds": 60,
                        # Longer than the line is gone, or nothing could be sent again.
                        "night_wave_seconds": 100 if "40" in name else 40,
                    },
                )
            ],
        }

# The other taps that change a game, lost for 40 s: the Robber's, the Drunk's, the
# Doppelganger's copy (her window made long enough to be told again), Ready on Your card.
DRUNK = (
    {"Ada": "Seer", "Bea": "Troublemaker", "Cal": "Robber", "Dan": "Drunk"},
    ["Werewolf", "Villager", "Insomniac"],
    {"Ada": "Cal", "Bea": ["Ada", "Cal"], "Cal": "Bea", "Dan": 0},
    {"Ada": "Dan", "Bea": "Dan", "Cal": "Dan", "Dan": "Ada"},
)
for left in ("", "_left"):
    long = {"voting_seconds": 60, "night_wave_seconds": 100}
    long["night_doppelganger_window_seconds"] = 75
    more = {"taps_again": not left, "lengths": long}
    for name, game in {
        "rob_40": g(*SAT, plan={("Cal", "choice"): ("cut", (40,))}, **more),
        "drunk_40": g(*DRUNK, plan={("Dan", "choice"): ("cut", (40,))}, **more),
        "copy_40": copies("Hunter", plan={("Ada", "choice"): ("cut", (40,))}, **more),
        "ready_40": g(*SAT, plan={("Bea", "ready"): ("cut", (40,))}, **more),
    }.items():
        EVENINGS[f"lost_{name}{left}"] = {"players": FOUR, "games": [game]}

# The same lost taps at a table whose vote, or talk, has no clock at all ("No clock" on
# the deck screen): nothing but this phone's tap can end the stage.
EVENINGS["no_clock_vote"] = {
    "players": FOUR,
    "games": [
        g(
            *SAT,
            plan={("Cal", "vote"): ("cut", (5,))},
            taps_again=False,
            lengths={"voting_seconds": 0},
        )
    ],
}
EVENINGS["no_clock_talk"] = {
    "players": FOUR,
    "games": [
        g(
            *SAT,
            plan={("Cal", "ready to vote"): ("cut", (5,))},
            taps_again=False,
            lengths={"discussion_seconds": 0},
        )
    ],
}

# The swap lost as the phone changes network, and on a line whose connections live on.
for word, how in (("kept", (False, True)), ("moved", (True, False, True))):
    EVENINGS[f"lost_swap_{word}"] = {
        "players": FOUR,
        "games": [
            g(
                *SAT,
                plan={("Bea", "choice"): ("cut", (5,), *how)},
                taps_again=False,
                lengths={"voting_seconds": 60, "night_wave_seconds": 40},
            )
        ],
    }

# A Choose whose first copy is lost: "Try again" while the app's own second copy is out,
# and a second copy the server refuses, after which the player chooses once more.
for word, refused in (("copy_out", False), ("refused", True)):
    EVENINGS[f"choose_{word}"] = {
        "players": FOUR,
        "games": [
            g(
                *SAT,
                plan={("Bea", "choice"): ("hold_choose", refused)},
                taps_again=not refused,
                lengths={"voting_seconds": 60, "night_wave_seconds": 100},
            )
        ],
    }

# A phone whose line is gone while the table moves to the next stage: how long after the
# line is back does it show the right screen? By `cut`'s ways of coming back.
for word, how in (("told", ()), ("kept", (False, True))):
    for seconds in (5, 40):
        cut = ("cut", (seconds,), *how)
        EVENINGS[f"missed_{word}_{seconds}"] = {
            "players": FOUR,
            "games": [
                g(
                    *SAT,
                    plan=plan,  # the most the table waits: a stage missed, not a turn
                    lengths={"night_wave_seconds": 120, "disconnect_grace_seconds": 60},
                )
                for plan in (
                    {("Ada", "look over"): cut, ("Cal", "talk over"): cut},
                    {("Bea", "night over"): cut, ("Dan", "vote over"): cut},
                )
            ],
        }

# Nobody there to end a talk with no clock: the ready ones' lines go, then Cal's, who is
# not ready; Ada is back first, Cal last or never. And everyone gone in one moment; and
# a phone that read the game and died before its socket.
# The server's ping notices a dead line after 30 to 52 s: 25 s later is surely the last.
for word, cal, ada in (
    ("last_back", (12, 99), 87),
    ("last_never", (12, None), 87),
    ("later_never", (25, None), 90),
    ("at_once", (0, 99), 87),
):
    EVENINGS[f"all_gone_{word}"] = {
        "players": FOUR,
        "games": [
            g(
                *SAT,
                all_gone={
                    "Ada": (0, ada),
                    "Bea": (0, ada + 5),
                    "Dan": (0, ada + 8),
                    "Cal": cal,
                },
                lengths={"discussion_seconds": 0, "disconnect_grace_seconds": 15},
            )
        ],
    }
EVENINGS["reads_and_dies"] = {
    "players": FOUR,
    "games": [
        g(
            *SAT,
            plan={("Bea", "deal"): "read_and_die"},
            reads_and_dies="Bea",
            watched=True,
            lengths={
                "discussion_seconds": 0,
                "disconnect_grace_seconds": 15,
                "card_look_seconds": 60,
                "night_wave_seconds": 60,
            },
        )
    ],
}

# A guest leaves on a line that is gone or just back, from the end board and from the
# table, and the others deal: nothing of the next game may reach the one who left.
for word, first, second in (
    ("recovering", "leave recovering", "leave offline"),
    ("offline", "leave offline", "leave recovering"),
    ("unread", "leave unread", "leave unread"),
):
    EVENINGS[f"leaves_{word}"] = {
        "players": [*FOUR, "Eve"],
        "games": [
            g(*small([*FOUR, "Eve"], "Bea", "Cal")),
            g(
                *small(["Ada", "Bea", "Dan", "Eve"], "Eve", "Dan"),
                at_end=[("Cal", first)],
            ),
            g(*small(["Ada", "Bea", "Eve"], "Bea", "Eve"), at_table=[("Dan", second)]),
        ],
    }

# Everyone holds their own card at night: two Werewolves, two Masons and the Minion; one of
# each; a Minion with no Werewolf. Then the same with names as long as a name may be.
FIVE = [*FOUR, "Eve"]


def held(roles, centre, acts, votes):
    return g(
        dict(zip(FIVE, roles, strict=True)),
        centre,
        acts,
        votes,
        plan={(n, "hold my card"): 5 for n in FIVE},
        lengths={"night_wave_seconds": 150, "night_min_window_seconds": 120},
    )


for word, names in (
    ("held", {}),
    ("held_long", {n: f"{n} Maximiliana Wood"[:20] for n in FIVE}),
):
    EVENINGS[word] = {
        "players": FIVE,
        "shown": names,
        "games": [
            held(
                ["Werewolf", "Werewolf", "Mason", "Mason", "Minion"],
                ["Seer", "Villager", "Villager"],
                {},
                {"Ada": "Cal", "Bea": "Cal", "Cal": "Ada", "Dan": "Ada", "Eve": "Cal"},
            ),
            held(
                ["Werewolf", "Villager", "Mason", "Seer", "Minion"],
                ["Mason", "Werewolf", "Villager"],
                {"Ada": 1, "Dan": "Ada"},
                {"Ada": "Cal", "Bea": "Ada", "Cal": "Ada", "Dan": "Ada", "Eve": "Cal"},
            ),
            held(
                ["Villager", "Villager", "Insomniac", "Seer", "Minion"],
                ["Werewolf", "Werewolf", "Villager"],
                {"Dan": "Eve"},
                {"Ada": "Eve", "Bea": "Eve", "Cal": "Eve", "Dan": "Eve", "Eve": "Ada"},
            ),
        ],
    }

EVENINGS["held_at_once"] = EVENINGS["held"] | {"at_once": True}

# Leave, Play again and Start the game, each tapped on a line just gone for 5 s; with a
# second tap, and (`_left`) without one for a minute.
for word, again in (("table_taps", True), ("table_taps_left", False)):
    EVENINGS[word] = {
        "players": FOUR,
        "games": [g(*small(FOUR, "Bea", "Cal"))],
        "table_taps": again,
    }

# Sets of evenings played by one name. lost_taps: every tap the table waits for goes into
# a dead line and nobody taps again; each must land by itself. The same run before and
# after a change: `tool/playtest/run.sh --h2 8014 lost_taps --times 2`.
SETS = {
    # A stage with no clock and phones that are gone, or here and silent.
    "no_clock": [
        "all_gone_last_back",
        "all_gone_last_never",
        "all_gone_later_never",
        "all_gone_at_once",
        "reads_and_dies",
        "no_clock_vote",
    ],
    # What a phone shows when it is back: after a missed stage, a missed deal, a reload.
    "comes_back": [
        "missed_told_5",
        "missed_told_40",
        "missed_kept_5",
        "missed_kept_40",
        "deal_cut_5",
        "deal_cut_40",
        "deal_kept_5",
        "deal_kept_40",
        "reloads",
        "cuts_short",
        "leaves_recovering",
        "leaves_offline",
    ],
    "lost_taps": [
        "lost_ready_40_left",
        "lost_copy_40_left",
        "lost_swap_5_left",
        "lost_swap_40_left",
        "lost_rob_40_left",
        "lost_drunk_40_left",
        "vote_left_told",
        "lost_pick_left",
        "no_clock_talk",
        "no_clock_vote",
        "lost_swap_moved",
        "lost_swap_kept",
    ],
}
