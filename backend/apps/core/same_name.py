"""No two at one table under one name: at the vote nobody could tell them apart.

Asked as somebody sits down (a join) and as they change their name, under the Lobby row
lock, which the caller holds, so of two phones at the same moment one gets the name.
The phone says ``"names_apart": true``: one from before this was here cannot show the
refusal (409 ``name_taken``) and sits down as it always did.

The same name is the same whatever its case and spaces (``plain``). Only a seat whose
phone is here holds its name (a practice player's always does): a friend with a new
phone, or whose browser was cleared, is not kept out by their own empty chair, and one who comes back
to that very chair (``apps.core.take_over``) is never asked. A phone
that sat down less than the cutoff ago and has had no line yet is on its way: here.
"""

from __future__ import annotations

from datetime import timedelta
from typing import Any

from django.core.exceptions import SuspiciousOperation
from django.utils import timezone

from rest_framework.exceptions import APIException

from . import games, keeps_nothing, practice, presence
from .models import Lobby

WORD = "names_apart"
TAKEN = {
    "detail": "Somebody at this table has that name.",
    "code": "name_taken",
}


def said(request: Any) -> bool:
    """Whether the phone can show the refusal. Anything but ``true``, a body that cannot
    be read included, is no."""
    try:
        body = request.data
    except APIException, SuspiciousOperation:
        return False
    return isinstance(body, dict) and body.get(WORD) is True


def plain(name: str) -> str:
    return " ".join(name.split()).casefold()


def taken(lobby: Lobby, user_id: int, name: str) -> bool:
    """Whether somebody else at ``lobby`` holds ``name``."""
    wanted = plain(name)
    alike = [
        seat
        for seat in lobby.players.select_related("user", "lobby")
        if seat.user_id != user_id and plain(seat.user.display_name) == wanted
    ]
    if not wanted or not alike:
        return False
    if any(practice.is_practice(seat.user) for seat in alike):
        return True
    here = presence.connected_user_ids(lobby_id=lobby.pk) | games.hooks_for(
        lobby
    ).connected_user_ids(lobby)
    on_its_way = timezone.now() - timedelta(seconds=presence.stale_seconds())
    return any(
        seat.user_id in here
        or (seat.disconnected_at is None and keeps_nothing.sat_down(seat) > on_its_way)
        for seat in alike
    )
