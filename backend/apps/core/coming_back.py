"""One who left a table while its game runs is back: ``join/`` by the same account.

The way back into THAT game, and only while it runs: the same seat in it, so the same
card and sign, and a new stay at the table (``joined_at``). After it, a join is a join.
Anybody else finds the table closed, as at any table that plays.

The game is locked before the Lobby (``GameHooks.seat_in_play``), so this is a transaction
of its own: the join has looked and let its locks go, and joins as anyone does if the
game was over by the time it was locked (``come_back`` returns None).
"""

from __future__ import annotations

from typing import Any, NamedTuple

from .effects import schedule_all_after_commit, send_after_commit
from .games import hooks_for
from .lobbies import add_member, announce_lobby, line_checks
from .models import Lobby, LobbyMember, User


class Back(NamedTuple):
    """The table (locked), the new seat at it and the join's answer: the lobby body, and
    ``game`` as ``GET /me/table/`` names it."""

    lobby: Lobby
    seat: LobbyMember
    body: dict[str, Any]


def come_back(seen: Lobby, user: User) -> Back | None:
    """Seat ``user`` at the table ``seen`` again. None, with nothing changed, when they
    have no seat in a game there to take again. Raises LobbyFullError. The caller holds
    the user's row and no other."""
    hooks = hooks_for(seen)
    playing = hooks.seat_in_play(seen, user.pk)
    if playing is None or not playing.is_left:
        return None
    lobby = Lobby.objects.select_for_update().filter(pk=seen.pk).first()
    if lobby is None or lobby.players.filter(user=user).exists():
        return None
    seat = add_member(lobby, user.pk, token=playing.token or None)
    body = announce_lobby(lobby)
    joined = {"type": "player.joined", "username": user.username}
    send_after_commit([(f"lobby_{lobby.code}", joined)])
    waits = playing.take_again()
    schedule_all_after_commit([*waits, *line_checks(lobby, user.pk)])
    return Back(lobby, seat, {**body, "game": hooks.member_game(lobby, user.pk)})
