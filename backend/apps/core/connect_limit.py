"""How long the server waits for a database connection: less than the phone waits for
the server.

The app gives up on a request after 10 s (``frontend/lib/core/api/api_client.dart``) and
offers "Try again". A request still waiting for its connection then would do its work
after the phone stopped listening, and the second try would do it again: a second guest,
a second table. So a connection has ``LIMIT`` seconds, and a request without one has done
nothing. The 3 s left are for the network and the request's own queries.

One limit for the whole connection: psycopg's ``connect_timeout`` is per address, and a
name can have several. No second try on an address that is slow: the first one's place in
the wait is lost with it. One that refuses hands on to the next address at once.

Installed by ``config/asgi.py``, so only the server has it: a command (a build's
``migrate``) and the timer worker, whose messages come again, wait as psycopg does.
"""

from __future__ import annotations

import ipaddress
import math
import socket
import time
from collections.abc import Callable
from typing import Any

from django.db.backends.postgresql.base import DatabaseWrapper

import psycopg

LIMIT = 7.0
LEAST = 2  # psycopg raises a shorter connect_timeout to this


def _addresses(params: dict[str, Any]) -> list[dict[str, Any]]:
    """What to add to ``params`` for each address of the database, in order."""
    host = params.get("host") or ""
    if not host or host.startswith("/") or "hostaddr" in params:
        return [{}]
    try:
        ipaddress.ip_address(host)
        return [{}]
    except ValueError:
        pass
    try:
        found = socket.getaddrinfo(
            host, params.get("port") or 5432, type=socket.SOCK_STREAM
        )
    except OSError:
        return [{}]  # psycopg looks it up again, and says what is wrong
    return [{"hostaddr": address[0]} for *_, address in found]


def _limited(original: Callable[..., Any]) -> Callable[..., Any]:
    def get_new_connection(self: DatabaseWrapper, conn_params: dict[str, Any]) -> Any:
        deadline = time.monotonic() + LIMIT
        failed: psycopg.OperationalError = psycopg.errors.ConnectionTimeout(
            "connection timeout expired"
        )
        for address in _addresses(conn_params):
            left = math.ceil(deadline - time.monotonic())
            if left < LEAST:
                break
            try:
                return original(
                    self, {**conn_params, **address, "connect_timeout": left}
                )
            except psycopg.OperationalError as error:
                failed = error
        raise failed

    get_new_connection.has_connect_limit = True  # ty: ignore[missing-attribute]
    return get_new_connection


def install() -> None:
    """Put the limit where Django makes a connection (once per process)."""
    if not hasattr(DatabaseWrapper.get_new_connection, "has_connect_limit"):
        DatabaseWrapper.get_new_connection = _limited(  # ty: ignore[invalid-assignment]
            DatabaseWrapper.get_new_connection
        )
