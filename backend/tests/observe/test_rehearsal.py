"""How often an alarm raised by play would have rung: from what is kept, telling nobody."""

from __future__ import annotations

import importlib.util
from datetime import UTC, datetime, timedelta
from pathlib import Path
from typing import Any
from unittest.mock import patch

import pytest

from apps.observe import rehearsal, report
from apps.observe.models import FieldSummary, ServerCount

from .summaries import summary

pytestmark = pytest.mark.django_db

SCRIPT = Path(__file__).resolve().parents[3] / "tool" / "field_report.py"
NOON = datetime(2026, 12, 20, 12, tzinfo=UTC)
READY = "POST /api/onuw/games/·/ready/"
BROKE = {"failed": {READY: {"server_error": 1}}}
OFFLINE = {"failed": {READY: {"no_answer": 4}}}
LOST = {"lost_taps": {"vote": {"lost": 2, "landed": 1}}}
LANDED = {"lost_taps": {"vote": {"lost": 1, "landed": 1}, "ready": {"landed": 1}}}


@pytest.fixture(autouse=True)
def _the_day_after():
    with patch.object(rehearsal.timezone, "now", return_value=NOON + timedelta(days=1)):
        yield


def sent(*over: dict[str, Any], hours_ago: int = 0, end: str = "end_board") -> None:
    for more in over:
        body = {"end": end} | summary()
        for part in ("failed", "lost_taps"):
            body.pop(part, None)
        FieldSummary.objects.create(
            received_at=NOON - timedelta(hours=hours_ago),
            body=body | {"end": end} | more,
        )


def failed(word: str, n: int, hours_ago: int = 0) -> None:
    hour = NOON - timedelta(hours=hours_ago)
    ServerCount.objects.create(word=word, hour=hour, n=n)


def rang(n: int = 3) -> dict[str, int]:
    return rehearsal.would_have_rung()["at"][str(n)]


def test_the_servers_own_failures_ring_together_within_one_hour_only() -> None:
    failed("timer_failed", 2)
    assert rang() == {"days": 0, "server": 0, "phones": 0}
    failed("socket_failed", 1, hours_ago=1)
    assert rang()["server"] == 0, "another hour"
    failed("request_failed", 1)
    assert rang() == {"days": 1, "server": 1, "phones": 0}
    assert rang(2)["server"] == 1
    assert rang(5)["server"] == 0


def test_phones_ring_for_the_servers_fault_or_a_tap_that_never_landed() -> None:
    sent(BROKE, LOST, OFFLINE, OFFLINE, LANDED, {})
    assert rang()["phones"] == 0
    assert rang(2)["phones"] == 1
    sent(BROKE | LOST)
    assert rang() == {"days": 1, "server": 0, "phones": 1}
    sent(BROKE | LOST)
    assert rang(5)["phones"] == 0, "one summary counts once"


def test_it_rings_once_a_day_whoever_rang_it() -> None:
    failed("timer_failed", 9)
    failed("timer_failed", 9, hours_ago=2)
    sent(BROKE, BROKE, BROKE, hours_ago=3)
    assert rang() == {"days": 1, "server": 1, "phones": 1}
    failed("timer_failed", 9, hours_ago=30)
    assert rang() == {"days": 2, "server": 2, "phones": 1}


def test_only_the_last_30_days_and_how_much_was_played_in_them() -> None:
    failed("timer_failed", 9, hours_ago=24 * 30)
    sent(BROKE, BROKE, BROKE, hours_ago=24 * 30)
    sent({}, {}, {})
    sent({}, hours_ago=24)
    sent({}, hours_ago=48, end="hidden")
    got = rehearsal.would_have_rung()
    assert (got["summaries_at_game_end"], got["days_played"]) == (4, 2)
    assert {at["days"] for at in got["at"].values()} == {0}


def test_the_owners_report_says_it_in_words_and_counts_only() -> None:
    failed("timer_failed", 3)
    sent(BROKE | LOST)
    got = rehearsal.would_have_rung()
    assert set(got) == {"summaries_at_game_end", "days_played", "at"}

    spec = importlib.util.spec_from_file_location("field_report", SCRIPT)
    assert spec and spec.loader
    tool = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(tool)
    line = "  at 3 in one hour: on 1 days (the server's own failures 1, phones' 0)"
    rows = FieldSummary.objects.order_by("-id")
    for built in (report.build([]), report.build(rows)):
        assert line in tool.text({**built, "would_have_rung": got})
        assert "only tried out" not in tool.text(built), "a server from before it"
