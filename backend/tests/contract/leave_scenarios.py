"""A guest leaves the table while its game runs, and comes back into that game.

One six-player table, recorded after every other table (``record_all`` calls it last),
so no earlier sample's ids, codes or clocks move.
"""

from __future__ import annotations

from .recorder import Recording
from .scenarios import CREATE, JOIN, ME, _choose_night, _deal_table, _join, _sign_in

LEAVE = "/lobbies/{code}/leave/"
SIX = ["Ana", "Ben", "Cleo", "Dev", "Esme", "Fin"]
DEALT = ("Seer", "Robber", "Werewolf", "Villager", "Werewolf", "Insomniac")


def leave_table(run: Recording) -> None:
    """The lobby code is taken from the create's answer (as the pass table's)."""
    t = run.table()
    _sign_in(t, SIX)
    created = t.call("POST", "Ana", CREATE, {"game_type": "onuw", "defaults": "v2"})
    t.code = created["code"]
    _join(t, SIX[1:])
    _deal_table(
        t,
        dict(zip(SIX, DEALT, strict=True)),
        ["Drunk", "Troublemaker", "Villager"],
        again=False,
    )
    _choose_night(t, SIX, {})
    t.clock.advance(20)
    # The server closes a leaver's lines; the recorder's phones do not hear closes.
    t.disconnect("Fin")
    t.record(
        "lobby/leave_in_game",
        "POST",
        "Fin",
        LEAVE,
        {"after_game": t.game_id},
        status=200,
        about="A guest leaves while a game runs (here in the talk): gone for the game at "
        "once, and their lines at this table close with 4012.",
    )
    t.record_event(
        "game/progress_left",
        "Ana",
        "game",
        "progress",
        about="The count after somebody left the table during the game: `left` names "
        "those of `gone` with no seat any more. The key is absent when nobody left.",
    )
    t.record(
        "game/me_discussion_left",
        "GET",
        "Ana",
        ME,
        status=200,
        about="/me/ for another player after that: `progress` is the same count.",
    )
    t.record(
        "game/me_discussion_beside_left",
        "GET",
        "Dev",
        ME,
        status=200,
        about="/me/ in the same talk for another seat (a Villager): a phone that one is "
        "compared with.",
    )
    t.clock.advance(20)
    t.record(
        "lobby/join_back_in_game",
        "POST",
        "Fin",
        JOIN,
        status=200,
        about="The one who left joins again while that game runs: the lobby body, and "
        "`game` as `GET /me/table/` gives it. The same seat and sign in the game. "
        "Anybody else gets `lobby_closed`.",
    )
