"""One player's own read of their game: every step of ``GET /me/``, in one place.

Two callers: the endpoint (``views.GameMeView``), and the game socket as it opens for a
phone that is behind the table (``GameConsumer._view_at_opening``). Who may read, and
what they are shown, is decided here for both.
"""

from __future__ import annotations

from typing import Any

from django.core.exceptions import ValidationError

from . import game_presence
from .models import Game, PlayerRole
from .own_view import me_body
from .repair import lazy_repair


class NoSuchGameError(Exception):
    """No game has this id."""


class NotAPlayerError(Exception):
    """This user has no seat in the game."""


def read_me(game_id: Any, user: Any) -> dict[str, Any]:
    """``user``'s own view of ``game_id``: the body of ``GET /me/``. Raises
    ``NoSuchGameError`` or ``NotAPlayerError``.

    On a socket that is opening, the player was just marked as here (``game_presence.
    register_connection``), so ``opened_by_reading`` finds nothing to do and asks the
    database nothing."""
    try:
        game = Game.objects.select_related("lobby").get(id=game_id)
    except (Game.DoesNotExist, ValueError, ValidationError) as error:
        raise NoSuchGameError from error
    try:
        player_role = PlayerRole.objects.get(game=game, user=user)
    except PlayerRole.DoesNotExist as error:
        raise NotAPlayerError from error

    all_player_roles = game_presence.opened_by_reading(game, player_role)
    if all_player_roles is None:
        all_player_roles = list(game.player_roles.select_related("user").all())

    # The lazy repair (``repair.py``: a lost practice move, a lost or unregistered
    # timer), also run by the game socket's heartbeat; this read shows the game
    # after it.
    reread = lazy_repair(game, all_player_roles)
    if reread is not None:
        player_role.refresh_from_db()
        all_player_roles = reread

    return me_body(game, player_role, all_player_roles)
