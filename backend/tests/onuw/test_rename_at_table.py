"""
A player at a waiting table changes their own name (``POST /lobbies/<code>/rename/``).

Same person, same seat: only the name moves, and every phone at the table hears it.
Refused once a game runs, here or at another table the caller plays at, and to anyone
not at the table. The last class sends a rename beside Start and beside a join on real
threads and connections, in a fixed order (``beside``).
"""

from __future__ import annotations

import threading
from collections.abc import Callable
from datetime import timedelta
from typing import Any
from unittest.mock import patch

from django.conf import settings as django_settings
from django.db import connection, connections, transaction
from django.urls import reverse
from django.utils import timezone

import pytest
from channels.db import database_sync_to_async
from rest_framework.test import APIClient

from apps.core.lobbies import add_member
from apps.core.models import Lobby, LobbyMember, User
from apps.onuw.models import Game
from tests.onuw.test_lobby_rev_writers import Tables
from tests.onuw.test_play_again import Table
from tests.sockets import (  # noqa: F401  (no_session_left: a fixture, named below)
    dialled,
    heard,
    no_session_left,
    signed,
    up_to_the_beat,
)

pytestmark = pytest.mark.integration

SEED = 20261224
HOST, GUEST, OTHER = range(3)
IN_GAME = (409, "lobby_in_game")
ELSEWHERE = (409, "in_another_game")
NOT_THERE = (403, "not_in_lobby")


def url(name: str, code: str) -> str:
    return reverse(name, kwargs={"code": code})


def rename(client: APIClient, code: str, name: Any) -> Any:
    return client.post(
        url("core:lobby-rename", code), {"display_name": name}, format="json"
    )


def answer(reply: Any) -> tuple[int, str | None]:
    return reply.status_code, reply.json().get("code")


def name_of(user_id: int) -> str:
    return User.objects.get(pk=user_id).display_name


def names_in(body: dict[str, Any]) -> dict[int, str]:
    return {p["user"]["id"]: p["user"]["display_name"] for p in body["players"]}


def long_idle(code: str) -> None:
    hours = django_settings.CORE_TABLE_RESUME_HOURS + 1
    long_ago = timezone.now() - timedelta(hours=hours)
    Lobby.objects.filter(code=code).update(updated_at=long_ago)


def nameless(body: dict[str, Any]) -> dict[str, Any]:
    """A lobby body without its number and without anybody's name."""
    people = [{**p, "user": {**p["user"], "display_name": ""}} for p in body["players"]]
    host = {**body["host"], "display_name": ""}
    return {**body, "rev": 0, "host": host, "players": people}


class TestANewName:
    @pytest.fixture
    def at_a_table(self, db, django_capture_on_commit_callbacks) -> tuple[Tables, str]:
        t = Tables(django_capture_on_commit_callbacks, ["ana", "ben", "cleo", "dev"])
        code = t.create("ana")
        for name in ("ben", "cleo", "dev"):
            t.call(name, "post", t.url(code, "lobby-join"))
        t.sent.clear()
        return t, code

    @pytest.mark.parametrize("who", ["ana", "cleo"])
    def test_it_is_answered_and_told_once_and_nothing_else_moves(
        self, at_a_table, who: str
    ) -> None:
        t, code = at_a_table
        before = t.get(code)

        reply = t.call(
            who, "post", t.url(code, "lobby-rename"), {"display_name": " Zoë 2 "}
        )

        assert reply.status_code == 200
        (told,) = t.told(code, 0)
        after = t.get(code)
        assert told == {"type": "lobby.update", "data": reply.data}
        assert after == reply.data
        assert after["rev"] == before["rev"] + 1
        assert nameless(after) == nameless(before)
        assert names_in(after) == {**names_in(before), t.users[who].id: "Zoë 2"}
        assert (after["host"]["display_name"] == "Zoë 2") == (who == "ana")

    def test_the_same_name_again_is_answered_the_same_and_told_to_nobody(
        self, at_a_table
    ) -> None:
        t, code = at_a_table
        ask = ("ben", "post", t.url(code, "lobby-rename"), {"display_name": "Benno"})
        first = t.call(*ask)
        t.sent.clear()

        again = t.call(*ask)

        assert (again.status_code, again.data) == (200, first.data)
        assert t.sent == []

    def test_another_waiting_table_of_the_same_person_hears_it_too(
        self, at_a_table
    ) -> None:
        t, code = at_a_table
        second = t.create("ben")
        t.sent.clear()

        reply = t.call(
            "ben", "post", t.url(second, "lobby-rename"), {"display_name": "Benno"}
        )

        assert reply.data["code"] == second
        for table in (code, second):
            (told,) = t.told(table, 0)
            assert told["data"] == t.get(table)
            assert names_in(told["data"])[t.users["ben"].id] == "Benno"

    def test_a_long_idle_table_of_the_same_person_is_not_told(self, at_a_table) -> None:
        t, idle = at_a_table
        code = t.create("ben")
        long_idle(idle)
        rev = t.get(idle)["rev"]
        t.sent.clear()

        reply = t.call(
            "ben", "post", t.url(code, "lobby-rename"), {"display_name": "Benno"}
        )

        assert reply.status_code == 200
        assert (len(t.told(code, 0)), t.told(idle, 0)) == (1, [])
        after = t.get(idle)
        assert after["rev"] == rev
        assert names_in(after)[t.users["ben"].id] == "Benno"


@pytest.mark.django_db(transaction=True)
@pytest.mark.usefixtures("no_session_left")
async def test_every_phone_at_the_table_is_told() -> None:
    in_db = database_sync_to_async
    table = await in_db(Table)(players=4)
    people = await in_db(lambda: [User.objects.get(pk=i) for i in table.ids])()
    sockets = [dialled(f"/ws/lobby/{table.code}/", signed(p)) for p in people]
    for socket in sockets:
        await up_to_the_beat(socket)

    reply = await in_db(rename)(table.clients[GUEST], table.code, "Benno")

    for socket in sockets:
        while True:
            event = await heard(socket)
            if (
                event["type"] == "lobby_update"
                and event["data"]["rev"] == (reply.data["rev"])
            ):
                break
        assert names_in(event["data"])[table.ids[GUEST]] == "Benno"
        await socket.disconnect()


@pytest.mark.django_db
class TestWhichNames:
    @pytest.mark.parametrize(
        "body",
        [
            {},
            [],
            "Benno",
            {"display_name": None},
            {"display_name": ""},
            {"display_name": "   "},
            {"display_name": "A" * 21},
            {"display_name": "Ben!"},
            {"display_name": "Ben  Two"},
            {"display_name": "Ben\nTwo"},
            {"display_name": ["Ben"]},
        ],
    )
    def test_a_name_a_new_guest_could_not_have_or_none_at_all_is_refused(
        self, body: Any
    ) -> None:
        table = Table(players=3)
        before, rev = name_of(table.ids[GUEST]), table.lobby().rev

        reply = table.clients[GUEST].post(
            url("core:lobby-rename", table.code), body, format="json"
        )

        assert answer(reply) == (400, "bad_request")
        assert isinstance(reply.json()["detail"], str)
        assert name_of(table.ids[GUEST]) == before
        assert table.lobby().rev == rev

    def test_the_longest_name_is_kept_whole(self) -> None:
        table = Table(players=3)
        reply = rename(table.clients[GUEST], table.code, "Maximiliana Longname")
        assert names_in(reply.data)[table.ids[GUEST]] == "Maximiliana Longname"


@pytest.mark.django_db
class TestWhoAndWhen:
    def test_the_same_person_keeps_the_sign_in_and_the_where_am_i(self) -> None:
        table = Table(players=4)
        ben = table.clients[GUEST]
        before = ben.get(reverse("core:my-table")).data
        accounts = User.objects.count()

        assert rename(ben, table.code, "Benno").status_code == 200

        assert ben.get(reverse("core:my-table")).data == before
        assert User.objects.count() == accounts

    def test_someone_not_at_the_table_is_refused(self) -> None:
        table, elsewhere = Table(players=3), Table(players=3)
        left = table.clients[OTHER]
        left.post(url("core:lobby-leave", table.code))
        rev = table.lobby().rev

        for client in (left, elsewhere.host):
            reply = rename(client, table.code, "Zed")
            assert answer(reply) == NOT_THERE
            assert reply.json()["detail"] == "You are not in this lobby."

        assert table.lobby().rev == rev
        assert not User.objects.filter(display_name="Zed").exists()

    def test_nobody_signed_in_and_no_such_table(self) -> None:
        table = Table(players=3)
        assert rename(APIClient(), table.code, "Zed").status_code == 401
        assert answer(rename(table.host, "ZZZZZZ", "Zed")) == (404, "lobby_not_found")

    def test_refused_from_the_deal_until_the_host_reopens_the_table(
        self, settings
    ) -> None:
        settings.DEBUG = True
        table = Table()
        before = name_of(table.ids[GUEST])
        game_id = table.start(SEED).data["game_id"]
        rev = table.lobby().rev
        assert answer(rename(table.clients[GUEST], table.code, "Benno")) == IN_GAME
        assert table.lobby().rev == rev

        table.finish_game(game_id)
        assert answer(rename(table.clients[GUEST], table.code, "Benno")) == IN_GAME
        assert name_of(table.ids[GUEST]) == before

        table.play_again()
        assert rename(table.clients[GUEST], table.code, "Benno").status_code == 200

    def test_a_rename_whose_answer_was_lost_is_answered_after_the_deal(
        self, settings, django_capture_on_commit_callbacks
    ) -> None:
        settings.DEBUG = True
        table = Table()
        ben = table.clients[GUEST]
        assert rename(ben, table.code, "Benno").status_code == 200
        waiting = TestARunningGameElsewhere.new_table(ben)
        assert table.start(SEED).status_code == 201

        for code in (table.code, waiting):
            as_read = ben.get(url("core:lobby-detail", code)).data
            with django_capture_on_commit_callbacks() as after_commit:
                again = rename(ben, code, "Benno")
            assert (again.status_code, again.data) == (200, as_read)
            assert after_commit == []
            assert ben.get(url("core:lobby-detail", code)).data == as_read

        stranger = Table(players=3)
        own = name_of(stranger.ids[HOST])
        assert answer(rename(stranger.host, table.code, own)) == NOT_THERE


@pytest.mark.django_db
class TestARunningGameElsewhere:
    """The name is one for every table, so it stands still while its owner plays."""

    @pytest.fixture
    def playing(self, settings) -> tuple[Table, str]:
        settings.DEBUG = True
        table = Table()
        return table, table.start(SEED).data["game_id"]

    @staticmethod
    def new_table(client: APIClient) -> str:
        made = client.post(
            reverse("core:lobby-list"), {"game_type": "onuw"}, format="json"
        )
        return made.data["code"]

    @pytest.mark.parametrize("leaves_first", [False, True])
    def test_refused_until_that_game_is_over(self, playing, leaves_first) -> None:
        table, game_id = playing
        ben = table.clients[GUEST]
        before = name_of(table.ids[GUEST])
        if leaves_first:
            ben.post(url("core:lobby-leave", table.code))
        waiting = self.new_table(ben)

        assert answer(rename(ben, waiting, "Benno")) == ELSEWHERE
        assert name_of(table.ids[GUEST]) == before

        table.finish_game(game_id)
        assert rename(ben, waiting, "Benno").status_code == 200

    def test_a_game_nobody_finished_does_not_hold_the_name_for_good(
        self, playing
    ) -> None:
        table, _game_id = playing
        waiting = self.new_table(table.clients[GUEST])
        long_idle(table.code)

        assert rename(table.clients[GUEST], waiting, "Benno").status_code == 200


def beside(
    first: Callable[[], Any], holds: str, second: Callable[[], Any]
) -> tuple[Any, Any]:
    """Both at the same moment: ``first`` stops right after its first statement that
    contains ``holds`` until ``second`` waits for one of its rows (or has ended)."""
    held, go_on = threading.Event(), threading.Event()
    replies: dict[str, Any] = {}

    def stop_after(execute, sql, params, many, context):
        result = execute(sql, params, many, context)
        if holds in sql and "FOR " in sql and not held.is_set():
            held.set()
            assert go_on.wait(20)
        return result

    def run_first() -> None:
        try:
            with connection.execute_wrapper(stop_after):
                replies["first"] = first()
        finally:
            connections.close_all()

    def run_second() -> None:
        try:
            replies["second"] = second()
        finally:
            connections.close_all()

    one = threading.Thread(target=run_first, daemon=True)
    two = threading.Thread(target=run_second, daemon=True)
    one.start()
    assert held.wait(20), f"the first request never ran {holds}"
    two.start()
    for _ in range(2000):
        two.join(0.01)
        if not two.is_alive() or _someone_waits_for_a_row():
            break
    go_on.set()
    one.join(20)
    two.join(20)
    return replies["first"], replies["second"]


def _someone_waits_for_a_row() -> bool:
    with connection.cursor() as cursor:
        cursor.execute(
            "SELECT 1 FROM pg_stat_activity "
            "WHERE datname = current_database() AND wait_event_type = 'Lock'"
        )
        return cursor.fetchone() is not None


USER_ROW, TABLE_ROW = 'FROM "core_user"', 'FROM "core_lobby"'


@pytest.mark.django_db(transaction=True)
class TestAtTheSameMoment:
    @pytest.fixture(autouse=True)
    def quiet(self, settings):
        settings.DEBUG = True
        with patch("apps.core.effects.get_channel_layer", return_value=None):
            yield

    @staticmethod
    def dealt_names(table: Table) -> dict[int, str]:
        game = Game.objects.get(lobby__code=table.code)
        players = table.host.get(
            reverse("onuw:player-list", kwargs={"game_id": game.id})
        )
        return {p["player_id"]: p["display_name"] for p in players.data["players"]}

    @pytest.mark.parametrize("seat", [HOST, GUEST])
    @pytest.mark.parametrize("holds", [USER_ROW, TABLE_ROW])
    def test_a_rename_just_before_start_is_dealt_or_refused(
        self, seat: int, holds: str
    ) -> None:
        table = Table()
        before = name_of(table.ids[seat])

        renamed, started = beside(
            lambda: rename(table.clients[seat], table.code, "Benno"),
            holds,
            lambda: table.start(SEED),
        )

        assert started.status_code == 201
        if holds == TABLE_ROW:
            assert renamed.status_code == 200
        else:
            assert answer(renamed) == IN_GAME
        dealt = "Benno" if holds == TABLE_ROW else before
        assert self.dealt_names(table)[table.ids[seat]] == dealt

    @pytest.mark.parametrize("seat", [HOST, GUEST])
    def test_a_rename_just_after_start_is_refused_and_the_deal_goes_on(
        self, seat: int
    ) -> None:
        table = Table()
        before = name_of(table.ids[seat])

        started, renamed = beside(
            lambda: table.start(SEED),
            TABLE_ROW,
            lambda: rename(table.clients[seat], table.code, "Benno"),
        )

        assert started.status_code == 201
        assert answer(renamed) == IN_GAME
        assert self.dealt_names(table)[table.ids[seat]] == before

    @pytest.mark.parametrize("holds", [USER_ROW, TABLE_ROW])
    @pytest.mark.parametrize("rename_first", [True, False])
    def test_a_rename_beside_a_repeated_join(
        self, holds: str, rename_first: bool
    ) -> None:
        table = Table()
        ben = table.clients[GUEST]

        def renames() -> Any:
            return rename(ben, table.code, "Benno")

        def joins() -> Any:
            return ben.post(url("core:lobby-join", table.code))

        if rename_first:
            renamed, joined = beside(renames, holds, joins)
        else:
            joined, renamed = beside(joins, holds, renames)

        assert renamed.status_code == 200
        assert answer(joined) == (400, "already_in_lobby")
        assert name_of(table.ids[GUEST]) == "Benno"
        members = LobbyMember.objects.filter(lobby__code=table.code)
        assert members.filter(user_id=table.ids[GUEST]).count() == 1

    def test_a_rename_beside_start_at_the_persons_other_table(self) -> None:
        table = Table()
        ben = table.clients[GUEST]
        other = TestARunningGameElsewhere.new_table(ben)
        before = name_of(table.ids[GUEST])

        started, renamed = beside(
            lambda: table.start(SEED), TABLE_ROW, lambda: rename(ben, other, "Benno")
        )

        assert started.status_code == 201
        assert answer(renamed) == ELSEWHERE
        assert self.dealt_names(table)[table.ids[GUEST]] == before

    @pytest.mark.parametrize("seat", [HOST, GUEST])
    @pytest.mark.parametrize("rename_first", [True, False])
    def test_a_rename_beside_a_leave(self, seat: int, rename_first: bool) -> None:
        table = Table()
        client, before = table.clients[seat], name_of(table.ids[seat])

        def renames() -> Any:
            return rename(client, table.code, "Benno")

        def leaves() -> Any:
            return client.post(url("core:lobby-leave", table.code))

        if rename_first:
            renamed, left = beside(renames, TABLE_ROW, leaves)
            assert renamed.status_code == 200
        else:
            left, renamed = beside(leaves, TABLE_ROW, renames)
            assert answer(renamed) == NOT_THERE

        assert left.status_code == 200
        assert name_of(table.ids[seat]) == ("Benno" if rename_first else before)
        assert table.ids[seat] not in names_in(
            table.clients[OTHER].get(url("core:lobby-detail", table.code)).data
        )

    @staticmethod
    def two_shared_tables() -> tuple[Table, str]:
        """The host and the guest sit at both; the second has the higher pk."""
        table = Table()
        second = TestARunningGameElsewhere.new_table(table.clients[GUEST])
        with transaction.atomic():
            lobby = Lobby.objects.select_for_update().get(code=second)
            add_member(lobby, table.ids[HOST])
        return table, second

    @pytest.mark.parametrize("holds", [USER_ROW, TABLE_ROW])
    @pytest.mark.parametrize("crossed", [False, True])
    def test_two_people_who_share_two_tables_rename_at_once(
        self, holds: str, crossed: bool
    ) -> None:
        table, second = self.two_shared_tables()
        codes = (second, table.code) if crossed else (table.code, second)
        revs = [Lobby.objects.get(code=code).rev for code in codes]

        replies = beside(
            lambda: rename(table.clients[HOST], codes[0], "Anna"),
            holds,
            lambda: rename(table.clients[GUEST], codes[1], "Benno"),
        )

        assert [reply.status_code for reply in replies] == [200, 200]
        for code, rev in zip(codes, revs, strict=True):
            body = table.host.get(url("core:lobby-detail", code)).data
            names = names_in(body)
            assert names[table.ids[HOST]] == "Anna"
            assert names[table.ids[GUEST]] == "Benno"
            assert body["rev"] == rev + 2

    @pytest.mark.parametrize("asked", ["first", "second"])
    def test_the_tables_are_locked_in_pk_order_whichever_is_asked_for(
        self, asked: str
    ) -> None:
        table, second = self.two_shared_tables()

        def holds_the_first_then_takes_the_second() -> str:
            with transaction.atomic():
                Lobby.objects.select_for_update().get(code=table.code)
                Lobby.objects.select_for_update(nowait=True).get(code=second)
            return "took both"

        code = table.code if asked == "first" else second
        took, renamed = beside(
            holds_the_first_then_takes_the_second,
            TABLE_ROW,
            lambda: rename(table.clients[GUEST], code, "Benno"),
        )

        assert (took, renamed.status_code) == ("took both", 200)
