"""Lobby operations shared by every game."""

from __future__ import annotations

import logging
from datetime import timedelta
from typing import Any

from django.conf import settings
from django.db import transaction
from django.db.models import F, Q
from django.utils import timezone

from apps.core import after_game, games, keeps_nothing, presence, timers, tokens
from apps.core.effects import schedule_all_after_commit, send_after_commit
from apps.core.models import Lobby, LobbyMember

logger = logging.getLogger(__name__)


class LobbyFullError(Exception):
    """No seat is left: the lobby is at ``max_players`` or every token is taken."""


def _log_token(lobby: Lobby, user_id: int, token: str) -> None:
    """Tokens are seeded by the lobby code; the log makes a table replayable."""
    logger.info("lobby %s: user %s takes token %s", lobby.code, user_id, token)


def touch(lobby_id: int) -> None:
    """Record table activity: ``Lobby.updated_at`` is when anything last happened.

    ``save()`` bumps it by itself; a queryset ``update()`` and the changes that
    only touch a member (join, leave) do not, so they call this. "Where am I"
    counts its resume window from here.
    """
    Lobby.objects.filter(pk=lobby_id).update(updated_at=timezone.now())


def add_member(lobby: Lobby, user_id: int, token: str | None = None) -> LobbyMember:
    """Seat a user at the table with the next free token, logged for replay.

    The caller holds the Lobby row lock inside an atomic block, so the capacity
    check, the token and the insert cannot interleave with another join. A
    practice player brings its own ``token`` (``practice.token_for``: its name's,
    outside the people's ten).

    Raises LobbyFullError.
    """
    if token is None:
        token = tokens.assign_token(lobby)
    limit = games.hooks_for(lobby).seat_limit(lobby)
    capacity = lobby.max_players if limit is None else min(lobby.max_players, limit)
    if token is None or lobby.players.count() >= capacity:
        raise LobbyFullError
    member = LobbyMember.objects.create(lobby=lobby, user_id=user_id, token=token)
    touch(lobby.pk)
    _log_token(lobby, user_id, token)
    return member


def one_more_seat(lobby: Lobby) -> bool:
    """Raise the table's own number (``GameHooks.seat_limit``) by one for a person who
    joins. False, with nothing stored, when the table holds no more people.

    The caller holds the Lobby row lock and has been refused by ``add_member``.
    """
    present = lobby.players.count()
    if present >= min(lobby.max_players, tokens.MAX_TABLE_SIZE):
        return False
    games.hooks_for(lobby).one_more_seat(lobby, present)
    return True


def current_table(user_id: int) -> dict[str, Any] | None:
    """The table the user is seated at now, for the app to resume (None = none).

    Starts from membership: the lobby the user sat down at last, with activity within
    ``CORE_TABLE_RESUME_HOURS`` (``Lobby.updated_at``: created, joined, left,
    settings, dealt, finished, played again). A table left last week, or a game
    nobody finished, does not pull them back. ``game`` is the lobby's newest game
    when the user plays in it, as the game app's hook reports it; the client
    routes on ``game.phase`` and ``status``.
    """
    seats = LobbyMember.objects.filter(
        user_id=user_id, lobby__updated_at__gte=resume_cutoff()
    ).select_related("lobby")
    member = max(
        seats, key=lambda seat: (keeps_nothing.sat_down(seat), seat.pk), default=None
    )
    if member is None:
        return None
    lobby = member.lobby
    return {
        "lobby_code": lobby.code,
        "game_type": lobby.game_type,
        "status": lobby.status,
        "is_host": lobby.is_host(user_id),
        "token": member.token,
        "game": games.hooks_for(lobby).member_game(lobby, user_id),
    }


def resume_cutoff() -> Any:
    return timezone.now() - timedelta(hours=settings.CORE_TABLE_RESUME_HOURS)


def other_active_table(user_id: int, exclude_lobby_id: int) -> Lobby | None:
    """The WAITING table, other than ``exclude_lobby_id``, the user is seated at,
    with activity within ``CORE_TABLE_RESUME_HOURS`` (the "where am I" window).

    Only waiting tables count, because a member can always leave a waiting table
    (``POST /lobbies/<code>/leave/``, the owner included): a refusal that points
    there can never trap anyone. A table in a game cannot be left by its owner,
    so it must not block a join (``/me/table/`` already routes people back to a
    game); a finished table is over."""
    member = (
        LobbyMember.objects.filter(
            user_id=user_id,
            lobby__status=Lobby.Status.WAITING,
            lobby__updated_at__gte=resume_cutoff(),
        )
        .exclude(lobby_id=exclude_lobby_id)
        .select_related("lobby")
        .order_by("-joined_at", "-id")
        .first()
    )
    return None if member is None else member.lobby


def connected_members(lobby: Lobby) -> set[int]:
    """Members shown as connected at the table: a fresh lobby socket or a socket
    on the lobby's newest game, or a phone that went away less than the game's
    ``presence_grace_seconds`` ago (so a blip is not shown), or who sat down less
    than that ago and whose first socket is still to come (``line_awaited``).
    The table's picture only: whether a phone is here for the host's role, a
    take-over or the game is asked elsewhere.

    The grace is measured on the instance clock (``timezone.now()``), as
    ``LobbyMember.disconnected_at`` and ``joined_at`` are written with it (like the
    game's own grace); socket freshness itself is on the database clock."""
    hooks = games.hooks_for(lobby)
    connected = presence.connected_user_ids(
        lobby_id=lobby.pk
    ) | hooks.connected_user_ids(lobby)
    grace = hooks.presence_grace_seconds(lobby)
    if grace > 0:
        recent = timezone.now() - timedelta(seconds=grace)
        seats = lobby.players.filter(
            Q(disconnected_at__isnull=True) | Q(disconnected_at__gt=recent)
        )
        connected |= {
            seat.user_id
            for seat in seats
            if seat.disconnected_at or keeps_nothing.sat_down(seat) > recent
        }
    return connected


def line_awaited(lobby: Lobby, user_id: int) -> None:
    """The member has just sat down and their first socket is still to come: if none
    came when the grace period ends, the presence check armed here tells the table
    (``host._announce_if_dropped``). Nothing is stored on the member: for the host's
    role they are neither here nor gone."""
    # One statement for the row: ``timers.schedule`` reads it first.
    schedule_all_after_commit(line_checks(lobby, user_id))


def line_checks(lobby: Lobby, user_id: int) -> list[timers.Plan]:
    """``line_awaited``'s timer, for a caller that stores others with it."""
    hooks = games.hooks_for(lobby)
    grace = hooks.presence_grace_seconds(lobby)
    if grace <= 0 or not hooks.shows_table_extras(lobby):
        return []
    return [presence.check_plan("lobby", lobby.pk, user_id, grace)]


def bump_rev(lobby: Lobby) -> int:
    """Raise the table's ``rev`` by one and return it.

    An UPDATE on the lobby row, so it takes (or waits for) the row lock: numbers
    are handed out in commit order. Then the WHOLE row is read again under that
    lock (``refresh_from_db()``, relation caches cleared too), so whatever is
    built from ``lobby`` afterwards is the row's content at this number, never an
    older copy the caller loaded: a body is never numbered ahead of its content.
    A caller saves its changes BEFORE this (unsaved ones on ``lobby`` are lost).
    Used by ``told_body``, and alone by a change the table hears about without a
    lobby body (``host_changed``, a game's end; the deal has ``set_in_game``)."""
    Lobby.objects.filter(pk=lobby.pk).update(rev=F("rev") + 1)
    lobby.refresh_from_db()
    return lobby.rev


def set_in_game(lobby: Lobby, settings: dict[str, Any]) -> None:
    """The deal's one write of the lobby: in a game now, and ``rev`` raised by one as
    ``bump_rev`` raises it, without reading the row again: a deal builds no body.
    ``settings``: the table's from now on, with what the game notes of the deal.

    The caller read ``lobby`` under the row lock it still holds, so the number it
    has is the newest one."""
    lobby.status = Lobby.Status.IN_GAME
    lobby.settings = settings
    lobby.rev += 1
    lobby.save(update_fields=["status", "settings", "rev", "updated_at"])


def told_body(lobby: Lobby) -> dict[str, Any]:
    """The ONE way to build a lobby body that is told to anyone because of a
    change (an answer, a ``lobby_update``): "telling is the bump". Raises ``rev``
    (``bump_rev``) and builds the body after it, inside the caller's transaction.
    A request that answers and broadcasts calls it once and uses the body for
    both. A plain read never calls it: it shows the ``rev`` of the row it loaded."""
    from apps.core.serializers import LobbySerializer

    bump_rev(lobby)
    return LobbySerializer(lobby).data


def announce_lobby(lobby: Lobby) -> dict[str, Any]:
    """Build the told body (``told_body``: one bump) and, after commit, send it to
    the table (``lobby_update``) for a table whose game opts in
    (``GameHooks.shows_table_extras``); nothing is sent otherwise. Returns the
    body, for a request that also answers with it."""
    data = told_body(lobby)
    if games.hooks_for(lobby).shows_table_extras(lobby):
        send_after_commit(
            [(f"lobby_{lobby.code}", {"type": "lobby.update", "data": data})]
        )
    return data


def ensure_tokens(lobby: Lobby, members: list[LobbyMember]) -> None:
    """Give a token to every member who has none (join order); call before a deal.

    A member made by code that predates tokens (a rollout, or a row created
    outside ``add_member``) is blank. With the Lobby row locked, each takes the
    next free token in the lobby's order; a legacy table over ten keeps blanks
    for the members beyond the tenth.
    """
    for member in members:
        if member.token:
            continue
        token = tokens.assign_token(lobby)
        if token is None:
            return
        LobbyMember.objects.filter(pk=member.pk).update(token=token)
        member.token = token
        _log_token(lobby, member.user_id, token)


class PlayAgainError(Exception):
    """Play again refused. ``status_code`` is the HTTP status to answer with, ``code``
    the machine's word for why, where there is one."""

    def __init__(self, status_code: int, detail: str, code: str | None = None) -> None:
        super().__init__(detail)
        self.status_code = status_code
        self.detail = detail
        self.code = code


def play_again(
    code: str, user_id: int, after: after_game.AfterGame | None = None
) -> dict[str, Any]:
    """Reopen a lobby whose game has finished, for the host to deal again.

    Keeps the members and the lobby's settings (the deck); sets the lobby back
    to waiting so the host can deal straight away (anyone can still leave). Atomic. After commit, tells the old game's
    players (``play.again``) and the lobby screens (``lobby.update``). The old
    game and its results are left untouched. Returns the lobby body: the told
    one (``told_body``, the same as the ``lobby_update``), or for a repeated
    request while the lobby is already waiting, a plain read (no bump).

    Raises PlayAgainError: 404 unknown lobby, 403 not the host, 409 ``game_dealt``
    the table dealt since the tap (``after``), 409 the lobby's newest game is not
    finished.
    """
    from apps.core.serializers import LobbySerializer

    with transaction.atomic():
        try:
            lobby = Lobby.objects.select_for_update().get(code=code)
        except Lobby.DoesNotExist:
            raise PlayAgainError(404, "Lobby not found.") from None
        if not lobby.is_host(user_id):
            raise PlayAgainError(403, "Only the host can start another game.")
        if after is not None and after.dealt_since(lobby, user_id):
            raise PlayAgainError(409, after_game.DEALT_DETAIL, after_game.DEALT_CODE)
        hooks = games.hooks_for(lobby)
        if not hooks.newest_game_finished(lobby):
            raise PlayAgainError(409, "The game is not finished yet.")
        if lobby.status == Lobby.Status.WAITING:
            return LobbySerializer(lobby).data  # Already reopened (a double tap).

        lobby.status = Lobby.Status.WAITING
        lobby.save(update_fields=["status", "updated_at"])
        data = told_body(lobby)
        messages = [(f"lobby_{lobby.code}", {"type": "lobby.update", "data": data})]
        game_group = hooks.newest_game_group(lobby)
        if game_group is not None:
            messages.insert(
                0, (game_group, {"type": "play.again", "lobby_code": lobby.code})
            )
        send_after_commit(messages)
    return data
