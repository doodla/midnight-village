"""What a test socket hears, beside the socket's own beat.

Every game and lobby socket sends its phone a ``beat`` as it opens and at each
heartbeat (``apps.core.presence.beat_frame``), so on a slow machine one may come
between any two frames. A test reads through the helpers here, which skip it; one that
reads a socket itself says in ``test_sockets_are_read_past_the_beat.py`` why it may.
"""

from __future__ import annotations

from datetime import timedelta
from typing import Any
from unittest.mock import patch

from django.db import connection

from channels.db import database_sync_to_async
from channels.layers import InMemoryChannelLayer, get_channel_layer
from channels.testing import WebsocketCommunicator
from rest_framework_simplejwt.tokens import AccessToken

# Imported as the tests load, not as one dials: it sets the logging up anew, which would
# take ``caplog`` out of the first test that dials.
from config.asgi import application


async def heard(communicator: Any, timeout: float = 2) -> dict[str, Any]:
    """The next frame ``communicator`` receives that is not a beat."""
    while True:
        frame = await communicator.receive_json_from(timeout=timeout)
        if frame.get("type") != "beat":
            return frame


def signed(user: Any, *, lasts: timedelta | None = None) -> str:
    """An access token for ``user``, as its phone holds one (``lasts``: its lifetime,
    negative for one that has run out)."""
    token = AccessToken.for_user(user)
    if lasts is not None:
        token.set_exp(lifetime=lasts)
    return str(token)


def dialled(path: str, token: str, query: bytes = b"") -> WebsocketCommunicator:
    """A socket to the whole server (origin check, sign-in, routes), as a phone dials
    it: ``token`` in its address, and ``query`` after it as given, byte for byte."""
    communicator = WebsocketCommunicator(application, path)
    communicator.scope["headers"] = [(b"origin", b"http://testserver")]
    communicator.scope["query_string"] = b"token=" + token.encode() + query
    return communicator


async def up_to_the_beat(communicator: WebsocketCommunicator) -> list[dict[str, Any]]:
    """What a socket sends as it opens: every frame up to and with its first beat."""
    connected, code = await communicator.connect(timeout=10)
    assert connected, f"refused: {code}"
    frames = []
    while True:
        frames.append(await communicator.receive_json_from(timeout=10))
        if frames[-1]["type"] == "beat":
            return frames


async def up_to_a_mark(
    communicator: WebsocketCommunicator, group: str
) -> list[dict[str, Any]]:
    """Every frame sent before a harmless message put on ``group`` now arrives."""
    layer = get_channel_layer()
    assert layer is not None
    await layer.group_send(group, {"type": "player.left", "player_id": -1})
    frames = []
    while True:
        frame = await communicator.receive_json_from(timeout=10)
        if frame["type"] == "player_left":
            return frames
        frames.append(frame)


async def news_so_far(
    communicator: WebsocketCommunicator, group: str
) -> list[dict[str, Any]]:
    """What the table told this socket up to now (``up_to_a_mark``), beats left out: how
    slow the machine is changes neither what is in it nor what is missing."""
    frames = await up_to_a_mark(communicator, group)
    return [frame for frame in frames if frame["type"] != "beat"]


def opening_view(game_id: Any, user: Any, at: str = "none") -> dict[str, Any] | None:
    """The view a game socket of ``user`` sends as it opens with ``at``, built in the
    test's own thread and transaction."""
    from apps.onuw import beat
    from apps.onuw.consumers import GameConsumer

    consumer = GameConsumer()
    consumer.game_id, consumer.user_id = game_id, user.id
    consumer.scope = {"user": user, "query_string": f"at={at}".encode()}
    consumer._beat_token = beat.token(game_id)
    read = consumer._view_at_opening()
    return None if read is None else read.body


class Trips:
    """The database queries and the channel layer's calls made while it is open."""

    def __init__(self) -> None:
        self.queries: list[str] = []
        self.layer: list[str] = []

    async def __aenter__(self) -> Trips:
        from apps.onuw.consumers import GameConsumer

        # Django records queries on the connection of the thread doing the
        # work. Opening a game now also uses a dedicated presence worker.
        register = GameConsumer._register_presence

        def counted(consumer: GameConsumer) -> Any:
            self._watch()
            try:
                return register(consumer)
            finally:
                self.queries.extend(self._watched())

        self._patches: list[Any] = [
            patch.object(InMemoryChannelLayer, name, self._counted(name))
            for name in ("group_add", "group_send", "send")
        ]
        self._patches.append(patch.object(GameConsumer, "_register_presence", counted))
        for one in self._patches:
            one.start()
        await database_sync_to_async(self._watch)()
        return self

    async def __aexit__(self, *_: Any) -> None:
        self.queries.extend(await database_sync_to_async(self._watched)())
        for one in self._patches:
            one.stop()

    def _counted(self, name: str) -> Any:
        real = getattr(InMemoryChannelLayer, name)

        async def call(layer: Any, *args: Any) -> Any:
            self.layer.append(name)
            return await real(layer, *args)

        return call

    @staticmethod
    def _watch() -> None:
        connection.force_debug_cursor = True
        connection.queries_log.clear()

    @staticmethod
    def _watched() -> list[str]:
        connection.force_debug_cursor = False
        return [q["sql"] for q in connection.queries_log if "sql" in q]
