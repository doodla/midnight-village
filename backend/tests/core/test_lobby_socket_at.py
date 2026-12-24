"""A phone back on its lobby socket says it is still waiting for the deal (``at=waiting``
in the address): when a game of the table is running and it plays in it, it hears
``game_started`` on that socket, as the table did while its line was dead."""

from __future__ import annotations

import logging
from datetime import timedelta
from typing import Any
from unittest.mock import patch

import pytest
from channels.db import database_sync_to_async

from apps.core import host
from apps.core.consumers import LobbyConsumer
from apps.core.lobbies import add_member
from apps.core.models import Lobby, LobbyMember, User
from apps.onuw.hooks import OnuwHooks
from apps.onuw.models import Game, Phase, PlayerRole
from tests.onuw.seating import Seated, seat_game
from tests.onuw.test_play_again import Table
from tests.sockets import (  # noqa: F401  (no_session_left: a fixture, named above the tests)
    Trips,
    dialled,
    no_session_left,
    signed,
    up_to_the_beat,
)

pytestmark = [
    pytest.mark.integration,
    pytest.mark.django_db(transaction=True),
    pytest.mark.usefixtures("no_session_left"),
]

in_db = database_sync_to_async
THREE = {"Ana": "Werewolf", "Ben": "Seer", "Cleo": "Robber"}
WAITING = b"&at=waiting"


def _path(lobby: Lobby) -> str:
    return f"/ws/lobby/{lobby.code}/"


async def _opened(lobby: Lobby, user: User, query: bytes = b"") -> list[dict[str, Any]]:
    """Every frame up to the first beat, and that nothing about a game follows it."""
    socket = dialled(_path(lobby), signed(user), query)
    frames = await up_to_the_beat(socket)
    later = []
    while not await socket.receive_nothing(timeout=0.1):
        later.append((await socket.receive_json_from())["type"])
    assert "game_started" not in later
    await socket.disconnect()
    return frames


def _seat(phase: str = Phase.NIGHT) -> tuple[Seated, Lobby]:
    seated = seat_game(THREE, phase=phase)
    return seated, seated.game.lobby


@pytest.mark.parametrize("phase", [Phase.NIGHT, Phase.DISCUSSION, Phase.VOTING])
async def test_a_waiting_phone_hears_the_game_that_runs(phase: str) -> None:
    (game, users, _host), lobby = await in_db(_seat)(phase)
    for user in users.values():
        plain = await _opened(lobby, user)
        assert [f["type"] for f in plain] == ["beat"]
        started = {"type": "game_started", "game_id": str(game.id)}
        assert await _opened(lobby, user, WAITING) == [started, *plain]


@pytest.mark.parametrize(
    "query",
    [
        b"&at",
        b"&at=",
        b"&at=none",
        b"&at=night.0",
        b"&at=WAITING",
        b"&at=waiting&at=waiting",
        b"&at=waiting%00",
        b"&at=\xff\xfe",
        b"&at=" + b"waiting" * 900,
    ],
)
async def test_anything_else_opens_the_socket_as_before(query: bytes, caplog) -> None:
    (_game, users, _host), lobby = await in_db(_seat)()
    plain = await _opened(lobby, users["Ben"])
    assert await _opened(lobby, users["Ben"], query) == plain
    assert not [r for r in caplog.records if r.levelno >= logging.WARNING]


async def test_no_game_running_no_news(settings) -> None:
    """Before the first deal, at the end board, and at a table open for another game."""
    settings.DEBUG = True  # lets the deal take a fixed seed
    table = await in_db(Table)()
    user = await in_db(User.objects.get)(id=table.ids[1])

    async def kinds() -> list[str]:
        lobby = await in_db(table.lobby)()
        return [f["type"] for f in await _opened(lobby, user, WAITING)]

    assert await kinds() == ["beat"]
    await in_db(table.play_to_results)()
    assert await kinds() == ["beat"]
    await in_db(table.play_again)()
    assert await kinds() == ["beat"]
    dealt = await in_db(table.start)(seed=8)
    lobby = await in_db(table.lobby)()
    [news, _beat] = await _opened(lobby, user, WAITING)
    assert news == {"type": "game_started", "game_id": dealt.data["game_id"]}


async def test_play_again_while_the_socket_opens_never_names_the_finished_game(
    settings,
) -> None:
    """The game ends and the table reopens between the two looks at the lobby."""
    settings.DEBUG = True  # lets the deal take a fixed seed
    table = await in_db(Table)()
    game_id = (await in_db(table.start)()).data["game_id"]
    lobby = await in_db(table.lobby)()
    user = await in_db(User.objects.get)(id=table.ids[1])
    read = LobbyConsumer._read_table
    seen = []

    def then_play_again(consumer: LobbyConsumer) -> tuple[int | None, str | None]:
        out = read(consumer)
        if not seen:
            seen.append(out[1])
            table.finish_game(game_id)
            assert table.play_again().status_code == 200
        return out

    with patch.object(LobbyConsumer, "_read_table", then_play_again):
        frames = await _opened(lobby, user, WAITING)
    assert seen == [Lobby.Status.IN_GAME]
    assert "game_started" not in [f["type"] for f in frames]


async def test_a_member_who_is_not_in_the_game_hears_nothing_of_it() -> None:
    (game, users, _host), lobby = await in_db(_seat)()
    guest = await in_db(User.objects.create_user)(username="late", password="p")
    await in_db(add_member)(lobby, guest.id)
    await in_db(PlayerRole.objects.filter(game=game, user=users["Cleo"]).delete)()
    for user in (guest, users["Cleo"]):
        frames = await _opened(lobby, user, WAITING)
        assert [f["type"] for f in frames] == ["beat"]


async def test_whoever_is_not_at_the_table_is_refused_as_before() -> None:
    (_game, users, _host), lobby = await in_db(_seat)()
    outsider = await in_db(User.objects.create_user)(username="out", password="p")
    ben = users["Ben"]
    await in_db(LobbyMember.objects.filter(lobby=lobby, user=ben).delete)()
    for user, token, code in [
        (outsider, signed(outsider), 4004),
        (ben, signed(ben), 4004),
        (users["Ana"], signed(users["Ana"], lasts=-timedelta(seconds=1)), 4001),
    ]:
        connected, closed = await dialled(_path(lobby), token, WAITING).connect()
        assert (connected, closed) == (False, code), user.username


async def test_news_that_cannot_be_read_costs_the_socket_nothing(caplog) -> None:
    (_game, users, _host), lobby = await in_db(_seat)()
    plain = await _opened(lobby, users["Ben"])
    with patch.object(OnuwHooks, "member_game", side_effect=RuntimeError("no")):
        assert await _opened(lobby, users["Ben"], WAITING) == plain
    failures = [r for r in caplog.records if r.levelno >= logging.ERROR]
    assert [r.name for r in failures] == ["apps.core.consumers"]


@pytest.mark.parametrize(
    ("where", "name", "found_by_the_look"),
    [
        (host, "register_lobby_connection", True),
        (LobbyConsumer, "_missed_game", False),
    ],
)
async def test_a_deal_while_the_socket_opens_is_heard(
    where: Any, name: str, found_by_the_look: bool, settings
) -> None:
    """The socket is in the table's group before it looks for a game: a deal before the
    look is found by it, one just after the look comes through the group."""
    settings.DEBUG = True  # lets the deal take a fixed seed
    table = await in_db(Table)()
    lobby = await in_db(table.lobby)()
    user = await in_db(User.objects.get)(id=table.ids[1])
    real = getattr(where, name)
    dealt = []

    def then_a_deal(*args: Any) -> Any:
        out = real(*args)
        if not dealt:
            dealt.append(table.start().data["game_id"])
        return out

    socket = dialled(_path(lobby), signed(user), WAITING)
    with patch.object(where, name, then_a_deal):
        frames = await up_to_the_beat(socket)
    news = {"type": "game_started", "game_id": dealt[0]}
    assert (frames[0] == news) is found_by_the_look
    while news not in frames:
        frames.append(await socket.receive_json_from(timeout=5))
    assert await in_db(Game.objects.count)() == 1
    await socket.disconnect()


async def test_the_news_goes_to_the_socket_that_asked_and_no_other() -> None:
    (_game, users, _host), lobby = await in_db(_seat)()
    other = dialled(_path(lobby), signed(users["Ana"]))
    await up_to_the_beat(other)
    [news, _beat] = await _opened(lobby, users["Ben"], WAITING)
    assert news["type"] == "game_started"
    while not await other.receive_nothing(timeout=0.1):
        assert (await other.receive_json_from())["type"] != "game_started"
    await other.disconnect()


async def test_only_a_phone_that_missed_the_deal_costs_anything() -> None:
    (_game, users, _host), lobby = await in_db(_seat)()
    ben = users["Ben"]
    kept = dialled(_path(lobby), signed(ben))
    await up_to_the_beat(kept)

    async def opening(query: bytes) -> tuple[int, list[str]]:
        async with Trips() as trips:
            socket = dialled(_path(lobby), signed(ben), query)
            await up_to_the_beat(socket)
        await socket.disconnect()
        return len(trips.queries), trips.layer

    queries, messages = await opening(b"")
    assert await opening(b"&at=night.0") == (queries, messages)
    assert await opening(WAITING) == (queries + 2, messages)
    await in_db(Lobby.objects.filter(pk=lobby.pk).update)(status=Lobby.Status.WAITING)
    assert await opening(WAITING) == await opening(b"")
    await kept.disconnect()
