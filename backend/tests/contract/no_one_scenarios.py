"""Votes for no one: a pick of no one not yet given, then two games where
"No one" has the most votes (outright, then tied with a player).

One six-player table, recorded after every other table (``record_all`` calls
it last), so no earlier sample's ids, codes or clocks move.
"""

from __future__ import annotations

from .recorder import Recording, Table
from .scenarios import (
    CREATE,
    ME,
    RESULTS,
    SIX,
    SIX_CENTER,
    SIX_DEALT,
    VOTE,
    _choose_night,
    _deal_table,
    _join,
    _sign_in,
    _to_vote,
)


def _give(t: Table, votes: dict[str, str | None]) -> None:
    """Every phone gives its vote 30 s into the vote (None: no one); the last
    reveals."""
    t.clock.advance(30)
    for voter, target in votes.items():
        chosen = None if target is None else t.pid(target)
        t.call("POST", voter, VOTE, {"target_player_id": chosen, "lock": True})


def no_one_table(run: Recording) -> None:
    """The lobby code is taken from the create's answer (as the pass table's)."""
    t = run.table()
    _sign_in(t, SIX)
    created = t.call("POST", "Ana", CREATE, {"game_type": "onuw", "defaults": "v2"})
    t.code = created["code"]
    _join(t, SIX[1:])

    _deal_table(t, SIX_DEALT, SIX_CENTER, again=False)
    _choose_night(t, SIX, {})
    _to_vote(t, SIX)
    t.record(
        "game/vote_picked_no_one",
        "POST",
        "Ana",
        VOTE,
        {"target_player_id": None, "lock": False},
        status=200,
        about="A pick of no one: the answer echoes the pick (null).",
    )
    t.record(
        "game/me_voting_no_one_picked",
        "GET",
        "Ana",
        ME,
        status=200,
        about="/me/ with a pick of no one that is not given yet "
        "(`my_vote.target_player_id` null, `locked` false).",
    )
    _give(
        t,
        {
            "Ana": None,
            "Ben": None,
            "Cleo": None,
            "Dev": None,
            "Esme": "Dev",
            "Fin": "Cleo",
        },
    )
    t.record(
        "game/results_no_one_wins",
        "GET",
        "Ana",
        RESULTS,
        status=200,
        about="Four of six vote for no one: nobody dies (`voted_no_one` on each); "
        "a Werewolf is at the table, so the Werewolves win.",
    )

    _deal_table(t, SIX_DEALT, SIX_CENTER)
    _choose_night(t, SIX, {})
    _to_vote(t, SIX)
    _give(
        t,
        {
            "Ana": None,
            "Ben": "Esme",
            "Cleo": "Dev",
            "Dev": None,
            "Esme": "Dev",
            "Fin": "Ana",
        },
    )
    t.record(
        "game/results_no_one_ties",
        "GET",
        "Ana",
        RESULTS,
        status=200,
        about="No one and Dev tie on two votes each: Dev dies, no one adds no death; "
        "the Werewolves win.",
    )
