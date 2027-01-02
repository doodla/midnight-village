"""Atomic persistence and retention for sanitized field reports.

Players are told "Deleted after 30 days", so it holds when nobody plays too: a timer
(``clear_old``) deletes what is old and sets itself again while anything is left. With
nobody playing it wakes the database once a day at most, and not at all for an empty
table. A day's first report sets it afresh, so a message that was lost is replaced and
the newest server takes it over.
"""

import hashlib
import logging
from datetime import timedelta
from typing import Any

from django.db import connection, transaction
from django.db.models import DateTimeField, Min, Q, QuerySet
from django.db.models.functions import Now, Trunc
from django.utils import timezone

from apps.core import timers
from apps.core.models import ScheduledTimer

from .models import DeliveryReceipt, FieldSummary, ServerCount

logger = logging.getLogger(__name__)

KEEP_DAYS = 30
KEEP_ROWS = 2_000
RECEIPT_HOURS = 48

CLEAR_KEY = "observe:clear_old"
DAY = timedelta(days=1)
# A day early, so what is found a day later is still inside ``KEEP_DAYS``.
CLEAR_AFTER = timedelta(days=KEEP_DAYS) - DAY
LONGEST_WAIT = timedelta(days=6)  # the queue holds a message for seven
TRY_AGAIN_AFTER = timedelta(minutes=5)  # one that could not be sent


def _claim_delivery(delivery_id: str) -> bool:
    """Only the first writer may store this summary, even across instances.

    The unique insert waits for a racing transaction. If saving its summary
    fails, the claim rolls back too and the waiting writer can take over.
    Keep receipts beyond the app's 24 h retry window, even if a busy day
    pushes the summary itself out of the newest KEEP_ROWS.
    """
    table = DeliveryReceipt._meta.db_table
    sql = f"""
        WITH gone AS (
          DELETE FROM {table}
          WHERE hour < STATEMENT_TIMESTAMP() - make_interval(hours => %s)
        )
        INSERT INTO {table} (digest, hour)
        VALUES (%s, date_trunc('hour', STATEMENT_TIMESTAMP()))
        ON CONFLICT (digest) DO NOTHING
    """  # noqa: S608 (model table name, values as parameters)
    with connection.cursor() as cursor:
        cursor.execute(
            sql, [RECEIPT_HOURS, hashlib.sha256(delivery_id.encode()).digest()]
        )
        return cursor.rowcount == 1


def save_summary(summary: dict[str, Any], device: str, delivery_id: str | None) -> None:
    """Return only after saving the report or recognizing a previous save."""
    _save(summary, device, delivery_id)
    keep_clearing()


@transaction.atomic
def _save(summary: dict[str, Any], device: str, delivery_id: str | None) -> None:
    if delivery_id is not None and not _claim_delivery(delivery_id):
        return
    row = FieldSummary.objects.create(
        received_at=Trunc(Now(), "hour", output_field=DateTimeField()),
        commit=summary["commit"],
        device=device,
        body=summary,
    )
    FieldSummary.objects.filter(
        Q(received_at__lt=Now() - timedelta(days=KEEP_DAYS))
        | Q(id__lte=row.id - KEEP_ROWS)
    ).delete()


def kept() -> QuerySet[FieldSummary]:
    """The reports young enough to be read."""
    return FieldSummary.objects.filter(
        received_at__gte=timezone.now() - timedelta(days=KEEP_DAYS)
    )


def keep_clearing() -> None:
    """Set the clearing's timer unless that was done today. Never raises: the report
    that came with it is saved."""
    try:
        with transaction.atomic():
            # One due may be firing now, and may not have seen this report.
            sent = Q(published_at__isnull=False, scheduled_at__gt=Now() - DAY)
            just_tried = Q(scheduled_at__gt=Now() - TRY_AGAIN_AFTER)
            row = ScheduledTimer.objects.filter(key=CLEAR_KEY)
            if row.filter(sent | just_tried, due_at__gt=Now()).exists():
                return
            on_its_way = row.values_list("token", flat=True).first() or ""
            wait = _next_clearing()
        if wait is not None:
            # A minute at least, for the other phones of a table to find it set.
            soon = max(wait, timedelta(minutes=1)).total_seconds()
            timers.schedule(CLEAR_KEY, soon, "clear_old", token=on_its_way)
    except Exception:
        logger.exception("Could not set the clearing of old reports")


def _next_clearing() -> timedelta | None:
    """How long until the oldest row is due to go; None when there is no row."""
    oldest = [
        FieldSummary.objects.aggregate(at=Min("received_at"))["at"],
        ServerCount.objects.aggregate(at=Min("hour"))["at"],
    ]
    left = [at + CLEAR_AFTER - timezone.now() for at in oldest if at is not None]
    return min(max(min(left), timedelta(0)), LONGEST_WAIT) if left else None


@timers.job("clear_old")
def clear_old() -> None:
    old = Now() - CLEAR_AFTER
    FieldSummary.objects.filter(received_at__lte=old).delete()
    ServerCount.objects.filter(hour__lte=old).delete()
    DeliveryReceipt.objects.filter(
        hour__lt=Now() - timedelta(hours=RECEIPT_HOURS)
    ).delete()
    wait = _next_clearing()
    if wait is not None:
        timers.schedule_next(CLEAR_KEY, max(wait, DAY).total_seconds(), "clear_old")
