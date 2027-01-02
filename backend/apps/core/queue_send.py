"""Sending one message to Vercel Queues, from wherever the server runs.

A send is signed with a short-lived token the host puts in the headers of each request and
each socket's handshake. The host's own library finds it only while that request is being
answered: for a socket, until it is accepted. A timer set by a tap, a beat or a closing
line comes after that. So the newest token that arrived, on any request or handshake, is
kept for the process (``keep_from``, called by ``config/asgi.py``) and handed to every
send.

Anybody can write that header, and the host may pass on a caller's own. So one made for
another project is not kept, and of the last few that came, one the queue says is no good
is let go, and after any refusal the next is tried. None is ever stored, logged or named in
an error.
"""

from __future__ import annotations

import base64
import contextvars
import functools
import json
import logging
import math
import os
import re
import threading
import time
from collections.abc import Iterable
from typing import Any

logger = logging.getLogger(__name__)

HEADER = b"x-vercel-oidc-token"
# One that ends sooner than this may run out on its way.
SPARE_SECONDS = 5.0
KEPT_AT_MOST = 8
# The queue drops a message this old unless told otherwise, arrived or not.
HELD_SECONDS = 24 * 3600
WELL_FORMED = re.compile(r"[A-Za-z0-9_=.-]{1,8192}")

_lock = threading.Lock()
_kept: dict[str, float] = {}  # token: when it ends (unix time); the last to come, last


def keep(token: str) -> None:
    """Keep ``token``, if it is ours and has not ended."""
    with _lock:
        ends = _kept.pop(token, None)
        if ends is None:
            # A header's odd bytes would fail each send before it left.
            ends = _ends(token) if WELL_FORMED.fullmatch(token) else 0.0
        if ends <= time.time():
            return
        _kept[token] = ends
        if len(_kept) > KEPT_AT_MOST:
            del _kept[next(iter(_kept))]


def usable() -> list[str]:
    """The kept tokens that can still be used, the one that lasts longest first."""
    with _lock:
        longest_first = sorted(_kept, key=_kept.__getitem__, reverse=True)
        soon = time.time() + SPARE_SECONDS
        return [token for token in longest_first if _kept[token] > soon]


def let_go(token: str | None = None) -> None:
    """Forget ``token``, or all of them."""
    with _lock:
        if token is None:
            _kept.clear()
        else:
            _kept.pop(token, None)


def _ends(token: str) -> float:
    """When ``token`` ends, as it says itself; 0 if it does not, or is not ours."""
    try:
        part = token.split(".")[1]
        says = json.loads(base64.urlsafe_b64decode(part + "=" * (-len(part) % 4)))
        ends = float(says["exp"])
        project = says.get("project_id")
    except ValueError, TypeError, KeyError, IndexError, RecursionError, OverflowError:
        return 0.0
    ours = os.environ.get("VERCEL_PROJECT_ID")
    if not ours or not project:
        _say_nothing_to_compare()
    elif project != ours:
        return 0.0
    return ends if math.isfinite(ends) else 0.0


@functools.cache
def _say_nothing_to_compare() -> None:
    """Once per process. The token is kept all the same: a timer set from an open socket
    has no other, and a table must not wait for good."""
    logger.error(
        "VERCEL_PROJECT_ID or the token's project is missing, so nobody can tell "
        "whether a token is ours."
    )


def keep_from(headers: Iterable[tuple[bytes, bytes]]) -> None:
    """Keep the token among a request's or a handshake's ``headers``, if it has one."""
    for name, value in headers:
        if name.lower() == HEADER:
            keep(value.decode("latin-1"))


def to_vercel(topic: str, payload: dict[str, Any], delay_seconds: float) -> None:
    """Send ``payload``, to arrive after the delay (the package is imported only here)."""
    from vercel.headers import get_headers, set_headers
    from vercel.queue import (
        ForbiddenError,
        QueueClient,
        QueueError,
        RetryableError,
        UnauthorizedError,
    )

    from .loop_calls import async_to_sync

    # The queue's own deliveries reach the worker past our ASGI app.
    for name, value in (get_headers() or {}).items():
        if name.lower().encode() == HEADER:
            keep(value)
    delay = max(0, math.ceil(delay_seconds))
    held = None if delay < HELD_SECONDS / 2 else delay + HELD_SECONDS

    def send(token: str | None) -> None:
        client = QueueClient(token=token)
        async_to_sync(client.send)(topic, payload, delay=delay, retention=held)

    refused: QueueError | None = None
    for token in usable():
        try:
            return send(token)
        except RetryableError:
            raise  # the network, or too many at once: nothing the token did
        except (UnauthorizedError, ForbiddenError) as error:
            let_go(token)
            refused = error
        except QueueError as error:
            if (error.status_code or 0) >= 500:
                raise
            # It may be the message, or a forged header's odd size: kept, the next tried.
            refused = error
    if refused is not None:
        raise refused

    def the_librarys_way() -> None:
        # It looks for one by itself, and says what it misses; but not in this request's
        # headers, where the one there was not ours.
        if os.environ.get("VERCEL_PROJECT_ID"):
            set_headers(None)
        send(None)

    contextvars.copy_context().run(the_librarys_way)
