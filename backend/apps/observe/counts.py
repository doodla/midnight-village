"""What the server counts of itself for the owner's report (``ServerCount``).

``add(word)`` is one statement: this hour's row of ``word`` (the database's clock)
made or raised by one. Only words of ``vocabulary.SERVER_COUNTS``; no ids. Rows
older than 30 days go with the next count of their word.
"""

from __future__ import annotations

import logging
import sys
from datetime import timedelta
from typing import Any

from django.db import OperationalError, connection
from django.utils import timezone

from apps.core.timers import release_connections

from .models import ServerCount
from .vocabulary import SERVER_COUNTS

logger = logging.getLogger(__name__)

KEEP_DAYS = 30


def add(word: str) -> None:
    """Count one ``word`` for this hour."""
    if word not in SERVER_COUNTS:
        raise ValueError(f"not a server count: {word!r}")
    table = ServerCount._meta.db_table
    sql = f"""
        WITH gone AS (
          DELETE FROM {table}
          WHERE word = %s AND hour < STATEMENT_TIMESTAMP() - make_interval(days => %s)
        )
        INSERT INTO {table} (word, hour, n)
        VALUES (%s, date_trunc('hour', STATEMENT_TIMESTAMP()), 1)
        ON CONFLICT (word, hour) DO UPDATE SET n = {table}.n + 1
    """  # noqa: S608 (the table name from the model, values as parameters)
    with connection.cursor() as cursor:
        cursor.execute(sql, [word, KEEP_DAYS, word])


def on_failure(*, word: str, error: BaseException | None, **_: Any) -> None:
    """Count one failure as it is handled. Never raises, and does not ask a database
    that just could not be reached (the watch between merges sees that one)."""
    if _unreachable(error):
        return
    try:
        add(word)
    except Exception:
        logger.warning("Could not count a %s", word, exc_info=True)
    finally:
        release_connections()


def on_request_exception(*, request: Any = None, **_: Any) -> None:
    """A view raised (Django answers 500). Only a route of ours counts, not what a
    robot asks for."""
    if getattr(request, "resolver_match", None) is not None:
        on_failure(word="request_failed", error=sys.exc_info()[1])


def _unreachable(error: BaseException | None) -> bool:
    """A connection that failed or broke has no SQLSTATE; a deadlock has one."""
    return (
        isinstance(error, OperationalError)
        and getattr(error.__cause__, "sqlstate", None) is None
    )


def totals() -> dict[str, dict[str, int]]:
    """Each word's count: the last 24 hours or so (whole hours), and the 30 days kept."""
    day = timezone.now() - timedelta(hours=24)
    last_day: dict[str, int] = {}
    last_30_days: dict[str, int] = {}
    for word, hour, n in ServerCount.objects.order_by("word").values_list(
        "word", "hour", "n"
    ):
        last_30_days[word] = last_30_days.get(word, 0) + n
        if hour >= day:
            last_day[word] = last_day.get(word, 0) + n
    return {"last_day": last_day, "last_30_days": last_30_days}
