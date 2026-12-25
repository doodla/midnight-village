"""
A friend whose browser keeps nothing gets their own seat back.

Such a browser is a new guest after every reload. It says ``"keeps_nothing": true`` as
it makes or joins a table; when it comes back under the same name, and the phone of its
seat is gone, the new guest sits down in that seat instead of beside it
(``apps.core.take_over``).

Real commits, real sockets and, against another request, real threads.
"""

from __future__ import annotations

import json
import logging
import threading
from collections.abc import Callable, Generator
from contextlib import contextmanager, nullcontext
from datetime import timedelta
from typing import Any
from unittest.mock import patch

from django.db import connections
from django.urls import reverse
from django.utils import timezone as clock

import pytest
from channels.db import database_sync_to_async
from channels.layers import get_channel_layer
from channels.testing import WebsocketCommunicator
from rest_framework.test import APIClient

from apps.core import host, lobbies, presence
from apps.core.consumers import LobbyConsumer
from apps.core.models import Lobby, LobbyMember, LobbySocket, ScheduledTimer, User
from apps.onuw.models import Game, PlayerRole, SocketPresence
from tests.lock_order import circles, recorded
from tests.onuw.test_leave_at_once import (
    AGAIN,
    DEALT,
    DONE,
    JOIN,
    LEAVE,
    NEXT,
    NOT_THERE,
    OTHER,
    OWNER,
    PATIENCE,
    START,
    THE_LOCK,
    Answer,
    around,
    dealt,
    nothing,
    seated,
)
from tests.onuw.test_play_again import DECK, TIMERS_OFF, Table
from tests.sockets import dialled, heard, news_so_far, signed, up_to_the_beat

pytestmark = [pytest.mark.integration, pytest.mark.django_db(transaction=True)]

in_thread = database_sync_to_async
NAME = "Quillon Ash"
NAMES = ("Ana", NAME, "Cleo", "Dev", "Esme")
WORD = {"keeps_nothing": True}
NO_SEAT = 4004
FULL: Answer = (400, "lobby_full")
SHUT: Answer = (400, "lobby_closed")
TAKE_OFF = "core:lobby-take-off"
MARK, RENAME, DETAIL = "core:lobby-again", "core:lobby-rename", "core:lobby-detail"

Work = Callable[[], Any]


@pytest.fixture(autouse=True)
def seeded_deals(settings: Any) -> None:
    settings.DEBUG = True


@contextmanager
def an_hour_ago() -> Generator[None]:
    now = clock.now
    with patch("django.utils.timezone.now", lambda: now() - timedelta(hours=1)):
        yield


@contextmanager
def ten_minutes_later() -> Generator[None]:
    now = clock.now
    with patch("django.utils.timezone.now", lambda: now() + timedelta(minutes=10)):
        yield


class Friends(Table):
    """A table that sat down an hour ago; ``saying`` are the seats whose browser said
    the word."""

    def __init__(
        self,
        names: tuple[str, ...] = NAMES,
        *,
        saying: tuple[int, ...] = (NEXT,),
        **settings: Any,
    ) -> None:
        self.clients, self.ids, self.deck = [], [], DECK
        with an_hour_ago():
            for name in reversed(names):
                self.arrives(name)
            self.clients.reverse()
            self.ids.reverse()
            self.host = self.clients[OWNER]
            said = WORD if OWNER in saying else {}
            table = {"roles": DECK, **TIMERS_OFF, **settings}
            made = self.host.post(
                reverse("core:lobby-list"),
                {"game_type": "onuw", "settings": table, **said},
                format="json",
            )
            assert made.status_code == 201, made.json()
            self.code = made.json()["code"]
            for seat in range(1, len(names)):
                assert tap(self, seat, JOIN, WORD if seat in saying else {}) == DONE

    def arrives(self, name: str) -> int:
        """A new guest, at no table yet: their place in ``clients`` and ``ids``."""
        client = APIClient(raise_request_exception=False)
        url = reverse("core:guest-create")
        made = client.post(url, {"display_name": name}, format="json").json()
        client.credentials(HTTP_AUTHORIZATION=f"Bearer {made['access']}")
        self.clients.append(client)
        self.ids.append(made["user"]["id"])
        return len(self.ids) - 1

    def sits_as(self, seat: int, newcomer: int) -> None:
        """From now on ``seat`` is played by the newcomer's phone."""
        clients, ids = self.clients, self.ids
        clients[seat], clients[newcomer] = clients[newcomer], clients[seat]
        ids[seat], ids[newcomer] = ids[newcomer], ids[seat]
        self.host = self.clients[OWNER]


def post(table: Table, seat: int, name: str, body: Any = None) -> Any:
    url = reverse(name, kwargs={"code": table.code})
    return table.clients[seat].post(url, {} if body is None else body, format="json")


def answer(reply: Any) -> Answer:
    refused = 400 <= reply.status_code < 500
    return reply.status_code, reply.json().get("code") if refused else None


def tap(table: Table, seat: int, name: str, body: Any = None) -> Answer:
    return answer(post(table, seat, name, body))


def comes_back(table: Friends, name: str = NAME, body: Any = None) -> int:
    """A new guest of this name joins with the word, and is let in."""
    newcomer = table.arrives(name)
    assert tap(table, newcomer, JOIN, WORD if body is None else body) == DONE
    return newcomer


def heard_from(table: Table, seat: int, seconds_ago: float) -> None:
    """The seat's phone has a line, last heard that long ago."""
    user_id = table.ids[seat]
    host.register_lobby_connection(table.code, user_id, f"line-{user_id}")
    then = clock.now() - timedelta(seconds=seconds_ago)
    LobbySocket.objects.filter(user_id=user_id).update(last_seen=then)


def gone(table: Table, *seats: int) -> None:
    """Their phones died without a word, a little longer ago than the cutoff; so they
    sat down before that."""
    for seat in seats:
        heard_from(table, seat, presence.stale_seconds() + 5)
        lobby, key = table.lobby(), str(member(table, seat).pk)
        if key in (noted := lobby.asked.get("keeps_nothing", {})):
            noted[key] -= 60 * 60 * 1000
            lobby.save(update_fields=["asked"])


def member(table: Table, seat: int) -> LobbyMember:
    return LobbyMember.objects.get(lobby__code=table.code, user_id=table.ids[seat])


def in_order(table: Table) -> list[tuple[str, int]]:
    """Every seat's sign and who sits there, in the order the table shows."""
    lobby = Lobby.objects.get(code=table.code)
    body = APIClient()
    body.force_authenticate(lobby.host)
    players = body.get(reverse(DETAIL, kwargs={"code": table.code})).json()["players"]
    return [(p["token"], p["user"]["id"]) for p in players]


def given_to(before: list[tuple[str, int]], old: int, new: int) -> list:
    return [(sign, new if who == old else who) for sign, who in before]


def act_as_host(table: Table, seat: int) -> None:
    Lobby.objects.filter(code=table.code).update(acting_host=table.ids[seat])


def notes(table: Table) -> Any:
    return table.lobby().asked.get("keeps_nothing")


class TestTheirOwnSeatAgain:
    @pytest.mark.parametrize("seat", [NEXT, len(NAMES) - 1])
    def test_the_new_guest_sits_where_the_old_one_sat(self, seat: int) -> None:
        table = Friends(saying=(seat,))
        gone(table, seat)
        before, was = in_order(table), member(table, seat)

        newcomer = comes_back(table, NAMES[seat])

        old, new = table.ids[seat], table.ids[newcomer]
        assert in_order(table) == given_to(before, old, new)
        now = member(table, newcomer)
        assert (now.pk, now.token) == (was.pk, was.token)
        assert now.joined_at > was.joined_at, "a stay of its own"

    @pytest.mark.parametrize("name", ["quillon ash", "QUILLON ASH", " Quillon   Ash "])
    def test_a_name_is_the_same_whatever_its_case_and_spaces(self, name: str) -> None:
        table = Friends()
        gone(table, NEXT)
        newcomer = table.arrives("Somebody")
        User.objects.filter(pk=table.ids[newcomer]).update(display_name=name)

        assert tap(table, newcomer, JOIN, WORD) == DONE

        assert table.ids[NEXT] not in seated(table)

    def test_of_two_such_seats_it_is_the_earliest(self) -> None:
        table = Friends(("Ana", NAME, NAME, "Dev"), saying=(1, 2))
        gone(table, 1, 2)
        before = in_order(table)

        first = comes_back(table)

        assert in_order(table) == given_to(before, table.ids[1], table.ids[first])

    @pytest.mark.parametrize("apart", [0, 1, 3, 1500])
    def test_the_order_holds_however_close_two_joins_were(self, apart: int) -> None:
        table = Friends()
        first = member(table, OWNER).joined_at
        for place, user_id in enumerate(table.ids):
            LobbyMember.objects.filter(user_id=user_id).update(
                joined_at=first + timedelta(microseconds=apart * place)
            )

        for _reload in range(3):
            gone(table, NEXT)
            before = in_order(table)
            newcomer = comes_back(table)
            new = table.ids[newcomer]
            assert in_order(table) == given_to(before, table.ids[NEXT], new)
            table.sits_as(NEXT, newcomer)
            LobbyMember.objects.filter(user_id=new).update(disconnected_at=clock.now())

    def test_a_reload_that_closed_its_line_cleanly_is_gone_at_once(self) -> None:
        table = Friends()
        user_id = table.ids[NEXT]
        host.register_lobby_connection(table.code, user_id, "line")
        host.unregister_lobby_connection(table.code, user_id, "line")

        comes_back(table)

        assert user_id not in seated(table)

    def test_at_a_full_table_too(self) -> None:
        table = Friends()
        Lobby.objects.filter(code=table.code).update(max_players=len(NAMES))
        gone(table, NEXT)
        assert tap(table, table.arrives("Fin"), JOIN, WORD) == FULL

        newcomer = comes_back(table)

        assert table.ids[newcomer] in seated(table)
        assert len(seated(table)) == len(NAMES)

    def test_the_tables_number_stays(self) -> None:
        table = Friends(seats=len(NAMES))
        gone(table, NEXT)

        comes_back(table)

        assert len(seated(table)) == len(NAMES)
        assert table.lobby().settings["seats"] == len(NAMES)

    def test_before_a_practice_player_makes_room(self) -> None:
        table = Friends(seats=len(NAMES) + 1)
        assert tap(table, OWNER, "core:lobby-practice", {"count": 1}) == DONE
        gone(table, NEXT)

        comes_back(table)

        assert len(seated(table)) == len(NAMES) + 1

    def test_where_am_i_names_the_table_they_sat_down_at_last(self) -> None:
        table = Friends()
        gone(table, NEXT)
        newcomer = table.arrives(NAME)
        elsewhere = Friends(("Uma", "Vic"), saying=())
        there = reverse(JOIN, kwargs={"code": elsewhere.code})
        assert table.clients[newcomer].post(there).status_code == 200
        Lobby.objects.filter(code=elsewhere.code).update(status=Lobby.Status.IN_GAME)

        assert tap(table, newcomer, JOIN, WORD) == DONE

        here = table.clients[newcomer].get(reverse("core:my-table")).json()["table"]
        assert (here["lobby_code"], here["game"]) == (table.code, None)


class TestAnOrdinaryNewSeat:
    """Whatever is missing, the newcomer sits down beside the seat, as ever."""

    def beside(self, table: Friends, name: str = NAME, body: Any = None) -> None:
        before = in_order(table)
        newcomer = comes_back(table, name, body)
        *others, (_sign, last) = in_order(table)
        assert (others, last) == (before, table.ids[newcomer])

    @pytest.mark.parametrize("word", [None, False, 1, "true", "", [True], {"a": 1}])
    def test_a_word_that_is_not_true_is_no_word(self, word: Any) -> None:
        table = Friends()
        gone(table, NEXT)

        self.beside(table, body={"keeps_nothing": word})

    @pytest.mark.parametrize(
        ("body", "kind"),
        [
            (b"", "application/json"),
            (b"{", "application/json"),
            (b"[" * 5000, "application/json"),
            (b'["keeps_nothing"]', "application/json"),
            (b"keeps_nothing=true", "application/x-www-form-urlencoded"),
            (b"keeps_nothing", "text/plain"),
        ],
    )
    def test_no_body_makes_a_join_fail(self, body: bytes, kind: str) -> None:
        table = Friends()
        gone(table, NEXT)
        newcomer = table.arrives(NAME)
        url = reverse(JOIN, kwargs={"code": table.code})

        reply = table.clients[newcomer].generic("POST", url, body, content_type=kind)

        assert reply.status_code == 200
        assert {table.ids[NEXT], table.ids[newcomer]} <= seated(table)

    @pytest.mark.parametrize("word", [None, False, "true", 1])
    def test_a_table_made_with_an_odd_word_keeps_things(self, word: Any) -> None:
        table = Friends(("Ana",), saying=())
        made = table.host.post(
            reverse("core:lobby-list"),
            {"game_type": "onuw", "keeps_nothing": word},
            format="json",
        )
        assert made.status_code == 201
        table.code = made.json()["code"]
        LobbyMember.objects.filter(lobby__code=table.code).update(
            disconnected_at=clock.now() - timedelta(hours=1)
        )

        self.beside(table, "Ana")

    def test_an_ordinary_phone_keeps_seat_and_role_however_long_it_sleeps(self) -> None:
        table = Friends(("Ana", NAME, "Cleo"), saying=())
        long = clock.now() - timedelta(hours=11)
        LobbyMember.objects.update(disconnected_at=long, joined_at=long)
        act_as_host(table, NEXT)

        self.beside(table)
        self.beside(table, "Ana")

        lobby = table.lobby()
        roles = (lobby.host_id, lobby.acting_host_id)
        assert roles == (table.ids[OWNER], table.ids[NEXT])

    def test_another_name(self) -> None:
        table = Friends()
        gone(table, NEXT)

        self.beside(table, "Quillon")

    def test_a_phone_heard_within_the_cutoff_is_not_gone(self) -> None:
        table = Friends()
        heard_from(table, NEXT, presence.stale_seconds() - 10)

        self.beside(table)

    def test_nor_one_that_has_not_opened_its_first_line_yet(self) -> None:
        table = Friends()
        gone(table, NEXT)
        table.sits_as(NEXT, comes_back(table))

        self.beside(table)

    def test_nor_one_still_on_the_end_board(self) -> None:
        table = Friends()
        game_id = table.play_to_results()
        assert table.play_again().status_code == 200
        gone(table, NEXT)
        SocketPresence.objects.create(
            game_id=game_id,
            user_id=table.ids[NEXT],
            channel_name="board",
            connected_at=clock.now(),
            last_seen=clock.now(),
        )

        self.beside(table)

    @pytest.mark.parametrize("of_the_seat", [True, False])
    def test_an_account_that_is_no_guest(self, of_the_seat: bool) -> None:
        table = Friends()
        gone(table, NEXT)
        newcomer = table.arrives(NAME)
        who = table.ids[NEXT if of_the_seat else newcomer]
        User.objects.filter(pk=who).update(is_guest=False)

        assert tap(table, newcomer, JOIN, WORD) == DONE

        assert {table.ids[NEXT], table.ids[newcomer]} <= seated(table)

    def test_a_practice_players_name(self) -> None:
        table = Friends()
        assert tap(table, OWNER, "core:lobby-practice", {"count": 1}) == DONE
        played = LobbyMember.objects.get(user__username__startswith="practice-")

        self.beside(table, played.user.display_name)


class TestTodaysRefusals:
    def test_while_a_game_runs_and_on_its_end_board(self) -> None:
        table = Friends()
        gone(table, NEXT)
        started = table.start()
        assert started.status_code == 201
        newcomer = table.arrives(NAME)
        closed = {"detail": "Lobby is not accepting players.", "code": "lobby_closed"}

        assert post(table, newcomer, JOIN, WORD).json() == closed
        guest, guest_id = table.clients.pop(), table.ids.pop()
        table.finish_game(started.json()["game_id"])
        table.clients.append(guest)
        table.ids.append(guest_id)
        assert post(table, newcomer, JOIN, WORD).json() == closed
        assert table.ids[NEXT] in seated(table)

    def test_somebody_who_already_sits_here(self) -> None:
        table = Friends(("Ana", NAME, NAME), saying=(1, 2))
        gone(table, 1)

        assert tap(table, 2, JOIN, WORD) == (400, "already_in_lobby")

        assert table.ids[1] in seated(table)

    def test_somebody_at_another_waiting_table(self) -> None:
        table = Friends()
        gone(table, NEXT)
        newcomer = table.arrives(NAME)
        made = table.clients[newcomer].post(
            reverse("core:lobby-list"), {"game_type": "onuw"}, format="json"
        )
        assert made.status_code == 201

        assert tap(table, newcomer, JOIN, WORD) == (409, "already_at_table")

        assert table.ids[NEXT] in seated(table)


class TestTheHostRole:
    def roles(self, table: Table) -> tuple[int, int | None]:
        lobby = table.lobby()
        return lobby.host_id, lobby.acting_host_id

    def test_it_comes_back_with_the_owners_seat(self) -> None:
        table = Friends(saying=(OWNER,))
        gone(table, OWNER)
        before = in_order(table)

        newcomer = comes_back(table, "Ana")

        assert self.roles(table) == (table.ids[newcomer], None)
        assert in_order(table) == given_to(
            before, table.ids[OWNER], table.ids[newcomer]
        )
        assert tap(table, OWNER, START) == (403, None)
        assert tap(table, newcomer, START) == DEALT

    def test_an_owner_who_comes_back_takes_it_from_the_acting_host(self) -> None:
        table = Friends(saying=(OWNER,))
        gone(table, OWNER)
        act_as_host(table, OTHER)

        newcomer = comes_back(table, "Ana")

        owner = table.ids[newcomer]
        assert self.roles(table) == (owner, table.ids[OTHER])
        host.register_lobby_connection(table.code, owner, "back")
        assert self.roles(table) == (owner, None)

    def test_it_comes_back_with_the_acting_hosts_seat(self) -> None:
        table = Friends()
        gone(table, NEXT)
        act_as_host(table, NEXT)

        newcomer = comes_back(table)

        assert self.roles(table) == (table.ids[OWNER], table.ids[newcomer])

    @pytest.mark.parametrize("passed", [False, True])
    def test_the_new_phone_shows_as_here_until_the_grace_period_is_over(
        self, passed: bool
    ) -> None:
        """The seat keeps its old place in the order; the friend sat down now."""
        table = Friends()
        gone(table, NEXT)

        newcomer = comes_back(table)

        with ten_minutes_later() if passed else nullcontext():
            shown = lobbies.connected_members(table.lobby())
        assert (table.ids[newcomer] in shown) is not passed

    @pytest.mark.uses_timers
    @pytest.mark.parametrize("seat", [OWNER, NEXT])
    def test_it_passes_on_when_the_new_phone_never_opens_a_line(
        self, seat: int
    ) -> None:
        table = Friends(saying=(seat,))
        gone(table, OWNER)
        gone(table, seat)
        if seat == NEXT:
            act_as_host(table, NEXT)
        newcomer = comes_back(table, NAMES[seat])
        lobby = table.lobby()
        assert lobby.effective_host_id == table.ids[newcomer]
        assert ScheduledTimer.objects.filter(key=host.timer_key(lobby)).exists()

        with ten_minutes_later():
            host.register_lobby_connection(table.code, table.ids[OTHER], "here")
            host._handover_due(lobby.pk)

            assert table.lobby().effective_host_id == table.ids[OTHER]

    @pytest.mark.uses_timers
    @pytest.mark.parametrize("said", [True, False])
    @pytest.mark.parametrize("seat", [OWNER, NEXT])
    def test_a_line_that_just_went_quiet_does_not_lose_it_at_once(
        self, seat: int, said: bool
    ) -> None:
        table = Friends(saying=(seat,) if said else ())
        heard_from(table, seat, presence.stale_seconds() + 1)
        if seat == NEXT:
            act_as_host(table, NEXT)

        host.register_lobby_connection(table.code, table.ids[OTHER], "a friend")

        assert table.lobby().effective_host_id == table.ids[seat]

    @pytest.mark.uses_timers
    def test_an_old_game_does_not_make_the_one_who_sat_down_now_long_gone(self) -> None:
        table = Friends(saying=(OWNER,))
        game_id = table.play_to_results()
        assert table.play_again().status_code == 200
        PlayerRole.objects.filter(game_id=game_id, user_id=table.ids[OWNER]).update(
            disconnected_at=clock.now() - timedelta(minutes=9), asked={}
        )
        gone(table, OWNER)
        newcomer = comes_back(table, "Ana")
        gone(table, newcomer)
        host.check_lobby_presence(table.lobby().pk, table.ids[newcomer])
        assert tap(table, OWNER, JOIN, WORD) == DONE  # the old tab, in front again

        host.register_lobby_connection(table.code, table.ids[OTHER], "a friend")

        assert table.lobby().effective_host_id == table.ids[OWNER]

    def test_no_other_seat_brings_it(self) -> None:
        table = Friends()
        gone(table, NEXT)
        act_as_host(table, OTHER)

        comes_back(table)

        assert self.roles(table) == (table.ids[OWNER], table.ids[OTHER])


class TestTheHostTakesThemOff:
    @pytest.mark.parametrize("seat", [OWNER, NEXT])
    def test_a_tap_that_means_the_old_phone_leaves_the_new_one_alone(
        self, seat: int
    ) -> None:
        table = Friends(saying=(seat,))
        gone(table, seat)
        tapper = OTHER if seat == OWNER else OWNER
        old_stay = member(table, seat).joined_at.isoformat()
        newcomer = comes_back(table, NAMES[seat])
        if seat == OWNER:
            act_as_host(table, OTHER)
        before = in_order(table)

        for place in (seat, newcomer):
            body = {"user_id": table.ids[place], "joined_at": old_stay}
            assert tap(table, tapper, TAKE_OFF, body) == DONE
            assert in_order(table) == before

        stay = member(table, newcomer).joined_at.isoformat()
        body = {"user_id": table.ids[newcomer], "joined_at": stay}
        assert tap(table, tapper, TAKE_OFF, body) == DONE
        assert table.ids[newcomer] not in seated(table)
        assert notes(table) is None

    @pytest.mark.parametrize("seat", [OWNER, NEXT])
    @pytest.mark.parametrize("off_first", [True, False])
    def test_at_the_same_moment(self, seat: int, off_first: bool) -> None:
        with recorded() as seen:
            table = Friends(saying=(seat,))
            gone(table, seat)
            tapper = OTHER if seat == OWNER else OWNER
            if seat == OWNER:
                act_as_host(table, OTHER)
            stay = member(table, seat).joined_at.isoformat()
            body = {"user_id": table.ids[seat], "joined_at": stay}
            newcomer = table.arrives(NAMES[seat])
            both = [
                lambda: tap(table, tapper, TAKE_OFF, body),
                lambda: tap(table, newcomer, JOIN, WORD),
            ]
            answers = race(*(both if off_first else reversed(both)))

        assert answers == [DONE, DONE]
        assert table.ids[seat] not in seated(table)
        assert table.ids[newcomer] in seated(table)
        assert len(seated(table)) == len(NAMES)
        assert len(notes(table)) == 1
        assert not circles(seen.transactions)


class TestSeveralGamesLater:
    def test_every_reload_is_dealt_into_the_next_game_once(self) -> None:
        table = Friends()
        old_games = []
        for seed in (7, 8, 9):
            game_id = table.play_to_results(seed)
            assert dealt_into(game_id) == set(table.ids[: len(NAMES)])
            assert tap(table, NEXT, MARK, {"again": True}) == DONE
            old_games.append((game_id, table.clients[NEXT]))
            assert table.play_again().status_code == 200
            gone(table, NEXT)

            newcomer = table.arrives(NAME)
            assert tap(table, newcomer, JOIN, WORD) == DONE
            table.sits_as(NEXT, newcomer)
            table.clients.pop()
            table.ids.pop()

            assert member(table, NEXT).again_after == ""
            assert seated(table) == set(table.ids)
            assert len(notes(table)) == 1
            results = reverse("onuw:results", kwargs={"game_id": game_id})
            assert table.clients[NEXT].get(results).status_code == 403

        for game_id, old_phone in old_games:
            results = reverse("onuw:results", kwargs={"game_id": game_id})
            assert old_phone.get(results).status_code == 200


def dealt_into(game_id: str) -> set[int]:
    return set(
        PlayerRole.objects.filter(game_id=game_id).values_list("user_id", flat=True)
    )


class TestTheOldPhone:
    def test_it_is_answered_as_somebody_who_left(self) -> None:
        table = Friends()
        table.play_to_results()
        assert table.play_again().status_code == 200
        gone(table, NEXT)
        comes_back(table)
        assert tap(table, OTHER, LEAVE) == DONE

        def told(seat: int) -> list[tuple[int, Any]]:
            client = table.clients[seat]
            here = reverse(DETAIL, kwargs={"code": table.code})
            replies = [
                client.get(reverse("core:my-table")),
                client.get(here),
                client.get(reverse("onuw:current-game")),
                client.patch(here, {"settings": {"seats": 9}}, format="json"),
                post(table, seat, LEAVE),
                post(table, seat, MARK, {"again": True}),
                post(table, seat, RENAME, {"display_name": "Zed"}),
                post(table, seat, AGAIN),
                post(table, seat, START),
                post(table, seat, "core:lobby-practice", {"count": 1}),
            ]
            return [(reply.status_code, reply.json()) for reply in replies]

        assert told(NEXT) == told(OTHER)
        assert tap(table, NEXT, LEAVE) == NOT_THERE
        assert User.objects.filter(pk=table.ids[NEXT], is_active=True).exists()


class TestTheNote:
    @pytest.mark.parametrize("seat", [OWNER, NEXT])
    def test_it_goes_with_a_leave(self, seat: int) -> None:
        table = Friends(saying=(seat,))
        assert notes(table)

        assert tap(table, seat, LEAVE) == DONE

        assert notes(table) is None

    def test_anothers_leave_leaves_it(self) -> None:
        table = Friends()
        was = notes(table)

        assert tap(table, OTHER, LEAVE) == DONE

        assert notes(table) == was

    def test_one_of_a_seat_that_went_another_way_goes_with_the_next(self) -> None:
        table = Friends()
        LobbyMember.objects.filter(user_id=table.ids[NEXT]).delete()

        comes_back(table)

        assert len(notes(table)) == 1

    def test_the_taps_kept_beside_it_leave_it_alone(self) -> None:
        table = Friends()
        was = notes(table)
        here = reverse(DETAIL, kwargs={"code": table.code})
        settings = {"discussion_seconds": 60, "keeps_nothing": {}}

        patched = table.host.patch(
            here, {"settings": settings, "asked": 5}, format="json"
        )
        assert patched.status_code == 200, patched.json()
        seat = {"count": 1, "asked": 6}
        assert tap(table, OWNER, "core:lobby-practice", seat) == DONE

        assert notes(table) == was
        assert set(table.lobby().asked) == {
            "discussion_seconds",
            "practice",
            "keeps_nothing",
        }
        assert "keeps_nothing" not in table.lobby().settings

    def test_a_join_without_the_word_writes_none(self) -> None:
        assert Friends(saying=()).lobby().asked == {}


class TestNothingTells:
    def test_the_answer_is_an_ordinary_joins(self) -> None:
        def shape(value: Any) -> Any:
            if isinstance(value, dict):
                return {key: shape(inner) for key, inner in value.items()}
            if isinstance(value, list):
                return [shape(inner) for inner in value[:1]]
            return type(value)

        table = Friends()
        ordinary = post(table, table.arrives(NAME), JOIN)
        gone(table, NEXT)
        reply = post(table, table.arrives(NAME), JOIN, WORD)

        assert table.ids[NEXT] not in seated(table)
        assert reply.status_code == ordinary.status_code == 200
        assert shape(reply.json()) == shape(ordinary.json())
        assert "keeps_nothing" not in reply.content.decode()
        assert str(table.ids[NEXT]) not in {
            str(p["user"]["id"]) for p in reply.json()["players"]
        }

    def test_the_log_has_no_name(self, caplog: pytest.LogCaptureFixture) -> None:
        table = Friends()
        gone(table, NEXT)

        with caplog.at_level(logging.DEBUG):
            comes_back(table)

        ours = [r.getMessage() for r in caplog.records if r.name.startswith("apps")]
        assert ours
        assert not [line for line in ours if "quillon" in line.lower()]


async def _line(kind: str, place: str, user: User) -> WebsocketCommunicator:
    socket = dialled(f"/ws/{kind}/{place}/", signed(user))
    await up_to_the_beat(socket)
    return socket


async def _to_the_close(socket: WebsocketCommunicator) -> tuple[list[dict], int]:
    """What the line says until the server closes it, and the code of the close."""
    frames: list[dict] = []
    while True:
        said = await socket.receive_output(timeout=10)
        if said["type"] == "websocket.close":
            await socket.disconnect(said["code"])
            return frames, said["code"]
        frame = json.loads(said["text"])
        if frame["type"] != "beat":
            frames.append(frame)


async def _still_open(socket: WebsocketCommunicator) -> bool:
    """Whether it still answers its phone (any frame gets the one refusal)."""
    await socket.send_json_to({})
    while True:
        said = await socket.receive_output(timeout=10)
        if said["type"] == "websocket.close":
            return False
        if json.loads(said["text"])["type"] == "error":
            return True


def _kinds(frames: list[dict]) -> list[str]:
    return [frame["type"] for frame in frames]


def _nobody_heard_them() -> None:
    """The lines stay open here, but the server has not heard them since the cutoff."""
    then = clock.now() - timedelta(seconds=presence.stale_seconds() + 5)
    LobbySocket.objects.update(last_seen=then)
    SocketPresence.objects.update(last_seen=then)


@database_sync_to_async
def _friends(*, after_a_game: bool = False) -> tuple[Friends, str, list[User]]:
    table = Friends()
    game_id = table.play_to_results() if after_a_game else ""
    if after_a_game:
        assert table.play_again().status_code == 200
    users = User.objects.in_bulk(table.ids)
    return table, game_id, [users[pk] for pk in table.ids]


async def test_the_others_hear_an_ordinary_join() -> None:
    table, _game_id, users = await _friends()
    watcher = await _line("lobby", table.code, users[OTHER])
    group = f"lobby_{table.code}"
    await news_so_far(watcher, group)

    await in_thread(comes_back)(table, "Somebody Else")
    ordinary = await news_so_far(watcher, group)
    await in_thread(gone)(table, NEXT)
    await news_so_far(watcher, group)
    await in_thread(comes_back)(table)
    taken_over = await news_so_far(watcher, group)

    assert _kinds(taken_over) == _kinds(ordinary) == ["lobby_update", "player_joined"]
    assert "keeps_nothing" not in json.dumps(taken_over)
    assert taken_over[1] == ordinary[1]
    await watcher.disconnect()


async def test_an_end_board_still_open_hears_an_ordinary_leave() -> None:
    table, game_id, users = await _friends(after_a_game=True)
    watcher = await _line("game", game_id, users[OTHER])
    await in_thread(gone)(table, NEXT)

    await in_thread(comes_back)(table)

    *_opening, told = await _all_so_far(watcher)
    assert told == {"type": "player_left", "player_id": users[NEXT].pk}
    await watcher.disconnect()


async def _all_so_far(socket: WebsocketCommunicator) -> list[dict]:
    await socket.send_json_to({})
    frames: list[dict] = []
    while True:
        frame = await heard(socket, timeout=10)
        if frame["type"] == "error":
            return frames
        frames.append(frame)


async def test_the_old_phones_lines_are_closed_and_no_others() -> None:
    table, game_id, users = await _friends(after_a_game=True)
    old = [
        await _line("lobby", table.code, users[NEXT]),
        await _line("game", game_id, users[NEXT]),
    ]
    others = [
        await _line("lobby", table.code, users[OTHER]),
        await _line("game", game_id, users[OTHER]),
    ]
    await in_thread(_nobody_heard_them)()

    await in_thread(comes_back)(table)

    assert [(await _to_the_close(line))[1] for line in old] == [NO_SEAT] * 2
    for line in others:
        assert await _still_open(line)
        await line.disconnect()
    left = LobbySocket.objects.filter(user=users[NEXT])
    assert not await in_thread(left.exists)()


async def test_a_line_that_was_just_opening_is_closed_too() -> None:
    """Let in while the seat was still theirs, in the table's group only once the
    close had gone by."""
    table, _game_id, users = await _friends()
    await in_thread(gone)(table, NEXT)
    look = vars(LobbyConsumer)["_check_lobby_membership"]

    async def then_taken_over(self: Any, *args: Any) -> bool:
        there: bool = await look(self, *args)
        await in_thread(comes_back)(table)
        return there

    line = dialled(f"/ws/lobby/{table.code}/", signed(users[NEXT]))
    with patch.object(LobbyConsumer, "_check_lobby_membership", then_taken_over):
        assert (await line.connect(timeout=10))[0]
        assert await _to_the_close(line) == ([], NO_SEAT)


async def test_a_close_that_comes_late_spares_somebody_seated_again() -> None:
    table, _game_id, users = await _friends()
    await in_thread(gone)(table, NEXT)
    await in_thread(comes_back)(table)
    assert await in_thread(tap)(table, NEXT, JOIN) == DONE
    line = await _line("lobby", table.code, users[NEXT])

    layer = get_channel_layer()
    assert layer is not None
    late = {"player_id": users[NEXT].pk, "lobby_code": table.code}
    await layer.group_send(f"lobby_{table.code}", {"type": "seat.lost", **late})

    assert await _still_open(line)
    await line.disconnect()


async def test_two_different_friends_of_one_name_whose_browsers_keep_nothing() -> None:
    """The second takes the seat of the first, whose phone was away past the cutoff.
    The first is not shut out: the code gives them a seat of their own."""
    table, _game_id, users = await _friends()
    first = users[NEXT]
    phone = await _line("lobby", table.code, first)

    within = await in_thread(comes_back)(table)
    assert {first.pk, table.ids[within]} <= await in_thread(seated)(table)
    assert await _still_open(phone), "a seat of their own, beside the first"
    assert await in_thread(tap)(table, within, LEAVE) == DONE

    await in_thread(_nobody_heard_them)()
    second = await in_thread(comes_back)(table)
    assert first.pk not in await in_thread(seated)(table)
    _frames, code = await _to_the_close(phone)
    assert code == NO_SEAT

    again = dialled(f"/ws/lobby/{table.code}/", signed(first))
    assert await again.connect(timeout=10) == (False, NO_SEAT)
    assert await in_thread(tap)(table, NEXT, LEAVE) == NOT_THERE
    assert await in_thread(tap)(table, NEXT, MARK, {"again": True}) == (
        403,
        "not_in_lobby",
    )

    line = await _line(
        "lobby", table.code, await User.objects.aget(pk=table.ids[second])
    )
    assert await in_thread(tap)(table, NEXT, JOIN, WORD) == DONE
    assert {first.pk, table.ids[second]} <= await in_thread(seated)(table)
    assert await _still_open(line)
    await line.disconnect()
    back = await _line("lobby", table.code, first)
    await back.disconnect()


def race(first: Work, second: Work) -> list[Any]:
    """Each on its own thread and connection: ``first`` gets the table's row and keeps
    it until ``second`` is about to ask for it."""
    held, asking = threading.Event(), threading.Event()
    done: list[Any] = [None, None]

    def keep() -> None:
        held.set()
        assert asking.wait(PATIENCE), "the second never asked for the row"
        threading.Event().wait(0.1)

    def run(place: int, work: Work, before: Work, after: Work) -> None:
        try:
            with around(THE_LOCK, before, after):
                done[place] = work()
        except Exception as error:
            done[place] = error
        finally:
            connections.close_all()

    threads = [
        threading.Thread(target=run, args=args, daemon=True)
        for args in ((0, first, nothing, keep), (1, second, asking.set, nothing))
    ]
    threads[0].start()
    assert held.wait(PATIENCE), f"the first never locked the table: {done[0]}"
    threads[1].start()
    for thread in threads:
        thread.join(PATIENCE)
        assert not thread.is_alive(), "they wait for each other"
    return done


class TestAtTheSameMoment:
    @pytest.mark.parametrize("full", [False, True])
    def test_two_newcomers_of_one_name(self, full: bool) -> None:
        table = Friends(seats=len(NAMES))
        if full:
            Lobby.objects.filter(code=table.code).update(max_players=len(NAMES))
        gone(table, NEXT)
        before = in_order(table)
        one, two = table.arrives(NAME), table.arrives(NAME)

        answers = race(
            lambda: tap(table, one, JOIN, WORD), lambda: tap(table, two, JOIN, WORD)
        )

        assert answers == [DONE, FULL if full else DONE]
        now = in_order(table)
        taken = given_to(before, table.ids[NEXT], table.ids[one])
        assert now[: len(NAMES)] == taken
        assert [who for _sign, who in now[len(NAMES) :]] == (
            [] if full else [table.ids[two]]
        )
        assert table.lobby().settings["seats"] == len(now)

    @pytest.mark.parametrize("deal_first", [True, False])
    def test_as_the_deal(self, deal_first: bool) -> None:
        table = Friends()
        gone(table, NEXT)
        newcomer = table.arrives(NAME)
        both: list[Work] = [
            lambda: tap(table, OWNER, START),
            lambda: tap(table, newcomer, JOIN, WORD),
        ]

        answers = race(*(both if deal_first else reversed(both)))

        assert answers == ([DEALT, SHUT] if deal_first else [DONE, DEALT])
        assert dealt(table) == seated(table)
        assert (table.ids[NEXT] in dealt(table)) is deal_first
        assert (table.ids[newcomer] in dealt(table)) is not deal_first
        assert Game.objects.count() == 1

    @pytest.mark.parametrize("back_first", [True, False])
    def test_as_the_old_phones_own_return(self, back_first: bool) -> None:
        table = Friends()
        gone(table, NEXT)
        old, newcomer = table.ids[NEXT], table.arrives(NAME)
        both: list[Work] = [
            lambda: host.register_lobby_connection(table.code, old, "back"),
            lambda: tap(table, newcomer, JOIN, WORD),
        ]

        answers = race(*(both if back_first else reversed(both)))

        assert answers == ([True, DONE] if back_first else [DONE, False])
        assert (old in seated(table)) is back_first
        assert table.ids[newcomer] in seated(table)
        assert LobbySocket.objects.filter(user_id=old).exists() is back_first

    @pytest.mark.parametrize("seat", [OWNER, NEXT])
    @pytest.mark.parametrize("leave_first", [True, False])
    def test_as_the_old_phones_late_leave(self, seat: int, leave_first: bool) -> None:
        table = Friends(saying=(seat,))
        gone(table, seat)
        newcomer = table.arrives(NAMES[seat])
        both: list[Work] = [
            lambda: tap(table, seat, LEAVE),
            lambda: tap(table, newcomer, JOIN, WORD),
        ]

        answers = race(*(both if leave_first else reversed(both)))

        assert answers == ([DONE, DONE] if leave_first else [DONE, NOT_THERE])
        expected = {*table.ids} - {table.ids[seat]}
        assert seated(table) == expected
        assert table.lobby().host_id in expected
        assert len(notes(table)) == 1

    @pytest.mark.uses_timers
    def test_it_locks_in_the_order_everything_else_does(self) -> None:
        with recorded() as seen:
            table = Friends(saying=(OWNER, NEXT))
            for seat in (OWNER, NEXT, OTHER):
                user_id = table.ids[seat]
                host.register_lobby_connection(table.code, user_id, f"l{seat}")
            gone(table, OWNER, NEXT)
            comes_back(table)
            newcomer = comes_back(table, "Ana")
            host.register_lobby_connection(table.code, table.ids[newcomer], "new")
            assert tap(table, OTHER, LEAVE) == DONE
            host.unregister_lobby_connection(table.code, table.ids[newcomer], "new")

        found = circles(seen.transactions)
        assert not found, "\n\n".join(map(str, found))
