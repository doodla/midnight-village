"""Delivery receipts and speed samples must commit together, including on retries."""

import hashlib
import json
import threading
from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from unittest.mock import patch

from django.db import DatabaseError, connection
from django.db.models.functions import Now
from django.test import override_settings
from django.urls import reverse

import pytest
from rest_framework.test import APIClient

from apps.observe import storage, views
from apps.observe.models import DeliveryReceipt, FieldSummary

from .summaries import summary
from .test_views import KEY, SUMMARY, beacon, read_report

pytestmark = [pytest.mark.integration, pytest.mark.django_db]

FIRST = "0123456789abcdef" * 2
SECOND = "abcdef0123456789" * 2


@override_settings(FIELD_REPORT_KEY=KEY)
def test_a_lost_reply_can_be_retried_without_recounting_the_vote() -> None:
    sent = summary(delivery_id=FIRST, vote_transport={"lock": {"accepted": 1}})
    assert beacon(sent) == 204
    assert beacon(sent) == 204
    row = FieldSummary.objects.get()
    assert "delivery_id" not in row.body
    receipt = DeliveryReceipt.objects.get()
    assert bytes(receipt.digest) == hashlib.sha256(FIRST.encode()).digest()
    assert (receipt.hour.minute, receipt.hour.second, receipt.hour.microsecond) == (
        0,
        0,
        0,
    )
    assert FIRST not in str(receipt)
    report = read_report().json()
    assert report["summaries"] == 1
    assert report["vote_transport"]["by"]["lock"]["accepted"] == 1
    assert FIRST not in json.dumps(report)
    assert receipt.digest.hex() not in json.dumps(report)


def test_disconnect_checkpoint_can_be_counted_separately() -> None:
    assert beacon(summary(delivery_id=FIRST, end="disconnect")) == 204
    assert FieldSummary.objects.get().body["end"] == "disconnect"


def test_identical_samples_from_separate_deliveries_or_old_apps_all_count() -> None:
    for sent in (
        summary(delivery_id=FIRST),
        summary(delivery_id=SECOND),
        summary(),
        summary(),
    ):
        assert beacon(sent) == 204
    assert FieldSummary.objects.count() == 4
    assert DeliveryReceipt.objects.count() == 2


@pytest.mark.parametrize(
    "bad",
    [
        None,
        False,
        1,
        {},
        [],
        "",
        FIRST[:-1],
        FIRST + "0",
        FIRST + "\n",
        FIRST.upper(),
        "z" * 32,
    ],
)
def test_a_bad_delivery_id_is_refused_before_saving(bad: object) -> None:
    assert beacon(summary(delivery_id=bad)) == 400
    assert not DeliveryReceipt.objects.exists()
    assert not FieldSummary.objects.exists()


def test_invalid_payload_cannot_reserve_a_receipt() -> None:
    assert beacon({"delivery_id": FIRST, "v": 1}) == 400
    assert beacon(summary(delivery_id=FIRST, padding="x" * views.MOST_BYTES)) == 413
    assert not DeliveryReceipt.objects.exists()
    assert beacon(summary(delivery_id=FIRST)) == 204
    assert FieldSummary.objects.count() == 1


def test_a_failed_save_never_acknowledges_or_blocks_a_retry() -> None:
    sent = summary(delivery_id=FIRST)
    with patch.object(FieldSummary.objects, "create", side_effect=DatabaseError):
        response = APIClient(raise_request_exception=False).post(
            reverse(SUMMARY), json.dumps(sent), content_type="text/plain"
        )
    assert response.status_code >= 500
    assert not DeliveryReceipt.objects.exists()
    assert beacon(sent) == 204
    assert FieldSummary.objects.count() == 1


@pytest.mark.django_db(transaction=True)
def test_two_tabs_replaying_the_same_report_at_once_both_get_a_receipt() -> None:
    together = threading.Barrier(2, timeout=10)
    claim = storage._claim_delivery

    def arrive(key: str) -> bool:
        together.wait()
        return claim(key)

    def replay() -> int:
        try:
            return beacon(summary(delivery_id=FIRST))
        finally:
            connection.close()

    with (
        patch.object(storage, "_claim_delivery", arrive),
        ThreadPoolExecutor(max_workers=2) as pool,
    ):
        requests = [pool.submit(replay) for _ in range(2)]
        assert [r.result(timeout=20) for r in requests] == [204, 204]
    assert FieldSummary.objects.count() == DeliveryReceipt.objects.count() == 1


def test_receipts_outlast_row_eviction_but_age_out(monkeypatch) -> None:
    monkeypatch.setattr(storage, "KEEP_ROWS", 1)
    assert beacon(summary(delivery_id=FIRST)) == 204
    first = DeliveryReceipt.objects.get()
    DeliveryReceipt.objects.filter(pk=first.pk).update(hour=Now() - timedelta(hours=25))
    assert beacon(summary(delivery_id=SECOND)) == 204
    newest = FieldSummary.objects.get().pk
    assert beacon(summary(delivery_id=FIRST)) == 204
    assert FieldSummary.objects.get().pk == newest
    assert DeliveryReceipt.objects.count() == 2
    DeliveryReceipt.objects.filter(pk=first.pk).update(hour=Now() - timedelta(hours=49))
    assert beacon(summary(delivery_id=SECOND)) == 204
    assert DeliveryReceipt.objects.get().pk != first.pk


@pytest.mark.parametrize(
    "counters",
    [
        {"vote_transport": {"lock": {"accepted": 1}}},
        {"lost_taps": {"vote": {"landed": 1}}},
        {"socket": {"events": 0, "opened": 0, "dropped": 2}},
    ],
)
def test_a_late_reply_after_the_tab_hid_is_kept(counters) -> None:
    assert beacon({"v": 1, **counters}) == 204
    body = FieldSummary.objects.get().body
    assert all(body[key] == value for key, value in counters.items())


@pytest.mark.parametrize(
    "counters",
    [
        {"vote_transport": {"lock": {"accepted": 0}}},
        {"vote_transport": {"lock": {"target": 1}}},
        {"lost_taps": {"vote": {"landed": -1}}},
        {"lost_taps": {"Ana": {"lost": 1}}},
    ],
)
def test_only_known_positive_counts_can_stand_alone(counters) -> None:
    assert beacon({"v": 1, **counters}) == 400
    assert not FieldSummary.objects.exists()
