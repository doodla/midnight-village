"""
A Leave or a Play again held up on a bad line never acts on a later game.

Either may carry ``after_game``: the game ``GET /me/table/`` named when the player
tapped, or null. When the table has dealt since, it is ``409 game_dealt`` and nothing
changes (``apps.core.after_game``).
"""

from __future__ import annotations

import json
import threading
from collections.abc import Callable
from typing import Any

from django.urls import reverse

import pytest

from apps.core.models import LobbyMember
from apps.onuw.models import Game
from tests.onuw.test_leave_at_once import (
    AGAIN,
    CLOSED,
    DEALT,
    DONE,
    LEAVE,
    NEXT,
    NOT_THERE,
    OTHER,
    OWNER,
    PATIENCE,
    START,
    Answer,
    Heard,
    Sent,
    any_number,
    at_once,
    dealt,
    heard,
    seated,
)
from tests.onuw.test_play_again import Table

__all__ = ["heard"]  # the fixture

pytestmark = pytest.mark.integration

GAME_DEALT: Answer = (409, "game_dealt")
BAD: Answer = (400, "bad_request")
NO_CODE: Answer = (409, None)
ONUW_AGAIN = "onuw:lobby-play-again"
BOTH_ADDRESSES = pytest.mark.parametrize("again", [AGAIN, ONUW_AGAIN])


def named(table: Table, seat: int) -> str | None:
    """What this phone knows: the game ``GET /me/table/`` names."""
    game = table.clients[seat].get(reverse("core:my-table")).data["table"]["game"]
    return game and game["game_id"]


def tap(table: Table, seat: int, name: str, *body: Any) -> Answer:
    reply = table.clients[seat].post(
        reverse(name, kwargs={"code": table.code}),
        *map(json.dumps, body),  # by hand: DRF's test client cannot send half a letter
        content_type="application/json",
    )
    refused = 400 <= reply.status_code < 500
    return reply.status_code, reply.json().get("code") if refused else None


def after(game: Any) -> dict[str, Any]:
    return {"after_game": game}


def state(table: Table) -> tuple:
    lobby = table.lobby()
    fields = (lobby.status, lobby.rev, lobby.host_id, lobby.acting_host_id)
    return *fields, lobby.updated_at, seated(table), Game.objects.count()


@pytest.fixture
def table(db: None) -> Table:
    return Table()


class TestALeaveHeldUp:
    def test_past_the_first_deal_it_takes_nobody_out(self, table: Table) -> None:
        knew = named(table, NEXT)
        assert knew is None
        table.start()
        before = state(table)

        assert tap(table, NEXT, LEAVE, after(knew)) == GAME_DEALT

        assert state(table) == before

    def test_past_play_again_and_the_next_deal_it_takes_nobody_out(
        self, table: Table
    ) -> None:
        first = table.play_to_results()
        table.play_again()
        assert named(table, NEXT) == first
        table.start()
        before = state(table)

        assert tap(table, NEXT, LEAVE, after(first)) == GAME_DEALT

        assert state(table) == before

    def test_the_owners_is_told_of_the_deal_too(self, table: Table) -> None:
        table.start()

        assert tap(table, OWNER, LEAVE, after(None)) == GAME_DEALT
        assert tap(table, OWNER, LEAVE, after(named(table, OWNER))) == NO_CODE

        assert table.ids[OWNER] in seated(table)

    @pytest.mark.parametrize("when", ["waiting", "in_game", "finished", "reopened"])
    def test_one_that_names_the_game_there_is_leaves(
        self, table: Table, when: str
    ) -> None:
        if when == "in_game":
            table.start()
        elif when != "waiting":
            table.play_to_results()
        if when == "reopened":
            table.play_again()

        assert tap(table, NEXT, LEAVE, after(named(table, NEXT))) == DONE

        assert table.ids[NEXT] not in seated(table)

    def test_someone_who_sat_down_after_the_game_knows_of_none(
        self, table: Table
    ) -> None:
        table.play_to_results()
        table.play_again()
        tap(table, NEXT, LEAVE)
        newcomer = Table(players=1)
        table.clients.append(newcomer.host)
        table.ids.append(newcomer.ids[OWNER])
        tap(newcomer, OWNER, LEAVE)
        seat = len(table.ids) - 1
        assert tap(table, seat, "core:lobby-join") == DONE
        assert named(table, seat) is None

        assert tap(table, seat, LEAVE, after(None)) == DONE

    def test_someone_back_after_a_game_without_them_knows_of_none(
        self, db: None
    ) -> None:
        """The game they did play is an older one: the newest is not theirs."""
        table = any_number()
        table.play_to_results()
        assert tap(table, NEXT, LEAVE) == DONE
        client, person = table.clients.pop(NEXT), table.ids.pop(NEXT)
        table.play_again()
        table.play_to_results()
        table.play_again()
        table.clients.append(client)
        table.ids.append(person)
        seat = len(table.ids) - 1
        assert tap(table, seat, "core:lobby-join") == DONE

        assert named(table, seat) is None
        assert tap(table, seat, LEAVE, after(None)) == DONE

    def test_sent_again_after_it_worked_it_is_answered_as_ever(self, db: None) -> None:
        """Its first copy got there: that answer comes before the deal's."""
        table = any_number()
        body = after(table.play_to_results())
        assert tap(table, NEXT, LEAVE, body) == DONE
        assert tap(table, NEXT, LEAVE, body) == NOT_THERE
        table.play_again()
        table.start()
        assert tap(table, NEXT, LEAVE, body) == NOT_THERE
        table.lobby().delete()
        assert tap(table, NEXT, LEAVE, body) == CLOSED


@BOTH_ADDRESSES
class TestAPlayAgainHeldUp:
    def test_past_a_whole_game_it_leaves_the_next_end_board_up(
        self, table: Table, again: str
    ) -> None:
        first = table.play_to_results()
        assert tap(table, OWNER, again, after(first)) == DONE
        second = table.play_to_results()
        before = state(table)

        assert tap(table, OWNER, again, after(first)) == GAME_DEALT

        assert state(table) == before
        assert table.lobby().status == "finished"
        assert tap(table, OWNER, again, after(second)) == DONE

    def test_while_the_next_game_runs_it_is_told_of_the_deal(
        self, table: Table, again: str
    ) -> None:
        first = table.play_to_results()
        table.play_again()
        table.start()

        assert tap(table, OWNER, again, after(first)) == GAME_DEALT
        assert tap(table, OWNER, again, after(named(table, OWNER))) == NO_CODE

    def test_a_second_copy_on_a_waiting_table_is_still_done(
        self, table: Table, again: str
    ) -> None:
        first = table.play_to_results()
        assert tap(table, OWNER, again, after(first)) == DONE
        before = state(table)

        assert tap(table, OWNER, again, after(first)) == DONE

        assert state(table) == before

    def test_the_refusals_there_were_come_first(self, table: Table, again: str) -> None:
        table.start()

        assert tap(table, NEXT, again, after(None)) == (403, None)
        table.lobby().delete()
        assert tap(table, OWNER, again, after(None)) == CLOSED


class TestTheField:
    def test_left_out_nothing_is_asked(self, table: Table) -> None:
        """A phone that does not know: as before the field, whatever was dealt."""
        table.play_to_results()
        table.play_again()
        table.play_to_results()

        assert tap(table, OWNER, AGAIN) == DONE
        table.start()
        assert tap(table, NEXT, LEAVE) == DONE
        assert tap(table, OTHER, LEAVE, {"other": None}) == DONE
        assert tap(table, OTHER + 1, LEAVE, [1]) == DONE

    @pytest.mark.parametrize(("seat", "name"), [(NEXT, LEAVE), (OWNER, AGAIN)])
    def test_neither_null_nor_a_string_is_a_bad_request(
        self, table: Table, seat: int, name: str
    ) -> None:
        before = state(table)

        for value in (0, 7, True, False, 1.5, [], ["x"], {}, {"a": 1}):
            assert tap(table, seat, name, after(value)) == BAD, value

        assert state(table) == before

    @pytest.mark.parametrize(("seat", "name"), [(NEXT, LEAVE), (OWNER, AGAIN)])
    @pytest.mark.parametrize(
        ("kind", "refused"), [("application/json", 400), ("text/plain", 415)]
    )
    def test_a_body_that_cannot_be_read_is_refused(
        self, table: Table, seat: int, name: str, kind: str, refused: int
    ) -> None:
        before = state(table)

        reply = table.clients[seat].post(
            reverse(name, kwargs={"code": table.code}), "{", content_type=kind
        )

        assert reply.status_code == refused
        assert state(table) == before

    def test_a_string_that_is_no_games_id_differs(self, table: Table) -> None:
        strings = ["", "null", "\x00", "\ud800", "7" * 5000, "a-game"]
        for value in strings:
            assert tap(table, NEXT, LEAVE, after(value)) == GAME_DEALT, value
        table.play_to_results()
        for value in strings:
            assert tap(table, NEXT, LEAVE, after(value)) == GAME_DEALT, value
            assert tap(table, OWNER, AGAIN, after(value)) == GAME_DEALT, value

        assert table.lobby().status == "finished"
        assert seated(table) == set(table.ids)

    def test_a_game_of_another_table_differs(self, table: Table) -> None:
        table.play_to_results()
        elsewhere = Table().play_to_results()

        assert tap(table, NEXT, LEAVE, after(elsewhere)) == GAME_DEALT


@pytest.mark.django_db(transaction=True)
class TestAtTheMomentOfADeal:
    """Asked under the table's lock: the deal is there whole, or not at all."""

    def test_a_leave_behind_the_deal_changes_nothing(self) -> None:
        table = any_number()

        answers = at_once(table, (OWNER, START), (OTHER, LEAVE, after(None)))

        assert answers == [DEALT, GAME_DEALT]
        assert dealt(table) == seated(table) == set(table.ids)

    def test_a_leave_ahead_of_the_deal_is_not_dealt_in(self) -> None:
        table = any_number()

        answers = at_once(table, (OTHER, LEAVE, after(None)), (OWNER, START))

        assert answers == [DONE, DEALT]
        assert dealt(table) == seated(table) == set(table.ids) - {table.ids[OTHER]}

    def test_a_play_again_behind_the_next_deal_changes_nothing(self) -> None:
        table = Table()
        first = table.play_to_results()
        table.play_again()

        answers = at_once(table, (OWNER, START), (OWNER, AGAIN, after(first)))

        assert answers == [DEALT, GAME_DEALT]
        assert table.lobby().status == "in_game"

    def test_two_copies_at_once_are_answered_as_without_it(self) -> None:
        table = Table()
        body = after(table.play_to_results())

        again = at_once(table, (OWNER, AGAIN, body), (OWNER, AGAIN, body))
        leave = at_once(table, (NEXT, LEAVE, body), (NEXT, LEAVE, body))

        assert again == [DONE, DONE]
        assert leave == [DONE, NOT_THERE]

    @pytest.mark.parametrize(("seat", "name"), [(OWNER, AGAIN), (NEXT, LEAVE)])
    def test_one_held_up_on_the_server_for_a_whole_game(
        self, heard: Heard, seat: int, name: str
    ) -> None:
        table = Table()
        first = table.play_to_results()

        def a_whole_game() -> None:
            table.play_again()
            table.play_to_results()
            heard.kinds.clear()

        late = held_up(table, (seat, name, after(first)), a_whole_game)

        assert late == GAME_DEALT
        assert table.lobby().status == "finished"
        assert LobbyMember.objects.filter(lobby=table.lobby()).count() == 5
        assert heard.kinds == []


def held_up(
    table: Table, late: tuple[int, str, dict[str, Any]], meanwhile: Callable[[], None]
) -> Answer:
    """``late`` is on the server, about to ask for the table's row, for as long as
    ``meanwhile`` takes."""
    asking, go = threading.Event(), threading.Event()

    def wait() -> None:
        asking.set()
        go.wait()

    sent = Sent(table, late, before=wait)
    try:
        assert asking.wait(PATIENCE), "the late request never asked for the row"
        meanwhile()
    finally:
        go.set()
    return sent.answer()
