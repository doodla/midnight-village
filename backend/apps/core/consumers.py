"""WebSocket consumers for core app."""

import asyncio
import contextlib
import logging
from collections.abc import Awaitable, Callable
from functools import partial
from typing import Any

from django.conf import settings
from django.db.models import Exists, OuterRef

from autobahn.exception import Disconnected
from channels.consumer import get_handler_name
from channels.db import database_sync_to_async
from channels.exceptions import StopConsumer
from channels.generic.websocket import (
    AsyncJsonWebsocketConsumer,
)

from . import failures, frames
from .channel_layer import hurry
from .middleware import query_values
from .serializers import without_usernames

logger = logging.getLogger(__name__)

TidyStep = Callable[[], Awaitable[None]]

AT_LENGTH = 32

NO_SEAT = 4004
TAKEN_OFF = 4010
LEFT_THE_TABLE = 4012


class TolerantJsonWebsocketConsumer(AsyncJsonWebsocketConsumer):
    """A consumer that drops group events it has no handler for.

    During a rollout the channel layer can hand an older instance an event type
    that only the new code knows; Channels would raise and close the player's
    socket. Here the event is logged at WARNING and ignored, so the socket stays
    open. With ``ONUW_STRICT_SOCKET_EVENTS`` (test, development, harness) it raises
    as Channels does, so a misspelled type in new code still fails the suite. Only
    the consumer's own events are affected: its connect, receive and disconnect
    handlers still dispatch as usual.

    A frame the phone sent (``websocket.receive``) is handled inside
    ``frames.received``: only an authenticated action view may write.

    However the connection ends (the phone leaves, an error, a cancelled task),
    ``tidy_steps`` run, once: Channels calls ``disconnect`` only for a phone that
    leaves, so ``__call__``, which every ending passes, sees to the others. After a
    cancelled one (a server stopping) a silent Redis is waited for briefly (``hurry``).
    One that ends by an error of ours is told to ``failures``; a phone that left as we
    wrote to it is none.
    """

    _tidying: asyncio.Future[None] | None = None
    _heartbeat_task: asyncio.Future[None] | None = None
    # This player was taken off the table or left it: the end of this line is no drop.
    _taken_off = False

    def tidy_steps(self) -> list[TidyStep]:
        """What undoes this connection, in order. Each step may find nothing to undo
        (a connection can end before it is let in), and one that fails is logged and
        does not stop the next."""
        return []

    async def __call__(self, scope, receive, send):
        phone_gone = False

        async def to_phone(message):
            # A group event can win dispatch just after the peer closed, before
            # websocket.disconnect. Daphne raises Disconnected, ASGI 2.4 uses
            # OSError. Only translate failures of the actual transport send.
            nonlocal phone_gone
            try:
                await send(message)
            except (Disconnected, OSError) as error:
                raise StopConsumer from error
            except Exception:
                phone_gone = True
                raise

        try:
            return await super().__call__(scope, receive, to_phone)
        except asyncio.CancelledError:
            hurry()
            raise
        except Exception as error:
            if not phone_gone:
                failures.tell_beside("socket_failed", error)
            raise
        finally:
            await self._tidied()

    async def disconnect(self, code):
        await self._tidied()

    async def _tidied(self) -> None:
        """Return once this connection is tidied up: begun by the first caller, and
        finished even if the caller is cancelled meanwhile (it is told afterwards)."""
        if self._tidying is None:
            self._tidying = asyncio.ensure_future(self._tidy())
        cancelled = None
        while not self._tidying.done():
            try:
                await asyncio.shield(self._tidying)
            except asyncio.CancelledError as error:
                cancelled = error
        if cancelled is not None:
            raise cancelled

    async def _tidy(self) -> None:
        for step in self.tidy_steps():
            try:
                await step()
            except TimeoutError as error:
                logger.warning("Tidying up after a %s: %s", type(self).__name__, error)
            except Exception:
                logger.exception("Tidying up after a %s failed", type(self).__name__)

    def _at(self) -> str | None:
        """Where the phone says it is (``at`` in the socket's address), or None: it
        does not say, says it twice, or at a length no stage has."""
        said = query_values(self.scope, "at")
        return said[0] if len(said) == 1 and len(said[0]) <= AT_LENGTH else None

    async def _leave_group(self, group: str) -> None:
        await self.channel_layer.group_discard(group, self.channel_name)

    async def _stop_heartbeat(self) -> None:
        if self._heartbeat_task is not None:
            self._heartbeat_task.cancel()
            with contextlib.suppress(asyncio.CancelledError):
                await self._heartbeat_task

    async def _end(self, code: int) -> None:
        """Close the line from here and tidy it up at once: nothing is sent after the
        close, whatever the table says meanwhile."""
        await self._stop_heartbeat()
        await self.close(code=code)
        await self.websocket_disconnect({"code": code})

    async def seat_lost(self, event):
        """A player's seat is another account's now (``apps.core.take_over``): their own
        lines at the table close, and no other line says a word of it. One who has sat
        down again since keeps theirs."""
        user = self.scope["user"]
        if user.id != event["player_id"]:
            return
        if not await self._is_seated(event["lobby_code"], user.id):
            await self._end(NO_SEAT)

    async def player_taken_off(self, event):
        """The host took a player off the table (``apps.core.leaving``): their own lines
        there close."""
        await self._gone_from_the_table(event, TAKEN_OFF)

    async def player_left_table(self, event):
        """A player left the table while its game runs (``apps.core.leaving``): their own
        lines there close, the other phones' of the same account too."""
        await self._gone_from_the_table(event, LEFT_THE_TABLE)

    async def _gone_from_the_table(self, event, code: int) -> None:
        """Close this line, and count it as no drop, if it is of the player ``event``
        names. One who has sat down again since keeps theirs."""
        user = self.scope["user"]
        if user.id != event["player_id"]:
            return
        if await self._is_seated(event["lobby_code"], user.id):
            return
        self._taken_off = True
        await self._end(code)

    async def _tell_itself(self, why: str, lobby_code: str) -> None:
        """Beside the line's own messages it was found that its player has left the
        table: it sends itself the message that closes it. A beat and a registration do
        not close it from where they run, as closing waits for both to end."""
        event = {
            "type": why,
            "player_id": self.scope["user"].id,
            "lobby_code": lobby_code,
        }
        await self.channel_layer.send(self.channel_name, event)

    @database_sync_to_async
    def _is_seated(self, code: str, user_id: int) -> bool:
        from apps.core.models import LobbyMember

        return LobbyMember.objects.filter(lobby__code=code, user_id=user_id).exists()

    async def receive(self, text_data=None, bytes_data=None, **kwargs):
        """Any frame from a phone gets the one answer ``receive_json`` gives: it is not
        read, so one that is not JSON, or not text, is no error and closes nothing."""
        await self.receive_json(None)

    async def dispatch(self, message):
        if getattr(self, get_handler_name(message), None) is None:
            if getattr(settings, "ONUW_STRICT_SOCKET_EVENTS", False):
                raise ValueError(f"No handler for message type {message['type']}")
            logger.warning("Ignoring event with no handler: %s", message.get("type"))
            return
        if message["type"] == "websocket.receive":
            with frames.received(type(self).__name__):
                await super().dispatch(message)
            return
        await super().dispatch(message)


class LobbyConsumer(TolerantJsonWebsocketConsumer):
    """WebSocket consumer for lobby real-time updates. A phone that says in the address
    it is still waiting for the deal (``at=waiting``) is told of a game that already
    runs as its socket opens (``_missed_game``)."""

    # The lobby's ``rev`` for the next beat frame (None until read).
    _rev: int | None = None
    # Set before the row is written: a connection that ends meanwhile takes it out.
    _presence_counted = False
    # Read again once this socket is in the table's group: a seat lost before that was
    # told to a group it was not in yet.
    _seated = True

    async def connect(self):
        self.lobby_code = self.scope["url_route"]["kwargs"]["code"]
        self.lobby_group_name = f"lobby_{self.lobby_code}"

        # Authenticate
        user = self.scope.get("user")
        if user is None or user.is_anonymous:
            await self.close(code=4001)
            return

        # Check lobby exists and user is a member
        is_member = await self._check_lobby_membership(self.lobby_code, user.id)
        if not is_member:
            await self.close(code=NO_SEAT)
            return

        # Join lobby group
        if self.channel_layer is None:
            await self.close(code=4000)
            return
        await self.channel_layer.group_add(
            self.lobby_group_name,
            self.channel_name,
        )

        await self.accept()
        from apps.core import presence

        # Presence, for host handover only (never broadcast). Counted after
        # accept; a rejected connection is never counted.
        self._presence_counted = True
        news = await self._count_connection(True)
        if not self._seated:
            await self._end(NO_SEAT)
        # Before the first beat: its ``rev`` would send a phone that missed the
        # deal to read the lobby over HTTP.
        if news is not None:
            await self.game_started(news)

        # The first beat at once: the phone learns the pace (and the table's
        # ``rev``) from the start, so the first interval is watched too.
        await self._send_beat()
        self._heartbeat_task = asyncio.ensure_future(
            presence.heartbeat_loop(self._send_beat, self._beat_db)
        )

    def tidy_steps(self) -> list[TidyStep]:
        steps: list[TidyStep] = []
        if hasattr(self, "lobby_group_name") and self.channel_layer is not None:
            steps.append(partial(self._leave_group, self.lobby_group_name))
        steps.append(self._stop_heartbeat)
        if self._presence_counted:
            steps.append(partial(self._count_connection, False))
        return steps

    async def receive_json(self, content, **kwargs):
        """Reject client-sent messages — lobby actions go through HTTP API."""
        await self.send_json(
            {"type": "error", "detail": "Use the HTTP API for lobby actions."}
        )

    # Event handlers for channel layer messages

    async def player_joined(self, event):
        """Handle player joined event."""
        await self.send_json(
            # Who joined is in the lobby body the phone reads next (its id and
            # display name). The account's username is nobody else's to know.
            {"type": "player_joined"}
        )

    async def player_left(self, event):
        """Handle player left event."""
        await self.send_json({"type": "player_left"})

    async def lobby_update(self, event):
        """Handle generic lobby update."""
        await self.send_json(
            {
                "type": "lobby_update",
                # An older server instance, during a deploy, still builds this
                # body with usernames: they are taken out here too.
                "data": without_usernames(event["data"]),
            }
        )

    async def host_changed(self, event):
        """The host role passed on, or went back to the owner."""
        await self.send_json(
            {
                "type": "host_changed",
                "host_id": event["host_id"],
                "host_name": event["host_name"],
                "original_host_id": event["original_host_id"],
                "reason": event["reason"],
                # The table's ``rev`` (absent from an older instance's event).
                **({"rev": event["rev"]} if "rev" in event else {}),
            }
        )

    async def game_started(self, event):
        """Handle game started event — forward to all lobby WebSocket clients."""
        await self.send_json(
            {
                "type": "game_started",
                "game_id": event["game_id"],
            }
        )

    @database_sync_to_async
    def _count_connection(self, opened: bool) -> dict[str, Any] | None:
        """Count this socket for host handover. Never fatal to the connection. As it
        opens, returns the running game its phone missed (``_missed_game``)."""
        import logging

        from apps.core import host

        try:
            if opened:
                host.register_lobby_connection(
                    self.lobby_code, self.scope["user"].id, self.channel_name
                )
                self._rev, status, self._seated = self._read_table()
                return self._missed_game(status) if self._seated else None
            else:
                host.unregister_lobby_connection(
                    self.lobby_code, self.scope["user"].id, self.channel_name
                )
        except Exception:
            logging.getLogger(__name__).exception(
                "Host handover bookkeeping failed for lobby %s", self.lobby_code
            )
        return None

    def _missed_game(self, status: str | None) -> dict[str, Any] | None:
        """The game now running at this table, when the phone says it still waits for
        the deal (``at=waiting``) and its player is in that game. The socket is in the
        table's group already, so a deal after this look is heard there."""
        from apps.core.games import hooks_for
        from apps.core.models import Lobby

        if status != Lobby.Status.IN_GAME or self._at() != "waiting":
            return None
        lobby = Lobby.objects.get(code=self.lobby_code)
        # Asked again: play again since ``status`` was read leaves the ended game the newest.
        if lobby.status != Lobby.Status.IN_GAME:
            return None
        return hooks_for(lobby).member_game(lobby, self.scope["user"].id)

    async def _send_beat(self):
        """The beat frame (``presence.beat_frame``) with the lobby's ``rev`` as
        the last beat read it: the same for every socket of the table. On time,
        whatever the database is doing."""
        from apps.core import presence

        token = None if self._rev is None else {"rev": self._rev}
        await self.send_json(presence.beat_frame(token))

    async def _beat_db(self):
        """One heartbeat's database work, beside its frame. Not thread-sensitive:
        a pool thread does it and releases its connection (nothing stays open
        between beats)."""
        has_left = await database_sync_to_async(
            self._beat_work, thread_sensitive=False
        )()
        if has_left:
            await self._tell_itself("player.left_table", self.lobby_code)

    def _beat_work(self) -> bool:
        """This socket's row refreshed and the lobby's ``rev`` read, in one
        statement (``presence.lobby_beat``), and the lobby's unsent timers sent; a row
        that is gone is registered again. True when it is gone because its player left
        the running game. Never fatal; the connection is closed at the end."""
        import logging

        from apps.core import host, presence, timers
        from apps.core.models import Lobby

        try:
            beat = presence.lobby_beat(self.channel_name)
            if beat is not None:
                lobby_id, self._rev = beat
                presence.ensure_check_timer("lobby", lobby_id, self.scope["user"].id)
                # One who is gone has no beat: whoever sits here sends their timers.
                timers.sweep(host.timer_prefixes(lobby_id))
            else:
                host.register_lobby_connection(
                    self.lobby_code, self.scope["user"].id, self.channel_name
                )
                self._rev, status, is_seated = self._read_table()
                return status == Lobby.Status.IN_GAME and not is_seated
        except Exception:
            logging.getLogger(__name__).exception(
                "Lobby presence heartbeat failed for %s", self.lobby_code
            )
        finally:
            timers.release_connections()
        return False

    def _read_table(self) -> tuple[int | None, str | None, bool]:
        """The table's ``rev`` and status, and whether this user sits there."""
        from apps.core.models import Lobby, LobbyMember

        seat = LobbyMember.objects.filter(
            lobby=OuterRef("pk"), user_id=self.scope["user"].id
        )
        table = Lobby.objects.filter(code=self.lobby_code).annotate(seated=Exists(seat))
        return table.values_list("rev", "status", "seated").first() or (
            None,
            None,
            False,
        )

    @database_sync_to_async
    def _check_lobby_membership(self, code, user_id):
        """Check if lobby exists and user is a member."""
        from apps.core.models import LobbyMember

        return LobbyMember.objects.filter(lobby__code=code, user_id=user_id).exists()
