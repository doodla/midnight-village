"""What a card count is: a whole number, never ``true`` (which Python takes for 1).

One place decides it (``engine.validation``), for the check, the deal and the bodies. A
table or a game stored with ``true`` goes on: it is the one card it was dealt as.
"""

from __future__ import annotations

from typing import Any

import pytest
from rest_framework.test import APIClient

from apps.core.lobbies import add_member
from apps.core.models import Lobby, User
from apps.onuw.engine.validation import TIMER_SETTING_KEYS
from apps.onuw.models import Game

pytestmark = [pytest.mark.integration, pytest.mark.django_db]

TRUE = {"Seer": True, "Robber": True, "Villager": 2, "Werewolf": 2}
WHOLE = {"Seer": 1, "Robber": 1, "Villager": 2, "Werewolf": 2}


def _table(settings: dict[str, Any]) -> tuple[APIClient, Lobby]:
    host = User.objects.create_user(username="cc_host")
    lobby = Lobby.objects.create(host=host, game_type="onuw", settings=settings)
    add_member(lobby, host.pk)
    for name in ("cc_b", "cc_c"):
        add_member(lobby, User.objects.create_user(username=name).pk)
    client = APIClient()
    client.force_authenticate(host)
    return client, lobby


@pytest.mark.parametrize("count", [True, False, 1.0, "1", None, -1])
def test_a_count_that_is_no_whole_number_is_refused(count: Any) -> None:
    client, lobby = _table({"roles": WHOLE})
    settings = {"roles": {**WHOLE, "Seer": count}}

    told = client.patch(
        f"/api/lobbies/{lobby.code}/", {"settings": settings}, format="json"
    )
    made = client.post(
        "/api/lobbies/", {"game_type": "onuw", "settings": settings}, format="json"
    )

    assert (told.status_code, made.status_code) == (400, 400)
    lobby.refresh_from_db()
    assert lobby.settings == {"roles": WHOLE}


def test_a_table_is_made_with_a_deck_that_only_the_deal_refuses() -> None:
    client, lobby = _table({"roles": WHOLE})
    settings = {"roles": {**WHOLE, "Mason": 1}}

    made = client.post(
        "/api/lobbies/", {"game_type": "onuw", "settings": settings}, format="json"
    )
    told = client.patch(
        f"/api/lobbies/{lobby.code}/", {"settings": settings}, format="json"
    )

    assert (made.status_code, told.status_code) == (201, 400)


@pytest.mark.parametrize("key", [*TIMER_SETTING_KEYS, "seats"])
@pytest.mark.parametrize("value", [True, False])
def test_no_other_whole_number_setting_takes_true(key: str, value: bool) -> None:
    client, lobby = _table({})
    told = client.patch(
        f"/api/lobbies/{lobby.code}/", {"settings": {key: value}}, format="json"
    )
    assert told.status_code == 400


def test_a_tables_size_is_never_true() -> None:
    client, _lobby = _table({})
    body = {"game_type": "onuw", "max_players": True}
    assert client.post("/api/lobbies/", body, format="json").status_code == 400


def test_a_table_stored_with_true_is_shown_and_dealt_as_one_card() -> None:
    client, lobby = _table({"deck": "custom", "roles": TRUE})
    path = f"/api/lobbies/{lobby.code}/"

    body = client.get(path).data
    assert body["deck_cards"] == WHOLE
    fits = {"ok": True, "need": 6, "have": 6, "seats": None, "offer": None}
    assert body["deal"] == fits
    paced = client.patch(path, {"settings": {"pace": "quick"}}, format="json")
    assert paced.status_code == 200

    dealt = client.post(f"/api/onuw/lobbies/{lobby.code}/start/", {}, format="json")
    assert dealt.status_code == 201, dealt.data
    game = Game.objects.get(id=dealt.data["game_id"])
    assert _json_equal(game.settings["roles"], WHOLE)
    assert client.get(path).data["deck_cards"] == WHOLE


def test_a_game_dealt_with_true_still_says_its_roles_as_numbers() -> None:
    client, lobby = _table({"deck": "custom", "roles": WHOLE})
    dealt = client.post(f"/api/onuw/lobbies/{lobby.code}/start/", {}, format="json")
    game = Game.objects.get(id=dealt.data["game_id"])
    game.settings = {**game.settings, "roles": TRUE}
    game.save(update_fields=["settings"])

    me = client.get(f"/api/onuw/games/{game.id}/me/").data
    said = {one["role"]: one["count"] for one in _roles_in_game(me)}
    assert _json_equal(said, WHOLE)
    body = client.get(f"/api/lobbies/{lobby.code}/").data
    assert body["deck_cards"] == WHOLE
    assert body["deal"]["have"] == 6


def _json_equal(counts: dict[str, Any], expected: dict[str, int]) -> bool:
    """Equal with ``true`` told from 1, which ``==`` does not."""
    return counts == expected and all(type(c) is int for c in counts.values())


def _roles_in_game(me: dict[str, Any]) -> list[dict[str, Any]]:
    return me["roles_in_game"] if "roles_in_game" in me else me["game"]["roles_in_game"]
