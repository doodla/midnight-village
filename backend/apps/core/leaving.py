"""A member goes from the table: by their own Leave, or taken off by the host.

``POST /lobbies/<code>/leave/`` and ``POST /lobbies/<code>/take-off/`` share one body
(``_goes``), so neither can forget what the other does. A take-off, and a Leave while a
game runs, also close that person's own lines at this table, after everything they are to
hear (``_close_lines``). Neither is a ban: the code lets them in again, and back into the
game they left while it runs (``apps.core.coming_back``).

Both name one stay by ``joined_at``, as the lobby body gives it: a copy held up on a bad
line never ends a later stay. A Leave may leave it out.

One decision, under the Lobby lock, from rows read under it. A running game is locked
before the Lobby (``GameHooks.seat_in_play``), as everything that happens in it does; so a
Leave looks first, and only at a table that plays does it start again with the game. The
sockets' rows go while both are held: nothing that holds one of those asks for the Lobby.
"""

from __future__ import annotations

from datetime import datetime
from typing import Any, cast

from django.db import transaction
from django.utils.dateparse import parse_datetime

from rest_framework import status
from rest_framework.permissions import IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from . import after_game, again, games, host, keeps_nothing, practice
from .effects import send_after_commit
from .lobbies import announce_lobby, touch
from .models import Lobby, LobbyMember
from .serializers import LobbySerializer


class LeavingError(Exception):
    """Refused: the HTTP status, a generic ``code`` where there is one, its words."""

    def __init__(self, status_code: int, code: str | None, detail: str) -> None:
        super().__init__(detail)
        self.status_code = status_code
        self.code = code
        self.detail = detail

    def answer(self) -> Response:
        coded = {} if self.code is None else {"code": self.code}
        return Response({"detail": self.detail, **coded}, status=self.status_code)


def read_stay(data: Any) -> datetime:
    """The body's ``joined_at``: a time with its zone, or a 400."""
    given = data.get("joined_at") if isinstance(data, dict) else None
    try:
        stay = parse_datetime(given) if isinstance(given, str) else None
    except ValueError:
        stay = None
    if stay is None or stay.tzinfo is None:
        raise LeavingError(
            400, "bad_request", "joined_at must be the time the lobby gives."
        )
    return stay


def _is_stay(member: LobbyMember, stay: datetime) -> bool:
    """Whether ``member`` sat down at ``stay``, to the millisecond: all a phone keeps."""

    def cut(at: datetime) -> datetime:
        return at.replace(microsecond=at.microsecond // 1000 * 1000)

    return cut(member.joined_at) == cut(stay)


def _locked(code: str) -> Lobby | None:
    return Lobby.objects.select_for_update().filter(code=code).first()


def _seats(lobby: Lobby, *user_ids: int) -> dict[int, LobbyMember]:
    rows = LobbyMember.objects.filter(lobby=lobby, user_id__in=user_ids)
    return {member.user_id: member for member in rows.select_related("user")}


def leave(
    code: str,
    user_id: int,
    after: after_game.AfterGame | None = None,
    stay: datetime | None = None,
) -> str:
    """The caller leaves the table; returns the answer's words.

    Raises LeavingError: 404 unknown table; 400 ``not_in_lobby``, also when they sit
    there anew since ``stay``; 409 ``game_dealt`` (``apps.core.after_game``); 409 for
    the owner while a game is on.
    """
    plays_at: Lobby | None = None
    # A game may be dealt, or end, between two looks: the last one settles for the seat
    # at the table.
    for is_last in (False, False, True):
        with transaction.atomic():
            seat = None
            if plays_at is not None:
                seat = games.hooks_for(plays_at).seat_in_play(plays_at, user_id)
            lobby = _locked(code)
            if lobby is None:
                raise LeavingError(404, None, "Lobby not found.")
            member = _who_may_leave(lobby, user_id, after, stay)
            if lobby.status == Lobby.Status.IN_GAME and seat is None and not is_last:
                plays_at = lobby
                continue
            told = _goes(lobby, member, seat=seat)
            if seat is not None:
                seat.leave()
                _close_lines(lobby, user_id, "player.left_table", seat)
                seat.go_on()
            break
    return "Lobby deleted." if told is None else "Left lobby."


def _who_may_leave(
    lobby: Lobby,
    user_id: int,
    after: after_game.AfterGame | None,
    stay: datetime | None,
) -> LobbyMember:
    member = _seats(lobby, user_id).get(user_id)
    if member is None or (stay is not None and not _is_stay(member, stay)):
        raise LeavingError(400, "not_in_lobby", "You are not in this lobby.")
    if after is not None and after.dealt_since(lobby, user_id):
        raise LeavingError(409, after_game.DEALT_CODE, after_game.DEALT_DETAIL)
    if lobby.host_id == user_id and lobby.status == Lobby.Status.IN_GAME:
        raise LeavingError(409, None, "Cannot leave while a game is in progress.")
    return member


def take_off(code: str, caller_id: int, user_id: int, stay: datetime) -> dict[str, Any]:
    """The host takes ``user_id``, who sat down at ``stay``, off the table; returns the
    lobby body: the told one, or a plain read when that stay is over already.

    Raises LeavingError: 404 ``lobby_not_found``; 403 ``not_in_lobby``, ``not_host``;
    409 ``lobby_in_game``; 400 ``bad_request`` for the host or a practice player.
    """
    with transaction.atomic():
        lobby = _locked(code)
        if lobby is None:
            raise LeavingError(404, "lobby_not_found", "Lobby not found.")
        seats = _seats(lobby, caller_id, user_id)
        if caller_id not in seats:
            raise LeavingError(403, "not_in_lobby", "You are not in this lobby.")
        if not lobby.is_host(caller_id):
            raise LeavingError(403, "not_host", "Only the host can take a friend off.")
        if lobby.status == Lobby.Status.IN_GAME:
            raise LeavingError(409, "lobby_in_game", "A game is on at this table.")
        if user_id == caller_id:
            raise LeavingError(400, "bad_request", "The host leaves with Leave.")
        member = seats.get(user_id)
        if member is not None and practice.is_practice(member.user):
            raise LeavingError(
                400, "bad_request", "Practice players go with practice/."
            )
        body = None
        if member is not None and _is_stay(member, stay):
            body = _goes(lobby, member, heir_id=caller_id)
            _close_lines(lobby, user_id, "player.taken_off")
        return LobbySerializer(lobby).data if body is None else body


def _goes(
    lobby: Lobby,
    member: LobbyMember,
    heir_id: int | None = None,
    seat: games.SeatInPlay | None = None,
) -> dict[str, Any] | None:
    """``member`` is off the table and everyone is told; returns the told lobby body.
    ``seat``: theirs in the game that runs, if one does: there is no end board to tell.

    The owner's going moves the ownership for good, to ``heir_id`` if given; with nobody
    else there but practice players the table closes instead, and None is returned."""
    user_id, seat_id = member.user_id, member.pk
    if lobby.host_id == user_id:
        if host.transfer_ownership(lobby, user_id, heir_id) is None:
            practice.close_table(lobby)
            return None
    else:
        member.delete()
        touch(lobby.pk)
        host.member_leaving(lobby, user_id)
    keeps_nothing.forget(lobby, seat_id)
    body = announce_lobby(lobby)
    if seat is None:
        again.tell_left(lobby, user_id)
    left = {"type": "player.left", "username": member.user.username}
    send_after_commit([(f"lobby_{lobby.code}", left)])
    return body


def _close_lines(
    lobby: Lobby, user_id: int, why: str, seat: games.SeatInPlay | None = None
) -> None:
    """The last thing they hear: their own lines close, with the code ``why`` stands for
    (``consumers.player_taken_off``, ``player_left_table``), on the lobby, its newest
    game and every older one they still have a line on. Their game sockets' rows go
    first, so no line that closes reads as a drop."""
    hooks = games.hooks_for(lobby)
    older = hooks.forget_sockets(lobby, user_id)
    off = {"type": why, "player_id": user_id, "lobby_code": lobby.code}
    newest = hooks.newest_game_group(lobby) if seat is None else seat.group
    groups = [f"lobby_{lobby.code}", newest, *older]
    each = dict.fromkeys(group for group in groups if group is not None)
    send_after_commit([(group, dict(off)) for group in each])


class LobbyTakeOffView(APIView):
    """``{"user_id": 7, "joined_at": "..."}``: the host takes a friend off (``take_off``).
    Answers the lobby body, also when that stay was over already."""

    permission_classes = [IsAuthenticated]

    def post(self, request: Request, code: str) -> Response:
        data = request.data
        try:
            user_id = data.get("user_id") if isinstance(data, dict) else None
            if type(user_id) is not int:  # a bool is an int
                raise LeavingError(400, "bad_request", "user_id must be a number.")
            stay = read_stay(data)
            body = take_off(code, cast(int, request.user.id), user_id, stay)
        except LeavingError as refused:
            return refused.answer()
        return Response(body, status=status.HTTP_200_OK)
