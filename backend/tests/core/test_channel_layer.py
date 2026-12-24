"""The live server's channel layer sends a commit's messages at once, in order, keeps a
quiet connection open and waits briefly for a Redis that does not answer
(``apps/core/channel_layer.py``), against a real Redis.

Redis: ``REDIS_TEST_URL`` (GitHub's backend job runs one), else a ``redis-server``
started here on a free port, else these tests are skipped.
"""

from __future__ import annotations

import asyncio
import contextlib
import importlib
import os
import shutil
import socket
import subprocess
import sys
import time
import uuid
from collections.abc import AsyncGenerator, Awaitable, Callable, Coroutine, Iterator
from typing import Any
from unittest.mock import patch

from django.http import HttpRequest, HttpResponse
from django.test import override_settings

import pytest
from asgiref.sync import async_to_sync
from channels.layers import channel_layers
from channels.testing import WebsocketCommunicator
from channels_redis.core import RedisChannelLayer
from redis.asyncio.client import Pipeline, Redis
from redis.exceptions import TimeoutError as RedisTimeoutError

from apps.core import channel_layer
from apps.core.channel_layer import BatchingRedisChannelLayer
from apps.core.consumers import TolerantJsonWebsocketConsumer

pytestmark = pytest.mark.unit


def _free_port() -> int:
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        return probe.getsockname()[1]


@pytest.fixture(scope="module")
def redis_url(tmp_path_factory: pytest.TempPathFactory) -> Iterator[str]:
    given = os.environ.get("REDIS_TEST_URL")
    if given:
        yield given
        return
    binary = shutil.which("redis-server")
    if binary is None:
        if os.environ.get("CI"):
            pytest.fail("no Redis on CI: REDIS_TEST_URL is not set")
        pytest.skip("no Redis: set REDIS_TEST_URL or install redis-server")
    port = _free_port()
    folder = tmp_path_factory.mktemp("redis")
    server = subprocess.Popen(  # noqa: S603  (a fixed local binary)
        [binary, "--port", str(port), "--save", "", "--dir", str(folder)],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    try:
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            with socket.socket() as probe:
                if probe.connect_ex(("127.0.0.1", port)) == 0:
                    break
            time.sleep(0.05)
        yield f"redis://127.0.0.1:{port}/0"
    finally:
        server.terminate()
        server.wait(timeout=10)


def _layers(url: str) -> tuple[BatchingRedisChannelLayer, RedisChannelLayer]:
    """The new layer and the previous build's (stock) one, on the same keys."""
    prefix = f"test{uuid.uuid4().hex[:8]}"
    return (
        BatchingRedisChannelLayer(hosts=[url], prefix=prefix),
        RedisChannelLayer(hosts=[url], prefix=prefix),
    )


async def _received(layer: RedisChannelLayer, channel: str, count: int) -> list[str]:
    got = []
    for _ in range(count):
        message = await asyncio.wait_for(layer.receive(channel), timeout=5)
        got.append(message["text"])
    return got


async def _closed(*layers: RedisChannelLayer) -> None:
    await layers[0].flush()
    for layer in layers:
        await layer.close_pools()


def test_every_socket_hears_a_batch_in_order_even_one_in_two_groups(redis_url):
    async def run() -> dict[str, list[str]]:
        new, old = _layers(redis_url)
        try:
            # Three phones on the game; Ana's socket also hears her own group.
            for channel in ("ana", "ben", "cleo"):
                await new.group_add("game_1", channel)
            await new.group_add("player_ana", "ana")
            await new.group_send_many(
                [
                    ("game_1", {"type": "t", "text": "progress"}),
                    ("player_ana", {"type": "t", "text": "yours"}),
                    ("game_1", {"type": "t", "text": "phase"}),
                    ("game_1", {"type": "t", "text": "count"}),
                ]
            )
            # Read by the previous build's layer: the same data in Redis.
            return {
                "ana": await _received(old, "ana", 4),
                "ben": await _received(old, "ben", 3),
                "cleo": await _received(old, "cleo", 3),
            }
        finally:
            await _closed(new, old)

    heard = asyncio.run(run())

    assert heard["ana"] == ["progress", "yours", "phase", "count"]
    assert heard["ben"] == heard["cleo"] == ["progress", "phase", "count"]


def test_two_batches_keep_their_order_when_the_clock_stands_still_or_steps_back(
    redis_url,
):
    # The second batch of one commit can go out within the same clock tick as the
    # first, and an instance clock can be stepped back: order holds by design.
    clock = [time.time() + 1000]

    async def run() -> dict[str, list[str]]:
        new, old = _layers(redis_url)
        try:
            for channel in ("ana", "ben", "cleo"):
                await new.group_add("game_1", channel)
            with patch("apps.core.channel_layer.time.time", lambda: clock[0]):
                await new.group_send_many(
                    [
                        ("game_1", {"type": "t", "text": "progress"}),
                        ("game_1", {"type": "t", "text": "phase"}),
                    ]
                )
                # The same tick, then a clock stepped back a second.
                await new.group_send_many([("game_1", {"type": "t", "text": "count"})])
                clock[0] -= 1
                await new.group_send_many([("game_1", {"type": "t", "text": "late"})])
            return {c: await _received(old, c, 4) for c in ("ana", "ben", "cleo")}
        finally:
            await _closed(new, old)

    heard = asyncio.run(run())

    for channel in ("ana", "ben", "cleo"):
        assert heard[channel] == ["progress", "phase", "count", "late"]


def test_a_batch_costs_two_round_trips_whatever_it_sends(redis_url):
    trips: list[str] = []
    command = Redis.execute_command
    pipeline = Pipeline.execute

    async def counted_command(self: Any, *args: Any, **kwargs: Any) -> Any:
        trips.append(str(args[0]))
        return await command(self, *args, **kwargs)

    async def counted_pipeline(self: Any, *args: Any, **kwargs: Any) -> Any:
        trips.append("PIPELINE")
        return await pipeline(self, *args, **kwargs)

    messages = [
        ("game_1", {"type": "t", "text": "progress"}),
        ("game_1", {"type": "t", "text": "phase"}),
        ("lobby_ABCD", {"type": "t", "text": "table"}),
    ]

    async def run() -> tuple[int, int]:
        new, old = _layers(redis_url)
        try:
            for channel in ("ana", "ben", "cleo", "dev", "esme", "fin"):
                await new.group_add("game_1", channel)
                await new.group_add("lobby_ABCD", f"lobby-{channel}")
            with (
                patch.object(Redis, "execute_command", counted_command),
                patch.object(Pipeline, "execute", counted_pipeline),
            ):
                await new.group_send_many(messages)
                batched = len(trips)
                trips.clear()
                for group, message in messages:
                    await old.group_send(group, message)
                one_by_one = len(trips)
            return batched, one_by_one
        finally:
            await _closed(new, old)

    batched, one_by_one = asyncio.run(run())

    assert batched == 2
    assert one_by_one == 12


def test_a_full_channel_drops_the_message_as_the_stock_layer_does(redis_url):
    async def run() -> list[str]:
        prefix = f"test{uuid.uuid4().hex[:8]}"
        new = BatchingRedisChannelLayer(hosts=[redis_url], prefix=prefix, capacity=2)
        try:
            await new.group_add("game_1", "ana")
            await new.group_send_many(
                [("game_1", {"type": "t", "text": str(n)}) for n in range(3)]
            )
            got = await _received(new, "ana", 2)
            with pytest.raises(TimeoutError):
                await asyncio.wait_for(new.receive("ana"), timeout=0.3)
            return got
        finally:
            await _closed(new)

    assert asyncio.run(run()) == ["0", "1"]


def test_an_empty_batch_sends_nothing(redis_url):
    async def run() -> None:
        new, old = _layers(redis_url)
        try:
            await new.group_send_many([])
        finally:
            await _closed(new, old)

    asyncio.run(run())


DEPLOYED = ("vercel", "production")


def _deployed_layers(monkeypatch: pytest.MonkeyPatch, url: str) -> dict[str, Any]:
    """The channel layer of each settings module that uses Redis, as it is written there."""
    for name, value in {
        "SECRET_KEY": "not-a-real-secret",
        "DB_USER": "app",
        "DB_PASSWORD": "p",
        "DB_HOST": "db.example.com",
        "DATABASE_URL": "postgres://app:p@db.example.com:5432/mv",
        "REDIS_URL": url,
    }.items():
        monkeypatch.setenv(name, value)
    layers = {}
    for name in DEPLOYED:
        module = f"config.settings.{name}"
        monkeypatch.delitem(sys.modules, module, raising=False)
        layers[name] = importlib.import_module(module).CHANNEL_LAYERS["default"]
        monkeypatch.delitem(sys.modules, module)
    return layers


class _Phone(TolerantJsonWebsocketConsumer):
    async def connect(self) -> None:
        await self.channel_layer.group_add("quiet_table", self.channel_name)
        await self.accept()

    async def news(self, event: dict[str, Any]) -> None:
        await self.send_json({"type": "news", "text": event["text"]})


def test_a_connection_quiet_past_the_listeners_wait_still_hears_the_next_message(
    redis_url, monkeypatch
):
    async def quiet_then_told(name: str) -> dict[str, Any]:
        consumer = type("Phone", (_Phone,), {"channel_layer_alias": name})
        phone = WebsocketCommunicator(consumer.as_asgi(), "/ws/")
        layer = channel_layers[name]
        try:
            assert (await phone.connect())[0]
            await asyncio.sleep(layer.brpop_timeout + 1)
            await layer.group_send("quiet_table", {"type": "news", "text": name})
            frame = await phone.receive_json_from(timeout=5)
            await phone.disconnect()
            return frame
        finally:
            await layer.close_pools()

    async def run() -> list[Any]:
        # Side by side: one wait for both.
        return await asyncio.gather(
            *(quiet_then_told(name) for name in DEPLOYED), return_exceptions=True
        )

    layers = _deployed_layers(monkeypatch, redis_url)
    for name, layer in layers.items():
        layer["CONFIG"] = {**layer["CONFIG"], "prefix": f"{name}{uuid.uuid4().hex[:8]}"}
    with override_settings(CHANNEL_LAYERS=layers):
        got = asyncio.run(run())

    assert got == [{"type": "news", "text": name} for name in DEPLOYED]


@pytest.mark.parametrize("wait", [1, 5, 60])
@pytest.mark.parametrize("host", ["redis://h:1", {"address": "redis://h:1"}])
def test_the_read_timeout_is_finite_and_longer_than_the_wait_whatever_the_wait(
    wait, host
):
    class Layer(BatchingRedisChannelLayer):
        brpop_timeout = wait

    read_timeout = (
        Layer(hosts=[host]).create_pool(0).connection_kwargs.get("socket_timeout")
    )

    assert read_timeout is not None, "left to redis-py's own default"
    assert wait < read_timeout < wait + 5


def test_a_redis_that_stops_answering_is_noticed():
    async def run() -> None:
        async def silent(reader: asyncio.StreamReader, _writer: Any) -> None:
            await reader.read()

        class Layer(BatchingRedisChannelLayer):
            brpop_timeout = 0.1

        server = await asyncio.start_server(silent, "127.0.0.1", 0)
        port = server.sockets[0].getsockname()[1]
        layer = Layer(hosts=[{"address": f"redis://127.0.0.1:{port}", "protocol": 2}])
        with patch("apps.core.channel_layer.READ_MARGIN_SECONDS", 0.2):
            try:
                with pytest.raises(RedisTimeoutError):
                    await asyncio.wait_for(layer.receive("ana"), timeout=5)
            finally:
                await layer.close_pools()
                server.close()

    asyncio.run(run())


class _Line:
    """The line to Redis: slow by ``delay`` each way, or holding everything back while
    ``answers`` is not set (from the first request that contains ``stop_at``)."""

    def __init__(self, url: str) -> None:
        host, port = url.split("//")[1].split("/")[0].split("@")[-1].split(":")
        self.redis = (host, int(port))
        self.delay = 0.0
        self.stop_at: bytes | None = None
        self.answers = asyncio.Event()
        self.answers.set()

    async def _carry(
        self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter
    ) -> None:
        with contextlib.suppress(ConnectionError):
            while data := await reader.read(65536):
                if self.stop_at is not None and self.stop_at in data:
                    self.stop_at = None
                    self.answers.clear()
                await asyncio.sleep(self.delay)
                await self.answers.wait()
                writer.write(data)
                await writer.drain()
        writer.close()

    async def _connected(
        self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter
    ) -> None:
        from_redis, to_redis = await asyncio.open_connection(*self.redis)
        await asyncio.gather(
            self._carry(reader, to_redis), self._carry(from_redis, writer)
        )

    @contextlib.asynccontextmanager
    async def layers(
        self,
    ) -> AsyncGenerator[tuple[BatchingRedisChannelLayer, RedisChannelLayer]]:
        """The new layer at the end of this line, and a stock one beside Redis."""
        host, port = self.redis
        async with await asyncio.start_server(self._connected, "127.0.0.1", 0) as line:
            beside = RedisChannelLayer(
                hosts=[f"redis://{host}:{port}/0"], prefix=f"test{uuid.uuid4().hex[:8]}"
            )
            here = line.sockets[0].getsockname()[1]
            layer = BatchingRedisChannelLayer(
                hosts=[f"redis://127.0.0.1:{here}/0"], prefix=beside.prefix
            )
            try:
                yield layer, beside
            finally:
                self.answers.set()
                await _closed(beside, layer)


def _patience(
    monkeypatch: pytest.MonkeyPatch, *, long: float, short: float, silence: float
) -> None:
    monkeypatch.setattr(channel_layer, "ANSWER_SECONDS", long)
    monkeypatch.setattr(channel_layer, "SILENT_ANSWER_SECONDS", short)
    monkeypatch.setattr(channel_layer, "SILENCE_SECONDS", silence)


def _told(text: str) -> list[tuple[str, dict[str, Any]]]:
    return [("game_1", {"type": "t", "text": text})]


async def _gives_up_after(work: Awaitable[None]) -> float:
    began = time.monotonic()
    with pytest.raises(TimeoutError, match="Redis did not answer"):
        await work
    return time.monotonic() - began


def test_a_slow_connection_that_answers_still_carries_the_message(redis_url):
    async def run() -> tuple[float, list[str]]:
        line = _Line(redis_url)
        async with line.layers() as (layer, beside):
            await beside.group_add("game_1", "ana")
            line.delay = 0.2  # 0.4 s a round trip, on a new connection
            began = time.monotonic()
            await layer.group_send_many(_told("slow"))
            took = time.monotonic() - began
            return took, await _received(beside, "ana", 1)

    took, heard = asyncio.run(run())

    assert heard == ["slow"]
    assert took > channel_layer.SILENT_ANSWER_SECONDS, "not slow enough to prove it"


def test_a_silent_redis_is_waited_for_once_then_only_tried(redis_url, monkeypatch):
    _patience(monkeypatch, long=0.6, short=0.05, silence=60)

    async def run() -> list[float]:
        line = _Line(redis_url)
        async with line.layers() as (layer, _beside):
            await layer.group_add("game_1", "ana")
            line.answers.clear()
            return [
                await _gives_up_after(layer.group_discard("game_1", "ana")),
                await _gives_up_after(layer.group_discard("player_ana", "ana")),
                await _gives_up_after(layer.group_send_many(_told("a"))),
                await _gives_up_after(layer.group_send_many(_told("b"))),
            ]

    first, *later = asyncio.run(run())

    assert 0.6 <= first < 5, "the listener's limit, not a send's"
    assert max(later) < 0.6, f"a later one waited the long wait again: {later}"


@pytest.mark.parametrize("ending", ["cancelled", "the phone leaves"])
def test_a_cancelled_connection_waits_less_for_a_silent_redis(
    redis_url, monkeypatch, ending
):
    """Cancelled is how a server that stops ends each of its connections."""
    _patience(monkeypatch, long=1.5, short=1, silence=60)
    monkeypatch.setattr(channel_layer, "CANCELLED_SECONDS", 0.4)

    class Seat(_Phone):
        def tidy_steps(self) -> list[Any]:
            leave = self.channel_layer.group_discard
            return [
                lambda: leave("quiet_table", self.channel_name),
                lambda: leave("seat_ana", self.channel_name),
            ]

    async def run() -> float:
        line = _Line(redis_url)
        async with line.layers() as (layer, _beside):
            with patch("channels.consumer.get_channel_layer", return_value=layer):
                phone = WebsocketCommunicator(Seat.as_asgi(), "/ws/")
                assert (await phone.connect())[0]
            line.answers.clear()
            began = time.monotonic()
            if ending == "cancelled":
                phone.future.cancel()
                with pytest.raises(asyncio.CancelledError):
                    await phone.future
            else:
                await phone.disconnect(timeout=10)
            return time.monotonic() - began

    took = asyncio.run(run())

    if ending == "cancelled":
        assert 0.2 <= took < 1
    else:
        assert took >= 1.5, "a phone that leaves is tidied up with the usual patience"


def test_messages_keep_their_order_when_redis_stops_in_the_middle_of_one(
    redis_url, monkeypatch
):
    _patience(monkeypatch, long=0.3, short=2, silence=60)

    async def run() -> tuple[list[str], int]:
        line = _Line(redis_url)
        async with line.layers() as (layer, beside):
            await layer.group_add("game_1", "ana")
            line.stop_at = b"EVAL"  # the push is on its way, and given up on
            await _gives_up_after(layer.group_send_many(_told("first")))
            second = asyncio.ensure_future(layer.group_send_many(_told("second")))
            await asyncio.sleep(0.05)
            line.answers.set()
            await second
            await layer.group_send_many(_told("third"))
            in_use = layer.connection(0).connection_pool._in_use_connections
            return await _received(beside, "ana", 3), len(in_use)

    heard, in_use = asyncio.run(run())

    assert heard == ["first", "second", "third"]
    assert in_use == 0, "a send that was given up on kept its connection"


@pytest.mark.parametrize("ends", ["by an answer", "by itself"])
def test_a_silence_ends_and_a_slow_connection_is_waited_for_again(
    redis_url, monkeypatch, ends
):
    # A round trip of 0.4 s: over the short limit, and all of them within the long one.
    silence = 60 if ends == "by an answer" else 0.3
    _patience(monkeypatch, long=3, short=0.3, silence=silence)

    async def run() -> list[str]:
        line = _Line(redis_url)
        async with line.layers() as (layer, beside):
            await layer.group_add("game_1", "ana")
            line.answers.clear()
            await _gives_up_after(layer.group_send_many(_told("lost")))
            line.answers.set()
            if ends == "by an answer":
                await layer.group_send_many(_told("back"))
            else:
                await asyncio.sleep(silence)
            line.delay = 0.2
            await layer.group_send_many(_told("slow"))
            return await _received(beside, "ana", 1 + (ends == "by an answer"))

    assert asyncio.run(run())[-1] == "slow"


def test_short_waits_that_run_out_do_not_make_the_silence_longer(
    redis_url, monkeypatch
):
    _patience(monkeypatch, long=0.6, short=0.05, silence=0.3)

    async def run() -> list[float]:
        line = _Line(redis_url)
        async with line.layers() as (layer, _beside):
            line.answers.clear()
            return [
                await _gives_up_after(layer.group_send_many(_told("lost")))
                for _ in range(15)
            ]

    first, *later = asyncio.run(run())

    assert first >= 0.6
    assert max(later) >= 0.6, "steady traffic kept every wait short"


def _in_a_request(work: Callable[[], Coroutine[Any, Any, None]]) -> None:
    def view(_request: HttpRequest) -> HttpResponse:
        async_to_sync(work)()
        return HttpResponse()

    channel_layer.RequestAllowanceMiddleware(view)(HttpRequest())


def test_waits_that_are_answered_take_nothing_from_a_request(redis_url, monkeypatch):
    _patience(monkeypatch, long=2, short=1, silence=60)
    monkeypatch.setattr(channel_layer, "REQUEST_SECONDS", 2.0)
    heard: list[str] = []
    took: list[float] = []

    async def work() -> None:
        line = _Line(redis_url)
        async with line.layers() as (layer, beside):
            await beside.group_add("game_1", "ana")
            line.delay = 0.06  # about 0.24 s a send
            began = time.monotonic()
            for index in range(12):
                await layer.group_send_many(_told(str(index)))
            took.append(time.monotonic() - began)
            heard.extend(await _received(beside, "ana", 12))

    _in_a_request(work)

    assert heard == [str(index) for index in range(12)]
    assert took[0] > 2.0, "not slow enough to prove it"


def test_a_request_with_little_left_does_not_shorten_the_waits_of_others(monkeypatch):
    _patience(monkeypatch, long=0.6, short=0.05, silence=0.1)
    monkeypatch.setattr(channel_layer, "REQUEST_SECONDS", 1.2)
    patience = channel_layer.Patience()
    waits: list[float] = []

    async def unanswered() -> None:
        async with patience.answer():
            await asyncio.sleep(60)

    async def work() -> None:
        waits.append(await _gives_up_after(unanswered()))
        await asyncio.sleep(0.15)  # the silence is over
        waits.append(await _gives_up_after(unanswered()))

    _in_a_request(work)
    waits.append(asyncio.run(_gives_up_after(unanswered())))

    in_full, half_of_the_rest, outside = waits
    assert in_full >= 0.6
    assert 0.3 <= half_of_the_rest < 0.6
    assert outside >= 0.6


def test_no_tap_waits_for_a_silent_redis_as_long_as_the_app_waits_for_the_tap():
    # frontend/lib/core/api/authenticated_client.dart, `timeout`.
    app_waits = 10
    in_all = channel_layer.REQUEST_SECONDS
    first, later = channel_layer.ANSWER_SECONDS, channel_layer.SILENT_ANSWER_SECONDS

    assert in_all <= app_waits - 2, "no room left for the tap's own work"
    assert app_waits <= channel_layer.SILENCE_SECONDS
    # A stage's batch is tried three times (``effects.send_built_after_commit``), after
    # the count: those four have their whole waits.
    assert first <= in_all / 2
    assert later <= (in_all - first - 2 * later) / 2
