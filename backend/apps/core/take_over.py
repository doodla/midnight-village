"""
A friend whose browser keeps nothing is back as a new guest: they get their own seat.

Only at a waiting table, for a guest who says the word (``apps.core.keeps_nothing``), and
only a seat that said it too, of a guest of the same name (whatever its case and spaces)
whose phone is gone; the earliest such seat. The caller, a join, has checked the table
and holds the newcomer's User row and the Lobby row. The old account's row is only read.

The seat stays the same row: its place in the order, its token and, if it had it, the
host role. The old account is then simply not at the table, as after a Leave; its lines
there are closed (``seat.lost``). Nobody is told that it was a take-over: the table hears
a join.

**Gone** is no open line within the cutoff (``apps.core.presence``), on the lobby or the
newest game. A phone that sat down less than the cutoff ago and has had no line yet is
still on its way, so of two newcomers at once the second gets a seat of its own. A line
that closed cleanly is gone at once: that is what a reload looks like.

**The order** is ``(joined_at, id)``, here and in every older server on the same
database. The new stay's ``joined_at`` is the old one a millisecond later, or half the
way to the next seat's where that is nearer. When they really sat down is in the note.
"""

from __future__ import annotations

import logging
from datetime import timedelta

from django.utils import timezone

from . import again, games, host, keeps_nothing, presence, timers
from .effects import after_commit, send_after_commit
from .lobbies import touch
from .models import Lobby, LobbyMember, LobbySocket, User

logger = logging.getLogger(__name__)

A_NEW_STAY = timedelta(milliseconds=1)


def _plain(user: User) -> str:
    return " ".join(user.display_name.split()).casefold()


def _seat_of(newcomer: User, lobby: Lobby, seats: list[LobbyMember]) -> int | None:
    """The place in ``seats`` of the one that is the newcomer's own, if any."""
    name = _plain(newcomer)
    alike = [
        (place, since)
        for place, seat in enumerate(seats)
        if (since := keeps_nothing.noted_since(lobby, seat)) is not None
        and seat.user.is_guest
        and name
        and _plain(seat.user) == name
    ]
    if not alike:
        return None
    here = presence.connected_user_ids(lobby_id=lobby.pk) | games.hooks_for(
        lobby
    ).connected_user_ids(lobby)
    on_its_way = timezone.now() - timedelta(seconds=presence.stale_seconds())
    for place, since in alike:
        seat = seats[place]
        had_a_line = seat.disconnected_at is not None
        if seat.user_id not in here and (had_a_line or since < on_its_way):
            return place
    return None


def take_seat(lobby: Lobby, newcomer: User) -> int | None:
    """Sit the newcomer down in the seat they had. Returns the account that had it (for
    ``tell``), or None, with nothing changed, when no seat is theirs."""
    if not newcomer.is_guest or not keeps_nothing.any_noted(lobby):
        return None
    seats = list(lobby.players.select_related("user").order_by("joined_at", "id"))
    place = _seat_of(newcomer, lobby, seats)
    if place is None:
        return None
    seat = seats[place]
    old: int = seat.user_id
    later = A_NEW_STAY
    if place + 1 < len(seats):
        later = min(later, (seats[place + 1].joined_at - seat.joined_at) / 2)

    LobbySocket.objects.filter(lobby=lobby, user_id=old).delete()
    check = presence.check_key("lobby", lobby.pk, old)
    after_commit(lambda: timers.cancel(check))
    seat.user = newcomer
    seat.joined_at += later
    seat.disconnected_at = None
    seat.again_after = ""
    seat.save(update_fields=["user", "joined_at", "disconnected_at", "again_after"])
    touch(lobby.pk)
    keeps_nothing.note(lobby, seat)
    logger.info(
        "lobby %s: user %s takes token %s over from user %s",
        lobby.code,
        newcomer.pk,
        seat.token,
        old,
    )
    host.seat_changed_hands(lobby, old, newcomer)
    return old


def tell(lobby: Lobby, old: int) -> None:
    """After the commit, and after the table heard the join: the end board's phones hear
    that ``old`` left, and ``old``'s own lines at this table close."""
    again.tell_left(lobby, old)
    lost = {"type": "seat.lost", "player_id": old, "lobby_code": lobby.code}
    board = games.hooks_for(lobby).newest_game_group(lobby)
    groups = [f"lobby_{lobby.code}", *([] if board is None else [board])]
    send_after_commit([(group, dict(lost)) for group in groups])
