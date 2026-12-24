"""The server counts its own failures: once each, in closed words, changing nothing."""

from __future__ import annotations

import asyncio
import importlib.util
from datetime import timedelta
from pathlib import Path
from unittest.mock import patch

from django.db import OperationalError
from django.test import Client
from django.utils import timezone

import psycopg
import pytest
from channels.testing import WebsocketCommunicator

from apps.core import failures, queue_worker, timers
from apps.core.consumers import TolerantJsonWebsocketConsumer
from apps.observe import counts
from apps.observe.models import ServerCount
from apps.observe.vocabulary import SERVER_COUNTS

SCRIPT = Path(__file__).resolve().parents[3] / "tool" / "field_report.py"
ONLINE = "/api/stats/online/"


def _counted() -> dict[str, int]:
    return counts.totals()["last_30_days"]


def _ask(error: Exception, path: str = ONLINE) -> int:
    """The status a player gets when a view raises ``error``."""
    with patch("apps.core.views_home.OnlineStatsView.get", side_effect=error):
        return Client(raise_request_exception=False).get(path).status_code


def _unreachable() -> OperationalError:
    error = OperationalError("connection failed")
    error.__cause__ = psycopg.OperationalError("connection failed")
    return error


def _deadlock() -> OperationalError:
    error = OperationalError("deadlock detected")
    error.__cause__ = psycopg.errors.DeadlockDetected("deadlock detected")
    return error


@pytest.mark.django_db
class TestARequest:
    def test_a_server_error_is_counted_once_and_answered_as_before(self) -> None:
        assert _ask(RuntimeError("Ana is the Seer")) == 500
        assert _counted() == {"request_failed": 1}
        assert _ask(_deadlock()) == 500
        assert _counted() == {"request_failed": 2}

    def test_a_refusal_and_an_address_that_is_not_ours_count_nothing(self) -> None:
        client = Client()
        assert client.get("/wp-login.php").status_code == 404
        assert client.get("/api/me/table/").status_code == 401
        assert _counted() == {}

    def test_a_database_that_cannot_be_reached_is_not_asked_again(self) -> None:
        with patch.object(counts, "add") as add:
            assert _ask(_unreachable()) == 500
        add.assert_not_called()

    def test_a_count_that_fails_leaves_the_answer_as_it_was(self) -> None:
        with patch.object(counts, "add", side_effect=RuntimeError("no")):
            assert _ask(ValueError()) == 500


@pytest.mark.django_db
def test_a_timer_that_fails_is_counted_and_still_goes_back_to_the_queue() -> None:
    with (
        patch.object(timers, "fire", side_effect=RuntimeError("job")),
        pytest.raises(RuntimeError, match="job"),
    ):
        queue_worker.handle_message({"key": "k", "token": "t"})
    assert _counted() == {"timer_failed": 1}


class _Socket(TolerantJsonWebsocketConsumer):
    async def receive_json(self, content, **kwargs):
        if content == "write":
            await self.send_json({"type": "answer"})
        else:
            raise RuntimeError("ours")


class TestASocket:
    def _told(self, content: str, *, phone_left: bool = False) -> list[str]:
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
                await socket.send_json_to(content)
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
