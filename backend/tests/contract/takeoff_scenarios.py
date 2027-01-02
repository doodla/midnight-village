"""The host takes a friend off the table, a Leave of an older stay, and the refusals.

One three-player table, recorded after the tables before it (``record_all`` has the order),
so no earlier sample's ids, codes or clocks move.
"""

from __future__ import annotations

from typing import Any

from .recorder import Recording, Table
from .scenarios import CREATE, JOIN, _deal_table, _join, _sign_in

TAKE_OFF = "/lobbies/{code}/take-off/"
LEAVE = "/lobbies/{code}/leave/"
THREE = ["Ada", "Bo", "Cy"]


def _seat(t: Table, name: str, body: dict[str, Any]) -> dict[str, Any]:
    """What a take-off of ``name`` sends, from the lobby body the host's phone holds."""
    user_id = t.pid(name)
    joined = next(p["joined_at"] for p in body["players"] if p["user"]["id"] == user_id)
    return {"user_id": user_id, "joined_at": joined}


def takeoff_table(run: Recording) -> None:
    """The lobby code is taken from the create's answer (as the pass table's)."""
    t = run.table()
    _sign_in(t, THREE)
    created = t.call("POST", "Ada", CREATE, {"game_type": "onuw", "defaults": "v2"})
    t.code = created["code"]
    _join(t, THREE[1:])
    body = t.call("GET", "Ada", "/lobbies/{code}/")
    cy = _seat(t, "Cy", body)

    t.record(
        "lobby/take_off_not_host",
        "POST",
        "Bo",
        TAKE_OFF,
        cy,
        status=403,
        about="A take-off by someone who is not the host: nothing changes.",
    )
    t.record(
        "lobby/take_off_yourself",
        "POST",
        "Ada",
        TAKE_OFF,
        _seat(t, "Ada", body),
        status=400,
        about="The host tries to take themself off (a practice player and a body with "
        "no proper `user_id` and `joined_at` are refused with the same code).",
    )
    t.record(
        "lobby/taken_off",
        "POST",
        "Ada",
        TAKE_OFF,
        cy,
        status=200,
        about="The host takes a friend off: the table's body without them, which every "
        "phone there hears as `lobby_update`, the friend's too. That stay again: the "
        "same answer, and nothing changes.",
    )
    t.clock.advance(60)
    t.call("POST", "Cy", JOIN)
    t.record(
        "lobby/leave_another_stay",
        "POST",
        "Cy",
        LEAVE,
        {"joined_at": cy["joined_at"]},
        status=400,
        about="A leave held up on the way, by a player who has sat down again since: "
        "nothing changes.",
    )
    _deal_table(
        t,
        {"Ada": "Seer", "Bo": "Werewolf", "Cy": "Villager"},
        ["Robber", "Troublemaker", "Villager"],
        again=False,
    )
    t.record(
        "lobby/take_off_in_game",
        "POST",
        "Ada",
        TAKE_OFF,
        cy,
        status=409,
        about="A take-off while a game is on: nothing changes.",
    )
