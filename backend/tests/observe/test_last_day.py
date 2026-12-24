"""The last day's words in the public health answer: true, and never more than words."""

from __future__ import annotations

from datetime import timedelta
from typing import Any
from unittest.mock import patch

from django.db import connection
from django.utils import timezone

import pytest

from apps.observe import counts
from apps.observe.last_day import MANY, _room, last_day
from apps.observe.models import FieldSummary, ServerCount

from .summaries import summary

pytestmark = pytest.mark.django_db

VOTE = "POST /api/onuw/games/·/vote/"


def _sent(hours_ago: int = 1, **parts: Any) -> None:
    FieldSummary.objects.create(
        body=summary() | {"failed": {}, "lost_taps": {}} | parts,
        commit="faf62a1",
        device="android chrome",
        received_at=timezone.now() - timedelta(hours=hours_ago),
    )


def test_a_quiet_day_a_good_evening_and_one_with_trouble_read_apart() -> None:
    quiet = {
        "game_ended": "no",
        "server_failures": "none",
        "requests_failed": "none",
        "taps_lost": "none",
        "storage": "plenty",
    }
    _sent(hours_ago=30, lost_taps={"vote": {"lost": 50}})
    ServerCount.objects.create(
        word="timer_failed", hour=timezone.now() - timedelta(hours=30), n=5
    )
    _sent(end="hidden")
    assert last_day() == quiet

    _sent()
    assert last_day() == {**quiet, "game_ended": "yes"}

    _sent(failed={VOTE: {"no_answer": MANY - 1, "server_error": 1}})
    _sent(lost_taps={"choose": {"lost": 1}})
    counts.add("timer_failed")
    assert last_day() == {
        "game_ended": "yes",
        "server_failures": "some",
        "requests_failed": "many",
        "taps_lost": "some",
        "storage": "plenty",
    }


def test_a_tap_that_landed_later_was_not_lost_even_if_two_summaries_say_so() -> None:
    _sent(lost_taps={"vote": {"lost": 1}})
    _sent(lost_taps={"vote": {"landed": 1}})
    assert last_day()["taps_lost"] == "none"


def test_the_public_words_never_say_which_tap_or_which_request() -> None:
    _sent(lost_taps={"choose": {"lost": 12}}, failed={VOTE: {"no_answer": 3}})
    words = {"yes", "no", "none", "some", "many", "plenty"}
    assert set(last_day().values()) <= words


def test_one_kind_that_landed_does_not_hide_another_that_never_did() -> None:
    _sent(lost_taps={"choose": {"lost": 1}, "vote": {"landed": 1}})
    assert last_day()["taps_lost"] == "some"


def test_whatever_was_sent_the_open_answer_fetches_one_row() -> None:
    for _ in range(5):
        _sent(lost_taps={"vote": {"lost": 1}}, failed={VOTE: {"no_answer": 1}})
    fetched = []

    def watch(execute, sql, params, many, context):
        result = execute(sql, params, many, context)
        fetched.append(context["cursor"].rowcount)
        return result

    with connection.execute_wrapper(watch):
        last_day()
    assert fetched == [1], "Fix: add up in the database, hand over one row"


@pytest.mark.parametrize(
    ("full", "word"),
    [(0.49, "plenty"), (0.5, "over half"), (0.79, "over half"), (0.8, "nearly full")],
)
def test_the_storage_word_comes_before_the_plan_is_full(full: float, word: str) -> None:
    with connection.cursor() as cursor:
        cursor.execute("SELECT pg_database_size(current_database())")
        ((size,),) = cursor.fetchall()
    with patch("apps.observe.last_day.PLAN", size / (full + 0.001)):
        assert last_day()["storage"] == word


def test_the_plan_is_one_gigabyte() -> None:
    assert _room(100 * 1024**2) == "plenty"
    assert _room(900 * 1024**2) == "nearly full"
