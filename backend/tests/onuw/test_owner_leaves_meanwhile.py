"""The owner leaves, and what waited for the table's row still finds the table.

Ownership moves to somebody else in the leave. Whoever waited for the row then reads it
with its new owner: no work is lost because the owner changed meanwhile.

Real threads on real connections, in a fixed order: the leave keeps the table's row, the
new owner already chosen, until the other one asks for it.
"""

from __future__ import annotations

import threading
from collections.abc import Callable
from contextlib import nullcontext
from datetime import timedelta
from typing import Any
from unittest.mock import patch

from django.db import connection, connections, transaction
from django.utils import timezone

import pytest

from apps.core import host, leaving, lobbies, timers
from apps.core.models import Lobby, LobbyMember, LobbySocket, ScheduledTimer
from apps.onuw import game_presence, services
from tests.onuw.test_leave_at_once import (
    DONE,
    LEAVE,
    OTHER,
    OWNER,
    PATIENCE,
    THE_LOCK,
    Sent,
    around,
    nothing,
)
from tests.onuw.test_play_again import Table

NEXT = 1

pytestmark = [pytest.mark.integration, pytest.mark.django_db(transaction=True)]

THE_NEW_OWNER = ('UPDATE "core_lobby" SET "host_id"',)


def until_somebody_waits_for_us() -> None:
    """Return once Postgres says another connection waits for a lock of this one."""
    with connection.cursor() as cursor:
        for _ in range(PATIENCE * 100):
            cursor.execute(
                "SELECT 1 FROM pg_locks WHERE NOT granted"
                " AND pg_backend_pid() = ANY(pg_blocking_pids(pid))"
            )
            if cursor.fetchone():
                return
            threading.Event().wait(0.01)
    raise AssertionError("nobody waited for the table's row")


def while_the_owner_leaves(
    table: Table, work: Callable[[], Any], *, at_its_end: bool = False
) -> Any:
    """Run ``work`` so that it waits for the row in which the owner changes: from the
    moment the new owner is written, or once the leave has read who is here."""
    chosen, asking = threading.Event(), threading.Event()
    done: list[Any] = []

    def keep() -> None:
        chosen.set()
        assert asking.wait(PATIENCE), "nobody asked for the table's row"
        until_somebody_waits_for_us()

    def run() -> None:
        try:
            with around(THE_LOCK, asking.set, nothing):
                done.append(work())
        finally:
            connections.close_all()

    def last(lobby: Lobby) -> dict[str, Any]:
        keep()
        return lobbies.announce_lobby(lobby)

    if at_its_end:
        held = patch.object(leaving, "announce_lobby", last)
        after: Callable[[], None] = nothing
    else:
        held, after = nullcontext(), keep
    with held:
        leave = Sent(table, (OWNER, LEAVE), after=after, step=THE_NEW_OWNER)
        assert chosen.wait(PATIENCE), "the owner never left"
        other = threading.Thread(target=run, daemon=True)
        other.start()
        assert leave.answer() == DONE
    other.join(PATIENCE)
    assert done, "the other one never ended"
    assert table.lobby().host_id == table.ids[NEXT]
    return done[0]


@pytest.fixture
def table(db, settings) -> Table:
    settings.DEBUG = True
    return Table()


def test_the_new_owners_game_line_closes_and_the_role_still_passes_on(table) -> None:
    game_id = table.play_to_results()
    for seat in (OWNER, NEXT, OTHER):
        game_presence.register_connection(game_id, table.ids[seat], f"g{seat}")

    def closes() -> bool:
        gone = game_presence.unregister_connection(game_id, table.ids[NEXT], "g1")
        services.report_game_presence(game_id, table.ids[NEXT], False)
        return gone

    with patch.object(timers, "schedule") as schedule:
        assert while_the_owner_leaves(table, closes, at_its_end=True)

    key = host.timer_key(table.lobby())
    assert key in [call.args[0] for call in schedule.call_args_list]


def test_a_silent_phones_check_is_not_used_up_for_nothing(table) -> None:
    lobby, silent = table.lobby(), table.ids[NEXT]
    host.register_lobby_connection(table.code, silent, "l1")
    LobbySocket.objects.filter(user_id=silent).update(
        last_seen=timezone.now() - timedelta(minutes=5)
    )

    while_the_owner_leaves(table, lambda: host.check_lobby_presence(lobby.pk, silent))

    member = LobbyMember.objects.get(lobby=lobby, user_id=silent)
    assert member.disconnected_at is not None


def test_a_line_that_opens_is_taken(table) -> None:
    friend = table.ids[OTHER]
    assert while_the_owner_leaves(
        table, lambda: host.register_lobby_connection(table.code, friend, "l2")
    )
    assert LobbySocket.objects.filter(user_id=friend).exists()


def test_a_line_that_closes_is_taken_away(table) -> None:
    friend = table.ids[OTHER]
    host.register_lobby_connection(table.code, table.ids[NEXT], "l1")
    host.register_lobby_connection(table.code, friend, "l2")
    assert while_the_owner_leaves(
        table, lambda: host.unregister_lobby_connection(table.code, friend, "l2")
    )
    assert not LobbySocket.objects.filter(user_id=friend).exists()


def test_the_lock_reads_the_table_with_its_new_owner(table) -> None:
    def read() -> tuple[int, int] | None:
        with transaction.atomic():
            lobby: Lobby | None = host._lock(code=table.code)
            return (lobby.host_id, lobby.host.pk) if lobby else None

    new = table.ids[NEXT]
    assert while_the_owner_leaves(table, read) == (new, new)


def test_the_lock_reads_the_table_with_its_new_acting_host(table) -> None:
    lobby, friend = table.lobby(), table.ids[OTHER]
    Lobby.objects.filter(pk=lobby.pk).update(acting_host=table.ids[NEXT])
    asking, held = threading.Event(), threading.Event()
    read: list[int] = []

    def wait_for_it() -> None:
        held.wait(PATIENCE)
        try:
            with around(THE_LOCK, asking.set, nothing), transaction.atomic():
                locked = host._lock(lobby.pk)
                read.append(locked.effective_host.pk if locked else 0)
        finally:
            connections.close_all()

    other = threading.Thread(target=wait_for_it, daemon=True)
    other.start()
    with transaction.atomic():
        Lobby.objects.filter(pk=lobby.pk).update(acting_host=friend)
        held.set()
        assert asking.wait(PATIENCE), "nobody asked for the table's row"
        until_somebody_waits_for_us()
    other.join(PATIENCE)

    assert read == [friend]


@pytest.mark.uses_timers
def test_the_new_owners_timer_outlives_the_leave(table) -> None:
    """The leave's own after-commit work comes last, once the close has set the timer."""
    for seat in (OWNER, NEXT, OTHER):
        host.register_lobby_connection(table.code, table.ids[seat], f"l{seat}")
    key, closed = host.timer_key(table.lobby()), threading.Event()
    real = timers.cancel

    def late(cancelled: str) -> None:
        if cancelled == key:
            assert closed.wait(PATIENCE), "the line never closed"
        real(cancelled)

    def closes() -> bool:
        try:
            return host.unregister_lobby_connection(table.code, table.ids[NEXT], "l1")
        finally:
            closed.set()

    with patch.object(timers, "cancel", late):
        assert while_the_owner_leaves(table, closes, at_its_end=True)

    assert ScheduledTimer.objects.filter(key=key).exists()
