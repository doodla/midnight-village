"""A socket's two rhythms, at the live settings: a frame often enough that a phone soon
notices a dead line, the database work no oftener than a row needs to stay fresh."""

from __future__ import annotations

import asyncio
import json
from typing import Any

from django.test import override_settings

import pytest

from apps.core import presence
from apps.core.consumers import LobbyConsumer
from apps.onuw.consumers import GameConsumer
from tests.app_socket import first_backoff_seconds, silent_beats_before_it_drops
from tests.privacy.two_deals import live_setting

PACE = (
    "ONUW_PRESENCE_FRAME_SECONDS",
    "ONUW_PRESENCE_HEARTBEAT_SECONDS",
    "ONUW_PRESENCE_STALE_SECONDS",
)


@pytest.fixture(autouse=True)
def _as_deployed():
    with override_settings(**{name: live_setting(name) for name in PACE}):
        yield


async def one_minute(
    monkeypatch: pytest.MonkeyPatch, *, stuck: bool = False
) -> tuple[list[float], list[float]]:
    """When the loop sent a frame and when it started work, on a clock of its own."""
    clock = 0.0
    frames: list[float] = []
    works: list[float] = []
    release = asyncio.Event()
    real_sleep = asyncio.sleep

    async def sleep(seconds: float) -> None:
        nonlocal clock
        for _ in range(3):
            await real_sleep(0)
        clock += seconds
        if clock > 60:
            release.set()
            raise asyncio.CancelledError

    async def frame() -> None:
        frames.append(clock)

    async def work() -> None:
        works.append(clock)
        if stuck:
            await release.wait()

    monkeypatch.setattr(asyncio, "sleep", sleep)
    with pytest.raises(asyncio.CancelledError):
        await presence.heartbeat_loop(frame, work)
    return frames, works


async def test_a_minute_has_twelve_frames_and_four_turns_of_work(monkeypatch) -> None:
    frames, works = await one_minute(monkeypatch)
    assert frames == [5.0 * n for n in range(1, 13)]
    assert works == [15, 30, 45, 60]


async def test_stuck_work_holds_no_frame_and_none_piles_up(monkeypatch) -> None:
    frames, works = await one_minute(monkeypatch, stuck=True)
    assert len(frames) == 12
    assert works == [15]


def test_a_phone_tries_again_within_fourteen_seconds_of_its_line_dying() -> None:
    told = presence.beat_frame()["every"]
    assert told * silent_beats_before_it_drops() + first_backoff_seconds() <= 14


async def test_the_phone_is_told_the_pace_the_frames_really_have(monkeypatch) -> None:
    frames, _ = await one_minute(monkeypatch)
    assert frames[1] - frames[0] == presence.beat_frame()["every"]


def test_a_row_outlives_one_missed_turn_of_work() -> None:
    assert presence.stale_seconds() > 2 * presence.heartbeat_seconds()


@pytest.mark.parametrize("consumer_class", [LobbyConsumer, GameConsumer])
async def test_a_frame_asks_the_database_and_redis_nothing(consumer_class) -> None:
    """No ``django_db`` mark: a query would raise. No channel layer: a send would too."""
    consumer: Any = consumer_class()
    consumer.channel_layer = None
    sent: list[dict[str, Any]] = []

    async def base_send(message: dict[str, Any]) -> None:
        sent.append(json.loads(message["text"]))

    consumer.base_send = base_send
    await consumer._send_beat()
    assert [frame["type"] for frame in sent] == ["beat"]


@pytest.mark.parametrize("heartbeat", [0, 0.1, 3])
def test_frames_are_never_rarer_than_the_work(heartbeat: float) -> None:
    with override_settings(ONUW_PRESENCE_HEARTBEAT_SECONDS=heartbeat):
        assert presence.beat_frame()["every"] == heartbeat


def _turn_of_work(consumer_class: Any, reads: Any) -> tuple[Any, list[dict[str, Any]]]:
    """A socket whose turn of work reads ``reads``, and what it sends."""
    consumer: Any = consumer_class()
    sent: list[dict[str, Any]] = []
    held = "_rev" if consumer_class is LobbyConsumer else "_beat_token"

    async def base_send(message: dict[str, Any]) -> None:
        sent.append(json.loads(message["text"]))

    consumer.base_send = base_send
    consumer._beat_work = lambda: setattr(consumer, held, reads)
    return consumer, sent


@pytest.mark.parametrize(
    ("consumer_class", "first", "second"),
    [
        (LobbyConsumer, 7, 8),
        (
            GameConsumer,
            {"phase": "night", "window": 1, "moved_on": False},
            {"phase": "night", "window": 2, "moved_on": False},
        ),
    ],
)
async def test_work_that_finds_the_table_moved_tells_the_phone_at_once(
    consumer_class, first, second
) -> None:
    """One frame when what the work read is new, not at the next frame's turn; none when
    it is what the phone was told already, and none on a socket that is closing."""
    consumer, sent = _turn_of_work(consumer_class, first)
    await consumer._beat_db()
    told = {"rev": first} if consumer_class is LobbyConsumer else first
    assert sent == [presence.beat_frame(told)]
    await consumer._beat_db()
    assert len(sent) == 1

    closing, sent = _turn_of_work(consumer_class, second)
    closing._tidying = asyncio.get_running_loop().create_future()
    await closing._beat_db()
    assert sent == []
