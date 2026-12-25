"""A player changes their own name at a waiting table, and the refusals.

One three-player table, a stranger and a second table, recorded after every other table
(``record_all`` calls it last), so no earlier sample's ids, codes or clocks move.
"""

from __future__ import annotations

from .recorder import Recording
from .scenarios import CREATE, JOIN, _deal_table, _join, _sign_in

RENAME = "/lobbies/{code}/rename/"
THREE = ["Ana", "Bne", "Cleo"]


def rename_table(run: Recording) -> None:
    """The lobby code is taken from the create's answer (as the pass table's)."""
    t = run.table()
    _sign_in(t, [*THREE, "Zoe", "ANA"])
    created = t.call("POST", "Ana", CREATE, {"game_type": "onuw", "defaults": "v2"})
    t.code = created["code"]
    _join(t, THREE[1:])

    t.record(
        "lobby/renamed",
        "POST",
        "Bne",
        RENAME,
        {"display_name": "Ben"},
        status=200,
        about="A player changes their own name: the table's body, which every phone "
        "there hears as `lobby_update`.",
    )
    t.record(
        "lobby/rename_no_name",
        "POST",
        "Bne",
        RENAME,
        {"display_name": ""},
        status=400,
        about="A rename with no name (or one a new guest could not have).",
    )
    t.record(
        "lobby/rename_name_taken",
        "POST",
        "Bne",
        RENAME,
        {"display_name": "ana", "names_apart": True},
        status=409,
        about="A rename to the name of somebody else at this table: nothing changes.",
    )
    t.record(
        "lobby/join_name_taken",
        "POST",
        "ANA",
        JOIN,
        {"names_apart": True},
        status=409,
        about="Joining under the name of somebody at the table: nothing changes.",
    )
    t.record(
        "lobby/rename_not_member",
        "POST",
        "Zoe",
        RENAME,
        {"display_name": "Zed"},
        status=403,
        about="A rename at a table you are not at.",
    )
    _deal_table(
        t,
        {"Ana": "Seer", "Bne": "Werewolf", "Cleo": "Villager"},
        ["Robber", "Troublemaker", "Villager"],
        again=False,
    )
    t.record(
        "lobby/rename_in_game",
        "POST",
        "Bne",
        RENAME,
        {"display_name": "Benno"},
        status=409,
        about="A rename once the game is dealt: nothing changes.",
    )
    other = t.call("POST", "Bne", CREATE, {"game_type": "onuw", "defaults": "v2"})
    t.code = other["code"]
    t.record(
        "lobby/rename_in_another_game",
        "POST",
        "Bne",
        RENAME,
        {"display_name": "Benno"},
        status=409,
        about="A rename at a waiting table by someone who plays in a running game "
        "at another: nothing changes.",
    )
