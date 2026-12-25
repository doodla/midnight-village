"""A knock on the phone of the one friend still missing, and the refusals.

One three-player table, recorded after every other table (``record_all`` calls it last),
so no earlier sample's ids, codes or clocks move.
"""

from __future__ import annotations

from .recorder import Recording
from .scenarios import (
    CREATE,
    GAME_READY,
    _choose_night,
    _deal_table,
    _join,
    _sign_in,
)

KNOCK = "/onuw/games/{game_id}/knock/"
THREE = ["Ana", "Ben", "Cleo"]


def knock_table(run: Recording) -> None:
    """The lobby code is taken from the create's answer (as the pass table's)."""
    t = run.table()
    _sign_in(t, THREE)
    created = t.call("POST", "Ana", CREATE, {"game_type": "onuw", "defaults": "v2"})
    t.code = created["code"]
    _join(t, THREE[1:])
    _deal_table(
        t,
        {"Ana": "Seer", "Ben": "Werewolf", "Cleo": "Villager"},
        ["Robber", "Troublemaker", "Villager"],
        again=False,
    )
    on_cleo = {"player_id": t.pid("Cleo")}
    t.record(
        "game/knock_wrong_stage",
        "POST",
        "Ana",
        KNOCK,
        on_cleo,
        status=409,
        about="A knock outside the talk and the vote, or for a stage that is over.",
    )
    _choose_night(t, THREE, {})
    t.clock.advance(60)
    t.call("POST", "Ana", GAME_READY, {"ready": True})
    t.record(
        "game/knock_not_ready",
        "POST",
        "Ben",
        KNOCK,
        on_cleo,
        status=409,
        about="A knock by someone who is not done in this stage.",
    )
    t.call("POST", "Ben", GAME_READY, {"ready": True})
    t.record(
        "game/knock",
        "POST",
        "Ana",
        KNOCK,
        on_cleo,
        status=200,
        about="A knock on the phone of the only one still missing: it went out.",
    )
    t.record_event(
        "game/knock",
        "Cleo",
        "game",
        "knock",
        about="Who is knocked on, to the whole table; never who knocked.",
    )
    t.record(
        "game/knock_not_sent",
        "POST",
        "Ben",
        KNOCK,
        on_cleo,
        status=200,
        about="A knock that did not go out: here one less than 5 s after the last.",
    )
    t.record(
        "game/knock_nobody",
        "POST",
        "Ana",
        KNOCK,
        {"player_id": t.pid("Ana")},
        status=400,
        about="A knock on oneself (or a practice player, or no player of this game).",
    )
