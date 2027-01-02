"""The phones' speed summaries in, and the owner's report out.

``POST /api/observe/summary/``: one summary (``summary.py``), via
a keepalive request or ``navigator.sendBeacon``: ``text/plain`` (so the browser asks no preflight),
JSON inside, at most ``MOST_BYTES``. No account: a beacon carries none, and the row
must not name one. Limited per address (``field_summary``). Each one kept stamps the
hour it came in (the database's clock, no finer) and clears, in one statement, what is
older than ``KEEP_DAYS`` and all but the newest ``KEEP_ROWS``.

``GET /api/observe/report/?last=N`` merges the last N summaries (``report.py``),
split per build, renderer and device class. Optional ``commit``, ``renderer`` and
``end`` filters apply before counting N. ``groups`` limits the groups returned.
Only the owner can read it. A summary sent mid-game says which screens and controls one phone
used, which can tell what it did at night, so the report is never public: it answers
only a request carrying the ``FIELD_REPORT_KEY`` environment variable's value in the
``X-Field-Report-Key`` header (``just field-report`` sends it from its own
environment). With the variable unset, or any other key, it answers 404, as if there
were no such page: closed by default, the summaries still kept.
"""

from __future__ import annotations

import hmac
import json
import re

from django.conf import settings
from django.db.models import Q

from rest_framework import status
from rest_framework.permissions import AllowAny
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.core.throttles import ClientAddressThrottle

from . import counts, diary, rehearsal, report, storage
from .summary import ENDS, RENDERERS, clean

MOST_BYTES = 8_192
DELIVERY_ID = re.compile(r"[0-9a-f]{32}")
DEFAULT_ROWS = 30
MOST_ROWS = 60
MOST_GROUPS = 12
MOST_EVENINGS = 20
KEY_HEADER = "HTTP_X_FIELD_REPORT_KEY"
COMMIT_PREFIX = re.compile(r"[0-9a-f]{1,40}")


class FieldSummaryThrottle(ClientAddressThrottle):
    """Its own allowance: a room of tables shares one address."""

    scope = "field_summary"


class FieldReportThrottle(ClientAddressThrottle):
    """The owner's reads, apart from the room's summaries."""

    scope = "field_report"


class SummaryView(APIView):
    authentication_classes: list = []
    permission_classes = [AllowAny]
    throttle_classes = [FieldSummaryThrottle]

    def post(self, request: Request) -> Response:
        raw = request.body
        if len(raw) > MOST_BYTES:
            return Response(
                {"code": "too_large"}, status=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE
            )
        delivery_id = None
        try:
            data = json.loads(raw)
            kept = clean(data)
            if kept is not None and "delivery_id" in data:
                delivery_id = data["delivery_id"]
                if not isinstance(delivery_id, str) or not DELIVERY_ID.fullmatch(
                    delivery_id
                ):
                    kept = None
        except ValueError, UnicodeDecodeError, RecursionError:
            kept = None
        if kept is None:
            return Response({"code": "bad_request"}, status=status.HTTP_400_BAD_REQUEST)
        summary, device = kept
        storage.save_summary(summary, device, delivery_id)
        return Response(status=status.HTTP_204_NO_CONTENT)


def owner_asks(request: Request) -> bool:
    """The request carries the owner's key, and a key is set."""
    key = getattr(settings, "FIELD_REPORT_KEY", "")
    given = request.META.get(KEY_HEADER, "")
    return bool(key) and hmac.compare_digest(given.encode(), key.encode())


class ReportView(APIView):
    authentication_classes: list = []
    permission_classes = [AllowAny]
    throttle_classes = [FieldReportThrottle]

    def get(self, request: Request) -> Response:
        if not owner_asks(request):
            return Response({"detail": "Not found."}, status=status.HTTP_404_NOT_FOUND)
        params = request.query_params
        try:
            last = int(params.get("last", DEFAULT_ROWS))
            groups = int(params.get("groups", report.MOST_GROUPS))
        except ValueError:
            return Response({"code": "bad_request"}, status=status.HTTP_400_BAD_REQUEST)
        last = max(1, min(last, MOST_ROWS))
        groups = max(1, min(groups, MOST_GROUPS))
        storage.keep_clearing()  # for rows older than the clearing itself
        rows = storage.kept()
        only: dict[str, str] = {}
        if commit := params.get("commit", ""):
            if not COMMIT_PREFIX.fullmatch(commit):
                return Response(
                    {"code": "bad_request"}, status=status.HTTP_400_BAD_REQUEST
                )
            only["commit"] = commit
            rows = rows.filter(commit__startswith=commit)
        if renderer := params.get("renderer", ""):
            if renderer not in (*RENDERERS, report.UNKNOWN):
                return Response(
                    {"code": "bad_request"}, status=status.HTTP_400_BAD_REQUEST
                )
            only["renderer"] = renderer
            rows = rows.filter(
                Q(body__env__renderer__isnull=True)
                if renderer == report.UNKNOWN
                else Q(body__env__renderer=renderer)
            )
        if end := params.get("end", ""):
            if end not in ENDS:
                return Response(
                    {"code": "bad_request"}, status=status.HTTP_400_BAD_REQUEST
                )
            only["end"] = end
            rows = rows.filter(body__end=end)
        # ``server``: what the server counted of itself over the last 30 days
        # (``counts.py``: a closed word and a number, no ids).
        built = report.build(rows[:last], groups)
        return Response(
            {
                **built,
                "filter": only,
                "server": counts.totals(),
                "would_have_rung": rehearsal.would_have_rung(),
            }
        )


class DiaryView(APIView):
    """``GET /api/observe/diary/?last=N``: the newest N evenings (``diary.py``), behind
    the same key as the report."""

    authentication_classes: list = []
    permission_classes = [AllowAny]
    throttle_classes = [FieldReportThrottle]

    def get(self, request: Request) -> Response:
        if not owner_asks(request):
            return Response({"detail": "Not found."}, status=status.HTTP_404_NOT_FOUND)
        try:
            last = int(request.query_params.get("last", 1))
        except ValueError:
            return Response({"code": "bad_request"}, status=status.HTTP_400_BAD_REQUEST)
        kept = diary.evenings(max(1, min(last, MOST_EVENINGS)))
        return Response({"evenings": kept})
