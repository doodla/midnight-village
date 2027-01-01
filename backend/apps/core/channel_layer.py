"""The live server's channel layer: a commit's socket messages in two Redis round trips,
a quiet connection that stays open (``create_pool``), and a short wait for a Redis that
does not answer (``Patience``).

``channels_redis`` sends one group message in four round trips, one after another
(drop expired members, read the members, drop expired messages, push), and a commit
that tells the table three things paid twelve before its answer left.
``group_send_many`` sends a list of ``(group, message)`` as one: one pipeline reads
every group's members, one script pushes every message to every member channel
(per Redis shard; the live server has one).

Order is kept for every socket: a channel's messages are read lowest score first,
and every message this process sends gets a score above the last one it gave (within
a batch in the order given, and from one batch to the next), also when one
socket is in two of the groups (a game socket hears its game and its player). The
data in Redis is exactly what ``group_send`` writes (same keys, members, expiry and
capacity rule), so an instance running the previous build receives these messages
as its own and its sends interleave as before.

Built on ``channels_redis.core.RedisChannelLayer`` 4.x internals (``_group_key``,
``_map_channel_keys_to_connection``, ``connection``, ``brpop_timeout``,
``create_pool``); ``tests/core/test_channel_layer.py``
runs it against a real Redis.
"""

from __future__ import annotations

import asyncio
import collections
import contextlib
import contextvars
import logging
import threading
import time
from collections.abc import AsyncGenerator, Callable
from typing import Any

from django.http import HttpRequest, HttpResponse

from channels_redis.core import RedisChannelLayer
from channels_redis.utils import create_pool

logger = logging.getLogger(__name__)

# Between two messages of one batch: far above a score's resolution (a double near
# 1.8e9 resolves 2.4e-7 s), far below the time between two commits.
SCORE_STEP = 1e-5

# How much longer a read waits for Redis than the listener asks Redis to wait
# (``brpop_timeout``): room for a late answer. The listener's limit (8 s) only: a tap's
# sends and a socket's leaving have their own (``Patience``).
READ_MARGIN_SECONDS = 3

# How long a send, or a socket leaving a group, waits for Redis from start to finish,
# connecting included. Network limits, not game timers. A batch on a new connection
# takes up to seven round trips (TCP, TLS, sign-in, the two of the batch), so 4 s lets
# it through at half a second each, or after two lost connection attempts (TCP tries
# again after 1 s, then 2 s).
ANSWER_SECONDS = 4.0
# The same, just after Redis has let one such wait run out: enough for a new connection
# at 140 ms a round trip.
SILENT_ANSWER_SECONDS = 1.0
# How long "just after" lasts, unless Redis answers sooner: as long as the app gives a
# request, so a tap tried again when the app has given up is not held the long wait.
SILENCE_SECONDS = 10.0
# What all the waits that run out may take from one HTTP request, however many sends it
# makes (a tap that opens a stage also plays the practice players, and each sends): under
# the 10 s the app gives it, with room for the tap's own work. A send may use half of
# what is left, so the first four wait as above and every later one is still tried.
REQUEST_SECONDS = 8.0
# The same for tidying up after a connection that was cancelled, which is how a server
# told to stop ends each one: it stops only once one of them has finished.
CANCELLED_SECONDS = 2.0

# The highest score this process has given: every new one is at least a step above
# it, so two batches keep their order however close together they go out and even
# if the instance clock steps back.
_last_score = 0.0
_scores_lock = threading.Lock()


def _next_scores(count: int, now: float) -> list[float]:
    global _last_score
    with _scores_lock:
        scores = []
        for _ in range(count):
            _last_score = max(now, _last_score + SCORE_STEP)
            scores.append(_last_score)
        return scores


PUSH_LUA = """
local n = #KEYS
local cutoff = ARGV[3 * n + 1]
local expiry = ARGV[3 * n + 2]
local over_capacity = 0
for i = 1, n do
    redis.call('ZREMRANGEBYSCORE', KEYS[i], 0, cutoff)
    if redis.call('ZCOUNT', KEYS[i], '-inf', '+inf') < tonumber(ARGV[n + i]) then
        redis.call('ZADD', KEYS[i], ARGV[2 * n + i], ARGV[i])
        redis.call('EXPIRE', KEYS[i], expiry)
    else
        over_capacity = over_capacity + 1
    end
end
return over_capacity
"""


class _Allowance:
    def __init__(self, seconds: float) -> None:
        self.left = seconds


# Shared by reference: a send runs in another thread, on a copy of the tap's context.
_allowance: contextvars.ContextVar[_Allowance | None] = contextvars.ContextVar(
    "redis_allowance", default=None
)


def hurry() -> None:
    """From here on this task, and what it starts, waits ``CANCELLED_SECONDS`` in all."""
    _allowance.set(_Allowance(CANCELLED_SECONDS))


class RequestAllowanceMiddleware:
    """Gives each HTTP request its ``REQUEST_SECONDS``. Work outside one (a socket that
    was not cancelled, a timer in this process) has none: there each wait has its own
    limit only."""

    def __init__(self, get_response: Callable[[HttpRequest], HttpResponse]) -> None:
        self.get_response = get_response

    def __call__(self, request: HttpRequest) -> HttpResponse:
        token = _allowance.set(_Allowance(REQUEST_SECONDS))
        try:
            return self.get_response(request)
        finally:
            _allowance.reset(token)


class Patience:
    """How long work waits for Redis: ``ANSWER_SECONDS``, and once that has run out,
    ``SILENT_ANSWER_SECONDS`` until Redis answers or ``SILENCE_SECONDS`` have passed;
    where there is an allowance (an HTTP request, a cancelled connection), never more
    than half of what is left of it.

    Shared by everything this process sends, since they wait in line: a tap's batches
    one after another, and every socket's presence on the one database thread. Each is
    still tried, so the first message after Redis is back goes out."""

    def __init__(self) -> None:
        self._silent_until = 0.0

    @contextlib.asynccontextmanager
    async def answer(self) -> AsyncGenerator[None]:
        silent = time.monotonic() < self._silent_until
        limit = SILENT_ANSWER_SECONDS if silent else ANSWER_SECONDS
        allowance = _allowance.get()
        if allowance is not None:
            limit = min(limit, allowance.left / 2)
        try:
            async with asyncio.timeout(limit):
                yield
        except TimeoutError:
            if allowance is not None:
                allowance.left -= limit
            # A shorter wait says too little about Redis to shorten everyone's.
            if limit >= ANSWER_SECONDS:
                self._silent_until = time.monotonic() + SILENCE_SECONDS
            raise TimeoutError(f"Redis did not answer within {limit:.3g} s") from None
        self._silent_until = 0.0


# A second script (with its keys and arguments) to go along with these messages, or None.
Rider = Callable[
    [list[tuple[str, dict[str, Any]]], str], tuple[str, list[str], list[Any]] | None
]


class BatchingRedisChannelLayer(RedisChannelLayer):
    # Asked with every batch and the layer's prefix: its script goes in the SAME round
    # trip as the reading of who listens, so also when nobody does. An error of its own
    # never reaches the messages (``apps.observe.diary``, set by that app as it starts).
    rider: Rider | None = None
    _ride_told = False

    def __init__(self, *args: Any, **kwargs: Any) -> None:
        super().__init__(*args, **kwargs)
        self._patience = Patience()

    def create_pool(self, index: int) -> Any:
        """Connections whose read timeout outlasts the listener's wait.

        A listener with nothing to hear waits ``brpop_timeout`` for Redis to say so. A
        read that gives up first ends a healthy, quiet connection by an error. Worked
        out from the wait, so the order holds if either changes; finite, so a Redis
        that stops answering is still noticed."""
        read_timeout = self.brpop_timeout + READ_MARGIN_SECONDS
        return create_pool({**self.hosts[index], "socket_timeout": read_timeout})

    async def join_game(self, table: str, private: str, channel: str) -> None:
        """Subscribe to both groups before accept, in one trip on a single shard."""
        self.require_valid_channel_name(channel)
        groups = (table, private)
        for group in groups:
            self.require_valid_group_name(group)
        shard = self.consistent_hash(table)
        async with self._patience.answer():
            if self.consistent_hash(private) != shard:
                for group in groups:
                    await self.group_add(group, channel)
                return
            pipe = self.connection(shard).pipeline(transaction=False)
            for group in groups:
                key = self._group_key(group)
                pipe.zadd(key, {channel: time.time()})
                pipe.expire(key, self.group_expiry)
            await pipe.execute()

    async def group_discard(self, group: str, channel: str) -> None:
        async with self._patience.answer():
            await super().group_discard(group, channel)

    async def group_send_many(self, messages: list[tuple[str, dict[str, Any]]]) -> None:
        """Send every ``(group, message)``, in order, in one round trip per step."""
        if messages:
            async with self._patience.answer():
                await self._send_batch(messages)

    async def _send_batch(self, messages: list[tuple[str, dict[str, Any]]]) -> None:
        groups = list(dict.fromkeys(group for group, _ in messages))
        for group in groups:
            self.require_valid_group_name(group)  # raises TypeError when not
        members = await self._members(groups, self._ride(messages))

        now = time.time()
        scores = _next_scores(len(messages), now)
        # Per shard: (channel key, serialised message, capacity, score), in order.
        pushes: dict[int, list[tuple[Any, Any, int, float]]] = collections.defaultdict(
            list
        )
        for (group, message), score in zip(messages, scores, strict=True):
            to_shard, key_message, key_capacity = self._map_channel_keys_to_connection(
                members[group], message
            )
            for shard, keys in to_shard.items():
                for key in keys:
                    pushes[shard].append(
                        (key, key_message[key], key_capacity[key], score)
                    )
        cutoff = int(now) - int(self.expiry)
        await asyncio.gather(
            *(self._push(shard, batch, cutoff) for shard, batch in pushes.items())
        )

    def _ride(
        self, messages: list[tuple[str, dict[str, Any]]]
    ) -> tuple[str, list[str], list[Any]] | None:
        rider = type(self).rider
        if rider is None:
            return None
        try:
            return rider(messages, self.prefix)
        except Exception:
            self._tell_once("Nothing rides with these messages", exc_info=True)
            return None

    def _tell_once(self, what: str, *args: Any, **kwargs: Any) -> None:
        """A rider that fails does so with every batch: one line in the logs."""
        if not self._ride_told:
            self._ride_told = True
            logger.warning(what, *args, **kwargs)

    async def _members(
        self, groups: list[str], rides: tuple[str, list[str], list[Any]] | None
    ) -> dict[str, list[str]]:
        """Every group's channels (expired members dropped first), one pipeline per
        shard holding groups."""
        by_shard: dict[int, list[str]] = collections.defaultdict(list)
        for group in groups:
            by_shard[self.consistent_hash(group)].append(group)
        expired = int(time.time()) - self.group_expiry
        members: dict[str, list[str]] = {}

        async def read(shard: int, names: list[str]) -> None:
            pipe = self.connection(shard).pipeline(transaction=False)
            for name in names:
                key = self._group_key(name)
                pipe.zremrangebyscore(key, min=0, max=expired)
                pipe.zrange(key, 0, -1)
            if rides is None or shard:
                replies = await pipe.execute()
            else:
                script, its_keys, its_args = rides
                pipe.eval(script, len(its_keys), *its_keys, *its_args)
                *replies, rode = await pipe.execute(raise_on_error=False)
                for reply in replies:
                    if isinstance(reply, Exception):
                        raise reply
                if isinstance(rode, Exception):
                    self._tell_once("What rode with the messages failed: %s", rode)
            for index, name in enumerate(names):
                members[name] = [c.decode("utf8") for c in replies[2 * index + 1]]

        await asyncio.gather(*(read(shard, names) for shard, names in by_shard.items()))
        return members

    async def _push(
        self, shard: int, batch: list[tuple[Any, Any, int, float]], cutoff: int
    ) -> None:
        keys = [key for key, _, _, _ in batch]
        args = [
            *(message for _, message, _, _ in batch),
            *(capacity for _, _, capacity, _ in batch),
            *(score for _, _, _, score in batch),
            cutoff,
            self.expiry,
        ]
        over = await self.connection(shard).eval(PUSH_LUA, len(keys), *keys, *args)
        if over:
            logger.info("%s of %s messages over capacity", over, len(batch))
