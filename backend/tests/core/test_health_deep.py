"""The deep health check (``/api/health/?deep=1``, ``apps/core/health.py``) and the watch's
step that reads it (``tool/deployed_check.py --deep``).

It must say ok only when the database and Redis really answer, fail fast when one
hangs, and never say more than "ok", "failed" or "not used" per part, and one word of
a fixed list for why the database failed.
"""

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
        def broken():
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
        monkeypatch.setattr(health, "database_answers", lambda: time.sleep(3) or True)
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

    def test_a_connection_given_up_on_is_slow_and_a_failed_query_an_error(
        self, api_client, monkeypatch
    ):
        def given_up(_self, _params):
            raise psycopg.errors.ConnectionTimeout("connection timeout expired")

        with monkeypatch.context() as patched:
            patched.setattr(DatabaseWrapper, "get_new_connection", given_up)
            assert deep(api_client).json()["database_why"] == "slow"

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


class FakeServer:
    def __init__(self, status, body):
        self.answer = (status, {}, body)

    def __call__(self, method, url, **kwargs):
        assert url.endswith("/api/health/?deep=1")
        return self.answer


class TestTheWatchReadsIt:
    def test_ok_passes(self, monkeypatch):
        body = b'{"status": "ok", "commit": "", "database": "ok", "redis": "ok"}'
        monkeypatch.setattr(deployed_check, "call", FakeServer(200, body))
        deployed_check.check_deep("https://server.test")

    def test_a_failed_part_says_which_and_where_to_look(self, monkeypatch):
        body = (
            b'{"status": "failed", "commit": "", "database": "failed", "redis": "ok"}'
        )
        monkeypatch.setattr(deployed_check, "call", FakeServer(503, body))
        with pytest.raises(deployed_check.Failed, match=r"database failed.*Neon"):
            deployed_check.check_deep("https://server.test")

    def test_a_build_that_ignores_deep_is_not_taken_for_healthy(self, monkeypatch):
        body = b'{"status": "ok", "commit": "abc"}'
        monkeypatch.setattr(deployed_check, "call", FakeServer(200, body))
        with pytest.raises(
            deployed_check.Failed, match="does not answer the deep check"
        ):
            deployed_check.check_deep("https://server.test")
