"""Players are told "Deleted after 30 days": true at a server nobody plays on, too."""

import threading
from datetime import timedelta
from unittest.mock import patch

from django.db import DatabaseError, connection
from django.db.models.functions import Now
from django.test import override_settings
from django.utils import timezone

import pytest

from apps.core import queue_worker, timers
from apps.core.models import ScheduledTimer
from apps.observe import counts, storage
from apps.observe.models import DeliveryReceipt, FieldSummary, ServerCount

from .summaries import summary
from .test_views import KEY, beacon, read_report

pytestmark = [
    pytest.mark.integration,
    pytest.mark.uses_timers,
    pytest.mark.django_db(transaction=True),
]
DAY = timedelta(days=1)


@pytest.fixture
def sent(settings):
    """The waits the queue was asked for."""
    settings.ONUW_TIMER_BACKEND = "vercel_queue"
    waits: list[timedelta] = []
    previous = timers.set_queue_sender(
        lambda _topic, _payload, delay: waits.append(timedelta(seconds=delay))
    )
    yield waits
    timers.set_queue_sender(previous)
    for key in list(timers._registry):
        timers.cancel(key)


def passes(wait: timedelta) -> None:
    """Time passes for every row, and the timer fires if it is due."""
    for model, field in (
        (FieldSummary, "received_at"),
        (ServerCount, "hour"),
        (DeliveryReceipt, "hour"),
        (ScheduledTimer, "due_at"),
    ):
        for row in model.objects.all():
            model.objects.filter(pk=row.pk).update(
                **{field: getattr(row, field) - wait}
            )
    for row in ScheduledTimer.objects.filter(due_at__lte=Now()):
        assert timers.fire(row.key, row.token).status == "ran"


def test_with_nobody_playing_every_report_is_gone_within_thirty_days(sent) -> None:
    assert beacon(summary(delivery_id="ab" * 16)) == 204
    counts.add("request_failed")
    days = 0
    while FieldSummary.objects.exists():
        passes(DAY)
        days += 1
        assert days <= storage.KEEP_DAYS

    assert days >= storage.KEEP_DAYS - 2, "deleted too early"
    assert not ServerCount.objects.exists()
    assert not DeliveryReceipt.objects.exists()
    assert not ScheduledTimer.objects.exists(), "nothing wakes an empty table"
    assert all(wait >= DAY for wait in sent), "more than once a day"
    assert all(wait <= storage.LONGEST_WAIT for wait in sent)


def test_a_younger_report_waits_for_its_own_day(sent) -> None:
    beacon(summary())
    passes(20 * DAY)
    beacon(summary())
    for _ in range(storage.KEEP_DAYS - 20):
        passes(DAY)
    assert FieldSummary.objects.count() == 1
    assert ScheduledTimer.objects.count() == 1


def test_more_reports_set_no_more_timers(sent) -> None:
    for _ in range(3):
        beacon(summary())
    assert len(sent) == 1


def test_a_days_first_report_sets_it_afresh(sent) -> None:
    """A lost message is replaced, and a new server takes the clearing over."""
    beacon(summary())
    ScheduledTimer.objects.update(scheduled_at=Now() - DAY)
    beacon(summary())
    beacon(summary())
    assert len(sent) == 2


def falls_due() -> dict[str, str]:
    """The clearing's message, due now, as the queue delivers it."""
    ScheduledTimer.objects.update(due_at=Now())
    row = ScheduledTimer.objects.get()
    return {"key": row.key, "token": row.token}


def test_a_clearing_that_cannot_send_the_next_is_delivered_again(sent) -> None:
    beacon(summary())
    FieldSummary.objects.update(received_at=Now() - 12 * DAY)
    message = falls_due()
    with (
        patch.object(timers, "_queue_sender", side_effect=ConnectionError("down")),
        pytest.raises(ConnectionError),
    ):
        queue_worker.handle_message(message)

    assert queue_worker.handle_message(message) == "ran"
    assert len(sent) == 2
    assert ScheduledTimer.objects.get().published_at


def test_a_message_on_its_way_still_clears_when_a_later_send_fails(sent) -> None:
    beacon(summary())
    row = ScheduledTimer.objects.get()
    ScheduledTimer.objects.update(scheduled_at=Now() - DAY)
    with patch.object(timers, "_queue_sender", side_effect=ConnectionError("down")):
        beacon(summary())
    falls_due()
    assert queue_worker.handle_message({"key": row.key, "token": row.token}) == "ran"


@pytest.mark.parametrize("error", [None, ConnectionError("down")])
def test_a_table_whose_clearing_is_due_sends_one_message(sent, error) -> None:
    beacon(summary())
    FieldSummary.objects.update(received_at=Now() - 29 * DAY)
    ScheduledTimer.objects.update(scheduled_at=Now() - DAY)
    with patch.object(timers, "_queue_sender", side_effect=error) as sender:
        for _ in range(4):
            beacon(summary())
    assert sender.call_count == 1


def test_a_report_during_the_clearing_gets_a_timer(sent) -> None:
    """The clearing did not see it, and its timer is going: it sets its own."""
    beacon(summary())
    FieldSummary.objects.update(received_at=Now() - 29 * DAY)
    message = falls_due()
    threads: list[threading.Thread] = []
    looks = storage._next_clearing

    def report() -> None:
        beacon(summary())
        connection.close()

    def looks_then_a_report_comes() -> timedelta | None:
        found = looks()
        if not threads:
            threads.append(threading.Thread(target=report))
            threads[0].start()
            threads[0].join(1)
        return found

    with patch.object(storage, "_next_clearing", looks_then_a_report_comes):
        assert queue_worker.handle_message(message) == "ran"
        threads[0].join(10)
    assert FieldSummary.objects.count() == 1
    assert ScheduledTimer.objects.exists()


def test_a_worker_that_saved_no_report_knows_the_job(sent) -> None:
    assert "apps.observe.storage" in timers.JOB_MODULES


def test_reports_hours_apart_do_not_wake_it_twice_in_a_day(sent) -> None:
    for hours in (0, 1, 5):
        beacon(summary())
        newest = FieldSummary.objects.latest("pk").pk
        FieldSummary.objects.filter(pk=newest).update(
            received_at=Now() - 29 * DAY + timedelta(hours=hours)
        )
    assert queue_worker.handle_message(falls_due()) == "ran"
    assert sent[-1] >= DAY
    passes(sent[-1])
    assert not FieldSummary.objects.exists(), "all gone by their thirtieth day"


def test_a_report_is_saved_whatever_happens_to_its_timer(sent) -> None:
    with patch.object(timers, "_queue_sender", side_effect=ConnectionError("down")):
        assert beacon(summary()) == 204
    with patch.object(timers, "schedule", side_effect=DatabaseError("gone")):
        ScheduledTimer.objects.all().delete()
        assert beacon(summary()) == 204
    assert FieldSummary.objects.count() == 2


def test_an_evening_whose_first_send_failed_sends_it_later(sent) -> None:
    with patch.object(timers, "_queue_sender", side_effect=ConnectionError("down")):
        beacon(summary())
    beacon(summary())
    assert sent == [], "not with every report"
    ScheduledTimer.objects.update(scheduled_at=Now() - storage.TRY_AGAIN_AFTER)
    beacon(summary())
    assert len(sent) == 1


@override_settings(FIELD_REPORT_KEY=KEY)
def test_rows_from_before_the_clearing_get_it_when_the_owner_reads(sent) -> None:
    FieldSummary.objects.create(body={}, received_at=timezone.now() - 40 * DAY)
    read_report()
    assert queue_worker.handle_message(falls_due()) == "ran"
    assert not FieldSummary.objects.exists()


@override_settings(FIELD_REPORT_KEY=KEY)
def test_the_owner_reads_none_that_is_too_old(sent) -> None:
    beacon(summary())
    FieldSummary.objects.update(received_at=Now() - timedelta(days=31))
    assert read_report().json()["summaries"] == 0
