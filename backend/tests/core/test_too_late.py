"""A request the phone has given up on makes nothing, wherever the time went
(``apps/core/too_late.py``): one person tapping "Try again" has one account and one
table."""

import re
from pathlib import Path

from django.contrib.auth import get_user_model
from django.db import connections

import pytest

from apps.core import server_timing, too_late
from apps.core.models import Lobby

from .door import Door

API = Path(__file__).resolve().parents[3] / "frontend" / "lib" / "core" / "api"
TABLE = {"game_type": "onuw", "defaults": "v2"}


@pytest.fixture
def through(monkeypatch):
    """Sends the requests' connections through a ``Door``; the limit is one second."""
    monkeypatch.setattr(too_late, "LIMIT", 1.0)
    default = connections["default"]
    real = dict(default.settings_dict)
    made = []

    def go(at, seconds):
        made.append(Door(at, seconds))
        default.close()
        default.settings_dict.update(made[-1].settings())
        return made[-1]

    yield go
    default.close()
    default.settings_dict.update(real)
    for each in made:
        each.close()


def guest(client):
    return client.post("/api/auth/guest/", {"display_name": "Ann"})


def guests():
    return get_user_model().objects.filter(display_name="Ann").count()


def table(client):
    return client.post("/api/lobbies/", TABLE, format="json")


# What is asked for, how many there are, and a query that comes after the first insert.
MAKES = [
    pytest.param(guest, guests, 'INSERT INTO "token_blacklist', id="a guest"),
    pytest.param(
        table, Lobby.objects.count, 'INSERT INTO "core_lobbymember', id="a table"
    ),
    # Read for the answer, once the table is made.
    pytest.param(
        table, Lobby.objects.count, 'FROM "core_lobbysocket', id="a table's answer"
    ),
]


@pytest.mark.integration
@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize(("ask", "count", "after_the_insert"), MAKES)
class TestTryAgainMakesOne:
    @pytest.fixture(autouse=True)
    def signed_in(self, api_client, ask):
        if ask is table:
            host = get_user_model().objects.create_user("host")
            api_client.force_authenticate(host)

    @pytest.mark.parametrize("slow", [Door.CONNECTION, Door.FIRST_QUERY, "after"])
    def test_a_late_request_makes_nothing_and_the_next_one_makes_it(
        self, through, api_client, ask, count, after_the_insert, slow
    ):
        door = through(after_the_insert if slow == "after" else slow, 1.3)
        late = ask(api_client)
        assert door.held
        # 5xx: the app says "Not sent." with "Try again" (api_exception.dart).
        assert late.status_code == 503
        assert count() == 0
        assert ask(api_client).status_code == 201
        assert count() == 1

    def test_a_slow_request_in_time_is_answered_as_ever(
        self, through, api_client, ask, count, after_the_insert
    ):
        door = through(after_the_insert, 0.4)
        assert ask(api_client).status_code == 201
        assert door.held
        assert count() == 1


@pytest.mark.integration
@pytest.mark.django_db
def test_a_refused_table_leaves_the_hosts_other_table_alone(
    api_client, monkeypatch, django_capture_on_commit_callbacks
):
    """A new table takes the host's practice players away from the others, and tells
    those tables: none of it for a table that was not made."""
    host = get_user_model().objects.create_user("host")
    api_client.force_authenticate(host)
    code = table(api_client).json()["code"]
    api_client.post(f"/api/lobbies/{code}/practice/", {"count": 2}, format="json")
    before = Lobby.objects.filter(code=code).values("rev", "settings", "updated_at")[0]

    monkeypatch.setattr(server_timing, "waited", lambda: too_late.LIMIT)
    with django_capture_on_commit_callbacks() as told:
        assert table(api_client).status_code == 503
    assert told == []
    other = Lobby.objects.get()
    assert other.players.count() == 3
    assert before == {name: getattr(other, name) for name in before}

    monkeypatch.undo()
    with django_capture_on_commit_callbacks() as told:
        assert table(api_client).status_code == 201
    assert told
    assert other.players.count() == 1


@pytest.mark.unit
def test_the_check_asks_the_database_nothing(monkeypatch):
    """No database mark: a query here would fail the test."""
    monkeypatch.setattr(server_timing, "waited", lambda: too_late.LIMIT - 0.1)
    too_late.check()
    monkeypatch.setattr(server_timing, "waited", lambda: too_late.LIMIT)
    with pytest.raises(too_late.TooLateError):
        too_late.check()


@pytest.mark.unit
def test_work_outside_a_request_is_never_too_late():
    assert server_timing.waited() is None
    too_late.check()


@pytest.mark.unit
def test_the_limit_leaves_the_phone_time_to_hear_the_answer():
    guest_client = re.findall(
        r"(?:connect|receive)Timeout: const Duration\(seconds: (\d+)\)",
        (API / "api_client.dart").read_text(),
    )
    table_client = re.findall(
        r"static const timeout = Duration\(seconds: (\d+)\)",
        (API / "authenticated_client.dart").read_text(),
    )
    assert guest_client, "api_client.dart no longer writes its timeouts this way"
    assert table_client, "authenticated_client.dart no longer writes its timeout so"
    phone = min(map(int, guest_client + table_client))
    assert phone - 2 <= too_late.LIMIT <= phone - 1.5
