"""The deep health check (``/api/health/?deep=1``, ``apps/core/health.py``) and the watch's
step that reads it (``tool/deployed_check.py --deep``).

It must say ok only when the database and Redis really answer, fail fast when one
hangs, and never say more than "ok", "failed" or "not used" per part, and one word of
a fixed list for why the database failed.
"""

import http.client
import socket
import time

from django.db import connections
from django.db.backends.postgresql.base import DatabaseWrapper
from django.test import override_settings
from django.urls import reverse

import psycopg
import pytest

import deployed_check
from apps.core import health

from .door import Door

pytestmark = pytest.mark.integration

ALLOWED = {"ok", "failed", "not used"}
SECRET = "postgres://owner:hunter2@db.example.com/live"


def deep(api_client):
    return api_client.get(reverse("core:health-check") + "?deep=1")


@pytest.mark.django_db
class TestDeepHealth:
    def test_a_reachable_database_is_ok_and_the_old_shape_is_kept(self, api_client):
        response = deep(api_client)
        assert response.status_code == 200
        assert response.json() == {
            "status": "ok",
            "commit": "",
            "database": "ok",
            "redis": "not used",
        }
        assert "no-store" in response["Cache-Control"]
        plain = api_client.get(reverse("core:health-check"))
        assert plain.json() == {"status": "ok", "commit": ""}

    def test_a_database_that_fails_is_a_503_that_says_nothing_more(
        self, api_client, monkeypatch
    ):
        def broken(_connected):
            raise RuntimeError(f"could not connect to {SECRET}")

        monkeypatch.setattr(health, "database_answers", broken)
        response = deep(api_client)
        assert response.status_code == 503
        body = response.json()
        assert body["status"] == "failed"
        assert body["database"] == "failed"
        assert body["database_why"] == "error"
        assert set(body) == {"status", "commit", "database", "database_why", "redis"}
        assert "hunter2" not in response.content.decode()

    def test_a_part_that_hangs_is_failed_within_the_limit(
        self, api_client, monkeypatch
    ):
        monkeypatch.setattr(health, "TIMEOUT", 0.2)
        monkeypatch.setattr(health, "database_answers", lambda _: time.sleep(3) or True)
        started = time.monotonic()
        response = deep(api_client)
        assert time.monotonic() - started < 2
        assert response.json()["database"] == "failed"
        assert response.json()["database_why"] == "slow"

    @pytest.mark.parametrize(("listens", "why"), [(True, "slow"), (False, "refused")])
    def test_a_real_connection_that_fails_says_which_way(
        self, api_client, monkeypatch, listens, why
    ):
        monkeypatch.setattr(health, "TIMEOUT", 1.0)
        make = connections.create_connection
        with socket.socket() as port:
            port.bind(("127.0.0.1", 0))
            if listens:
                port.listen()

            def elsewhere(alias):
                conn = make(alias)
                conn.settings_dict = {
                    **conn.settings_dict,
                    "HOST": "127.0.0.1",
                    "PORT": str(port.getsockname()[1]),
                }
                return conn

            monkeypatch.setattr(connections, "create_connection", elsewhere)
            response = deep(api_client)
        assert response.status_code == 503
        body = response.json()
        assert (body["database"], body["database_why"]) == ("failed", why)
        assert "127.0.0.1" not in response.content.decode()

    @pytest.mark.parametrize(
        ("held", "why"), [(Door.CONNECTION, "slow"), (Door.FIRST_QUERY, "slow_query")]
    )
    def test_slow_says_where(self, api_client, monkeypatch, held, why):
        monkeypatch.setattr(health, "TIMEOUT", 1.0)
        door = Door(held, 5)
        settings = door.settings()
        make = connections.create_connection

        def through_the_door(alias):
            conn = make(alias)
            conn.settings_dict = {**conn.settings_dict, **settings}
            return conn

        monkeypatch.setattr(connections, "create_connection", through_the_door)
        try:
            response = deep(api_client)
        finally:
            door.close()
        assert door.held
        assert response.json()["database_why"] == why

    def test_a_connection_given_up_on_is_slow_and_a_failed_query_an_error(
        self, api_client, monkeypatch
    ):
        waits = []

        def given_up(_self, params):
            waits.append(params["connect_timeout"])
            raise psycopg.errors.ConnectionTimeout("connection timeout expired")

        with monkeypatch.context() as patched:
            patched.setattr(DatabaseWrapper, "get_new_connection", given_up)
            assert deep(api_client).json()["database_why"] == "slow"

        assert waits == [health.TIMEOUT]

        def broken(_self):
            raise psycopg.OperationalError(f"terminated {SECRET}")

        monkeypatch.setattr(DatabaseWrapper, "create_cursor", broken)
        response = deep(api_client)
        assert response.json()["database_why"] == "error"
        assert "hunter2" not in response.content.decode()

    @override_settings(
        CHANNEL_LAYERS={
            "default": {
                "BACKEND": "channels_redis.core.RedisChannelLayer",
                "CONFIG": {"hosts": ["redis://127.0.0.1:1/0"]},
            }
        }
    )
    def test_a_redis_that_does_not_answer_is_failed(self, api_client):
        response = deep(api_client)
        assert response.status_code == 503
        body = response.json()
        assert body["redis"] == "failed"
        assert body["database"] == "ok"
        assert "database_why" not in body
        assert set(body.values()) - {""} <= ALLOWED

    def test_a_redis_that_answers_is_ok(self, api_client, monkeypatch):
        monkeypatch.setattr(health, "redis_url", lambda: "redis://example.test:6379/0")
        monkeypatch.setattr(health, "redis_answers", lambda url: True)
        assert deep(api_client).json()["redis"] == "ok"


OK = (200, b'{"status": "ok", "commit": "", "database": "ok", "redis": "ok"}')
OLD_FAILED = (
    503,
    b'{"status": "failed", "commit": "", "database": "failed", "redis": "ok"}',
)
SLOW = (503, OLD_FAILED[1].replace(b"}", b', "database_why": "slow"}'))
REDIS_FAILED = (
    503,
    b'{"status": "failed", "commit": "", "database": "ok", "redis": "failed"}',
)
IGNORES_DEEP = (200, b'{"status": "ok", "commit": "abc"}')
deep_step = deployed_check.beside("deployed_deep")


@pytest.fixture
def server(monkeypatch):
    """Answers the deep check with these, in order; what was asked and slept."""

    def answers(*given):
        left, seen = list(given), []

        def call(method, url, **limit):
            assert url.endswith("/api/health/?deep=1")
            seen.append(limit)
            answer = left.pop(0)
            if isinstance(answer, Exception):
                raise answer
            return answer[0], {}, answer[1]

        monkeypatch.setattr(deployed_check, "call", call)
        monkeypatch.setattr(deep_step.time, "sleep", seen.append)
        return seen

    return answers


def said(_answers):
    with pytest.raises(deployed_check.Failed) as failed:
        deployed_check.check_deep("https://server.test")
    return str(failed.value)


class TestTheWatchReadsIt:
    def test_ok_passes_and_is_asked_once(self, server):
        seen = server(OK)
        deployed_check.check_deep("https://server.test")
        assert seen == [{}]

    @pytest.mark.parametrize(
        "first",
        [
            SLOW,
            OLD_FAILED,
            deployed_check.Failed("no answer"),
            http.client.IncompleteRead(b"{"),
            TimeoutError("the read operation timed out"),
            (200, b"[]"),
            (503, b"null"),
        ],
    )
    def test_one_failure_is_asked_again_and_is_no_red(self, server, first, capsys):
        seen = server(first, OK)
        deployed_check.check_deep("https://server.test")
        assert seen == [{}, deep_step.AGAIN, {"timeout": deep_step.LIMIT}]
        assert "failed once" in capsys.readouterr().out

    def test_two_failures_in_a_row_are_red_and_say_the_word(self, server):
        text = said(server(SLOW, SLOW))
        assert "database failed (slow), redis ok" in text

    @pytest.mark.parametrize(
        "second",
        [
            deployed_check.Failed("GET /: no answer (timed out)"),
            TimeoutError("timed out"),
            (502, b"<html>timed out</html>"),
        ],
    )
    def test_no_answer_after_a_failed_database_still_names_the_database(
        self, server, second
    ):
        text = said(server(SLOW, second))
        assert "database failed (slow), redis ok" in text
        assert "timed out" in text or "502" in text

    def test_a_second_answer_is_not_mixed_with_the_first(self, server):
        text = said(server(SLOW, REDIS_FAILED))
        assert "database ok, redis failed" in text
        assert "database failed" not in text

    def test_a_fault_in_both_is_red(self, server):
        server(TimeoutError("first"), TimeoutError("second"))
        with pytest.raises(TimeoutError, match="second"):
            deployed_check.check_deep("https://server.test")

    def test_a_server_from_before_the_word_is_read_as_it_was(self, server):
        text = said(server(OLD_FAILED, OLD_FAILED))
        assert "database failed, redis ok" in text
        assert "Neon" in text

    def test_a_word_not_on_the_list_is_not_repeated(self, server):
        odd = (503, SLOW[1].replace(b"slow", b"db.example.com"))
        assert "example" not in said(server(odd, odd))

    def test_both_sides_have_the_same_words(self):
        assert deep_step.WHY == health.WHY

    def test_a_build_that_ignores_deep_is_not_taken_for_healthy(self, server):
        assert "does not answer the deep check" in said(
            server(IGNORES_DEEP, IGNORES_DEEP)
        )

    def test_a_look_is_at_most_twenty_seconds_longer(self):
        """The watch looks twice inside its step's limit (live-watch.yml)."""
        assert deep_step.AGAIN + deep_step.LIMIT <= 20
