"""
Who is connected to a GAME, from socket rows (``SocketPresence``).

The generic machinery (staleness timeout, heartbeat, durable presence checks,
lobby sockets) lives in ``apps.core.presence``; this module adds the game's reads
(who is connected) and re-exports the generic helpers so game code has one place
to import from. The game's presence CHECK is registered in ``services.py``, with
the timer jobs.
See ``apps/core/presence.py`` for the design (rows with heartbeats, a durable
``presence_check`` timer that notices silent deaths, nothing reset at start-up).
"""

from __future__ import annotations

import logging
from datetime import timedelta
from typing import TYPE_CHECKING, Any

from django.db.models import (
    BooleanField,
    Exists,
    ExpressionWrapper,
    OuterRef,
    Q,
    QuerySet,
)
from django.db.models.functions import Now

from apps.core.models import LobbyMember
from apps.core.presence import (  # noqa: F401  (re-exported)
    beat_frame,
    check_key,
    check_params,
    cutoff,
    ensure_check_timer,
    heartbeat_loop,
    heartbeat_seconds,
    locked,
    look_again,
    seconds_since_newest,
    stale_seconds,
    sweep,
    take_out,
)
from apps.core.presence import fresh_rows as lobby_rows

if TYPE_CHECKING:
    from .models import PlayerRole

logger = logging.getLogger(__name__)


def fresh_rows(*, game_id: Any, user_id: int | None = None):
    """Game socket rows seen within the staleness timeout."""
    from .models import SocketPresence

    queryset = SocketPresence.objects.filter(game_id=game_id, last_seen__gte=cutoff())
    if user_id is not None:
        queryset = queryset.filter(user_id=user_id)
    return queryset


def online_sockets():
    """(user id, lobby id) of every fresh game socket: this game's share of
    ``GET /api/stats/online/`` (registered with ``apps.core.online``)."""
    from .models import SocketPresence

    return SocketPresence.objects.filter(last_seen__gte=cutoff()).values_list(
        "user_id", "game__lobby_id"
    )


def connected_user_ids(*, game_id: Any) -> set[int]:
    """Users with at least one fresh socket on the game."""
    return set(fresh_rows(game_id=game_id).values_list("user_id", flat=True))


def silent_seconds() -> float:
    """After this long without a beat a line is taken for dead where a friend's vote
    hangs on it: two beats missed, sooner than ``stale_seconds`` gives it up."""
    return 2 * heartbeat_seconds()


def with_silent(players: QuerySet[PlayerRole]) -> QuerySet[PlayerRole]:
    """Read a game's players with ``is_silent`` set on each: their sockets on it have all
    missed two beats, stale or not yet."""
    from .models import SocketPresence

    sockets = SocketPresence.objects.filter(
        game_id=OuterRef("game_id"), user_id=OuterRef("user_id")
    )
    heard = sockets.filter(last_seen__gte=Now() - timedelta(seconds=silent_seconds()))
    return players.annotate(is_silent=Exists(sockets) & ~Exists(heard))


def with_at_the_table(members: QuerySet[LobbyMember]) -> QuerySet[LobbyMember]:
    """Read lobby members with ``at_the_table`` set on each: a fresh socket on the
    lobby or on any game of it (a phone still on the last game's end board has no
    lobby socket)."""
    from .models import SocketPresence

    in_the_lobby = lobby_rows().filter(
        lobby_id=OuterRef("lobby_id"), user_id=OuterRef("user_id")
    )
    on_a_game = SocketPresence.objects.filter(
        game__lobby_id=OuterRef("lobby_id"),
        user_id=OuterRef("user_id"),
        last_seen__gte=cutoff(),
    )
    return members.annotate(at_the_table=Exists(in_the_lobby) | Exists(on_a_game))


def annotate(player_roles: list, game_id: Any) -> list:
    """Set ``is_connected`` and ``is_silent`` (``with_silent``) on each PlayerRole from
    ONE query (returns the list)."""
    from .models import SocketPresence

    heard_since = Now() - timedelta(seconds=silent_seconds())
    sockets = SocketPresence.objects.filter(game_id=game_id).annotate(
        fresh=ExpressionWrapper(
            Q(last_seen__gte=cutoff()), output_field=BooleanField()
        ),
        heard=ExpressionWrapper(
            Q(last_seen__gte=heard_since), output_field=BooleanField()
        ),
    )
    known: set[int] = set()
    connected: set[int] = set()
    speaking: set[int] = set()
    for user_id, fresh, heard in sockets.values_list("user_id", "fresh", "heard"):
        known.add(user_id)
        if fresh:
            connected.add(user_id)
        if heard:
            speaking.add(user_id)
    for pr in player_roles:
        pr.is_connected = pr.user_id in connected
        pr.is_silent = pr.user_id in known - speaking
    return player_roles
