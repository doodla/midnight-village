"""
The host takes a friend off the table (``POST /lobbies/<code>/take-off/``), and a Leave
that names its own stay (``joined_at``).

A take-off is a leave somebody else asked for: the same rows go, the same things are
told, and then the friend's own lines at this table are closed with 4010. Both name one
stay at the table, so a late copy never touches a later one.

Real commits, real sockets and, against another request, real threads.
"""

from __future__ import annotations

import asyncio
import json
import threading
from collections.abc import Callable, Generator
from datetime import UTC, datetime, timedelta
from typing import Any
from unittest.mock import patch

from django.db import connection, connections, transaction
from django.test.utils import CaptureQueriesContext
from django.urls import reverse
from django.utils import timezone as clock

import pytest
from channels.db import database_sync_to_async
from channels.layers import get_channel_layer
from channels.testing import WebsocketCommunicator
from rest_framework.test import APIClient

from apps.core import host, practice, presence
from apps.core.consumers import LobbyConsumer, TolerantJsonWebsocketConsumer
from apps.core.models import Lobby, LobbyMember, LobbySocket, ScheduledTimer, User
from apps.onuw import game_presence
from apps.onuw.consumers import GameConsumer
from apps.onuw.models import Game, PlayerRole, SocketPresence
from tests.lock_order import circles, recorded
from tests.onuw.test_leave_at_once import (
    AGAIN,
    CLOSED,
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
    any_number,
    around,
    dealt,
    nothing,
    seated,
)
from tests.onuw.test_play_again import Table
from tests.sockets import dialled, heard, signed, up_to_the_beat

pytestmark = [pytest.mark.integration, pytest.mark.django_db(transaction=True)]

in_thread = database_sync_to_async
TAKE_OFF = "core:lobby-take-off"
TAKEN_OFF = 4010
NOT_HOST: Answer = (403, "not_host")
NOT_AT_IT: Answer = (403, "not_in_lobby")
IN_GAME: Answer = (409, "lobby_in_game")
BAD: Answer = (400, "bad_request")

Body = dict[str, Any]


class Told:
    """Stands in for the channel layer: every message sent, and to whom."""

    def __init__(self) -> None:
        self.sent: list[tuple[str, dict[str, Any]]] = []

    async def group_send(self, group: str, event: dict[str, Any]) -> None:
        self.sent.append((group.split("_")[0], event))

    def kinds(self) -> list[tuple[str, str]]:
        return [(group, event["type"]) for group, event in self.sent]


@pytest.fixture
def told() -> Generator[Told]:
    layer = Told()
    with patch("apps.core.effects.get_channel_layer", return_value=layer):
        yield layer


@pytest.fixture
def table(settings: Any) -> Table:
    settings.DEBUG = True
    return Table()


def member(table: Table, seat: int) -> LobbyMember:
    return LobbyMember.objects.get(lobby__code=table.code, user_id=table.ids[seat])


def stay(table: Table, seat: int) -> str:
    """This stay's ``joined_at``, as the lobby body gives it."""
    players = table.lobby_body()["players"]
    return next(p["joined_at"] for p in players if p["user"]["id"] == table.ids[seat])


def off(table: Table, seat: int) -> Body:
    return {"user_id": table.ids[seat], "joined_at": stay(table, seat)}


def post(table: Table, seat: int, name: str, body: Any = None) -> Any:
    client = APIClient(raise_request_exception=False)
    client.credentials(**table.clients[seat]._credentials)
    url = reverse(name, kwargs={"code": table.code})
    said = json.dumps({} if body is None else body)
    return client.generic("POST", url, said, content_type="application/json")


def answer(reply: Any) -> Answer:
    refused = 400 <= reply.status_code < 500
    return reply.status_code, reply.json().get("code") if refused else None


def tap(table: Table, seat: int, name: str, body: Any = None) -> Answer:
    return answer(post(table, seat, name, body))


def act_as_host(table: Table, seat: int) -> None:
    Lobby.objects.filter(code=table.code).update(acting_host=table.ids[seat])


def state(table: Table) -> tuple:
    lobby = table.lobby()
    fields = (lobby.status, lobby.rev, lobby.host_id, lobby.acting_host_id)
    return *fields, lobby.updated_at, seated(table), Game.objects.count()


class TestWhoMayAndWhom:
    def test_the_host_takes_a_friend_off(self, table: Table) -> None:
        reply = post(table, OWNER, TAKE_OFF, off(table, NEXT))

        assert reply.status_code == 200
        assert (
            reply.json()
            == table.host.get(
                reverse("core:lobby-detail", kwargs={"code": table.code})
            ).json()
        )
        assert table.ids[NEXT] not in {p["user"]["id"] for p in reply.json()["players"]}
        assert seated(table) == set(table.ids) - {table.ids[NEXT]}

    def test_a_guest_may_not(self, table: Table) -> None:
        before, body = state(table), off(table, OTHER)

        assert tap(table, NEXT, TAKE_OFF, body) == NOT_HOST

        assert state(table) == before

    def test_the_owner_may_not_while_another_is_the_host(self, table: Table) -> None:
        act_as_host(table, NEXT)

        assert tap(table, OWNER, TAKE_OFF, off(table, OTHER)) == NOT_HOST

    def test_a_stranger_is_told_they_are_not_at_the_table(self, table: Table) -> None:
        body = off(table, NEXT)
        assert tap(table, OTHER, LEAVE) == DONE

        assert tap(table, OTHER, TAKE_OFF, body) == NOT_AT_IT

    def test_there_is_no_such_table(self, table: Table) -> None:
        body = off(table, NEXT)
        table.code = "ZZZZZZ"

        assert tap(table, OWNER, TAKE_OFF, body) == (404, "lobby_not_found")

    def test_never_while_a_game_is_on(self, table: Table) -> None:
        body = off(table, NEXT)
        table.start()
        before = state(table)

        assert tap(table, OWNER, TAKE_OFF, body) == IN_GAME

        assert state(table) == before

    def test_the_host_cannot_take_themself_off(self, table: Table) -> None:
        before = state(table)

        assert tap(table, OWNER, TAKE_OFF, off(table, OWNER)) == BAD

        assert state(table) == before

    def test_a_practice_player_has_an_address_of_their_own(self, table: Table) -> None:
        assert tap(table, OWNER, "core:lobby-practice", {"count": 1}) == DONE
        (seat,) = practice.members(table.lobby())
        body = {"user_id": seat.user_id, "joined_at": seat.joined_at.isoformat()}

        assert tap(table, OWNER, TAKE_OFF, body) == BAD

        assert seat.user_id in seated(table)

    @pytest.mark.parametrize(
        "odd",
        [
            {"user_id": None},
            {"user_id": True},
            {"user_id": "7"},
            {"user_id": 7.0},
            {"joined_at": None},
            {"joined_at": 1766650000},
            {"joined_at": ""},
            {"joined_at": "yesterday"},
            {"joined_at": "2026-02-31T10:00:00Z"},
            {"joined_at": "2026-12-25"},
            {"joined_at": "2026-12-25T10:00:00.123"},
            {"joined_at": "\ud800"},
        ],
        ids=str,
    )
    def test_a_wrong_body(self, table: Table, odd: Body) -> None:
        before, right = state(table), off(table, NEXT)
        (key,) = odd
        without = {name: value for name, value in right.items() if name != key}

        assert tap(table, OWNER, TAKE_OFF, {**right, **odd}) == BAD
        assert tap(table, OWNER, TAKE_OFF, without) == BAD
        assert tap(table, OWNER, TAKE_OFF, [right]) == BAD

        assert state(table) == before


class TestWhichStay:
    def test_the_time_is_read_to_the_millisecond_in_either_spelling(
        self, table: Table
    ) -> None:
        joined = datetime(2026, 12, 25, 10, 0, 0, 123987, tzinfo=UTC)
        rows = LobbyMember.objects.filter(pk=member(table, NEXT).pk)
        rows.update(joined_at=joined)
        old = {"user_id": table.ids[NEXT], "joined_at": "2026-12-25T10:00:00.122Z"}
        for wrong in (old["joined_at"], "0001-01-01T00:00:00+14:00"):
            assert tap(table, OWNER, TAKE_OFF, {**old, "joined_at": wrong}) == DONE
            assert table.ids[NEXT] in seated(table)

        for right in (
            "2026-12-25T10:00:00.123Z",
            "2026-12-25T10:00:00.123+00:00",
            "2026-12-25T12:00:00.123987+02:00",
        ):
            assert tap(table, OWNER, TAKE_OFF, {**old, "joined_at": right}) == DONE
            assert table.ids[NEXT] not in seated(table)
            assert tap(table, NEXT, JOIN) == DONE
            LobbyMember.objects.filter(user_id=table.ids[NEXT]).update(joined_at=joined)

    def test_the_same_tap_twice_is_once(self, table: Table, told: Told) -> None:
        body = off(table, NEXT)
        assert tap(table, OWNER, TAKE_OFF, body) == DONE
        once = state(table)
        told.sent.clear()

        again = post(table, OWNER, TAKE_OFF, body)

        assert again.status_code == 200
        assert again.json()["rev"] == table.lobby().rev
        assert state(table) == once
        assert told.sent == []

    def test_a_late_first_tap_leaves_a_friend_who_is_back_alone(
        self, table: Table, told: Told
    ) -> None:
        body = off(table, NEXT)
        assert tap(table, OWNER, TAKE_OFF, body) == DONE
        assert tap(table, NEXT, JOIN) == DONE
        before = state(table)
        told.sent.clear()

        assert tap(table, OWNER, TAKE_OFF, body) == DONE

        assert state(table) == before
        assert told.sent == []
        assert tap(table, OWNER, TAKE_OFF, off(table, NEXT)) == DONE
        assert table.ids[NEXT] not in seated(table)

    def test_someone_who_was_never_there(self, table: Table) -> None:
        before = state(table)
        for nobody in (-1, 0, 10**30):
            body = {"user_id": nobody, "joined_at": stay(table, NEXT)}
            assert tap(table, OWNER, TAKE_OFF, body) == DONE
        assert state(table) == before


class TestALeaveThatNamesItsStay:
    def test_an_old_copy_after_a_new_stay_changes_nothing(
        self, table: Table, told: Told
    ) -> None:
        old = {"joined_at": stay(table, NEXT)}
        assert tap(table, NEXT, LEAVE, old) == DONE
        assert tap(table, NEXT, JOIN) == DONE
        before = state(table)
        told.sent.clear()

        assert tap(table, NEXT, LEAVE, old) == NOT_THERE

        assert state(table) == before
        assert told.sent == []

    @pytest.mark.parametrize("seat", [OWNER, NEXT])
    def test_the_right_stay_leaves(self, table: Table, seat: int) -> None:
        body = {"joined_at": stay(table, seat), "after_game": None}

        assert tap(table, seat, LEAVE, body) == DONE

        assert table.ids[seat] not in seated(table)

    def test_left_out_leaves(self, table: Table) -> None:
        assert tap(table, NEXT, LEAVE) == DONE
        assert tap(table, NEXT, JOIN) == DONE
        assert tap(table, NEXT, LEAVE, {"after_game": None}) == DONE

        assert table.ids[NEXT] not in seated(table)

    def test_another_stay_is_said_before_another_game(self, table: Table) -> None:
        old = {"joined_at": stay(table, NEXT), "after_game": None}
        assert tap(table, NEXT, LEAVE) == DONE
        assert tap(table, NEXT, JOIN) == DONE
        body = {**old, "joined_at": stay(table, NEXT)}
        table.start()

        assert tap(table, NEXT, LEAVE, old) == NOT_THERE
        assert tap(table, NEXT, LEAVE, body) == (409, "game_dealt")

        assert table.ids[NEXT] in seated(table)

    @pytest.mark.parametrize("odd", [None, 7, True, [], "", "soon", "2026-12-25T10:00"])
    def test_what_is_no_time_is_refused(self, table: Table, odd: Any) -> None:
        before = state(table)

        assert tap(table, NEXT, LEAVE, {"joined_at": odd}) == BAD

        assert state(table) == before


class TestTheTableAfterwards:
    def test_everything_is_told_in_order(self, table: Table, told: Told) -> None:
        table.play_to_results()
        body = off(table, NEXT)
        told.sent.clear()

        assert tap(table, OWNER, TAKE_OFF, body) == DONE

        assert told.kinds() == [
            ("lobby", "lobby.update"),
            ("game", "player.left"),
            ("lobby", "player.left"),
            ("lobby", "player.taken_off"),
            ("game", "player.taken_off"),
        ]
        players = told.sent[0][1]["data"]["players"]
        assert table.ids[NEXT] not in {p["user"]["id"] for p in players}

    def test_a_leave_closes_no_line(self, table: Table, told: Told) -> None:
        assert tap(table, NEXT, LEAVE) == DONE

        assert ("lobby", "player.taken_off") not in told.kinds()

    @pytest.mark.uses_timers
    @pytest.mark.parametrize("name", [TAKE_OFF, LEAVE])
    @pytest.mark.parametrize("seat", [OWNER, NEXT])
    def test_nothing_of_the_friends_lines_is_left(
        self, table: Table, told: Told, seat: int, name: str
    ) -> None:
        act_as_host(table, OTHER)
        for line in ("phone", "tablet"):
            host.register_lobby_connection(table.code, table.ids[seat], line)
        act_as_host(table, OTHER)  # the owner's own line took the role back
        lobby = table.lobby()
        key = presence.check_key("lobby", lobby.pk, table.ids[seat])
        assert ScheduledTimer.objects.filter(key=key).exists()

        if name == TAKE_OFF:
            assert tap(table, OTHER, name, off(table, seat)) == DONE
        else:
            assert tap(table, seat, name) == DONE

        assert not LobbySocket.objects.filter(user_id=table.ids[seat]).exists()
        if seat == OWNER:
            assert not ScheduledTimer.objects.filter(key=key).exists()
            return
        told.sent.clear()
        assert host.check_lobby_presence(lobby.pk, table.ids[seat]) is False
        assert told.sent == [], "the guest's check finds nobody and says nothing"

    @pytest.mark.uses_timers
    def test_a_guests_leave_touches_no_presence_check(self, table: Table) -> None:
        host.register_lobby_connection(table.code, table.ids[NEXT], "phone")
        key = presence.check_key("lobby", table.lobby().pk, table.ids[NEXT])
        check = ScheduledTimer.objects.filter(key=key).values("token", "due_at")
        before = list(check)

        assert tap(table, NEXT, LEAVE) == DONE

        assert before
        assert list(check.all()) == before

    def test_the_owner_goes_and_the_one_who_tapped_has_the_table(
        self, table: Table
    ) -> None:
        for seat in (NEXT, OTHER):
            host.register_lobby_connection(table.code, table.ids[seat], f"l{seat}")
        act_as_host(table, OTHER)

        assert tap(table, OTHER, TAKE_OFF, off(table, OWNER)) == DONE

        lobby = table.lobby()
        assert (lobby.host_id, lobby.acting_host_id) == (table.ids[OTHER], None)

    def test_the_owners_own_leave_passes_it_to_the_first_who_is_there(
        self, table: Table
    ) -> None:
        for seat in (NEXT, OTHER):
            host.register_lobby_connection(table.code, table.ids[seat], f"l{seat}")
        act_as_host(table, OTHER)

        assert tap(table, OWNER, LEAVE) == DONE

        lobby = table.lobby()
        assert (lobby.host_id, lobby.acting_host_id) == (table.ids[NEXT], None)

    def test_the_absent_owner_is_taken_off_by_the_acting_host(
        self, table: Table, told: Told
    ) -> None:
        act_as_host(table, OTHER)
        host.register_lobby_connection(table.code, table.ids[OTHER], "phone")
        told.sent.clear()

        assert tap(table, OTHER, TAKE_OFF, off(table, OWNER)) == DONE

        lobby = table.lobby()
        assert (lobby.host_id, lobby.acting_host_id) == (table.ids[OTHER], None)
        assert table.ids[OWNER] not in seated(table)
        assert told.kinds() == [
            ("lobby", "host.changed"),
            ("lobby", "lobby.update"),
            ("lobby", "player.left"),
            ("lobby", "player.taken_off"),
        ]
        assert told.sent[0][1]["reason"] == "transferred"
        assert tap(table, OWNER, JOIN) == DONE
        assert table.lobby().host_id == table.ids[OTHER]

    @pytest.mark.parametrize("reopened", [False, True])
    def test_from_the_end_board_the_next_deal_is_without_them(
        self, reopened: bool
    ) -> None:
        table = any_number()
        first = table.play_to_results()
        body = off(table, NEXT)
        if reopened:
            assert tap(table, OWNER, AGAIN) == DONE
        assert tap(table, OWNER, TAKE_OFF, body) == DONE
        if not reopened:
            assert tap(table, OWNER, AGAIN) == DONE

        assert tap(table, OWNER, START) == DEALT

        newest = Game.objects.exclude(id=first).get()
        players = PlayerRole.objects.filter(game=newest)
        assert set(players.values_list("user_id", flat=True)) == seated(table)
        assert table.ids[NEXT] not in seated(table)

    def test_a_deck_too_big_for_those_left_is_as_after_a_leave(self) -> None:
        left, taken = Table(), Table()

        assert tap(left, NEXT, LEAVE) == DONE
        assert tap(taken, OWNER, TAKE_OFF, off(taken, NEXT)) == DONE

        after_leave, after_take_off = left.lobby_body(), taken.lobby_body()
        assert after_leave["deal"] == after_take_off["deal"]
        assert after_take_off["deal"]["ok"] is False
        assert after_take_off["rev"] == after_leave["rev"]
        refused = post(taken, OWNER, START)
        assert refused.status_code == 400
        assert refused.json() == post(left, OWNER, START).json()


@database_sync_to_async
def _a_finished_table() -> tuple[Table, str, list[User]]:
    table = Table()
    game_id = table.play_to_results()
    users = User.objects.in_bulk(table.ids)
    return table, game_id, [users[pk] for pk in table.ids]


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
        frame = _frame(said)
        if frame["type"] not in ("beat", "host_changed", "player_presence"):
            frames.append(frame)


def _frame(said: dict[str, Any]) -> dict[str, Any]:
    frame: dict[str, Any] = json.loads(said["text"])
    return frame


async def _told_so_far(socket: WebsocketCommunicator) -> list[dict[str, Any]]:
    """What the line said up to now: up to the one refusal any frame gets."""
    await socket.send_json_to({})
    frames: list[dict[str, Any]] = []
    while not frames or frames[-1]["type"] != "error":
        frames.append(await heard(socket, timeout=10))
    return frames


async def _still_open(socket: WebsocketCommunicator) -> bool:
    """Whether it still answers its phone (any frame gets the one refusal)."""
    await socket.send_json_to({})
    while True:
        said = await socket.receive_output(timeout=10)
        if said["type"] == "websocket.close":
            return False
        if _frame(said)["type"] == "error":
            return True


async def test_the_friends_phone_hears_it_and_both_its_lines_are_closed() -> None:
    table, game_id, users = await _a_finished_table()
    friend = users[NEXT]
    lobby_line = await _line("lobby", table.code, friend)
    game_line = await _line("game", game_id, friend)
    others = [
        await _line("lobby", table.code, users[OTHER]),
        await _line("game", game_id, users[OTHER]),
    ]

    body = await in_thread(off)(table, NEXT)
    assert await in_thread(tap)(table, OWNER, TAKE_OFF, body) == DONE

    frames, code = await _to_the_close(lobby_line)
    *opening, told, left = frames
    assert {f["type"] for f in opening} <= {"lobby_update"}, "the sockets that opened"
    assert (told["type"], left) == ("lobby_update", {"type": "player_left"})
    assert friend.pk not in {p["user"]["id"] for p in told["data"]["players"]}
    assert code == TAKEN_OFF
    frames, code = await _to_the_close(game_line)
    assert frames == [{"type": "player_left", "player_id": friend.pk}]
    assert code == TAKEN_OFF

    for line in others:
        assert await _still_open(line)
        await line.disconnect()


async def test_every_line_of_the_friend_is_closed_and_none_says_it_dropped() -> None:
    table, game_id, users = await _a_finished_table()
    friend = users[NEXT]
    lines = [
        await _line(kind, place, friend)
        for kind, place in (("lobby", table.code), ("game", game_id))
        for _phone in range(2)
    ]
    watcher = await _line("game", game_id, users[OTHER])

    body = await in_thread(off)(table, NEXT)
    assert await in_thread(tap)(table, OWNER, TAKE_OFF, body) == DONE
    codes = [(await _to_the_close(line))[1] for line in lines]

    assert codes == [TAKEN_OFF] * 4

    def what_is_left() -> tuple:
        player = PlayerRole.objects.get(game_id=game_id, user=friend)
        return (
            player.disconnected_at,
            LobbySocket.objects.filter(user=friend).count(),
            SocketPresence.objects.filter(user=friend).count(),
        )

    assert await in_thread(what_is_left)() == (None, 0, 0)
    about = [f for f in await _told_so_far(watcher) if f.get("player_id") == friend.pk]
    assert about == [{"type": "player_left", "player_id": friend.pk}]
    await watcher.disconnect()


async def test_a_beat_just_before_the_close_makes_it_no_drop() -> None:
    """The beat finds the line's row gone and writes it again; then the line closes."""
    table, game_id, users = await _a_finished_table()
    friend = users[NEXT]
    line = await _line("game", game_id, friend)
    watcher = await _line("game", game_id, users[OTHER])
    body = await in_thread(off)(table, NEXT)
    look = vars(TolerantJsonWebsocketConsumer)["_is_seated"]
    written = []

    async def after_a_beat(self: Any, *args: Any) -> bool:
        await self._beat_db()
        rows = SocketPresence.objects.filter(user=friend)
        written.append(await in_thread(rows.count)())
        seated_now: bool = await look(self, *args)
        return seated_now

    with patch.object(GameConsumer, "_is_seated", after_a_beat):
        assert await in_thread(tap)(table, OWNER, TAKE_OFF, body) == DONE
        assert (await _to_the_close(line))[1] == TAKEN_OFF

    def what_is_left() -> tuple:
        player = PlayerRole.objects.get(game_id=game_id, user=friend)
        rows = SocketPresence.objects.filter(user=friend)
        return player.disconnected_at, rows.count()

    assert written == [1]
    assert await in_thread(what_is_left)() == (None, 0)
    about = [f for f in await _told_so_far(watcher) if f.get("player_id") == friend.pk]
    assert {
        "type": "player_presence",
        "player_id": friend.pk,
        "connected": False,
    } not in about
    await watcher.disconnect()


@pytest.mark.parametrize("kind", ["lobby", "game"])
async def test_no_beat_comes_after_the_close(settings: Any, kind: str) -> None:
    """Also while the line is slow to leave its groups."""
    settings.ONUW_PRESENCE_FRAME_SECONDS = 0.02
    table, game_id, users = await _a_finished_table()
    body = await in_thread(off)(table, NEXT)
    consumer = LobbyConsumer if kind == "lobby" else GameConsumer
    leaves = consumer._leave_group

    async def slowly(self: Any, group: str) -> None:
        await asyncio.sleep(0.2)
        await leaves(self, group)

    line = await _line(kind, table.code if kind == "lobby" else game_id, users[NEXT])
    with patch.object(consumer, "_leave_group", slowly):
        assert await in_thread(tap)(table, OWNER, TAKE_OFF, body) == DONE
        while (said := await line.receive_output(timeout=10))[
            "type"
        ] == "websocket.send":
            pass
        assert said["code"] == TAKEN_OFF
        await line.wait(timeout=10)
    assert line.output_queue.empty(), line.output_queue.get_nowait()


async def test_a_line_on_an_older_game_of_the_table_is_closed_too() -> None:
    table, first, users = await _a_finished_table()
    old = await _line("game", first, users[NEXT])

    def another_game() -> tuple[Body, str]:
        assert tap(table, OWNER, AGAIN) == DONE
        return off(table, NEXT), table.play_to_results()

    body, second = await in_thread(another_game)()
    assert second != first
    new = await _line("game", second, users[NEXT])
    others = await _line("game", first, users[OTHER])

    assert await in_thread(tap)(table, OWNER, TAKE_OFF, body) == DONE

    for line in (old, new):
        assert (await _to_the_close(line))[1] == TAKEN_OFF
    assert await _still_open(others)
    await others.disconnect()


async def test_a_game_line_that_opens_afterwards_is_let_in_as_after_a_leave() -> None:
    table, game_id, users = await _a_finished_table()
    body = await in_thread(off)(table, NEXT)
    assert await in_thread(tap)(table, OWNER, TAKE_OFF, body) == DONE
    assert await in_thread(tap)(table, OTHER, LEAVE) == DONE

    for seat in (NEXT, OTHER):
        line = await _line("game", game_id, users[seat])
        assert await _still_open(line)
        await line.disconnect()

    def back() -> None:
        assert tap(table, NEXT, JOIN) == (400, "lobby_closed")
        assert tap(table, OWNER, AGAIN) == DONE
        assert tap(table, NEXT, JOIN) == DONE

    await in_thread(back)()


async def test_the_same_account_at_another_table_is_left_alone() -> None:
    table, _game_id, users = await _a_finished_table()
    friend = users[NEXT]

    def another() -> str:
        client = table.clients[NEXT]
        made = client.post(
            reverse("core:lobby-list"), {"game_type": "onuw"}, format="json"
        )
        code: str = made.data["code"]
        return code

    elsewhere = await in_thread(another)()
    here = await _line("lobby", table.code, friend)
    there = await _line("lobby", elsewhere, friend)

    body = await in_thread(off)(table, NEXT)
    assert await in_thread(tap)(table, OWNER, TAKE_OFF, body) == DONE

    assert (await _to_the_close(here))[1] == TAKEN_OFF
    assert await _still_open(there)

    def there_now() -> tuple:
        seat = LobbyMember.objects.get(lobby__code=elsewhere, user=friend)
        return seat.disconnected_at, LobbySocket.objects.filter(user=friend).count()

    assert await in_thread(there_now)() == (None, 1)
    await there.disconnect()


async def test_a_line_that_opens_afterwards_finds_no_seat() -> None:
    table, _game_id, users = await _a_finished_table()
    body = await in_thread(off)(table, NEXT)
    assert await in_thread(tap)(table, OWNER, TAKE_OFF, body) == DONE

    late = dialled(f"/ws/lobby/{table.code}/", signed(users[NEXT]))

    assert await late.connect(timeout=10) == (False, 4004)


async def test_a_gone_guest_gives_a_full_tables_seat_to_a_newcomer() -> None:
    newcomer = 5

    def a_full_table() -> tuple[Table, User]:
        table = Table()
        url = reverse("core:lobby-detail", kwargs={"code": table.code})
        full = {"settings": {"seats": len(table.ids)}}
        assert table.host.patch(url, full, format="json").status_code == 200
        late = APIClient()
        made = late.post(reverse("core:guest-create"), {}, format="json").json()
        late.credentials(HTTP_AUTHORIZATION=f"Bearer {made['access']}")
        table.clients.append(late)
        table.ids.append(made["user"]["id"])
        return table, User.objects.get(pk=table.ids[NEXT])

    table, gone = await in_thread(a_full_table)()
    phone = await _line("lobby", table.code, gone)
    await phone.disconnect()

    def the_seat_changes_hands() -> tuple[Body, tuple]:
        long_ago = clock.now() - timedelta(hours=1)
        LobbyMember.objects.filter(user=gone).update(disconnected_at=long_ago)
        shown = {p["user"]["id"]: p for p in table.lobby_body()["players"]}
        assert shown[gone.pk]["connected"] is False
        assert tap(table, newcomer, JOIN) == (400, "lobby_full")

        old = off(table, NEXT)
        assert tap(table, OWNER, TAKE_OFF, old) == DONE
        assert tap(table, newcomer, JOIN) == DONE
        assert seated(table) == set(table.ids) - {gone.pk}
        return {"joined_at": old["joined_at"]}, state(table)

    old_stay, after = await in_thread(the_seat_changes_hands)()

    def the_old_phone_wakes() -> None:
        woken = table.clients[NEXT]
        assert woken.get(reverse("core:my-table")).json() == {"table": None}
        read = woken.get(reverse("core:lobby-detail", kwargs={"code": table.code}))
        assert read.status_code == 200, "a lobby is read by its code, seated or not"
        there = {p["user"]["id"] for p in read.json()["players"]}
        assert there == set(table.ids) - {gone.pk}
        for body in (None, old_stay):
            assert tap(table, NEXT, LEAVE, body) == NOT_THERE

    await in_thread(the_old_phone_wakes)()
    line = dialled(f"/ws/lobby/{table.code}/", signed(gone))
    assert await line.connect(timeout=10) == (False, 4004)

    assert await in_thread(state)(table) == after


async def test_a_line_that_was_just_opening_is_not_left_open() -> None:
    """Let in while the friend still sat there, in the table's group only once the
    close had gone by."""
    table, _game_id, users = await _a_finished_table()
    body = await in_thread(off)(table, NEXT)
    look = vars(LobbyConsumer)["_check_lobby_membership"]

    async def then_taken_off(self: Any, *args: Any) -> bool:
        there: bool = await look(self, *args)
        assert await in_thread(tap)(table, OWNER, TAKE_OFF, body) == DONE
        return there

    line = dialled(f"/ws/lobby/{table.code}/", signed(users[NEXT]))
    with patch.object(LobbyConsumer, "_check_lobby_membership", then_taken_off):
        assert (await line.connect(timeout=10))[0]
        assert await _to_the_close(line) == ([], 4004)


async def test_a_close_that_comes_late_spares_a_friend_who_is_back() -> None:
    table, game_id, users = await _a_finished_table()
    friend = users[NEXT]

    def off_and_back() -> list[tuple[str, dict[str, Any]]]:
        layer = Told()
        assert tap(table, OWNER, AGAIN) == DONE
        with patch("apps.core.effects.get_channel_layer", return_value=layer):
            assert tap(table, OWNER, TAKE_OFF, off(table, NEXT)) == DONE
        assert tap(table, NEXT, JOIN) == DONE
        return [m for m in layer.sent if m[1]["type"] == "player.taken_off"]

    late = await in_thread(off_and_back)()
    assert [group for group, _ in late] == ["lobby", "game"]
    lines = [
        await _line("lobby", table.code, friend),
        await _line("game", game_id, friend),
    ]

    layer = get_channel_layer()
    assert layer is not None
    await layer.group_send(f"lobby_{table.code}", late[0][1])
    await layer.group_send(f"game_{game_id}", late[1][1])

    for line in lines:
        assert await _still_open(line)
        await line.disconnect()


Work = Callable[[], Any]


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
    def test_as_their_own_leave(self, table: Table, told: Told) -> None:
        for leave_first in (True, False):
            body = off(table, NEXT)
            told.sent.clear()
            taps: list[Work] = [
                lambda: tap(table, NEXT, LEAVE),
                lambda b=body: tap(table, OWNER, TAKE_OFF, b),
            ]
            answers = race(*(taps if leave_first else reversed(taps)))

            assert answers == ([DONE, DONE] if leave_first else [DONE, NOT_THERE])
            assert table.ids[NEXT] not in seated(table)
            assert told.kinds().count(("lobby", "player.left")) == 1
            assert tap(table, NEXT, JOIN) == DONE

    def test_as_they_sit_down_again(self, table: Table) -> None:
        body, was = off(table, NEXT), member(table, NEXT).pk

        answers = race(
            lambda: tap(table, OWNER, TAKE_OFF, body), lambda: tap(table, NEXT, JOIN)
        )

        assert answers == [DONE, DONE]
        assert member(table, NEXT).pk != was

    def test_as_they_sit_down_again_first(self, table: Table) -> None:
        body = off(table, NEXT)
        assert tap(table, NEXT, LEAVE) == DONE

        answers = race(
            lambda: tap(table, NEXT, JOIN), lambda: tap(table, OWNER, TAKE_OFF, body)
        )

        assert answers == [DONE, DONE]
        assert table.ids[NEXT] in seated(table)

    @pytest.mark.parametrize("deal_first", [True, False])
    def test_as_the_deal(self, deal_first: bool) -> None:
        table = any_number()
        body = off(table, NEXT)
        taps: list[Work] = [
            lambda: tap(table, OWNER, START),
            lambda: tap(table, OWNER, TAKE_OFF, body),
        ]

        answers = race(*(taps if deal_first else reversed(taps)))

        assert answers == ([DEALT, IN_GAME] if deal_first else [DONE, DEALT])
        assert dealt(table) == seated(table)
        assert (table.ids[NEXT] in seated(table)) is deal_first

    @pytest.mark.parametrize("back_first", [True, False])
    def test_as_the_owner_comes_back(self, table: Table, back_first: bool) -> None:
        act_as_host(table, NEXT)
        owner, body = table.ids[OWNER], off(table, OWNER)
        both: list[Work] = [
            lambda: host.register_lobby_connection(table.code, owner, "back"),
            lambda: tap(table, NEXT, TAKE_OFF, body),
        ]

        answers = race(*(both if back_first else reversed(both)))

        lobby = table.lobby()
        if back_first:
            assert answers == [True, NOT_HOST]
            assert (lobby.host_id, lobby.acting_host_id) == (owner, None)
        else:
            assert answers == [DONE, False]
            assert (lobby.host_id, lobby.acting_host_id) == (table.ids[NEXT], None)
        assert (owner in seated(table)) is back_first
        assert LobbySocket.objects.filter(user_id=owner).exists() is back_first

    def test_twice(self, table: Table, told: Told) -> None:
        body = off(table, NEXT)
        told.sent.clear()

        def once() -> Answer:
            return tap(table, OWNER, TAKE_OFF, body)

        assert race(once, once) == [DONE, DONE]
        assert told.kinds().count(("lobby", "player.left")) == 1

    @pytest.mark.uses_timers
    def test_it_locks_in_the_order_everything_else_does(self, table: Table) -> None:
        with recorded() as seen:
            game_id = table.play_to_results()
            for seat in (OWNER, NEXT, OTHER):
                user_id = table.ids[seat]
                host.register_lobby_connection(table.code, user_id, f"l{seat}")
                game_presence.register_connection(game_id, user_id, f"g{seat}")
            assert tap(table, OWNER, TAKE_OFF, off(table, NEXT)) == DONE
            for seat in (NEXT, OTHER):
                user_id = table.ids[seat]
                game_presence.unregister_connection(game_id, user_id, f"g{seat}")
                host.unregister_lobby_connection(table.code, user_id, f"l{seat}")
            act_as_host(table, OTHER)
            assert tap(table, OTHER, TAKE_OFF, off(table, OWNER)) == DONE

        found = circles(seen.transactions)
        assert not found, "\n\n".join(map(str, found))


def _until_somebody_waits_for_us() -> None:
    """Returns once another connection waits for a row this one has locked."""
    with connection.cursor() as cursor:
        for _ in range(PATIENCE * 100):
            cursor.execute(
                "SELECT count(*) FROM pg_locks WHERE NOT granted"
                " AND pg_backend_pid() = ANY(pg_blocking_pids(pid))"
            )
            waiting = cursor.fetchone()
            if waiting and waiting[0]:
                return
            threading.Event().wait(0.01)
    raise AssertionError("nobody waited")


class TestSeveralLinesOfOneFriend:
    """Who takes more than one of a friend's socket rows takes them in one order
    (``presence.locked``): in two, Postgres would stop one of the two."""

    @pytest.mark.parametrize("live_first", [True, False])
    def test_one_of_them_closes_during_the_take_off(
        self, table: Table, live_first: bool
    ) -> None:
        game_id, friend = table.play_to_results(), table.ids[NEXT]
        for name in ("live", "dead") if live_first else ("dead", "live"):
            game_presence.register_connection(game_id, friend, name)
        long_ago = clock.now() - timedelta(hours=1)
        SocketPresence.objects.filter(channel_name="dead").update(last_seen=long_ago)
        body, held = off(table, NEXT), threading.Event()
        done: dict[str, Any] = {}

        def keep() -> None:
            held.set()
            _until_somebody_waits_for_us()

        def run(name: str, work: Work, after: Work) -> None:
            try:
                with around(('FROM "onuw_socketpresence"',), nothing, after):
                    done[name] = work()
            except Exception as error:
                done[name] = error
            finally:
                held.set()
                connections.close_all()

        works: list[tuple[str, Work, Work]] = [
            (
                "close",
                lambda: game_presence.unregister_connection(game_id, friend, "live"),
                keep,
            ),
            ("take off", lambda: tap(table, OWNER, TAKE_OFF, body), nothing),
        ]
        threads = [
            threading.Thread(target=run, args=work, daemon=True) for work in works
        ]
        threads[0].start()
        assert held.wait(PATIENCE)
        threads[1].start()
        for thread in threads:
            thread.join(PATIENCE)
            assert not thread.is_alive(), "they wait for each other"

        assert done == {"close": True, "take off": DONE}
        assert not SocketPresence.objects.filter(user_id=friend).exists()

    @pytest.mark.parametrize(
        "ending",
        ["opens", "closes", "checked", "taken off"],
    )
    @pytest.mark.parametrize("kind", ["lobby", "game"])
    def test_their_rows_are_locked_by_id_first(
        self, table: Table, kind: str, ending: str
    ) -> None:
        game_id, friend = table.play_to_results(), table.ids[NEXT]
        lobby, body = table.lobby(), off(table, NEXT)
        rows: Any = LobbySocket if kind == "lobby" else SocketPresence
        opens: Any = host.register_lobby_connection
        closes: Any = host.unregister_lobby_connection
        checked: Any = host.check_lobby_presence
        place: Any = table.code
        if kind == "game":
            opens = game_presence.register_connection
            closes = game_presence.unregister_connection
            checked, place = game_presence.check_game_presence, game_id
        for name in ("one", "two"):
            opens(place, friend, name)
        rows.objects.update(last_seen=clock.now() - timedelta(hours=1))
        works: dict[str, Work] = {
            "opens": lambda: opens(place, friend, "three"),
            "closes": lambda: closes(place, friend, "two"),
            "checked": lambda: checked(
                lobby.pk if kind == "lobby" else game_id, friend
            ),
            "taken off": lambda: tap(table, OWNER, TAKE_OFF, body),
        }

        with CaptureQueriesContext(connection) as asked:
            works[ending]()

        name = rows._meta.db_table
        taking = [
            sql
            for sql in (query["sql"] for query in asked.captured_queries)
            if name in sql and (sql.startswith("DELETE") or "FOR UPDATE" in sql)
        ]
        assert "ORDER BY" in taking[0] and '."id" ASC FOR UPDATE' in taking[0], taking
        assert not rows.objects.filter(channel_name__in=["one", "two"]).exists()

    def test_a_take_off_waits_for_a_beat_and_still_takes_the_row(
        self, table: Table
    ) -> None:
        game_id, friend = table.play_to_results(), table.ids[NEXT]
        game_presence.register_connection(game_id, friend, "phone")
        body = off(table, NEXT)
        done = []

        def take_off() -> None:
            try:
                done.append(tap(table, OWNER, TAKE_OFF, body))
            finally:
                connections.close_all()

        taking = threading.Thread(target=take_off, daemon=True)
        with transaction.atomic():
            SocketPresence.objects.update(last_seen=clock.now())
            taking.start()
            _until_somebody_waits_for_us()
        taking.join(PATIENCE)

        assert done == [DONE]
        assert not SocketPresence.objects.filter(user_id=friend).exists()


def test_a_phone_that_died_unseen_is_not_said_to_drop_later(table: Table) -> None:
    game_id, friend = table.play_to_results(), table.ids[NEXT]
    game_presence.register_connection(game_id, friend, "phone")
    SocketPresence.objects.update(last_seen=clock.now() - timedelta(hours=1))

    assert tap(table, OWNER, TAKE_OFF, off(table, NEXT)) == DONE

    assert game_presence.check_game_presence(game_id, friend) is False
    player = PlayerRole.objects.get(game_id=game_id, user_id=friend)
    assert player.disconnected_at is None


def test_the_last_one_left_still_closes_the_table(table: Table) -> None:
    for seat in range(1, len(table.ids)):
        assert tap(table, OWNER, TAKE_OFF, off(table, seat)) == DONE

    assert tap(table, OWNER, LEAVE) == DONE
    assert tap(table, OWNER, LEAVE) == CLOSED
