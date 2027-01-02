"""One player's own read of their game: every step of ``GET /me/``, in one place.

Two callers: the endpoint (``views.GameMeView``), and the game socket as it opens for a
phone that is behind the table (``GameConsumer._view_at_opening``). Who may read, and
what they are shown, is decided here for both.
"""

from __future__ import annotations

from typing import Any, NamedTuple

from django.core.exceptions import ValidationError

from . import game_presence
from .models import Game, PlayerRole
from .own_view import me_body
from .repair import lazy_repair


class NoSuchGameError(Exception):
    """No game has this id."""


class NotAPlayerError(Exception):
    """This user has no seat in the game, or left the table during it."""


class MyRead(NamedTuple):
    """A player's own view and what it was built from: ``game`` and all its rows in
    seat order, ``user`` loaded."""

    body: dict[str, Any]
    game: Game
    player_roles: list[PlayerRole]


def read_me(game_id: Any, user: Any) -> dict[str, Any]:
    """The body of ``GET /me/`` (``read``)."""
    return read(game_id, user).body


def read(game_id: Any, user: Any) -> MyRead:
    """``user``'s own view of ``game_id``, and the rows it shows. Raises
    ``NoSuchGameError`` or ``NotAPlayerError``.

    On a socket that is opening, a player already marked as here (``game_presence.
    register_connection``) costs nothing in ``opened_by_reading``. A socket that takes
    actions reads first: there this read is what marks them."""
    try:
        game = Game.objects.select_related("lobby").get(id=game_id)
    except (Game.DoesNotExist, ValueError, ValidationError) as error:
        raise NoSuchGameError from error
    try:
        player_role = PlayerRole.at_the_table().get(game=game, user=user)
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

    body = me_body(game, player_role, all_player_roles)
    return MyRead(body, game, all_player_roles)
