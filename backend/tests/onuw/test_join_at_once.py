"""
Join against every other tap on a table, and one person's two tables, at the same moment.

A join takes the joining person's own row, then the table's; the others hold the
table's row and write rows that point at people. Neither may wait for the other in a
circle: Postgres ends one, and that phone gets a 500.
"""

from __future__ import annotations

import threading
from itertools import product
from typing import Any

from django.db.models.functions import Now
from django.urls import reverse

import pytest
from rest_framework.test import APIClient

from apps.core.lobbies import add_member
from apps.core.models import Lobby, LobbyMember, LobbySocket, User
from apps.onuw.engine.decks import auto_deck
from apps.onuw.models import Game, Phase, PlayerRole
from tests.onuw.test_leave_at_once import (
    AGAIN,
    BOTH_WAYS,
    CREATE,
    DEALT,
    DONE,
    JOIN,
    LEAVE,
    NEXT,
    OTHER,
    OWNER,
    PATIENCE,
    SET,
    START,
    THE_SEAT,
    Answer,
    Sent,
    Tap,
    any_number,
    at_once,
    dealt,
    in_turn,
    seated,
)
from tests.onuw.test_play_again import Table

pytestmark = [pytest.mark.integration, pytest.mark.django_db(transaction=True)]

NEWCOMER = 4
ALREADY: Answer = (400, "already_in_lobby")
SHUT: Answer = (400, "lobby_closed")
FULL: Answer = (400, "lobby_full")


def with_a_guest() -> tuple[APIClient, int]:
    """Somebody who is at no table."""
    client = APIClient()
    made = client.post(reverse("core:guest-create"), {}, format="json").json()
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {made['access']}")
    return client, made["user"]["id"]


def with_a_newcomer() -> Table:
    """Four at the table, and a fifth person who is at none."""
    table = any_number()
    client, user_id = with_a_guest()
    table.clients.append(client)
    table.ids.append(user_id)
    return table


def lay(table: Table, *, game_over: bool = False) -> None:
    """A new table for the same people (guests are slow to make, and counted), each
    seat another role: the owner; one who is connected, so that a role passes to them;
    the acting host; one more; and the newcomer."""
    settings = table.lobby().settings
    Lobby.objects.all().delete()
    lobby = Lobby.objects.create(
        host_id=table.ids[OWNER], game_type="onuw", settings=settings
    )
    table.code = lobby.code
    for user_id in table.ids[:NEWCOMER]:
        add_member(lobby, user_id)
    LobbySocket.objects.create(
        lobby=lobby,
        user_id=table.ids[NEXT],
        channel_name="next",
        connected_at=Now(),
        last_seen=Now(),
    )
    if game_over:
        assert Sent(table, (OWNER, START)).answer() == DEALT
        Game.objects.filter(lobby=lobby).update(phase=Phase.RESULTS)
        lobby.status = Lobby.Status.FINISHED
    lobby.acting_host_id = table.ids[OTHER]
    lobby.save(update_fields=["acting_host", "status"])


def left_behind(table: Table) -> dict[str, Any]:
    """The table as stored, its people named by seat."""
    seat = {None: None} | {user: i for i, user in enumerate(table.ids)}
    lobby = table.lobby()
    members = LobbyMember.objects.filter(lobby=lobby).order_by("joined_at", "id")
    roles = PlayerRole.objects.filter(game__lobby=lobby)
    return {
        "status": lobby.status,
        "rev": lobby.rev,
        "owner": seat[lobby.host_id],
        "acting": seat[lobby.acting_host_id],
        "seated": [seat[m.user_id] for m in members],
        "dealt": sorted(table.ids.index(role.user_id) for role in roles),
    }


WHO = {
    LEAVE: (OWNER, NEXT, OTHER, NEWCOMER),
    START: (OWNER, OTHER),
    AGAIN: (OWNER, OTHER),
    JOIN: (OWNER, NEXT, OTHER, NEWCOMER),
}


@pytest.mark.parametrize(
    ("first", "second"),
    list(product(WHO, repeat=2)),
    ids=lambda name: name.split("-", 1)[1],
)
def test_two_taps_at_once_end_as_one_after_the_other(first: str, second: str) -> None:
    table = with_a_newcomer()
    wrong = {}
    for one, two in product(WHO[first], WHO[second]):
        ends = []
        for send in (in_turn, at_once):
            lay(table, game_over=AGAIN in (first, second))
            answers = send(table, (one, first), (two, second))
            ends.append((answers, left_behind(table)))
        if ends[0] != ends[1] or any(status >= 500 for status, _ in answers):
            wrong[one, two] = ends

    assert wrong == {}


class TestAJoinSentAgain:
    """By somebody at the table, whose first answer was lost."""

    @pytest.mark.parametrize("longer", [0, 1.5])
    @pytest.mark.parametrize(
        ("other", "seat", "done"),
        [
            ((OWNER, LEAVE), NEXT, DONE),
            ((OTHER, LEAVE), NEXT, DONE),
            ((OWNER, START), OTHER, DEALT),
            ((NEWCOMER, JOIN), OWNER, DONE),
            ((OWNER, CREATE), OWNER, DEALT),
        ],
    )
    def test_it_stops_nobody_however_long_the_table_is_held(
        self, other: Tap, seat: int, done: Answer, longer: float
    ) -> None:
        table = with_a_newcomer()
        if other == (OTHER, LEAVE):
            lay(table)

        answers = at_once(table, other, (seat, JOIN), longer=longer)

        assert answers == [done, ALREADY]

    @BOTH_WAYS
    def test_the_game_has_started(self, send: Any) -> None:
        table, other = with_a_newcomer(), with_a_newcomer()

        assert send(table, (OWNER, START), (NEXT, JOIN)) == [DEALT, ALREADY]
        assert send(other, (OWNER, START), (NEWCOMER, JOIN)) == [DEALT, SHUT]

    @BOTH_WAYS
    def test_the_table_is_full(self, send: Any) -> None:
        table = with_a_newcomer()
        Lobby.objects.filter(code=table.code).update(max_players=4)

        assert send(table, (NEXT, JOIN), (NEWCOMER, JOIN)) == [ALREADY, FULL]
        assert send(table, (NEWCOMER, JOIN), (NEXT, JOIN)) == [FULL, ALREADY]

    @BOTH_WAYS
    def test_the_last_seat_was_taken_by_the_first_copy(self, send: Any) -> None:
        table = with_a_newcomer()
        Lobby.objects.filter(code=table.code).update(max_players=5)

        assert send(table, (NEWCOMER, JOIN), (NEWCOMER, JOIN)) == [DONE, ALREADY]


def set_for(number: int, *, seated_now: int = 4, at_the_door: int = 1) -> Table:
    """A table set for ``number`` with ``seated_now`` people, and people at its door:
    ``NEWCOMER`` is the first of them, the last in ``clients`` the last."""
    table = with_a_newcomer()
    for _ in range(at_the_door - 1):
        another = with_a_guest()
        table.clients.append(another[0])
        table.ids.append(another[1])
    lobby = table.lobby()
    lobby.settings = {**lobby.settings, "seats": number}
    lobby.save(update_fields=["settings"])
    for i in range(seated_now - NEWCOMER):
        add_member(lobby, User.objects.create_user(username=f"filler{i}").pk)
    return table


class TestATableFullByItsNumber:
    """The number is a target: who joins past it sits down, and it follows."""

    SECOND = NEWCOMER + 1

    @staticmethod
    def number_and_people(table: Table) -> tuple[int | None, int]:
        return table.lobby().settings["seats"], len(seated(table))

    @BOTH_WAYS
    @pytest.mark.parametrize(
        ("number", "here", "answers", "after"),
        [
            (5, 4, [DONE, DONE], (6, 6)),  # one seat left: it rises once
            (4, 4, [DONE, DONE], (6, 6)),
            (9, 9, [DONE, FULL], (10, 10)),
            (10, 10, [FULL, FULL], (10, 10)),
        ],
    )
    def test_two_friends_at_the_door(
        self,
        send: Any,
        number: int,
        here: int,
        answers: list[Answer],
        after: tuple[int, int],
    ) -> None:
        table = set_for(number, seated_now=here, at_the_door=2)

        assert send(table, (NEWCOMER, JOIN), (self.SECOND, JOIN)) == answers

        assert self.number_and_people(table) == after

    @BOTH_WAYS
    @pytest.mark.parametrize("joins_first", [True, False])
    def test_the_host_deals(self, send: Any, joins_first: bool) -> None:
        table = set_for(4)
        taps: list[Tap] = [(NEWCOMER, JOIN), (OWNER, START)]

        answers = send(table, *(taps if joins_first else reversed(taps)))

        assert answers == ([DONE, DEALT] if joins_first else [DEALT, SHUT])
        players = 5 if joins_first else 4
        assert dealt(table) == set(table.ids[:players]) == seated(table)
        cards = Game.objects.get(lobby__code=table.code).settings["roles"]
        assert cards == auto_deck(players)

    @BOTH_WAYS
    def test_the_host_deals_hand_chosen_cards_that_no_longer_do(
        self, send: Any
    ) -> None:
        table = set_for(4)
        lobby = table.lobby()
        lobby.settings |= {"deck": "custom", "roles": auto_deck(4)}
        lobby.save(update_fields=["settings"])

        answers = send(table, (NEWCOMER, JOIN), (OWNER, START))

        assert answers == [DONE, (400, None)]
        assert self.number_and_people(table) == (5, 5)
        assert not Game.objects.filter(lobby=lobby).exists()

    @BOTH_WAYS
    @pytest.mark.parametrize(
        ("asked", "joins_first", "second", "after"),
        [
            (4, True, (400, "bad_request"), (5, 5)),
            (4, False, DONE, (5, 5)),
            (6, True, DONE, (6, 5)),
            (6, False, DONE, (6, 5)),
            (None, True, DONE, (None, 5)),
            (None, False, DONE, (None, 5)),
        ],
    )
    def test_the_host_changes_the_number(
        self,
        send: Any,
        asked: int | None,
        joins_first: bool,
        second: Answer,
        after: tuple[int | None, int],
    ) -> None:
        table = set_for(4)
        change: Tap = (OWNER, SET, {"settings": {"seats": asked}})
        taps: list[Tap] = [(NEWCOMER, JOIN), change]

        answers = send(table, *(taps if joins_first else reversed(taps)))

        assert answers == [DONE, second]
        assert self.number_and_people(table) == after


class TestOnePersonAndTwoTables:
    @staticmethod
    def two_tables() -> tuple[Table, Table]:
        one, two = with_a_newcomer(), any_number()
        two.clients.append(one.clients[NEWCOMER])
        two.ids.append(one.ids[NEWCOMER])
        return one, two

    @staticmethod
    def held_at_the_seat(
        table: Table, tap: str, elsewhere: Table, other: str
    ) -> list[Answer]:
        """``tap`` has made its checks and waits, just before it takes the seat,
        until ``other`` is answered or has had time enough to show it waits."""
        checked, answered = threading.Event(), threading.Event()

        def wait() -> None:
            checked.set()
            answered.wait(0.5)

        first = Sent(table, (NEWCOMER, tap), before=wait, step=THE_SEAT)
        assert checked.wait(PATIENCE), "the first request never took a seat"
        second = Sent(elsewhere, (NEWCOMER, other))
        second.join(0.5)
        answered.set()
        return [first.answer(), second.answer()]

    def test_two_joins_leave_them_at_one(self) -> None:
        one, two = self.two_tables()

        answers = self.held_at_the_seat(one, JOIN, two, JOIN)

        assert answers == [DONE, (409, "already_at_table")]
        assert one.ids[NEWCOMER] in seated(one)
        assert one.ids[NEWCOMER] not in seated(two)

    @pytest.mark.parametrize("first", [JOIN, CREATE])
    def test_a_join_and_a_new_table_both_count(self, first: str) -> None:
        """A new table is never refused for the one its owner sits at, so this is
        what the join and then the new table give in turn."""
        one, two = self.two_tables()
        second = CREATE if first == JOIN else JOIN

        answers = self.held_at_the_seat(one, first, two, second)

        assert sorted(answers) == [DONE, DEALT]
        assert LobbyMember.objects.filter(user=one.ids[NEWCOMER]).count() == 2
