"""Every answer says when the server got its request: a ``Server-Now`` header.

``Server-Now: 1709844600.3`` is the server's time in unix seconds, always with one
decimal, rounded down: the server's clock had reached it, so it is never ahead. Every
phone counts a stage's time against it. ``Date`` cannot serve: it has whole seconds,
and the live host has been seen sending one 10 to 15 s old.

It is read as the request arrives, before any work and without the database. A time
read as the answer leaves would hold how long the work took, which can depend on what
other players did (``tests/perf/test_header_hides_play.py`` holds that rule).

An answer a cache keeps (``GET /api/stats/online/``) repeats the time it was made with.
"""

from __future__ import annotations

from collections.abc import Callable
from datetime import UTC, datetime, timedelta

from django.http import HttpRequest, HttpResponse
from django.utils import timezone

EPOCH = datetime(1970, 1, 1, tzinfo=UTC)
TENTH = timedelta(milliseconds=100)


def header(now: datetime) -> str:
    # Whole tenths: a float on its way to one decimal can round up.
    seconds, tenth = divmod((now - EPOCH) // TENTH, 10)
    return f"{seconds}.{tenth}"


class ServerNowMiddleware:
    def __init__(self, get_response: Callable[[HttpRequest], HttpResponse]) -> None:
        self.get_response = get_response

    def __call__(self, request: HttpRequest) -> HttpResponse:
        arrived = header(timezone.now())
        response = self.get_response(request)
        response["Server-Now"] = arrived
        return response
