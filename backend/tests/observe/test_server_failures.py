"""The server counts its own failures: once each, in closed words, changing nothing."""

from __future__ import annotations

import asyncio
import importlib.util
import json
import threading
import time
from datetime import timedelta
from pathlib import Path
from typing import Any
from unittest.mock import patch

from django.db import InterfaceError, OperationalError, connections
from django.test import Client
from django.test.client import AsyncClient
from django.utils import timezone

import psycopg
import pytest
from channels.db import database_sync_to_async
from channels.testing import WebsocketCommunicator

from apps.core import failures, queue_worker, timers
from apps.core.consumers import TolerantJsonWebsocketConsumer
from apps.observe import counts, report
from apps.observe.models import ServerCount
from apps.observe.vocabulary import SERVER_COUNTS
from apps.onuw import socket_actions

SCRIPT = Path(__file__).resolve().parents[3] / "tool" / "field_report.py"
ONLINE = "/api/stats/online/"


def _counted() -> dict[str, int]:
    return counts.totals()["last_30_days"]


def _counts_end() -> None:
    """Wait for the counts under way: an answer waits only ``PATIENCE`` for its own."""
    for thread in threading.enumerate():
        if thread.name == "count-a-failure":
            thread.join(30)
            assert not thread.is_alive(), "a count never ended"


def _ask(error: Exception, path: str = ONLINE) -> int:
    """The status a player gets when a view raises ``error``."""
    with patch("apps.core.views_home.OnlineStatsView.get", side_effect=error):
        return Client(raise_request_exception=False).get(path).status_code


def _database(kind: type[psycopg.Error]) -> Exception:
    """psycopg's error as Django hands it on."""
    django = InterfaceError if kind is psycopg.InterfaceError else OperationalError
    error = django(kind.__name__)
    error.__cause__ = kind(kind.__name__)
    return error


# a connection that failed (no code), one already closed, and every code of a database
# that is down, full, or behind a pooler that gave up waiting for it
GONE = [
    psycopg.OperationalError,
    psycopg.InterfaceError,
    *(
        kind
        for kind in vars(psycopg.errors).values()
        if isinstance(kind, type)
        and issubclass(kind, psycopg.OperationalError)
        and (kind.sqlstate or "").startswith(("08", "53", "57P"))
    ),
]


@pytest.mark.django_db
class TestARequest:
    def test_a_server_error_is_counted_once_and_answered_as_before(self) -> None:
        assert _ask(RuntimeError("Ana is the Seer")) == 500
        assert _counted() == {"request_failed": 1}

    @pytest.mark.parametrize(
        "kind",
        [
            psycopg.errors.DeadlockDetected,
            psycopg.errors.LockNotAvailable,
            psycopg.errors.QueryCanceled,
        ],
    )
    def test_an_error_of_a_database_that_answers_is_counted(self, kind) -> None:
        assert _ask(_database(kind)) == 500
        assert _counted() == {"request_failed": 1}

    def test_a_refusal_and_an_address_that_is_not_ours_count_nothing(self) -> None:
        client = Client()
        assert client.get("/wp-login.php").status_code == 404
        assert client.get("/api/me/table/").status_code == 401
        assert _counted() == {}

    def test_a_database_that_is_down_or_full_is_not_asked_again(self) -> None:
        assert len(GONE) > 10
        for kind in GONE:
            with patch.object(counts, "add") as add:
                assert _ask(_database(kind)) == 500
            assert not add.called, f"asked again after {kind.__name__} {kind.sqlstate}"

    def test_a_count_that_fails_leaves_the_answer_as_it_was(self) -> None:
        with patch.object(counts, "add", side_effect=RuntimeError("no")):
            assert _ask(ValueError()) == 500


@pytest.mark.django_db(transaction=True)
def test_as_the_live_server_runs_one_row_and_no_connection_left_open() -> None:
    """Django handles an async request's error on another thread, with a connection of
    its own that nothing else closes."""
    seen = []
    add = counts.add

    def watched(word: str) -> None:
        add(word)
        seen.append(connections["default"])

    async def ask() -> int:
        client = AsyncClient(raise_request_exception=False)
        return (await client.get(ONLINE)).status_code

    with (
        patch("apps.core.views_home.OnlineStatsView.get", side_effect=KeyError("x")),
        patch.object(counts, "add", watched),
    ):
        assert asyncio.run(ask()) == 500
        _counts_end()
    assert _counted() == {"request_failed": 1}
    (used,) = seen
    assert used is not connections["default"], "another thread's"
    assert used.connection is None, "left open"


@pytest.mark.django_db(transaction=True)
def test_a_count_that_hangs_holds_no_answer_and_piles_up_no_threads() -> None:
    let_go, started = threading.Event(), []

    def hangs(word: str) -> None:
        started.append(word)
        let_go.wait(10)

    try:
        with patch.object(counts, "add", hangs):
            for _ in range(counts.AT_ONCE + 3):
                before = time.monotonic()
                assert _ask(RuntimeError()) == 500
                assert time.monotonic() - before < 0.9
            assert len(started) == counts.AT_ONCE
    finally:
        let_go.set()
    _counts_end()
    assert _ask(RuntimeError()) == 500
    _counts_end()
    assert _counted() == {"request_failed": 1}, "once they end it counts again"


@pytest.mark.django_db(transaction=True)
def test_a_thread_that_cannot_start_loses_one_count_not_all_that_follow() -> None:
    no_thread = RuntimeError("can't start new thread")
    with patch.object(counts.threading.Thread, "start", side_effect=no_thread):
        for _ in range(counts.AT_ONCE + 1):
            assert _ask(ValueError()) == 500
    assert _ask(ValueError()) == 500
    _counts_end()
    assert _counted() == {"request_failed": 1}


@pytest.mark.django_db
def test_a_timer_that_fails_is_counted_and_still_goes_back_to_the_queue() -> None:
    with (
        patch.object(timers, "fire", side_effect=RuntimeError("job")),
        pytest.raises(RuntimeError, match="job"),
    ):
        queue_worker.handle_message({"key": "k", "token": "t"})
    assert _counted() == {"timer_failed": 1}


class _Socket(TolerantJsonWebsocketConsumer):
    async def receive(self, text_data=None, bytes_data=None, **kwargs):
        if text_data == "write":
            await self.send_json({"type": "answer"})
        else:
            raise RuntimeError("ours")


class TestASocket:
    def _told(self, content: str, *, phone_left: bool = False) -> list[str]:
        """What is told of a socket that dies of the frame ``content``."""

        async def play() -> list[str]:
            told: list[str] = []
            app = _Socket.as_asgi()

            async def leaving(scope, receive, send):
                async def out(message):
                    if phone_left and message["type"] == "websocket.send":
                        raise RuntimeError("the phone is gone")
                    await send(message)

                await app(scope, receive, out)

            with patch.object(
                failures, "tell_beside", lambda word, _error: told.append(word)
            ):
                socket = WebsocketCommunicator(leaving, "/")
                assert (await socket.connect())[0]
                await socket.send_to(text_data=content)
                with pytest.raises(RuntimeError):
                    await socket.wait()
            return told

        return asyncio.run(play())

    def test_one_that_dies_of_our_error_is_told_once(self) -> None:
        assert self._told("break") == ["socket_failed"]

    def test_a_phone_that_left_as_we_wrote_to_it_is_no_failure(self) -> None:
        assert self._told("write", phone_left=True) == []

    def test_telling_waits_for_nobody_and_reaches_who_counts(self) -> None:
        heard = []

        def hear(*, word, **_):
            heard.append(word)

        async def tell() -> None:
            failures.tell_beside("socket_failed", RuntimeError())
            assert heard == [], "the socket did not wait"
            await asyncio.gather(*failures._telling)

        failures.failed.connect(hear)
        try:
            with patch.object(counts, "add") as add:
                asyncio.run(tell())
        finally:
            failures.failed.disconnect(hear)
        assert heard == ["socket_failed"]
        add.assert_called_once_with("socket_failed")


def test_counts_that_hang_leave_the_heartbeats_their_threads() -> None:
    let_go, started = threading.Event(), []

    def hangs(word: str) -> None:
        started.append(word)
        let_go.wait(10)

    async def play() -> None:
        try:
            for _ in range(40):
                failures.tell_beside("socket_failed", RuntimeError())
            while not started:
                await asyncio.sleep(0.01)
            beat = database_sync_to_async(lambda: "beat", thread_sensitive=False)
            assert await asyncio.wait_for(beat(), 1.5) == "beat"
        finally:
            let_go.set()
        await asyncio.gather(*failures._telling)
        assert len(started) == failures.AT_ONCE, "those above it are lost"
        failures.tell_beside("socket_failed", RuntimeError())
        await asyncio.gather(*failures._telling)
        assert len(started) == failures.AT_ONCE + 1, "once they end it counts again"

    with patch.object(counts, "add", hangs):
        asyncio.run(play())


def test_a_tap_over_the_game_socket_that_fails_counts_as_a_request() -> None:
    told: list[tuple[str, BaseException]] = []
    ours = RuntimeError("ours")
    tap = {"type": "action", "id": 7, "kind": "ready", "body": {"asked": 1}}

    def ask(answer: Any) -> Any:
        with (
            patch.object(socket_actions, "_post", side_effect=answer),
            patch.object(failures, "tell_beside", lambda *what: told.append(what)),
        ):
            return asyncio.run(socket_actions.reply(json.dumps(tap), "game", "token"))

    refused = ask([(409, {"code": "wrong_stage"})])
    assert (refused["status"], told) == (409, []), "a refusal is no failure"

    failed = ask(ours)
    assert (failed["id"], failed["status"]) == (7, 500)
    assert told == [("request_failed", ours)]


@pytest.mark.django_db
def test_a_count_older_than_30_days_is_not_in_the_30_days() -> None:
    for days, n in ((29, 2), (31, 5)):
        ServerCount.objects.create(
            word="timer_failed", hour=timezone.now() - timedelta(days=days), n=n
        )
    assert counts.totals() == {"last_day": {}, "last_30_days": {"timer_failed": 2}}


@pytest.mark.django_db
def test_the_report_tells_the_last_day_from_the_month_in_plain_words() -> None:
    hour = timezone.now().replace(minute=0, second=0, microsecond=0)
    for ago, n in ((1, 2), (50, 3)):
        ServerCount.objects.create(
            word="timer_failed", hour=hour - timedelta(hours=ago), n=n
        )
    assert counts.totals() == {
        "last_day": {"timer_failed": 2},
        "last_30_days": {"timer_failed": 5},
    }

    spec = importlib.util.spec_from_file_location("field_report", SCRIPT)
    assert spec and spec.loader
    tool = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(tool)
    assert set(tool.SERVER) == SERVER_COUNTS
    assert (
        "  timers that failed (each try): 2 in the last day, 5 in 30 days"
        in tool.server_text(counts.totals())
    )
    assert "  none in 30 days" in tool.server_text({})
    # a server too broken to take a summary still tells its own
    empty = {**report.build([]), "filter": {}, "server": counts.totals()}
    assert "timers that failed" in tool.text(empty)
    assert "timers that failed" in tool.text({**empty, "filter": {"commit": "abc"}})
