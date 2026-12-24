"""The last day in a few words, and how full the database is, for the deep health answer (``apps.core.health``).

The answer is public, so words only: ``game_ended`` is ``yes`` or ``no``; ``storage`` is ``_room``'s; the
others are ``none``, ``some`` or ``many`` (``MANY`` and more). No number, no kind of tap (a night
action would say what somebody did), no build, no hour. It sets off nothing by itself,
and what phones send is open to anyone, so it is a hint, never a proof.

Anybody may ask, as often as they like: the database adds up and hands over one row.
"""

from __future__ import annotations

from django.db import connection

from .models import FieldSummary, ServerCount

MANY = 10
PLAN = (
    1024**3
)  # bytes the free plan holds, per branch; only our own database is counted

_SQL = f"""
    WITH day AS (
      SELECT body FROM {FieldSummary._meta.db_table}
      WHERE received_at >= STATEMENT_TIMESTAMP() - INTERVAL '24 hours'
    ), taps AS (
      SELECT SUM(COALESCE((t.value->>'lost')::int, 0))
             - SUM(COALESCE((t.value->>'landed')::int, 0)) AS never
      FROM day, jsonb_each(COALESCE(day.body->'lost_taps', '{{}}'::jsonb)) t
      GROUP BY t.key
    )
    SELECT
      EXISTS (SELECT 1 FROM day WHERE body->>'end' = 'end_board'),
      (SELECT SUM(n) FROM {ServerCount._meta.db_table}
       WHERE hour >= STATEMENT_TIMESTAMP() - INTERVAL '24 hours'),
      (SELECT SUM(COALESCE((f.value->>'no_answer')::int, 0)
                  + COALESCE((f.value->>'server_error')::int, 0))
       FROM day, jsonb_each(COALESCE(day.body->'failed', '{{}}'::jsonb)) f),
      (SELECT SUM(GREATEST(never, 0)) FROM taps),
      pg_database_size(current_database())
"""  # noqa: S608 (the table names from the models)


def _word(n: int | None) -> str:
    return "none" if not n else "some" if n < MANY else "many"


def _room(size: int) -> str:
    """``storage``: a word long before the plan's end, for the owner to act on."""
    if size >= 0.8 * PLAN:
        return "nearly full"
    return "over half" if size >= 0.5 * PLAN else "plenty"


def last_day() -> dict[str, str]:
    with connection.cursor() as cursor:
        cursor.execute(_SQL)
        ((ended, server, requests, taps, size),) = cursor.fetchall()
    return {
        "game_ended": "yes" if ended else "no",
        "server_failures": _word(server),
        "requests_failed": _word(requests),
        "taps_lost": _word(taps),
        "storage": _room(size),
    }
