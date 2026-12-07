"""The end board: a member's "Play again" mark, and leaves told to the game's phones.

Once a table's newest game is over its phones show the end board and listen on that
game's socket group (``GameHooks.end_board``), not the lobby's. A member who played
in it may mark that they want another game and take the mark back
(``POST /lobbies/<code>/again/``, a target: the same value twice is as once); the
game's phones hear ``again.mark`` after commit. A leave while the newest game is over
is told there too (``player.left``), between Play again and the next deal included.
Both are public, like the rest of the end board, and neither moves or holds anyone.

The mark is stored as the id of the game it answers (``LobbyMember.again_after``), so
it shows on that game's board only, and the deal clears it (``clear_marks``).
"""

from __future__ import annotations

from collections.abc import Iterable
from typing import Any

from django.db import transaction

from apps.core import games
from apps.core.effects import send_after_commit
from apps.core.lobbies import touch
from apps.core.models import Lobby, LobbyMember


class MarkError(Exception):
    """A mark refused: the HTTP status, a generic ``code`` and its words."""

    def __init__(self, status_code: int, code: str, detail: str) -> None:
        super().__init__(detail)
        self.status_code = status_code
        self.code = code
        self.detail = detail


def set_mark(code: str, user_id: int, again: bool) -> dict[str, Any]:
    """Set (``again``) or clear the caller's mark on the table's finished game and
    return what is stored, ``{"player_id", "again"}``. A change is told to the game's
    phones after commit; the same value again changes and tells nothing.

    Lobby row lock first, as play again and the deal take it, so a mark never lands
    once the table is waiting again. Raises MarkError: 404 unknown table; 403
    ``not_in_lobby`` for anyone not at the table who played the game; 409
    ``wrong_stage`` unless the table is at its newest game's end."""
    with transaction.atomic():
        lobby = Lobby.objects.select_for_update().filter(code=code).first()
        if lobby is None:
            raise MarkError(404, "not_found", "Lobby not found.")
        member = LobbyMember.objects.filter(lobby=lobby, user_id=user_id).first()
        board = games.hooks_for(lobby).end_board(lobby)
        if member is None:
            raise MarkError(403, "not_in_lobby", "You are not in this lobby.")
        if board is None or lobby.status != Lobby.Status.FINISHED:
            raise MarkError(409, "wrong_stage", "The game is not at its end.")
        if user_id not in board.players:
            raise MarkError(403, "not_in_lobby", "You are not in this lobby.")
        stored = board.game_id if again else ""
        told = {"player_id": user_id, "again": again}
        if member.again_after != stored:
            LobbyMember.objects.filter(pk=member.pk).update(again_after=stored)
            touch(lobby.pk)
            send_after_commit([(board.group, {"type": "again.mark", **told})])
    return told


def tell_left(lobby: Lobby, user_id: int) -> None:
    """A member left: if the table's newest game is over, its phones hear it after
    commit. The caller holds the Lobby row lock inside its atomic block."""
    board = games.hooks_for(lobby).end_board(lobby)
    if board is not None:
        send_after_commit(
            [(board.group, {"type": "player.left", "player_id": user_id})]
        )


def clear_marks(members: Iterable[LobbyMember]) -> None:
    """The deal: no mark outlives the game it answered. Writes only when someone
    marked, so a deal with no marks costs nothing."""
    marked = [m.pk for m in members if m.again_after]
    if marked:
        LobbyMember.objects.filter(pk__in=marked).update(again_after="")
