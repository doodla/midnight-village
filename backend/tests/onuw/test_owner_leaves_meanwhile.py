"""The owner leaves, and what waited for the table's row still finds the table.

Ownership moves to somebody else in the leave. Whoever waited for the row then reads it
with its new owner: no work is lost because the owner changed meanwhile.

Real threads on real connections, in a fixed order: the leave keeps the table's row, the
new owner already chosen, until the other one asks for it.
"""

from __future__ import annotations

import ast
import threading
from collections.abc import Callable
from contextlib import nullcontext
from datetime import timedelta
from pathlib import Path
from typing import Any
from unittest.mock import patch

from django.db import connections, transaction
from django.utils import timezone

import pytest

from apps.core import host, lobbies, timers, views
from apps.core.models import Lobby, LobbyMember, LobbySocket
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
        threading.Event().wait(0.3)

    def run() -> None:
        try:
            with around(THE_LOCK, asking.set, nothing):
                done.append(work())
        finally:
            connections.close_all()

    def last(lobby: Lobby) -> None:
        keep()
        lobbies.announce_lobby(lobby)

    if at_its_end:
        held = patch.object(views, "announce_lobby", last)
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


# A locked read with a join finds no row when the joined column changed while it waited.
# A seat never changes its game or its person.
JOINS_WHAT_NEVER_CHANGES = {"hooks.py:lock_games"}


def _words_of(call: ast.AST) -> set[str]:
    """The method names of one chain: ``a.b(...).c(...)`` is b and c."""
    words = set()
    while isinstance(call, ast.Call) and isinstance(call.func, ast.Attribute):
        words.add(call.func.attr)
        call = call.func.value
    return words


def test_no_other_locked_read_joins_another_table() -> None:
    found = {
        f"{path.name}:{function.name}"
        for path in (Path(__file__).resolve().parents[2] / "apps").rglob("*.py")
        for function in ast.walk(ast.parse(path.read_text()))
        if isinstance(function, ast.FunctionDef)
        for call in ast.walk(function)
        if {"select_for_update", "select_related"} <= _words_of(call)
    }
    assert found == JOINS_WHAT_NEVER_CHANGES
