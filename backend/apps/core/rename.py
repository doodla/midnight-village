"""A player at a waiting table changes their own name (``POST /lobbies/<code>/rename/``).

A name is stored once, on the account (``User.display_name``), and every table and game
reads it there. So a rename is refused while the caller plays in a running game at any
table, and every waiting table they sit at hears the new one.

Lock order: the caller's User row, then their tables. A join takes them in that order, so
the other one would deadlock with it. The User lock is ``no_key``: a deal or a handover
holds its Lobby and writes rows that point at the account, which a plain lock would hold
up, again a deadlock.
"""

from __future__ import annotations

from typing import Any, cast

from django.db import transaction
from django.db.models import Q

from rest_framework import status
from rest_framework.permissions import IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from . import games, same_name
from .lobbies import announce_lobby, resume_cutoff, touch
from .models import Lobby, LobbyMember, User
from .serializers import GuestCreateSerializer, LobbySerializer


class RenameError(Exception):
    """A rename refused: the HTTP status, a generic ``code`` and its words."""

    def __init__(self, status_code: int, code: str, detail: str) -> None:
        super().__init__(detail)
        self.status_code = status_code
        self.code = code
        self.detail = detail


def read_name(data: Any) -> str:
    """The name a body asks for, by the rules of a new guest's; none is an error here."""
    given = GuestCreateSerializer(data=data)
    if not given.is_valid():
        words = given.errors.get("display_name") or ["Send a display_name."]
        raise RenameError(400, "bad_request", str(words[0]))
    name = given.validated_data["display_name"]
    if not name:
        raise RenameError(400, "bad_request", "Send a display_name.")
    return name


def rename(
    code: str, user_id: int, name: str, *, apart: bool = False
) -> dict[str, Any]:
    """Give the caller, a member of the waiting table ``code``, the name ``name`` and
    return the table's body: the told one, or a plain read when the name is the same.

    Raises RenameError: 404 ``lobby_not_found``; 403 ``not_in_lobby``; 409
    ``lobby_in_game`` from the deal until the host reopens the table; 409
    ``in_another_game`` while the caller plays in a running game elsewhere; 409
    ``name_taken`` when somebody else at this table has it (``apart``:
    ``apps.core.same_name``).
    """
    with transaction.atomic():
        user = User.objects.select_for_update(no_key=True).filter(pk=user_id).first()
        # All their tables in one statement, in pk order (as practice.lock_with_theirs),
        # so none of them is dealt between the check and the save.
        seats = LobbyMember.objects.filter(user_id=user_id)
        tables = list(
            Lobby.objects.select_for_update()
            .filter(Q(code=code) | Q(pk__in=seats.values("lobby_id")))
            .order_by("pk")
        )
        lobby = next((table for table in tables if table.code == code), None)
        if lobby is None:
            raise RenameError(404, "lobby_not_found", "Lobby not found.")
        # Read again under the locks: a leave may have come first.
        seated_at = set(seats.values_list("lobby_id", flat=True))
        if user is None or lobby.pk not in seated_at:
            raise RenameError(403, "not_in_lobby", "You are not in this lobby.")
        # Before the table's status: a phone that lost the answer asks again, perhaps
        # after the deal.
        if user.display_name == name:
            return LobbySerializer(lobby).data
        if lobby.status != Lobby.Status.WAITING:
            raise RenameError(
                409, "lobby_in_game", "Names change only while the table is waiting."
            )
        if games.in_running_game(user_id, resume_cutoff()):
            raise RenameError(
                409,
                "in_another_game",
                "Your name cannot change while you play at another table.",
            )

        if apart and same_name.taken(lobby, user_id, name):
            raise RenameError(409, same_name.TAKEN["code"], same_name.TAKEN["detail"])

        user.display_name = name
        user.save(update_fields=["display_name"])
        touch(lobby.pk)
        for other in tables:
            if (
                other is not lobby
                and other.pk in seated_at
                and other.status == Lobby.Status.WAITING
                and other.updated_at >= resume_cutoff()
            ):
                announce_lobby(other)
        return announce_lobby(lobby)


class LobbyRenameView(APIView):
    """``{"display_name": "..."}``: the caller's own new name (``rename``). Answers the
    lobby body, as join does. 400 ``bad_request`` for a name a new guest could not have,
    an empty or a missing one."""

    permission_classes = [IsAuthenticated]

    def post(self, request: Request, code: str) -> Response:
        try:
            name = read_name(request.data)
            apart = same_name.said(request)
            data = rename(code, cast(int, request.user.id), name, apart=apart)
        except RenameError as refused:
            return Response(
                {"detail": refused.detail, "code": refused.code},
                status=refused.status_code,
            )
        return Response(data, status=status.HTTP_200_OK)
