"""However a connection ends, nothing of it is left behind.

The lobby's socket and the game's leave the same three things while they are open: a
place in their channel groups, a heartbeat task and a presence row. Every test here
runs for both (``KINDS``), ends the connection one way, and looks for the three.
"""

from __future__ import annotations

import asyncio
import contextlib
import threading
from collections import Counter
from collections.abc import Awaitable, Callable
from typing import Any, NamedTuple
from unittest.mock import patch

import pytest
from autobahn.exception import Disconnected
from channels.db import database_sync_to_async
from channels.layers import InMemoryChannelLayer, get_channel_layer
from channels.testing import WebsocketCommunicator

from apps.core import host
from apps.core.consumers import LobbyConsumer
from apps.core.models import LobbySocket
from apps.onuw import game_presence, groups
from apps.onuw.consumers import GameConsumer
from apps.onuw.models import Phase, SocketPresence
from tests.onuw.seating import seat_game
from tests.sockets import heard

pytestmark = [pytest.mark.integration, pytest.mark.django_db(transaction=True)]


class Kind(NamedTuple):
    consumer: Any
    rows: Any
    groups: int
    module: Any
    register: str
    unregister: str


KINDS = {
    "lobby": Kind(
        LobbyConsumer,
        LobbySocket,
        1,
        host,
        "register_lobby_connection",
        "unregister_lobby_connection",
    ),
    "game": Kind(
        GameConsumer,
        SocketPresence,
        2,
        game_presence,
        "register_connection",
        "unregister_connection",
    ),
}


@pytest.fixture(autouse=True)
def _empty_groups() -> None:
    """The in-memory layer outlives a test: what another left in it is not ours."""
    get_channel_layer().groups.clear()


@pytest.fixture(params=KINDS)
def kind(request: pytest.FixtureRequest) -> Kind:
    return KINDS[request.param]


@database_sync_to_async
def _table() -> tuple[Any, list[Any]]:
    game, users, _host = seat_game(
        {"ana": "Villager", "ben": "Villager", "cleo": "Villager"},
        ["Villager", "Villager", "Villager"],
        phase=Phase.DISCUSSION,
    )
    return game, list(users.values())


def _socket(kind: Kind, game: Any, user: Any) -> WebsocketCommunicator:
    socket = WebsocketCommunicator(kind.consumer.as_asgi(), "/ws/")
    socket.scope["user"] = user
    socket.scope["url_route"] = {
        "kwargs": {"code": game.lobby.code, "game_id": str(game.id)}
    }
    return socket


def _heartbeats() -> int:
    return sum(
        getattr(task.get_coro(), "__qualname__", "") == "heartbeat_loop"
        for task in asyncio.all_tasks()
    )


async def _open(socket: WebsocketCommunicator) -> None:
    """Connected, counted and beating: the phone is let in before the other two."""
    before = _heartbeats()
    assert (await socket.connect())[0]
    async with asyncio.timeout(5):
        while _heartbeats() == before:
            await asyncio.sleep(0.01)


class Listener:
    """A listener that breaks when told to (the channel layer's ``receive`` raises)."""

    def __init__(self) -> None:
        self.snapped = asyncio.Event()

    async def open(self, socket: WebsocketCommunicator) -> None:
        async def receive(_layer: Any, _channel: str) -> None:
            await self.snapped.wait()
            raise ConnectionError("the listener broke")

        # The consumer takes its listener as it starts: only this socket has this one.
        with patch.object(InMemoryChannelLayer, "receive", receive):
            await _open(socket)

    async def snap(self, socket: WebsocketCommunicator) -> None:
        self.snapped.set()
        with pytest.raises(ConnectionError, match="the listener broke"):
            await socket.wait(timeout=5)


async def _cancel(socket: WebsocketCommunicator) -> None:
    socket.future.cancel()
    with pytest.raises(asyncio.CancelledError):
        await socket.future


@database_sync_to_async
def _rows(kind: Kind, user: Any) -> int:
    return kind.rows.objects.filter(user=user).count()


def _places() -> int:
    """How many places in groups the layer holds, over every socket."""
    return sum(len(channels) for channels in get_channel_layer().groups.values())


async def _left(kind: Kind, user: Any) -> dict[str, int]:
    return {
        "heartbeats": _heartbeats(),
        "rows": await _rows(kind, user),
        "places": _places(),
    }


NOTHING = {"heartbeats": 0, "rows": 0, "places": 0}


async def test_a_broken_listener_leaves_nothing_behind(kind: Kind) -> None:
    game, (_ana, ben, _cleo) = await _table()
    socket, listener = _socket(kind, game, ben), Listener()
    await listener.open(socket)
    assert await _left(kind, ben) == {
        "heartbeats": 1,
        "rows": 1,
        "places": kind.groups,
    }

    await listener.snap(socket)

    assert await _left(kind, ben) == NOTHING


async def test_a_cancelled_connection_leaves_nothing_behind(kind: Kind) -> None:
    game, (_ana, ben, _cleo) = await _table()
    socket = _socket(kind, game, ben)
    await _open(socket)

    await _cancel(socket)

    assert await _left(kind, ben) == NOTHING


async def test_a_normal_disconnect_tidies_exactly_once(kind: Kind) -> None:
    game, (_ana, ben, _cleo) = await _table()
    socket = _socket(kind, game, ben)
    await _open(socket)
    calls: Counter[str] = Counter()
    discard = InMemoryChannelLayer.group_discard
    unregister = getattr(kind.module, kind.unregister)

    async def counted_discard(layer: Any, group: str, channel: str) -> None:
        calls["left a group"] += 1
        await discard(layer, group, channel)

    def counted_unregister(*args: Any) -> bool:
        calls["row taken out"] += 1
        return unregister(*args)

    with (
        patch.object(InMemoryChannelLayer, "group_discard", counted_discard),
        patch.object(kind.module, kind.unregister, counted_unregister),
    ):
        await socket.disconnect()

    assert calls == {"left a group": kind.groups, "row taken out": 1}
    assert await _left(kind, ben) == NOTHING


async def _phone_leaves(socket: WebsocketCommunicator) -> None:
    await socket.disconnect()


@pytest.mark.parametrize("end", [_phone_leaves, _cancel])
async def test_a_group_that_cannot_be_left_does_not_stop_the_rest(
    kind: Kind, end: Callable[[WebsocketCommunicator], Awaitable[None]]
) -> None:
    game, (_ana, ben, _cleo) = await _table()
    socket = _socket(kind, game, ben)
    await _open(socket)
    tried = []

    async def broken(_layer: Any, group: str, _channel: str) -> None:
        tried.append(group)
        raise ConnectionError("the channel layer is away")

    with patch.object(InMemoryChannelLayer, "group_discard", broken):
        await end(socket)

    assert len(tried) == kind.groups
    left = await _left(kind, ben)
    assert (left["heartbeats"], left["rows"]) == (0, 0)


async def test_a_row_that_cannot_be_taken_out_does_not_stop_the_rest(
    kind: Kind,
) -> None:
    game, (_ana, ben, _cleo) = await _table()
    socket = _socket(kind, game, ben)
    await _open(socket)

    with patch.object(kind.module, kind.unregister, side_effect=OSError("no database")):
        await socket.disconnect()

    assert await _left(kind, ben) == {"heartbeats": 0, "rows": 1, "places": 0}


async def test_a_connection_cancelled_while_it_tidies_finishes_and_then_ends_cancelled(
    kind: Kind,
) -> None:
    game, (_ana, ben, _cleo) = await _table()
    socket = _socket(kind, game, ben)
    await _open(socket)
    discard = InMemoryChannelLayer.group_discard
    leaving, go_on = asyncio.Event(), asyncio.Event()

    async def slow(layer: Any, group: str, channel: str) -> None:
        leaving.set()
        await go_on.wait()
        await discard(layer, group, channel)

    with patch.object(InMemoryChannelLayer, "group_discard", slow):
        await socket.send_input({"type": "websocket.disconnect", "code": 1000})
        await asyncio.wait_for(leaving.wait(), 5)
        for _ in range(2):
            socket.future.cancel()
            await asyncio.sleep(0.01)
        go_on.set()
        # Whoever cancelled it must see that it was: not a connection that ended well.
        with pytest.raises(asyncio.CancelledError):
            await socket.future

    assert await _left(kind, ben) == NOTHING


async def test_a_connection_cancelled_while_it_is_counted_is_uncounted(
    kind: Kind,
) -> None:
    game, (_ana, ben, _cleo) = await _table()
    socket = _socket(kind, game, ben)
    register = getattr(kind.module, kind.register)
    loop = asyncio.get_running_loop()
    counted, go_on = asyncio.Event(), threading.Event()

    def slow(*args: Any) -> bool:
        came = register(*args)
        loop.call_soon_threadsafe(counted.set)
        go_on.wait(5)
        return came

    with patch.object(kind.module, kind.register, slow):
        await socket.send_input({"type": "websocket.connect"})
        await asyncio.wait_for(counted.wait(), 5)
        socket.future.cancel()
        go_on.set()
        with contextlib.suppress(asyncio.CancelledError):
            await socket.future

    assert await _left(kind, ben) == NOTHING


async def test_the_same_players_other_socket_stays_connected(kind: Kind) -> None:
    game, (_ana, ben, _cleo) = await _table()
    first, second, listener = (
        _socket(kind, game, ben),
        _socket(kind, game, ben),
        Listener(),
    )
    await listener.open(first)
    await _open(second)

    await listener.snap(first)

    assert await _left(kind, ben) == {
        "heartbeats": 1,
        "rows": 1,
        "places": kind.groups,
    }
    layer = get_channel_layer()
    for group in list(layer.groups):
        await layer.group_send(group, {"type": "player_left", "player_id": 0})
    frames = []
    while not frames or frames[-1]["type"] != "player_left":
        frames.append(await heard(second))
    assert {"type": "player_presence", "player_id": ben.id, "connected": False} not in (
        frames
    )
    await second.disconnect()
    assert await _left(kind, ben) == NOTHING


async def test_slow_registration_does_not_block_an_open_sockets_reveal() -> None:
    game, (ana, ben, _) = await _table()
    listener = _socket(KINDS["game"], game, ana)
    joining = _socket(KINDS["game"], game, ben)
    await _open(listener)
    loop = asyncio.get_running_loop()
    started, release = asyncio.Event(), threading.Event()
    register = game_presence.register_connection

    def stalled(*args: Any) -> bool:
        loop.call_soon_threadsafe(started.set)
        release.wait(10)
        return register(*args)

    with patch.object(game_presence, "register_connection", stalled):
        try:
            assert (await joining.connect())[0]
            await asyncio.wait_for(started.wait(), 5)
            event = {"type": "vote_reveal", "votes": {str(ana.id): ben.id}}
            await get_channel_layer().group_send(groups.game_group(game.id), event)
            async with asyncio.timeout(5):
                while (frame := await heard(listener))["type"] != "vote_reveal":
                    pass
                assert frame == event
        finally:
            release.set()
            await joining.disconnect(timeout=5)
            await listener.disconnect(timeout=5)


@pytest.mark.parametrize("closed", [Disconnected, BrokenPipeError])
async def test_a_broadcast_that_crosses_a_phone_close_tidies_up(kind, closed):
    game, (_, ben, _) = await _table()
    socket = _socket(kind, game, ben)
    consumer = socket.application
    gone = asyncio.Event()

    async def crossing(scope, receive, send):
        async def to_phone(message):
            if gone.is_set() and message["type"] == "websocket.send":
                raise closed("phone closed")
            await send(message)

        await consumer(scope, receive, to_phone)

    socket.application = crossing
    await _open(socket)
    gone.set()
    layer = get_channel_layer()
    for group in list(layer.groups):
        await layer.group_send(group, {"type": "player_left", "player_id": 0})
    await asyncio.wait_for(asyncio.shield(socket.future), 3)
    assert await _left(kind, ben) == NOTHING
