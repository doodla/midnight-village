"""``GET /api/me/table/``, and a Leave or a Play again that names its game, ask the
game app through one hook; core imports no game app."""

from django.urls import reverse

import pytest
from rest_framework import status
from rest_framework.test import APIClient

from apps.core import games, practice
from apps.core.games import GameHooks
from apps.core.models import Lobby, User

pytestmark = pytest.mark.integration


def guest_client() -> tuple[APIClient, int]:
    client = APIClient()
    response = client.post(reverse("core:guest-create"), {}, format="json")
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {response.data['access']}")
    return client, response.data["user"]["id"]


def where(client: APIClient) -> dict:
    response = client.get(reverse("core:my-table"))
    assert response.status_code == status.HTTP_200_OK
    return response.data["table"]


class FakeGameHooks(GameHooks):
    def __init__(self) -> None:
        self.asked: list[tuple[str, int]] = []

    def member_game(self, lobby, user_id):
        self.asked.append((lobby.code, user_id))
        return {"game_id": "the-hooks-answer", "phase": "whatever"}


class TestCoreUsesHooks:
    def test_core_view_uses_hooks_not_game_app(self, db) -> None:
        hooks = FakeGameHooks()
        games.register("fakegame", hooks)
        try:
            guest, user_id = guest_client()
            created = guest.post(
                reverse("core:lobby-list"), {"game_type": "fakegame"}, format="json"
            )

            answer = where(guest)

            assert answer["game_type"] == "fakegame"
            assert answer["game"] == {
                "game_id": "the-hooks-answer",
                "phase": "whatever",
            }
            assert hooks.asked == [(created.data["code"], user_id)]
        finally:
            games._registry.pop("fakegame", None)

    @pytest.mark.parametrize("name", ["core:lobby-leave", "core:lobby-play-again"])
    def test_a_held_up_tap_is_judged_by_the_answer_my_table_gives(
        self, db, name: str
    ) -> None:
        hooks = FakeGameHooks()
        games.register("fakegame", hooks)
        try:
            guest, user_id = guest_client()
            code = guest.post(
                reverse("core:lobby-list"), {"game_type": "fakegame"}, format="json"
            ).data["code"]
            tap = {"path": reverse(name, kwargs={"code": code}), "format": "json"}

            other = guest.post(data={"after_game": "another"}, **tap)
            same = guest.post(data={"after_game": "the-hooks-answer"}, **tap)

            assert (other.status_code, other.data["code"]) == (409, "game_dealt")
            assert same.data.get("code") != "game_dealt"
            assert hooks.asked == [(code, user_id)] * 2
        finally:
            games._registry.pop("fakegame", None)

    def test_a_game_without_lock_games_still_takes_its_practice_accounts_with_it(
        self, db
    ) -> None:
        owner = User.objects.create_user(username="owner")
        played = User.objects.create_user(username=f"{practice.USERNAME_PREFIX}gone")

        class Forgets(GameHooks):
            def played_user_ids(self, lobby, username_prefix=""):
                return {played.pk}

        games.register("fakegame", Forgets())
        try:
            practice.close_table(Lobby.objects.create(host=owner, game_type="fakegame"))
        finally:
            games._registry.pop("fakegame", None)

        assert not User.objects.filter(pk=played.pk).exists()

    def test_a_game_type_with_no_hooks_has_no_game(self, db) -> None:
        guest, _ = guest_client()
        guest.post(reverse("core:lobby-list"), {"game_type": "nogame"}, format="json")

        assert where(guest)["game"] is None
