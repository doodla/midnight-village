"""How often an alarm raised by play would have rung. Nothing rings: it is worked out from
what is kept anyway, only as the owner reads the report, so no player pays for it.

It would ring in an hour in which

* ``server``: the server counted ``n`` failures of its own (``ServerCount``), or
* ``phones``: ``n`` summaries told of trouble that is not the phone's own line: a request
  answered with a server error, or a tap lost that did not land. (``no_answer`` alone is
  mostly the phone's own network.)

and at most once a day (UTC), so ``days`` is how many times the owner would have been told.
``n`` is not chosen yet: ``TRIED`` are set side by side. Known to be off: a phone that hides
its tab sends more than one summary, and a tap lost in one summary may land in the next.
"""

from __future__ import annotations

from collections import Counter
from collections.abc import Iterable
from datetime import datetime, timedelta
from typing import Any

from django.db.models import Q
from django.utils import timezone

from .models import FieldSummary, ServerCount

TRIED = (2, 3, 5)
DAYS = 30  # as long as both are kept


def _trouble(body: dict[str, Any]) -> bool:
    return any(n.get("server_error") for n in body.get("failed", {}).values()) or any(
        n.get("lost", 0) > n.get("landed", 0)
        for n in body.get("lost_taps", {}).values()
    )


def _days(hours: Iterable[datetime]) -> int:
    return len({hour.date() for hour in hours})


def would_have_rung() -> dict[str, Any]:
    since = timezone.now() - timedelta(days=DAYS)
    server: Counter[datetime] = Counter()
    for hour, n in ServerCount.objects.filter(hour__gte=since).values_list("hour", "n"):
        server[hour] += n
    phones: Counter[datetime] = Counter()
    sent = FieldSummary.objects.filter(received_at__gte=since)
    told = sent.filter(Q(body__has_key="failed") | Q(body__has_key="lost_taps"))
    for hour, body in told.values_list("received_at", "body"):
        phones[hour] += _trouble(body)
    ended = sent.filter(body__end="end_board")
    return {
        "summaries_at_game_end": ended.count(),
        "days_played": _days(ended.values_list("received_at", flat=True)),
        "at": {
            str(n): {
                "days": _days(h for c in (server, phones) for h in c if c[h] >= n),
                "server": _days(h for h in server if server[h] >= n),
                "phones": _days(h for h in phones if phones[h] >= n),
            }
            for n in TRIED
        },
    }
