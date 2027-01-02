"""What the server counts of itself for the owner's report (``ServerCount``).

``add(word)`` is one statement: this hour's row of ``word`` (the database's clock)
made or raised by one. Only words of ``vocabulary.SERVER_COUNTS``; no ids. Rows
older than 30 days go with the next count of their word, and are never reported.
"""

from __future__ import annotations

import logging
import sys
import threading
from datetime import timedelta
from typing import Any

from django.db import InterfaceError, OperationalError, connection
from django.utils import timezone

from apps.core.timers import release_connections

from .models import ServerCount
from .vocabulary import SERVER_COUNTS

logger = logging.getLogger(__name__)

KEEP_DAYS = 30
PATIENCE = 0.3  # seconds a failed request's answer waits for its count
AT_ONCE = 4  # counts under way together; with a database that hangs, the rest are lost
_counting = threading.BoundedSemaphore(AT_ONCE)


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


def on_request_exception(**_: Any) -> None:
    """Django answers 500, and a phone waits for that answer: at most ``PATIENCE`` for
    the count, which goes on alone or is lost. An address that is not ours is a 404,
    which Django never tells."""
    error = sys.exc_info()[1]
    if connection.in_atomic_block:  # a test's transaction: only this thread sees it
        on_failure(word="request_failed", error=error)
        return
    if not _counting.acquire(blocking=False):
        return

    def count() -> None:
        try:
            on_failure(word="request_failed", error=error)
        finally:
            _counting.release()

    thread = threading.Thread(target=count, name="count-a-failure", daemon=True)
    try:
        thread.start()
    except RuntimeError:  # no thread to be had: this count is lost, the next is not
        _counting.release()
        logger.warning("Could not count a failed request: no thread")
        return
    thread.join(PATIENCE)


def _unreachable(error: BaseException | None) -> bool:
    """The database is down, full or out of patience, unless its code is one of a
    database that answers: a deadlock (40), a lock not had (55), a query cut short."""
    if not isinstance(error, OperationalError | InterfaceError):
        return False
    code = getattr(error.__cause__, "sqlstate", None) or ""
    return not (code[:2] in ("40", "55") or code == "57014")


def totals() -> dict[str, dict[str, int]]:
    """Each word's count: the last 24 hours or so (whole hours), and the 30 days kept."""
    now = timezone.now()
    day = now - timedelta(hours=24)
    kept = ServerCount.objects.filter(hour__gte=now - timedelta(days=KEEP_DAYS))
    last_day: dict[str, int] = {}
    last_30_days: dict[str, int] = {}
    for word, hour, n in kept.order_by("word").values_list("word", "hour", "n"):
        last_30_days[word] = last_30_days.get(word, 0) + n
        if hour >= day:
            last_day[word] = last_day.get(word, 0) + n
    return {"last_day": last_day, "last_30_days": last_30_days}
