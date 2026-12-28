"""ONUW game WebSocket consumer."""

import asyncio
import logging
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from functools import partial
from typing import TYPE_CHECKING, Any

from django.conf import settings
from django.core.exceptions import ValidationError

from channels.db import database_sync_to_async

from apps.core import timers
from apps.core.consumers import TidyStep, TolerantJsonWebsocketConsumer
from apps.core.middleware import query_values

from . import groups, presence, socket_actions

if TYPE_CHECKING:
    from .me import MyRead

logger = logging.getLogger(__name__)


# Channels normally runs every socket's thread-sensitive database calls in
# one thread. A reconnect burst can then block unrelated tables and even
# dispatch of private replies. Keep each game's presence changes in order,
# including cleanup queued while registration is still finishing on cancel.
_PRESENCE_WORKERS = tuple(
    ThreadPoolExecutor(max_workers=1, thread_name_prefix=f"presence-{i}")
    for i in range(4)
)


async def _presence_job[T](game_id: object, work: Callable[[], T]) -> T:
    def run() -> T:
        try:
            return work()
        finally:
            timers.release_connections()

    worker = _PRESENCE_WORKERS[hash(str(game_id)) % len(_PRESENCE_WORKERS)]
    return await database_sync_to_async(run, thread_sensitive=False, executor=worker)()


def _host_presence(game_id, user_id, connected: bool) -> None:
    """Tell host handover about a game socket opening / closing (never fatal)."""
    from . import services

    try:
        services.report_game_presence(game_id, user_id, connected)
    except Exception:
        logger.exception("Host handover check failed for game %s", game_id)


class GameConsumer(TolerantJsonWebsocketConsumer):
    """
    WebSocket consumer for an ONUW game session.

    Each connected player joins two channel groups:
    - game_{game_id}: broadcast channel for all players (every table event:
      counts, windows, phases, the reveal, the results, presence, host, play again)
    - game_{game_id}_player_{user_id}: this player's own channel: their own view
      as each stage opens (``own_view``), and nothing else

    A phone may say in the address which stage it holds (``at``): when the table is
    at a later one, its own view is the first thing this socket sends it
    (``_view_at_opening``), and at the end the results right after it.

    An event type with no handler here (one an older deployment still sends while
    a new one goes live) is dropped by ``TolerantJsonWebsocketConsumer``.
    """

    # The table's token for the next beat frame (``beat.py``), and whether the
    # game is at its results (then no beat elects or repairs).
    _beat_token = None
    _at_results = False
    # Set before the row is written: a connection that ends meanwhile takes it out.
    _presence_counted = False
    _action_token: str | None = None

    async def connect(self):
        self.game_id = self.scope["url_route"]["kwargs"]["game_id"]
        user = self.scope.get("user")

        # Validate user is a player in this game
        if user is None or user.is_anonymous:
            await self.close(code=4003)
            return

        is_player = await self._is_player(self.game_id, user.id)
        if not is_player:
            await self.close(code=4003)
            return

        self.user_id = user.id
        self.game_group = groups.game_group(self.game_id)
        self.player_group = groups.player_group(self.game_id, self.user_id)

        if self.channel_layer is None:
            await self.close(code=4000)
            return

        # Join both groups
        await self.channel_layer.group_add(self.game_group, self.channel_name)
        await self.channel_layer.group_add(self.player_group, self.channel_name)

        await self.accept()

        # Presence: count this socket (a player may have several open). After
        # accept, so the group already includes this client and it hears its
        # own "connected" event.
        self._presence_counted = True
        view, results = await _presence_job(self.game_id, self._register_presence)
        # Before the first beat: its token would send a phone that is behind to
        # read ``/me/`` over HTTP, which may hang on the line that just died.
        if view is not None:
            await self.own_view({"me": view})
        if results is not None:
            await self.game_results({"data": results})
        # The first beat at once: the phone learns the pace (and the table's
        # token) from the start, so the first interval is watched too.
        await self._send_beat()
        if settings.ONUW_SOCKET_ACTIONS and query_values(self.scope, "actions") == [
            "1"
        ]:
            self._action_token = self.scope.get("authenticated_token")
            if self._action_token:
                await self.send_json(socket_actions.CAPABILITY)
        self._heartbeat_task = asyncio.ensure_future(
            presence.heartbeat_loop(self._send_beat, self._beat_db)
        )

    def tidy_steps(self) -> list[TidyStep]:
        steps: list[TidyStep] = []
        if hasattr(self, "game_group") and self.channel_layer is not None:
            steps += [
                partial(self._leave_group, self.game_group),
                partial(self._leave_group, self.player_group),
            ]
        steps.append(self._stop_heartbeat)
        # Only a socket that was counted can be uncounted (a rejected connection
        # is tidied up too).
        if self._presence_counted:
            steps.append(
                partial(_presence_job, self.game_id, self._unregister_presence)
            )
        return steps

    async def receive(self, text_data=None, bytes_data=None, **kwargs):
        if self._action_token:
            reply = await socket_actions.reply(
                text_data, self.game_id, self._action_token
            )
            if reply is not None:
                # Private, even if the same player has another socket open.
                await self.send_json(reply)
                return
        await super().receive(text_data, bytes_data, **kwargs)

    async def receive_json(self, content, **kwargs):
        """Unnegotiated or unsupported messages keep the original answer."""
        await self.send_json(
            {"type": "error", "detail": "Use the HTTP API for game actions."}
        )

    # ── Event handlers ──────────────────────────────────────────────────────

    async def night_window(self, event):
        """Broadcast: a night window opened. The same event for every phone; its
        prompt came just before, in its own view (``own_view``)."""
        await self.send_json(
            {
                "type": "night_window",
                "window": event["window"],
                "deadline": event.get("deadline"),
            }
        )

    async def phase_change(self, event):
        """Broadcast: the game phase has changed."""
        await self.send_json(
            {
                "type": "phase_change",
                "phase": event["phase"],
                "deadline": event.get("deadline"),
            }
        )

    async def progress(self, event):
        """Broadcast: how many players have locked in / are ready, and who is still
        pending and who left (absent from an event a previous build sent)."""
        message = {
            "type": "progress",
            "stage": event["stage"],
            "done": event["done"],
            "needed": event["needed"],
        }
        for key in ("pending", "gone"):
            if key in event:
                message[key] = event[key]
        await self.send_json(message)

    async def vote_reveal(self, event):
        """Broadcast: all votes revealed simultaneously."""
        await self.send_json(
            {
                "type": "vote_reveal",
                "votes": event["votes"],
            }
        )

    async def player_presence(self, event):
        """Broadcast: a player's connection changed (public information)."""
        await self.send_json(
            {
                "type": "player_presence",
                "player_id": event["player_id"],
                "connected": event["connected"],
            }
        )

    async def knock(self, event):
        """Broadcast: who is knocked on, the last one missing (``knock.py``)."""
        await self.send_json({"type": "knock", "player_id": event["player_id"]})

    async def host_changed(self, event):
        """Broadcast: the host role passed on, or went back to the owner."""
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

    async def play_again(self, event):
        """Broadcast: the host reopened the lobby for another game."""
        await self.send_json(
            {
                "type": "play_again",
                "lobby_code": event["lobby_code"],
            }
        )

    async def again_mark(self, event):
        """Broadcast: at the end board, a player's "Play again" mark was set or
        cleared (``apps.core.again``)."""
        await self.send_json(
            {
                "type": "again_mark",
                "player_id": event["player_id"],
                "again": event["again"],
            }
        )

    async def player_left(self, event):
        """Broadcast: at the end board (the newest game is over), a player left
        the table."""
        await self.send_json({"type": "player_left", "player_id": event["player_id"]})

    async def own_view(self, event):
        """Private: this player's own view as a stage opens (``own_view``), sent to
        the player's own group. Forwarded only when it is this socket's player's
        own (its ``player_id``): a view addressed anywhere else reaches nobody."""
        view = event.get("me")
        if not isinstance(view, dict) or view.get("player_id") != self.user_id:
            logger.error("An own view reached a socket it is not for: dropped")
            return
        await self.send_json({"type": "me", "me": view})

    async def game_results(self, event):
        """Broadcast: game results after vote resolution."""
        await self.send_json(
            {
                "type": "game_results",
                "data": event["data"],
            }
        )

    # ── Helpers ─────────────────────────────────────────────────────────────

    def _register_presence(self) -> tuple[dict[str, Any] | None, dict[str, Any] | None]:
        """Count this socket. Returns what a phone behind the table is sent first: the
        player's own view (``_view_at_opening``) and, at the end, the results."""
        from . import beat, game_presence

        # The token is read first: a read that fails leaves nothing counted.
        self._beat_token = beat.token(self.game_id)
        if game_presence.register_connection(
            self.game_id, self.user_id, self.channel_name
        ):
            _host_presence(self.game_id, self.user_id, True)
        read = self._view_at_opening()
        if read is None:
            return None, None
        return read.body, self._results_at_opening(read)

    def _view_at_opening(self) -> MyRead | None:
        """The body of ``GET /me/`` when the table is at a later stage than the one
        the phone says it holds (``at``), else None, with no query. Never fatal: the
        phone then reads, as one that says nothing does.

        The socket is in its groups already, so a stage that opens after the token was
        read is heard there; the view is read later still, so it is of the token's
        stage or a newer one, and a phone keeps the latest stage it was given."""
        from . import me, own_view, protocol

        token = self._beat_token
        # The HTTP door refuses an account that was switched off; this one is asked.
        if token is None or not self.scope["user"].is_active:
            return None
        try:
            # Inside the try: the row may hold a stage this build does not know.
            if not protocol.is_later(token["phase"], token["window"], than=self._at()):
                return None
            read = me.read(self.game_id, self.scope["user"])
            return read._replace(body=own_view.as_http(read.body))
        except me.NoSuchGameError, me.NotAPlayerError:
            return None
        except Exception:
            logger.exception("No own view as a socket of game %s opened", self.game_id)
            return None

    def _results_at_opening(self, read: MyRead) -> dict[str, Any] | None:
        """``game_results``'s data when the view just read is of the results, from the
        very rows it shows, if this player may read them over HTTP (``results.refusal``);
        else None, with no query. Never fatal: the phone then reads them itself."""
        from . import own_view, results

        try:
            if results.refusal(self.scope["user"], read.game, read.player_roles):
                return None
            return own_view.as_http(results.results_news(read.game, read.player_roles))
        except Exception:
            logger.exception("No results as a socket of game %s opened", self.game_id)
            return None

    def _unregister_presence(self):
        from . import game_presence

        if game_presence.unregister_connection(
            self.game_id, self.user_id, self.channel_name
        ):
            _host_presence(self.game_id, self.user_id, False)

    async def _send_beat(self):
        """The beat frame (``presence.beat_frame``): the table's token as the
        last turn of work read it (``beat.py``), the same for every socket of
        the game. On time, whatever the database is doing."""
        await self.send_json(presence.beat_frame(self._beat_token))

    async def _beat_db(self):
        """One heartbeat's database work, beside its frame: this socket's row,
        the token for the next frame and, from the game's oldest fresh socket,
        the game's lazy repair (``repair.py``: a lost timer or practice move must
        not wait for a phone to read)."""
        # Not thread-sensitive: a pool thread does the beat and releases its
        # database connection, so nothing stays open between beats and the beats
        # never queue behind (or close the connection of) other consumers' work.
        came_back = await database_sync_to_async(
            self._beat_work, thread_sensitive=False
        )()
        if came_back:
            await database_sync_to_async(_host_presence)(
                self.game_id, self.user_id, True
            )

    def _beat_work(self) -> bool:
        """The presence first (it drives grace periods and host handover), then
        the repair, which may fail or wait on a lock without touching it; one
        connection, closed at the end whatever happened. True when the row was
        gone and the socket came back."""
        from . import beat, game_presence, repair
        from .models import Phase

        try:
            found = beat.refresh(self.channel_name, elect=not self._at_results)
            came_back = False
            if found.found:
                presence.ensure_check_timer("game", self.game_id, self.user_id)
                token = found.token
            else:
                came_back = game_presence.register_connection(
                    self.game_id, self.user_id, self.channel_name
                )
                token = beat.token(self.game_id)
            if token is not None:
                self._beat_token = token
                self._at_results = token["phase"] == Phase.RESULTS
            if found.oldest and not self._at_results:
                repair.repair_on_beat(self.game_id)
            return came_back
        finally:
            timers.release_connections()

    @database_sync_to_async
    def _is_player(self, game_id, user_id):
        from .models import PlayerRole

        try:
            return PlayerRole.objects.filter(game_id=game_id, user_id=user_id).exists()
        except ValidationError:  # no id a game can have: an unknown game
            return False
