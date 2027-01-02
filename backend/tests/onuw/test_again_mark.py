"""
The end board: a guest's "Play again" mark, and leaves heard by the game's phones.

After a game is over its phones show the end board and listen on the game's socket.
A member who played in it marks that they want another game, or takes the mark back
(``POST /lobbies/<code>/again/``, a target); every phone of the game hears it
(``again_mark``) and the results body carries it (``players[].again``). A leave while
the newest game is over is heard there too (``player_left``) and shows in the results
(``players[].left``). Nothing waits on a mark and nothing moves anyone; the next deal
clears every mark. All through the real API.
"""

from typing import Any
from unittest.mock import patch

from django.test import TransactionTestCase
from django.urls import reverse

import pytest
from asgiref.sync import sync_to_async
from channels.db import database_sync_to_async
from channels.testing import WebsocketCommunicator
from rest_framework import status
from rest_framework.test import APIClient

from apps.core import again
from apps.core.models import Lobby, LobbyMember
from apps.onuw.consumers import GameConsumer
from apps.onuw.models import Game, Phase
from tests.onuw.seating import seat_game
from tests.onuw.test_play_again import Table
from tests.sockets import heard

pytestmark = pytest.mark.integration


@pytest.fixture
def table(db, settings):
    settings.DEBUG = True
    return Table()


def mark(table: Table, seat: int, value: Any, *, code: str | None = None):
    return table.clients[seat].post(
        reverse("core:lobby-again", kwargs={"code": code or table.code}),
        {"again": value},
        format="json",
    )


def leave(client: APIClient, code: str):
    return client.post(reverse("core:lobby-leave", kwargs={"code": code}))


def seats_of(table: Table, game_id: str, seat: int = 0) -> dict[int, dict[str, Any]]:
    body = table.clients[seat].get(reverse("onuw:results", kwargs={"game_id": game_id}))
    assert body.status_code == status.HTTP_200_OK, body.data
    return {p["player_id"]: p for p in body.data["players"]}


class Sent:
    """The channel messages sent inside ``with sent():`` blocks, each block's
    after-commit sends run as it ends."""

    def __init__(self, capture: Any) -> None:
        self.messages: list[tuple[str, dict[str, Any]]] = []
        self._capture = capture

    def __call__(self) -> Any:
        self.messages.clear()
        return self._capture(execute=True)

    def to(self, group: str) -> list[dict[str, Any]]:
        return [event for g, event in self.messages if g == group]


@pytest.fixture
def sent(django_capture_on_commit_callbacks):
    record = Sent(django_capture_on_commit_callbacks)
    layer = type(
        "L", (), {"group_send": lambda self, g, e: record.messages.append((g, e))}
    )()
    with (
        patch("apps.core.effects.get_channel_layer", return_value=layer),
        patch("apps.core.effects.async_to_sync", side_effect=lambda f: f),
    ):
        yield record


class TestTheMark:
    def test_a_guest_marks_and_every_seat_reads_it_in_the_results(self, table):
        game_id = table.play_to_results()

        answer = mark(table, 2, True)

        assert answer.status_code == status.HTTP_200_OK, answer.data
        assert answer.data == {"player_id": table.ids[2], "again": True}
        for seat in range(5):
            seats = seats_of(table, game_id, seat)
            assert seats[table.ids[2]]["again"] is True
            assert [pid for pid, p in seats.items() if p["again"]] == [table.ids[2]]
            assert not any(p["left"] for p in seats.values())

    def test_the_mark_is_taken_back(self, table):
        game_id = table.play_to_results()
        mark(table, 3, True)

        answer = mark(table, 3, False)

        assert answer.status_code == status.HTTP_200_OK
        assert answer.data == {"player_id": table.ids[3], "again": False}
        assert seats_of(table, game_id)[table.ids[3]]["again"] is False

    def test_the_host_may_mark_too(self, table):
        game_id = table.play_to_results()

        assert mark(table, 0, True).status_code == status.HTTP_200_OK
        assert seats_of(table, game_id, 4)[table.ids[0]]["again"] is True

    def test_the_same_mark_twice_is_as_once(self, table, sent):
        game_id = table.play_to_results()

        with sent():
            first = mark(table, 1, True)
            second = mark(table, 1, True)

        assert first.data == second.data == {"player_id": table.ids[1], "again": True}
        assert sent.to(f"game_{game_id}") == [
            {"type": "again.mark", "player_id": table.ids[1], "again": True}
        ]

    def test_taking_back_a_mark_never_made_tells_nobody(self, table, sent):
        game_id = table.play_to_results()

        with sent():
            answer = mark(table, 1, False)

        assert answer.data == {"player_id": table.ids[1], "again": False}
        assert sent.to(f"game_{game_id}") == []

    def test_setting_and_clearing_are_told_to_the_games_phones_only(self, table, sent):
        game_id = table.play_to_results()

        with sent():
            mark(table, 4, True)
            mark(table, 4, False)

        assert sent.messages == [
            (
                f"game_{game_id}",
                {"type": "again.mark", "player_id": table.ids[4], "again": True},
            ),
            (
                f"game_{game_id}",
                {"type": "again.mark", "player_id": table.ids[4], "again": False},
            ),
        ]

    def test_a_mark_moves_nobody_and_changes_the_table_number_not_at_all(self, table):
        table.play_to_results()
        before = table.lobby()

        mark(table, 2, True)

        after = table.lobby()
        assert after.status == Lobby.Status.FINISHED
        assert after.rev == before.rev
        assert LobbyMember.objects.filter(lobby=after).count() == 5

    def test_the_hosts_play_again_never_waits_on_marks(self, table):
        table.play_to_results()
        mark(table, 1, True)

        assert table.play_again().status_code == status.HTTP_200_OK
        assert table.start(seed=8).status_code == status.HTTP_201_CREATED


class TestRefused:
    @pytest.mark.parametrize("value", ["true", 1, None, [True], {"on": True}])
    def test_anything_but_true_or_false_is_a_bad_request(self, table, value):
        table.play_to_results()

        answer = mark(table, 1, value)

        assert answer.status_code == status.HTTP_400_BAD_REQUEST
        assert answer.data["code"] == "bad_request"

    def test_a_body_with_no_mark_is_a_bad_request(self, table):
        table.play_to_results()

        answer = table.clients[1].post(
            reverse("core:lobby-again", kwargs={"code": table.code}),
            {},
            format="json",
        )

        assert answer.status_code == status.HTTP_400_BAD_REQUEST

    def test_someone_not_at_the_table_is_refused(self, table, sent):
        game_id = table.play_to_results()
        other = Table()
        other.play_to_results()

        with sent():
            answer = mark(other, 1, True, code=table.code)

        assert answer.status_code == status.HTTP_403_FORBIDDEN
        assert answer.data["code"] == "not_in_lobby"
        assert sent.to(f"game_{game_id}") == []

    def test_a_member_who_left_is_refused(self, table):
        game_id = table.play_to_results()
        leave(table.clients[2], table.code)

        answer = mark(table, 2, True)

        assert answer.status_code == status.HTTP_403_FORBIDDEN
        assert answer.data["code"] == "not_in_lobby"
        assert seats_of(table, game_id)[table.ids[2]]["again"] is False

    def test_a_later_joiner_marking_a_waiting_table_is_wrong_stage(self, table):
        table.play_to_results()
        table.play_again()
        newcomer = APIClient()
        token = newcomer.post(reverse("core:guest-create"), {}, format="json").data[
            "access"
        ]
        newcomer.credentials(HTTP_AUTHORIZATION=f"Bearer {token}")
        newcomer.post(reverse("core:lobby-join", kwargs={"code": table.code}))

        answer = newcomer.post(
            reverse("core:lobby-again", kwargs={"code": table.code}),
            {"again": True},
            format="json",
        )

        assert answer.status_code == status.HTTP_409_CONFLICT
        assert answer.data["code"] == "wrong_stage"

    def test_an_unknown_table_is_404(self, table):
        table.play_to_results()

        assert mark(table, 1, True, code="ZZZZZZ").status_code == 404

    def test_login_is_required(self, table):
        table.play_to_results()

        answer = APIClient().post(
            reverse("core:lobby-again", kwargs={"code": table.code}),
            {"again": True},
            format="json",
        )

        assert answer.status_code == status.HTTP_401_UNAUTHORIZED

    def test_refused_before_any_game(self, table):
        answer = mark(table, 1, True)

        assert answer.status_code == status.HTTP_409_CONFLICT
        assert answer.data["code"] == "wrong_stage"

    @pytest.mark.parametrize("phase", [Phase.NIGHT, Phase.DISCUSSION, Phase.VOTING])
    def test_refused_while_a_game_runs(self, table, phase):
        game_id = table.start().data["game_id"]
        Game.objects.filter(id=game_id).update(phase=phase)

        answer = mark(table, 1, True)

        assert answer.status_code == status.HTTP_409_CONFLICT
        assert answer.data["code"] == "wrong_stage"

    def test_refused_once_the_table_is_waiting_again(self, table, sent):
        game_id = table.play_to_results()
        table.play_again()

        with sent():
            answer = mark(table, 1, True)

        assert answer.status_code == status.HTTP_409_CONFLICT
        assert answer.data["code"] == "wrong_stage"
        assert seats_of(table, game_id)[table.ids[1]]["again"] is False
        assert sent.messages == []

    def test_taking_a_mark_back_is_refused_once_the_table_is_waiting_again(self, table):
        game_id = table.play_to_results()
        mark(table, 1, True)
        table.play_again()

        answer = mark(table, 1, False)

        assert answer.status_code == status.HTTP_409_CONFLICT
        assert seats_of(table, game_id)[table.ids[1]]["again"] is True


class TestTheNextGameClearsTheMarks:
    def test_no_mark_survives_the_next_deal(self, table):
        first = table.play_to_results(seed=7)
        mark(table, 1, True)
        mark(table, 3, True)
        table.play_again()

        assert table.start(seed=8).status_code == status.HTTP_201_CREATED

        assert not LobbyMember.objects.filter(lobby=table.lobby()).exclude(
            again_after=""
        )
        assert not any(p["again"] for p in seats_of(table, first).values())

    def test_the_next_games_board_starts_with_no_marks(self, table):
        table.play_to_results(seed=7)
        mark(table, 1, True)
        table.play_again()

        second = table.play_to_results(seed=8)

        assert not any(p["again"] for p in seats_of(table, second).values())

    def test_a_mark_left_from_an_older_game_never_shows_on_a_newer_board(self, table):
        first = table.play_to_results(seed=7)
        table.play_again()
        second = table.play_to_results(seed=8)
        LobbyMember.objects.filter(lobby=table.lobby(), user_id=table.ids[2]).update(
            again_after=first
        )

        assert seats_of(table, second)[table.ids[2]]["again"] is False
        assert seats_of(table, first)[table.ids[2]]["again"] is True

    def test_clearing_reads_nothing_when_nobody_marked(
        self, table, django_assert_num_queries
    ):
        members = list(LobbyMember.objects.filter(lobby=table.lobby()))

        with django_assert_num_queries(0):
            again.clear_marks(members)


class TestLeavesAtTheEndBoard:
    def test_a_guest_leaving_is_heard_by_the_games_phones_and_the_lobby(
        self, table, sent
    ):
        game_id = table.play_to_results()

        with sent():
            answer = leave(table.clients[3], table.code)

        assert answer.status_code == status.HTTP_200_OK

        assert sent.to(f"game_{game_id}") == [
            {"type": "player.left", "player_id": table.ids[3]}
        ]
        assert sorted(e["type"] for e in sent.to(f"lobby_{table.code}")) == [
            "lobby.update",
            "player.left",
        ]

    def test_the_results_show_who_has_left(self, table):
        game_id = table.play_to_results()
        mark(table, 3, True)

        leave(table.clients[3], table.code)

        seats = seats_of(table, game_id, 1)
        assert seats[table.ids[3]]["left"] is True
        assert seats[table.ids[3]]["again"] is False
        assert [pid for pid, p in seats.items() if p["left"]] == [table.ids[3]]

    def test_the_host_may_leave_the_end_board_and_the_table_passes_on(
        self, table, sent
    ):
        game_id = table.play_to_results()

        with sent():
            answer = leave(table.host, table.code)

        assert answer.status_code == status.HTTP_200_OK
        lobby = table.lobby()
        assert lobby.host_id == table.ids[1]
        assert lobby.status == Lobby.Status.FINISHED
        game_events = sent.to(f"game_{game_id}")
        assert {"type": "player.left", "player_id": table.ids[0]} in game_events
        assert "host.changed" in [e["type"] for e in game_events]
        assert seats_of(table, game_id, 1)[table.ids[0]]["left"] is True
        assert mark(table, 1, True).status_code == status.HTTP_200_OK

    def test_a_leave_while_the_table_waits_between_games_still_reaches_the_board(
        self, table, sent
    ):
        game_id = table.play_to_results()
        table.play_again()

        with sent():
            leave(table.clients[4], table.code)

        assert sent.to(f"game_{game_id}") == [
            {"type": "player.left", "player_id": table.ids[4]}
        ]

    def test_a_leave_during_a_game_tells_the_game_they_are_gone(self, table, sent):
        game_id = table.start().data["game_id"]
        guest = table.ids[4]

        with sent():
            leave(table.clients[4], table.code)

        assert sent.to(f"game_{game_id}") == [
            {"type": "player.presence", "player_id": guest, "connected": False},
            {
                "type": "player.left_table",
                "player_id": guest,
                "lobby_code": table.code,
            },
        ]

    def test_a_leave_before_any_game_tells_only_the_lobby(self, table, sent):
        with sent():
            leave(table.clients[4], table.code)

        assert {g for g, _ in sent.messages} == {f"lobby_{table.code}"}


@database_sync_to_async
def _finished_table():
    game, users, _host = seat_game(
        {"am_host": "Villager", "am_guest": "Villager", "am_third": "Werewolf"},
        phase=Phase.RESULTS,
    )
    Lobby.objects.filter(id=game.lobby_id).update(status=Lobby.Status.FINISHED)
    game.lobby.refresh_from_db()
    return game, users


class TestPhonesHearIt(TransactionTestCase):
    @pytest.mark.asyncio
    async def test_the_game_socket_hears_marks_and_leaves(self):
        game, users = await _finished_table()
        guest, third = users["am_guest"], users["am_third"]
        socket = WebsocketCommunicator(GameConsumer.as_asgi(), f"/ws/game/{game.id}/")
        socket.scope["user"] = users["am_host"]
        socket.scope["url_route"] = {"kwargs": {"game_id": str(game.id)}}
        assert (await socket.connect())[0]
        await heard(socket)

        await sync_to_async(again.set_mark)(game.lobby.code, guest.id, True)
        assert await heard(socket) == {
            "type": "again_mark",
            "player_id": guest.id,
            "again": True,
        }

        client = APIClient()
        client.force_authenticate(third)
        await sync_to_async(leave)(client, game.lobby.code)
        assert await heard(socket) == {"type": "player_left", "player_id": third.id}
        await socket.disconnect()
