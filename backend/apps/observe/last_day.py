"""The last day in a few words, for the deep health answer (``apps.core.health``).

The answer is public, so words only: ``played`` is ``yes`` or ``no``; the others are
``none``, ``some`` or ``many`` (``MANY`` and more). No number, no kind of tap (a night
action would say what somebody did), no build, no hour. It sets off nothing by itself.
"""

from __future__ import annotations

from datetime import timedelta
from typing import Any

from django.utils import timezone

from . import counts
from .models import FieldSummary

MANY = 10


def _word(n: int) -> str:
    return "none" if n <= 0 else "some" if n < MANY else "many"


def _sum(tallies: list[dict[str, Any] | None], name: str) -> int:
    return sum(n.get(name, 0) for t in tallies if t for n in t.values())


def last_day() -> dict[str, str]:
    """Two reads: the server's own counts, and of the day's summaries only the parts
    that say something failed."""
    rows = list(
        FieldSummary.objects.filter(
            received_at__gte=timezone.now() - timedelta(hours=24)
        ).values_list("body__failed", "body__lost_taps")
    )
    failed = [r[0] for r in rows]
    taps = [r[1] for r in rows]
    return {
        "played": "yes" if rows else "no",
        "server_failures": _word(sum(counts.totals()["last_day"].values())),
        "requests_failed": _word(
            _sum(failed, "no_answer") + _sum(failed, "server_error")
        ),
        "taps_lost": _word(_sum(taps, "lost") - _sum(taps, "landed")),
    }
