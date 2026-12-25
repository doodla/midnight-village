"""Every answer carries ``Server-Now``: the server's time when the request arrived
(``apps/core/server_now.py``), in one form, whatever the answer is."""

import re
from datetime import UTC, datetime, timedelta

from django.conf import settings
from django.core.cache import cache
from django.http import HttpResponse
from django.test import RequestFactory
from django.utils import timezone

import pytest
from rest_framework.test import APIClient
from rest_framework.throttling import SimpleRateThrottle

from apps.core import views
from apps.core.server_now import ServerNowMiddleware
from tests.contract.recorder import START, Clock

ARRIVED = "1709844600.0"  # START, in unix seconds
HEALTH = "/api/health/"


@pytest.fixture
def clock(monkeypatch) -> Clock:
    held = Clock(START)
    monkeypatch.setattr(timezone, "now", held)
    return held


@pytest.fixture
def client() -> APIClient:
    return APIClient(raise_request_exception=False)


@pytest.mark.parametrize("work_seconds", [0, 0.4, 7])
def test_the_time_is_the_arrival_however_long_the_work_takes(
    clock: Clock, work_seconds: float
) -> None:
    def view(request):
        clock.advance(work_seconds)
        return HttpResponse("ok")

    response = ServerNowMiddleware(view)(RequestFactory().get("/"))

    assert response["Server-Now"] == ARRIVED


@pytest.mark.parametrize(
    ("moment", "header"),
    [
        (datetime(2024, 3, 7, 20, 50, tzinfo=UTC), "1709844600.0"),
        (datetime(2024, 3, 7, 20, 50, 0, 99_999, tzinfo=UTC), "1709844600.0"),
        (datetime(2024, 3, 7, 20, 50, 0, 100_000, tzinfo=UTC), "1709844600.1"),
        (datetime(2024, 3, 7, 20, 50, 0, 350_000, tzinfo=UTC), "1709844600.3"),
        (datetime(2024, 3, 7, 20, 50, 59, 999_999, tzinfo=UTC), "1709844659.9"),
    ],
)
def test_unix_seconds_with_one_decimal_rounded_down(
    clock: Clock, moment: datetime, header: str
) -> None:
    clock.now = moment

    response = ServerNowMiddleware(lambda r: HttpResponse())(RequestFactory().get("/"))

    assert response["Server-Now"] == header


def test_every_tenth_of_a_second_is_told_exactly_and_at_one_length(
    clock: Clock,
) -> None:
    view = ServerNowMiddleware(lambda r: HttpResponse())
    told = []
    for tenth in range(1000):
        clock.now = START + timedelta(milliseconds=100 * tenth)
        told.append(view(RequestFactory().get("/"))["Server-Now"])

    assert told == [f"{1709844600 + n // 10}.{n % 10}" for n in range(1000)]
    assert all(re.fullmatch(r"\d{10}\.\d", header) for header in told)


def test_it_stands_before_everything_else() -> None:
    assert settings.MIDDLEWARE[0] == "apps.core.server_now.ServerNowMiddleware"


def test_a_health_check_carries_it_and_asks_the_database_nothing(
    clock: Clock, client: APIClient
) -> None:
    # No database access is allowed in this test: a query would raise.
    response = client.get(HEALTH)

    assert (response.status_code, response["Server-Now"]) == (200, ARRIVED)
    preflight = client.options(HEALTH, HTTP_ACCESS_CONTROL_REQUEST_METHOD="GET")
    assert preflight["Server-Now"] == ARRIVED


@pytest.mark.parametrize(
    ("path", "headers", "status"),
    [
        ("/api/nowhere/", {}, 404),
        ("/api/me/table/", {}, 401),
        ("/admin/login/", {"HTTP_HOST": "elsewhere.example"}, 400),
    ],
)
def test_a_refusal_carries_it(
    clock: Clock, client: APIClient, path: str, headers: dict[str, str], status: int
) -> None:
    response = client.get(path, **headers)

    assert (response.status_code, response["Server-Now"]) == (status, ARRIVED)


def test_an_answer_to_a_crash_carries_it(
    clock: Clock, client: APIClient, monkeypatch
) -> None:
    def crash(*args, **kwargs):
        clock.advance(3)
        raise RuntimeError("a fault in a view")

    monkeypatch.setattr(views.MyTableView, "dispatch", crash)

    response = client.get("/api/me/table/")

    assert (response.status_code, response["Server-Now"]) == (500, ARRIVED)


@pytest.mark.django_db
def test_a_throttled_answer_carries_it(
    clock: Clock, client: APIClient, monkeypatch
) -> None:
    rates = {**SimpleRateThrottle.THROTTLE_RATES, "sign_up": "1/minute"}
    monkeypatch.setattr(SimpleRateThrottle, "THROTTLE_RATES", rates)
    cache.clear()
    try:
        client.post("/api/auth/guest/", {}, format="json")
        response = client.post("/api/auth/guest/", {}, format="json")
    finally:
        cache.clear()

    assert (response.status_code, response["Server-Now"]) == (429, ARRIVED)
