"""A scanned link's one request: a guest and a seat, together or not at all."""

from __future__ import annotations

import pytest
from rest_framework.test import APIClient

from apps.core import sit, tokens
from apps.core.models import Lobby, LobbyMember, User

pytestmark = pytest.mark.django_db


@pytest.fixture(autouse=True)
def fresh_arrivals(monkeypatch):
    monkeypatch.setattr(sit, "arrivals", sit.Arrivals())


@pytest.fixture
def table():
    host = User.objects.create_user(username="host", display_name="Ada")
    lobby = Lobby.objects.create(code="ABC234", host=host, game_type="onuw")
    LobbyMember.objects.create(
        lobby=lobby, user=host, token=tokens.token_order("ABC234")[0]
    )
    return lobby


def ask(code="ABC234"):
    return APIClient().post(f"/api/lobbies/{code}/sit/")


def test_a_scan_seats_a_guest_named_after_the_seats_own_mark(table):
    answer = ask()

    assert answer.status_code == 201
    mark = tokens.token_order("ABC234")[1]
    me = answer.data["user"]
    assert me["display_name"] == sit.ANIMALS[mark]
    seat = LobbyMember.objects.get(user_id=me["id"])
    assert (seat.lobby_id, seat.token) == (table.pk, mark)
    names = [
        player["user"]["display_name"] for player in answer.data["lobby"]["players"]
    ]
    assert names == ["Ada", me["display_name"]]


def test_the_seat_is_the_accounts_own_afterwards(table):
    access = ask().data["access"]
    phone = APIClient()
    phone.credentials(HTTP_AUTHORIZATION=f"Bearer {access}")

    assert phone.get("/api/me/table/").data["table"]["lobby_code"] == "ABC234"


def test_every_mark_has_an_animal_and_no_two_share_one():
    assert set(sit.ANIMALS) == set(tokens.TOKENS)
    assert len(set(sit.ANIMALS.values())) == len(tokens.TOKENS)


def test_a_full_table_refuses_and_leaves_no_account(table):
    while ask().status_code == 201:
        pass
    people = User.objects.count()

    answer = ask()

    assert (answer.status_code, answer.data["code"]) == (400, "lobby_full")
    assert User.objects.count() == people


@pytest.mark.parametrize(
    ("code", "status", "why"),
    [("ZZZ999", 404, "lobby_not_found"), ("ABC234", 400, "lobby_closed")],
)
def test_no_seat_at_a_table_that_is_gone_or_playing(table, code, status, why):
    Lobby.objects.filter(pk=table.pk).update(status=Lobby.Status.IN_GAME)
    people = User.objects.count()

    answer = ask(code)

    assert (answer.status_code, answer.data["code"]) == (status, why)
    assert User.objects.count() == people


def test_both_orders_are_tried_then_the_sooner_one_is_told():
    seen = sit.Arrivals(seed=3)
    for _ in range(2 * sit.Arrivals.LEAST):
        order = seen.order()
        seen.heard(order, 500, 3000 if order == "table" else 4000)

    told = [seen.order() for _ in range(200)]

    assert told.count("table") > 150
    assert "together" in told


def test_a_phones_times_are_kept_and_nonsense_is_not():
    def send(body):
        return (
            APIClient()
            .post("/api/arrivals/", body, content_type="text/plain")
            .status_code
        )

    assert send('{"first": "table", "table_ms": 400, "app_ms": 2500}') == 204
    for body in ("", "[]", "{}", '{"first": "x", "table_ms": 1, "app_ms": 1}'):
        assert send(body) == 400
    assert send('{"first": "table", "table_ms": -1, "app_ms": 1}') == 400
