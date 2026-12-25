"""
Leave, Start and Play again, sent twice or against each other at the same moment.

The app sends one of these again when its answer was lost, so two copies of one tap
are ordinary. Whatever the order, a table's owner is at it, a leave is told once, the
later copy gets the answer a late copy gets, and nobody gets a 5xx.

Real threads on real connections, in a fixed order: ``at_once`` has the first request
hold the table's row until the second is about to ask for it.
"""

from __future__ import annotations

import threading
from collections.abc import Callable, Generator
from contextlib import contextmanager
from itertools import product
from typing import Any
from unittest.mock import patch

from django.db import connection, connections
from django.urls import reverse

import pytest
from rest_framework.test import APIClient

from apps.core.models import Lobby, LobbyMember
from apps.onuw.models import Game, PlayerRole
from tests.onuw.test_play_again import TIMERS_OFF, Table

pytestmark = [pytest.mark.integration, pytest.mark.django_db(transaction=True)]

PATIENCE = 20
OWNER, NEXT, OTHER = range(3)
LEAVE, START, AGAIN = "core:lobby-leave", "onuw:game-start", "core:lobby-play-again"
JOIN, CREATE = "core:lobby-join", "core:lobby-list"
SET = "core:lobby-detail"  # the host's PATCH
THE_LOCK = ("FOR UPDATE", 'FROM "core_lobby"')
THE_PERSON = ("UPDATE", 'FROM "core_user"')
THE_SEAT = ('INSERT INTO "core_lobbymember"',)

Tap = tuple[int, str] | tuple[int, str, dict[str, Any]]
Answer = tuple[int, str | None]

DONE: Answer = (200, None)
DEALT: Answer = (201, None)
NOT_THERE: Answer = (400, "not_in_lobby")
CLOSED: Answer = (404, None)


@contextmanager
def around(
    step: tuple[str, ...], before: Callable[[], None], after: Callable[[], None]
) -> Generator[None]:
    """Run ``before`` / ``after`` right around this connection's first query that
    says all of ``step``."""
    met = False

    def wrapper(execute, sql, params, many, context):
        nonlocal met
        if met or not all(words in sql for words in step):
            return execute(sql, params, many, context)
        met = True
        before()
        result = execute(sql, params, many, context)
        after()
        return result

    with connection.execute_wrapper(wrapper):
        yield


def nothing() -> None:
    pass


class Sent(threading.Thread):
    """One request, on its own thread and database connection."""

    def __init__(
        self,
        table: Table,
        tap: Tap,
        *,
        before: Callable[[], None] = nothing,
        after: Callable[[], None] = nothing,
        step: tuple[str, ...] = THE_LOCK,
    ) -> None:
        super().__init__(daemon=True)
        seat, name, *body = tap
        self.client = APIClient(raise_request_exception=False)
        self.client.credentials(**table.clients[seat]._credentials)
        created = name == CREATE
        self.url = reverse(name, kwargs=None if created else {"code": table.code})
        self.body = body[0] if body else {"game_type": "onuw"} if created else {}
        self.send = self.client.patch if name == SET else self.client.post
        self.around = around(step, before, after)
        self.reply: Any = None
        self.start()

    def run(self) -> None:
        try:
            with self.around:
                self.reply = self.send(self.url, self.body, format="json")
        finally:
            connections.close_all()

    def answer(self) -> Answer:
        self.join(PATIENCE)
        assert self.reply is not None, "the request never ended"
        status = self.reply.status_code
        refused = 400 <= status < 500
        return status, self.reply.json().get("code") if refused else None


def at_once(
    table: Table, first: Tap, second: Tap, *, longer: float = 0
) -> list[Answer]:
    """Both on their way at the same moment; ``first`` gets the table's row and keeps
    it until ``second`` has done all it does before asking for that row, and
    ``longer`` seconds more. (One person's second join waits before that, for the
    person's own row.)"""
    held, asking = threading.Event(), threading.Event()

    def keep() -> None:
        held.set()
        assert asking.wait(PATIENCE), "the second request never asked for the row"
        threading.Event().wait(longer)

    one = Sent(table, first, after=keep)
    assert held.wait(PATIENCE), "the first request never locked the table"
    waits_at = THE_PERSON if first == second and first[1] == JOIN else THE_LOCK
    two = Sent(table, second, before=asking.set, step=waits_at)
    return [one.answer(), two.answer()]


def in_turn(table: Table, first: Tap, second: Tap) -> list[Answer]:
    return [Sent(table, first).answer(), Sent(table, second).answer()]


BOTH_WAYS = pytest.mark.parametrize("send", [at_once, in_turn])


class Heard:
    """Stands in for the channel layer: every event sent."""

    def __init__(self) -> None:
        self.kinds: list[str] = []

    async def group_send(self, group: str, event: dict[str, Any]) -> None:
        self.kinds.append(event["type"])


@pytest.fixture
def heard() -> Generator[Heard]:
    layer = Heard()
    with patch("apps.core.effects.get_channel_layer", return_value=layer):
        yield layer


def seated(table: Table) -> set[int]:
    members = LobbyMember.objects.filter(lobby__code=table.code)
    return set(members.values_list("user_id", flat=True))


def dealt(table: Table) -> set[int]:
    game = Game.objects.get(lobby__code=table.code)
    return set(PlayerRole.objects.filter(game=game).values_list("user_id", flat=True))


def any_number(players: int = 4) -> Table:
    """A table that deals whoever is there (the automatic deck)."""
    table = Table(players=players)
    Lobby.objects.filter(code=table.code).update(
        settings={**TIMERS_OFF, "deck": "auto"}
    )
    return table


class TestTwoLeavesAtOnce:
    @pytest.mark.parametrize(
        ("first", "second"), list(product((OWNER, NEXT, OTHER), repeat=2))
    )
    def test_a_table_never_has_an_owner_who_is_not_at_it(
        self, heard: Heard, first: int, second: int
    ) -> None:
        table = Table(players=4)
        heard.kinds.clear()

        answers = at_once(table, (first, LEAVE), (second, LEAVE))

        twice = first == second
        assert table.lobby().host_id in seated(table)
        assert answers == [DONE, NOT_THERE if twice else DONE]
        assert seated(table) == set(table.ids) - {table.ids[first], table.ids[second]}
        assert heard.kinds.count("player.left") == (1 if twice else 2)

    @pytest.mark.parametrize("seat", [OWNER, NEXT])
    def test_one_leave_sent_twice_is_told_and_handed_on_once(
        self, heard: Heard, seat: int
    ) -> None:
        table = Table(players=4)
        if seat != OWNER:
            Lobby.objects.filter(code=table.code).update(acting_host=table.ids[seat])
        rev = table.lobby().rev
        heard.kinds.clear()

        at_once(table, (seat, LEAVE), (seat, LEAVE))

        assert sorted(heard.kinds) == ["host.changed", "lobby.update", "player.left"]
        assert table.lobby().rev == rev + 2
        assert table.lobby().acting_host_id is None

    def test_the_last_ones_leave_sent_twice_closes_the_table_once(self) -> None:
        table = Table(players=1)

        answers = at_once(table, (OWNER, LEAVE), (OWNER, LEAVE))

        assert answers == [DONE, CLOSED]
        assert not Lobby.objects.filter(code=table.code).exists()

    def test_a_copy_that_finds_the_table_closed_is_answered_404(self) -> None:
        """Its first copy got there, then the owner, the last one left, closed it."""
        table = Table(players=2)

        def the_table_closes() -> None:
            assert in_turn(table, (NEXT, LEAVE), (OWNER, LEAVE)) == [DONE, DONE]

        late = Sent(table, (NEXT, LEAVE), before=the_table_closes)

        assert late.answer() == CLOSED

    def test_a_guest_made_owner_of_a_dealt_table_is_refused_as_an_owner_is(
        self,
    ) -> None:
        table = any_number()

        def the_table_passes_on_and_deals() -> None:
            assert in_turn(table, (OWNER, LEAVE), (NEXT, START)) == [DONE, DEALT]

        late = Sent(table, (NEXT, LEAVE), before=the_table_passes_on_and_deals)

        assert late.answer() == (409, None)
        assert table.lobby().host_id == table.ids[NEXT]
        assert dealt(table) == seated(table) == set(table.ids[1:])


class TestALeaveAndAStartAtOnce:
    """The deal holds exactly who is at the table when it is dealt."""

    def test_a_guest_who_leaves_first_is_not_dealt_in(self) -> None:
        table = any_number()

        answers = at_once(table, (OTHER, LEAVE), (OWNER, START))

        assert answers == [DONE, DEALT]
        assert dealt(table) == seated(table) == set(table.ids) - {table.ids[OTHER]}
        assert table.lobby().host_id in seated(table)

    def test_a_guest_who_leaves_second_was_dealt_in_and_may_still_go(self) -> None:
        table = any_number()

        answers = at_once(table, (OWNER, START), (OTHER, LEAVE))

        assert answers == [DEALT, DONE]
        assert dealt(table) == set(table.ids)
        assert seated(table) == set(table.ids) - {table.ids[OTHER]}
        assert table.lobby().host_id in seated(table)

    def test_an_owner_who_leaves_first_deals_nothing(self) -> None:
        table = any_number()

        answers = at_once(table, (OWNER, LEAVE), (OWNER, START))

        assert answers == [DONE, (403, None)]
        assert not Game.objects.filter(lobby__code=table.code).exists()
        assert table.lobby().host_id == table.ids[NEXT]
        assert Sent(table, (NEXT, START)).answer() == DEALT
        assert dealt(table) == seated(table) == set(table.ids[1:])

    def test_an_owner_who_leaves_second_is_refused(self) -> None:
        table = any_number()

        answers = at_once(table, (OWNER, START), (OWNER, LEAVE))

        assert answers == [DEALT, (409, None)]
        assert dealt(table) == seated(table) == set(table.ids)
        assert table.lobby().host_id == table.ids[OWNER]


class TestWhatALateCopyIsAnswered:
    """The app counts on these; it does not repeat any of the three after a 5xx."""

    def test_a_leave_from_a_table_one_is_not_at(self) -> None:
        table = Table(players=2)
        guest, owner = (NEXT, LEAVE), (OWNER, LEAVE)

        assert in_turn(table, guest, guest) == [DONE, NOT_THERE]
        assert in_turn(table, owner, owner) == [DONE, CLOSED]
        assert Sent(table, guest).answer() == CLOSED

    @BOTH_WAYS
    def test_a_start_says_the_table_is_not_waiting(self, send: Any) -> None:
        table = any_number()

        answers = send(table, (OWNER, START), (OWNER, START))

        assert answers == [DEALT, (400, "lobby_not_waiting")]
        assert Game.objects.filter(lobby__code=table.code).count() == 1

    def test_no_other_refused_start_says_so(self) -> None:
        table = Table(players=2)

        answers = in_turn(table, (NEXT, START), (OWNER, START))

        assert answers == [(403, None), (400, None)]

    @BOTH_WAYS
    def test_a_play_again_on_a_table_already_waiting_changes_nothing(
        self, heard: Heard, send: Any
    ) -> None:
        table = Table()
        table.play_to_results()
        rev = table.lobby().rev
        heard.kinds.clear()

        answers = send(table, (OWNER, AGAIN), (OWNER, AGAIN))

        assert answers == [DONE, DONE]
        assert (table.lobby().status, table.lobby().rev) == ("waiting", rev + 1)
        assert sorted(heard.kinds) == ["lobby.update", "play.again"]

    @BOTH_WAYS
    def test_a_play_again_while_a_game_runs_is_refused(self, send: Any) -> None:
        table = Table()
        table.play_to_results()
        table.play_again()

        answers = send(table, (OWNER, START), (OWNER, AGAIN))

        assert answers == [DEALT, (409, None)]
        assert table.lobby().status == "in_game"
