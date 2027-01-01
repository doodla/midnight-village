"""Atomic persistence and retention for sanitized field reports."""

import hashlib
from datetime import timedelta
from typing import Any

from django.db import connection, transaction
from django.db.models import DateTimeField, Q
from django.db.models.functions import Now, Trunc

from .models import DeliveryReceipt, FieldSummary

KEEP_DAYS = 30
KEEP_ROWS = 2_000
RECEIPT_HOURS = 48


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


@transaction.atomic
def save_summary(summary: dict[str, Any], device: str, delivery_id: str | None) -> None:
    """Return only after saving the report or recognizing a previous save."""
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
