"""How often an alarm raised by play would have rung. Nothing rings: it is worked out from
what is kept anyway, only as the owner reads the report, so no player pays for it.

It would ring in an hour in which there were ``n`` or more

* ``server``: failures the server counted of its own (``ServerCount``), or
* ``requests``: summaries that tell of a request answered with a server error,

and at most once a day (UTC): ``days`` is how many times the owner would have been told.
``n`` is not chosen yet: ``TRIED`` are set side by side.

``lost_taps`` (summaries with a tap lost and never landed) stands beside them and is not in
``days``: one bad line does that, a second press that worked reads so too, and so does the
tap that ended its stage (often the last one waited for) when only its answer was lost.

Counted from ``COUNTED_FROM``, when both were live: a day before it could not have rung.
Known to be off: the server's own count misses a database that is down; a phone that
hides its tab sends more than one summary, and one that leaves before the end board is
still sends none for that game.
"""

from __future__ import annotations

from collections import Counter
from collections.abc import Iterable
from datetime import UTC, datetime, timedelta
from typing import Any

from django.utils import timezone

from apps.core.wire import wire_time

from .models import FieldSummary, ServerCount

TRIED = (2, 3, 5)
COUNTED_FROM = datetime(2026, 12, 25, tzinfo=UTC)
DAYS = 30  # UTC dates, today's among them; both are kept as long


def _days(hours: Iterable[datetime]) -> int:
    return len({hour.date() for hour in hours})


def would_have_rung() -> dict[str, Any]:
    today = timezone.now().replace(hour=0, minute=0, second=0, microsecond=0)
    since = max(COUNTED_FROM, today - timedelta(days=DAYS - 1))
    sent = FieldSummary.objects.filter(received_at__gte=since)
    server: Counter[datetime] = Counter()
    for hour, n in ServerCount.objects.filter(hour__gte=since).values_list("hour", "n"):
        server[hour] += n
    requests: Counter[datetime] = Counter()
    for hour, by in sent.filter(body__has_key="failed").values_list(
        "received_at", "body__failed"
    ):
        requests[hour] += any(n.get("server_error") for n in by.values())
    taps: Counter[datetime] = Counter()
    for hour, by in sent.filter(body__has_key="lost_taps").values_list(
        "received_at", "body__lost_taps"
    ):
        taps[hour] += any(n.get("lost", 0) > n.get("landed", 0) for n in by.values())
    ended = sent.filter(body__end="end_board")
    return {
        "since": wire_time(since),
        "summaries_at_game_end": ended.count(),
        "days_played": _days(ended.values_list("received_at", flat=True)),
        "at": {
            str(n): {
                "days": _days(h for c in (server, requests) for h in c if c[h] >= n),
                "server": _days(h for h in server if server[h] >= n),
                "requests": _days(h for h in requests if requests[h] >= n),
                "lost_taps": _days(h for h in taps if taps[h] >= n),
            }
            for n in TRIED
        },
    }
