# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""The viewer's sockets in the two-deal test (two_deals.py): its real consumers, and every
frame they send, recorded into what the viewer is told."""

from __future__ import annotations

import asyncio
import contextlib
import json
from collections.abc import Callable
from typing import Any
from unittest.mock import patch

from django.db import transaction

from asgiref.sync import async_to_sync, sync_to_async
from channels.exceptions import StopConsumer

from apps.core.consumers import LEFT_THE_TABLE

# The sockets a phone holds at a table, each a real consumer: every frame of each is
# kept, and each must be heard beating in every game (test_two_deals.py).
SOCKETS = ("lobby", "game")
# What a phone whose line died says as it opens each socket again (``at``), always behind
# the table: nothing loaded, the night's first stage, still waiting for the deal.
SAYS = {"game": ("none", "night.0"), "lobby": ("waiting",)}


class _Joins:
    """The channel layer as a socket's consumer sees it: the groups it joins are kept
    (that is where the layer delivers to it); everything else is the real layer's."""

    def __init__(self, layer: Any, joined: set[str]) -> None:
        self.layer, self.joined = layer, joined

    async def group_add(self, group: str, channel: str) -> None:
        self.joined.add(group)

    async def group_discard(self, group: str, channel: str) -> None:
        self.joined.discard(group)

    def __getattr__(self, name: str) -> Any:
        return getattr(self.layer, name)


async def _in_transaction[T](_game_id: object, work: Callable[[], T]) -> T:
    """The presence pool would read another connection's view of the game.
    Run the same registration and catch-up on the transaction that dealt it.
    """
    return await sync_to_async(work, thread_sensitive=True)()


class ViewerSocket:
    """One of the viewer's sockets: its REAL consumer, and every frame it sends.

    Channels would run the consumer's database work in another thread, whose connection
    cannot see the test's transaction. Here every call runs through ``async_to_sync``
    from the test's thread, so the consumer's thread-sensitive database work runs in
    this thread, on this connection (Channels' own closing of "old" connections around
    it is switched off: inside the test's transaction it would close this one). The
    heartbeat's timing is the one thing not the consumer's own: its loop is stopped as
    connect starts it, and ``beat`` does one beat as the loop would (the beat's
    database work, then its frame)."""

    def __init__(
        self, table: Any, kind: str, cls: type, *, at: str = "", **kwargs: str
    ) -> None:
        self.table, self.kind = table, kind
        self.joined: set[str] = set()
        self.closed = False  # by the server
        self.code: int | None = None
        self.since = len(table.layer.sent)  # what the layer carried before it opened
        consumer = cls()
        consumer.scope = {
            "type": "websocket",
            "user": table.players[table.viewer].user,
            "url_route": {"kwargs": kwargs},
            "query_string": f"at={at}".encode() if at else b"",
        }
        consumer.channel_layer = _Joins(table.layer, self.joined)
        consumer.channel_name = f"viewer-{kind}-socket{at and '-' + at}"
        consumer.base_send = self._sent
        self.consumer = consumer
        self._run(self._open)

    async def _sent(self, message: dict[str, Any]) -> None:
        assert not self.closed, f"sent after the {self.kind} line closed: {message}"
        self.closed = message["type"] == "websocket.close"
        self.code = message.get("code")
        frame = json.loads(message["text"]) if "text" in message else message
        self.table.told.append(["ws", self.kind, frame])

    async def _open(self) -> None:
        await self.consumer.websocket_connect({"type": "websocket.connect"})
        task = getattr(self.consumer, "_heartbeat_task", None)
        if task is not None:
            task.cancel()
            with contextlib.suppress(asyncio.CancelledError):
                await task

    def _run(self, work: Callable[..., Any], *args: Any) -> None:
        with (
            patch("channels.db.close_old_connections", lambda: None),
            patch("apps.onuw.consumers._presence_job", _in_transaction),
            self.table._capture_on_commit(execute=True),
        ):
            async_to_sync(work)(*args)

    def deliver(self, index: int, group: str, message: dict[str, Any]) -> bool:
        """The layer's message, through the consumer's own handler, if it reaches this
        socket (sent since it opened, to a group it joined): whether it did. One it
        answers by closing is the last: the close is told with its code, and the line
        must be out of every group."""
        if index < self.since or group not in self.joined:
            return False
        with contextlib.suppress(StopConsumer):
            self._run(self.consumer.dispatch, message)
        assert not (self.closed and self.joined), f"closed, still in {self.joined}"
        return True

    def beat(self) -> None:
        if self.closed:
            assert self.code == LEFT_THE_TABLE, f"closed with {self.code}"
            return
        with self.table._capture_on_commit(execute=True):
            self.consumer._beat_work()
        self._run(self.consumer._send_beat)


class _UndoError(Exception):
    pass


def open_again(table: Any) -> None:
    """Each of the viewer's lines the server closed, opened anew in its place: the write
    that closed it was undone, so the viewer has its seat."""
    for n, socket in enumerate(table.sockets):
        if socket.closed:
            where = socket.consumer.scope["url_route"]["kwargs"]
            cls = type(socket.consumer)
            table.sockets[n] = ViewerSocket(table, socket.kind, cls, **where)
    table.drain()


def come_back(table: Any) -> None:
    """The viewer's line died at this stage and each of its sockets opens once more,
    saying where its phone was (``SAYS``); each is undone after. What it is sent joins
    what the viewer is told, so it is compared like every answer; and its own view must
    be, to the letter, what its own ``GET /me/`` answers now."""
    _status, read = table.request("GET", table.viewer, "/onuw/games/{game_id}/me/")
    here = (read["phase"], read["current_wave"])
    for socket in list(table.sockets):
        for at in SAYS[socket.kind]:
            before = len(table.told)
            where = socket.consumer.scope["url_route"]["kwargs"]
            with contextlib.suppress(_UndoError), transaction.atomic():
                ViewerSocket(table, socket.kind, type(socket.consumer), at=at, **where)
                raise _UndoError
            _accepted, news = (item[2] for item in table.told[before : before + 2])
            if socket.kind == "lobby":
                assert news["type"] == "game_started", news
            elif at == "none" or here != ("night", 0):
                assert news == {"type": "me", "me": read}, f"at={at}: not its own view"
    table.drain()
