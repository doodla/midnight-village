"""The deep health check: can this build reach its database and its Redis right now?

``GET /api/health/?deep=1`` (``views_home.health_check``) answers::

    {"status": "ok", "commit": "<sha>", "database": "ok", "redis": "ok"}

with 200 when every part is ok and 503 when one is ``"failed"``. It says no more of them:
no error text, no host, no timing (the reason is logged on the server). ``redis`` is
``"not used"`` where the channel layer is in memory (development, tests).

A failed database has one more field, ``database_why``, one of ``WHY``'s words: ``slow``
(no connection in time), ``slow_query`` (connected, no answer in time), ``refused`` (no
connection could be made: turned away, or nothing there) or ``error`` (anything else). A
reader that does not know it needs nothing new.

Each part runs on its own thread with its own connection and has ``TIMEOUT`` seconds;
a part that does not answer in time is ``"failed"`` and the answer does not wait for it.
The database part opens a fresh connection (never the request's), runs ``SELECT 1`` and
closes it; the Redis part sends one ``PING`` on a fresh client. So a call costs two
connections to the database, one to Redis with one command, and writes nothing. It wakes
a sleeping Neon compute, which is what the scheduled watch wants to know about
(docs/dev/deploy-vercel.md, "The watch between merges").

An app that watches the play may add ``last_day`` (``tell_last_day``): a few words on how
the last day went, read once the database has said ok. It is beside the point of the
check, so it never makes it ``failed``: in time or not at all (``"not known"``).
"""

from __future__ import annotations

import logging
import threading
import time
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from concurrent.futures import TimeoutError as PartTimedOut
from typing import Any

from django.conf import settings
from django.db import OperationalError, connections

import psycopg

logger = logging.getLogger(__name__)

TIMEOUT = 5.0  # seconds per part: a Neon compute wakes in about one

WHY = ("slow", "slow_query", "refused", "error")

_last_day: Callable[[], dict[str, str]] | None = None


def tell_last_day(read: Callable[[], dict[str, str]]) -> None:
    global _last_day
    _last_day = read


class RefusedError(Exception):
    pass


def database_answers(connected: threading.Event) -> bool:
    """``connected`` is set as soon as there is a connection, before any query (Django
    may make one of its own on a new connection): the answer reads it when this is slow."""
    conn = connections.create_connection("default")
    connect = conn.get_new_connection

    def noted(params: dict[str, Any]) -> Any:
        made = connect({**params, "connect_timeout": int(TIMEOUT)})
        connected.set()
        return made

    conn.get_new_connection = noted  # ty: ignore[invalid-assignment]
    try:
        try:
            conn.ensure_connection()
        except OperationalError as error:
            if connected.is_set():
                raise
            if isinstance(error.__cause__, psycopg.errors.ConnectionTimeout):
                raise TimeoutError from error
            raise RefusedError from error
        with conn.cursor() as cursor:
            cursor.execute("SELECT 1")
            return cursor.fetchone() == (1,)
    finally:
        conn.close()


def redis_url() -> str | None:
    """The Redis the channel layer uses, or None when it uses none."""
    hosts = settings.CHANNEL_LAYERS["default"].get("CONFIG", {}).get("hosts") or []
    if not hosts:
        return None
    host = hosts[0]
    return host if isinstance(host, str) else host.get("address")


def redis_answers(url: str) -> bool:
    import redis  # channels_redis's own client

    client = redis.Redis.from_url(
        url, socket_timeout=TIMEOUT, socket_connect_timeout=TIMEOUT, protocol=2
    )
    try:
        return client.ping() is True
    finally:
        client.close()


def _read_last_day() -> dict[str, str]:
    from .timers import release_connections

    try:
        return _last_day() if _last_day else {}
    finally:
        release_connections()


def deep_health() -> tuple[dict[str, str], dict[str, str] | str]:
    """{"database": ..., "redis": ...}: each "ok", "failed" or (Redis) "not used", with
    ``database_why`` when the database failed; and the last day's words."""
    url = redis_url()
    connected = threading.Event()
    parts = {"database": lambda: database_answers(connected)}
    if url:
        parts["redis"] = lambda: redis_answers(url)
    pool = ThreadPoolExecutor(max_workers=len(parts))
    futures = {name: pool.submit(check) for name, check in parts.items()}
    deadline = (
        time.monotonic() + TIMEOUT
    )  # the parts run side by side: one limit for all
    result: dict[str, str] = {}
    for name, future in futures.items():
        why = "error"
        try:
            left = max(0.0, deadline - time.monotonic())
            result[name] = "ok" if future.result(timeout=left) else "failed"
        except PartTimedOut:
            logger.warning("deep health: %s did not answer in %s s", name, TIMEOUT)
            result[name] = "failed"
            why = "slow_query" if connected.is_set() else "slow"
        except RefusedError:
            logger.warning("deep health: %s refused the connection", name)
            result[name], why = "failed", "refused"
        except Exception as e:
            logger.warning("deep health: %s failed: %s", name, type(e).__name__)
            result[name] = "failed"
        if name == "database" and result[name] == "failed":
            result["database_why"] = why
    last_day: dict[str, str] | str = "not known"
    if result["database"] == "ok":  # one that is down is not asked twice
        try:
            left = max(0.0, deadline - time.monotonic())
            last_day = pool.submit(_read_last_day).result(timeout=left)
        except Exception as e:
            logger.warning("deep health: the last day: %s", type(e).__name__)
    pool.shutdown(wait=False, cancel_futures=True)  # never wait for a part that hangs
    result.setdefault("redis", "not used")
    return result, last_day
