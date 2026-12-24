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
def _the_day_after_and_counted_for_long():
    with (
        patch.object(rehearsal.timezone, "now", return_value=NOON + timedelta(days=1)),
        patch.object(rehearsal, "COUNTED_FROM", NOON - timedelta(days=90)),
    ):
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


def at(n: int = 3) -> dict[str, int]:
    return rehearsal.would_have_rung()["at"][str(n)]


def rang(**days: int) -> dict[str, int]:
    return {"days": 0, "server": 0, "requests": 0, "lost_taps": 0} | days


def test_the_servers_own_failures_add_up_within_one_hour_only() -> None:
    failed("timer_failed", 2)
    failed("socket_failed", 1, hours_ago=1)
    assert at() == rang()
    failed("request_failed", 1)
    assert at() == at(2) == rang(days=1, server=1)
    assert at(5) == rang()


def test_phones_ring_for_the_servers_errors_never_for_their_own_line() -> None:
    sent(BROKE, BROKE, OFFLINE, OFFLINE, {})
    assert at() == rang()
    assert at(2) == rang(days=1, requests=1)
    sent(BROKE | LOST)
    assert at() == rang(days=1, requests=1)
    assert at(5) == rang(), "one summary counts once"


def test_lost_taps_stand_beside_it_and_do_not_ring() -> None:
    sent(LOST, LOST, LANDED)
    assert at() == rang()
    sent(OFFLINE | LOST)
    assert at() == rang(lost_taps=1)


def test_the_servers_failures_and_the_phones_are_not_added_together() -> None:
    failed("timer_failed", 2)
    sent(BROKE, BROKE)
    assert at() == rang()


def test_it_rings_once_a_day_whoever_rang_it() -> None:
    failed("timer_failed", 9)
    failed("timer_failed", 9, hours_ago=2)
    sent(BROKE, BROKE, BROKE, hours_ago=3)
    assert at() == rang(days=1, server=1, requests=1)
    failed("timer_failed", 9, hours_ago=30)
    assert at() == rang(days=2, server=2, requests=1)


def test_thirty_days_and_how_much_was_played_in_them() -> None:
    first = 24 * 28 + 12  # the first hour of the 30th day back, today's among them
    for hours_ago in (first, first + 1):
        failed("timer_failed", 9, hours_ago=hours_ago)
        sent(BROKE | LOST, BROKE | LOST, BROKE | LOST, hours_ago=hours_ago)
    sent({}, hours_ago=48, end="hidden")
    got = rehearsal.would_have_rung()
    assert got["since"].startswith("2026-11-22T00:00")
    assert (got["summaries_at_game_end"], got["days_played"]) == (3, 1)
    assert got["at"]["3"] == rang(days=1, server=1, requests=1, lost_taps=1)


def test_a_day_before_anything_was_counted_is_no_quiet_day() -> None:
    sent({}, {}, hours_ago=24)
    sent({})
    with patch.object(rehearsal, "COUNTED_FROM", NOON):
        got = rehearsal.would_have_rung()
    assert (got["summaries_at_game_end"], got["days_played"]) == (1, 1)


def test_the_owners_report_says_it_in_words_and_counts_only() -> None:
    failed("timer_failed", 3)
    sent(BROKE | LOST)
    got = rehearsal.would_have_rung()
    assert set(got) == {"since", "summaries_at_game_end", "days_played", "at"}

    spec = importlib.util.spec_from_file_location("field_report", SCRIPT)
    assert spec and spec.loader
    tool = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(tool)
    line = (
        "  3 or more in one hour: it would have rung on 1 day (the server's own failures: "
        "1 day; phones that got a server error: 0 days). Not in it, lost taps: 2 days"
    )
    got["at"]["3"]["lost_taps"] = 2
    rows = FieldSummary.objects.order_by("-id")
    for built in (report.build([]), report.build(rows)):
        assert line in tool.text({**built, "would_have_rung": got})
        assert "only tried out" not in tool.text(built), "a server from before it"
