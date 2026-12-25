"""
A Leave or a Play again held up on a bad line never acts on a later game.

Either may carry ``"after_game"``: the game the phone knew of when the player tapped,
as ``GET /me/table/`` names it (``GameHooks.member_game``: the table's newest game, if
this player plays in it), or null when it knew of none. Under the Lobby lock the
server asks the same hook. Another answer means the table was dealt a game the tap was
not meant for: ``409 game_dealt``, and nothing changes. The deal takes that lock too,
so the answer cannot change before the request is done.

Left out is not null: that phone does not know, and is not asked about.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any

from rest_framework import status
from rest_framework.response import Response

from . import games
from .models import Lobby

FIELD = "after_game"
DEALT_CODE = "game_dealt"
DEALT_DETAIL = "The table has dealt since that tap."
BAD_DETAIL = "after_game must be a game's id or null."


@dataclass(frozen=True)
class AfterGame:
    """What a request carried: a game's id, or None for no game."""

    game_id: str | None

    def dealt_since(self, lobby: Lobby, user_id: int) -> bool:
        """Whether the player's game at this table is another one now. One query; the
        caller holds the Lobby row lock."""
        game = games.hooks_for(lobby).member_game(lobby, user_id)
        return self.game_id != (None if game is None else game["game_id"])


def read(data: Any) -> tuple[AfterGame | None, Response | None]:
    """The request's ``after_game``: (None, None) when left out; a 400
    ``bad_request`` when it is neither null nor a string."""
    if not isinstance(data, dict) or FIELD not in data:
        return None, None
    game_id = data[FIELD]
    if game_id is not None and not isinstance(game_id, str):
        return None, Response(
            {"detail": BAD_DETAIL, "code": "bad_request"},
            status=status.HTTP_400_BAD_REQUEST,
        )
    return AfterGame(game_id), None
