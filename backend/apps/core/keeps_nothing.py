"""
A browser that keeps nothing for a page: after a reload it is a new guest.

Such a phone says ``"keeps_nothing": true`` as it makes or joins a table, and the seat
it gets is noted in ``Lobby.asked["keeps_nothing"]``: ``{"<seat id>": <when they sat
down, ms>}``. Only a noted seat can be given to a newcomer (``apps.core.take_over``).
Nobody is told of a note.

The key is a seat's own id, never used twice, so a note that outlives its seat (an older
server's Leave does not know of it) means nothing, and goes when the next one is written.
Every write is under the Lobby row lock, which the caller holds.
"""

from __future__ import annotations

from datetime import UTC, datetime
from typing import Any

from django.core.exceptions import SuspiciousOperation
from django.utils import timezone

from rest_framework.exceptions import APIException

from .models import Lobby, LobbyMember

KEY = "keeps_nothing"


def said(request: Any) -> bool:
    """Whether the phone says so in an API request. Anything but ``true``, a body that
    cannot be read included, is no: it never makes a request fail."""
    try:
        body = request.data
    except APIException, SuspiciousOperation:
        return False
    return isinstance(body, dict) and body.get(KEY) is True


def _notes(lobby: Lobby) -> dict[str, int]:
    stored = lobby.asked.get(KEY) if isinstance(lobby.asked, dict) else None
    return stored if isinstance(stored, dict) else {}


def _keep(lobby: Lobby, notes: dict[str, int]) -> None:
    others: dict[str, Any] = lobby.asked if isinstance(lobby.asked, dict) else {}
    lobby.asked = {key: value for key, value in others.items() if key != KEY}
    if notes:
        lobby.asked[KEY] = notes
    lobby.save(update_fields=["asked"])


def note(lobby: Lobby, seat: LobbyMember) -> None:
    """The phone that sat down in ``seat`` just now keeps nothing."""
    seats = {str(pk) for pk in lobby.players.values_list("pk", flat=True)}
    kept = {key: at for key, at in _notes(lobby).items() if key in seats}
    now = int(timezone.now().timestamp() * 1000)
    _keep(lobby, {**kept, str(seat.pk): now})


def forget(lobby: Lobby, seat_id: int) -> None:
    """The seat is gone. Writes only if it was noted."""
    notes = _notes(lobby)
    if str(seat_id) in notes:
        _keep(lobby, {key: at for key, at in notes.items() if key != str(seat_id)})


def any_noted(lobby: Lobby) -> bool:
    return bool(_notes(lobby))


def noted_since(lobby: Lobby, seat: LobbyMember) -> datetime | None:
    """When the phone that keeps nothing sat down in ``seat``; None for a phone that
    keeps things."""
    at = _notes(lobby).get(str(seat.pk))
    return datetime.fromtimestamp(at / 1000, UTC) if type(at) is int else None


def sat_down(seat: LobbyMember) -> datetime:
    """When whoever sits in ``seat`` sat down: ``joined_at``, but for a seat that was
    taken over, whose ``joined_at`` keeps its place in the order."""
    return noted_since(seat.lobby, seat) or seat.joined_at
