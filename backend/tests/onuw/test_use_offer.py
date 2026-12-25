"""
The host takes up the cards the game offers (``deal.offer`` in the lobby body,
``POST /lobbies/<code>/use-offer/``).

Only the offer the game would still make is applied, whole, and the table hears of it
once. The last class sends the tap beside a join, beside itself and beside Start on real
threads and connections, in a fixed order (``beside``). Which cards are offered:
``test_offer_engine.py``.
"""

from __future__ import annotations

from typing import Any

from django.urls import reverse

import pytest
from rest_framework.test import APIClient

from apps.core.models import Lobby
from apps.onuw.models import Game
from tests.onuw.test_lobby_rev_writers import Tables
from tests.onuw.test_play_again import TIMERS_OFF, Table
from tests.onuw.test_rename_at_table import TABLE_ROW, answer, beside, url

pytestmark = pytest.mark.integration

CORE = {"Werewolf": 2, "Seer": 1, "Robber": 1, "Troublemaker": 1}
FOR_SIX = {**CORE, "Insomniac": 1, "Villager": 3}
FOR_FOUR = {**CORE, "Insomniac": 1, "Villager": 1}
TWO_OUT = {"seats": None, "out": {"Villager": 2}, "in": {}}
MOVED = (409, "offer_moved")
STALE = (409, "stale_request")
SEED = 20261225


@pytest.fixture
def four(db, django_capture_on_commit_callbacks) -> tuple[Tables, str]:
    """Four at an open table whose own set is for six. ``eve`` is not at it."""
    t = Tables(django_capture_on_commit_callbacks, ["ana", "ben", "cleo", "dev", "eve"])
    settings = {"deck": "custom", "roles": FOR_SIX, "pace": "quick"}
    code = t.create("ana", settings=settings)
    for name in ("ben", "cleo", "dev"):
        t.call(name, "post", t.url(code, "lobby-join"))
    t.sent.clear()
    return t, code


def use(t: Tables, code: str, offer: Any, who: str = "ana", **more: Any) -> Any:
    body = {"offer": offer, **more}
    return t.call(who, "post", t.url(code, "lobby-use-offer"), body)


def change(t: Tables, code: str, settings: dict[str, Any], **more: Any) -> Any:
    return t.call("ana", "patch", t.url(code), {"settings": settings, **more})


class TestCardsPutInByHand:
    def test_the_hosts_own_cards_stay_when_friends_go_home(self, four) -> None:
        t, code = four
        own = {**CORE, "Mason": 2, "Drunk": 1, "Insomniac": 1}
        change(t, code, {"roles": own, "seats": 6})
        change(t, code, {"by_hand": {"Seer": 1}})  # the server's own: not taken
        assert t.get(code)["settings"]["by_hand"] == {"Mason": 2, "Drunk": 1}

        # The Insomniac was in the set before: it goes before the Drunk.
        special = {"Drunk": 1, "Insomniac": 1, "Hunter": 1}
        change(t, code, {"roles": {**CORE, **special, "Villager": 1}})
        change(t, code, {"seats": 4})
        two_out = t.get(code)["deal"]["offer"]
        assert two_out == {
            "seats": None,
            "out": {"Villager": 1, "Insomniac": 1},
            "in": {},
        }
        assert use(t, code, two_out).status_code == 200
        assert t.get(code)["settings"]["roles"]["Drunk"] == 1

        change(t, code, {"deck": "auto"})
        assert "by_hand" not in t.get(code)["settings"]


class TestTheHostsTap:
    def test_it_is_applied_answered_and_told_once(self, four) -> None:
        t, code = four
        before = t.get(code)
        assert before["deal"] == {
            "ok": False,
            "need": 7,
            "have": 9,
            "seats": None,
            "offer": TWO_OUT,
        }

        reply = use(t, code, before["deal"]["offer"])

        assert reply.status_code == 200
        assert reply.data["settings"] == {**before["settings"], "roles": FOR_FOUR}
        assert reply.data["deal"]["ok"] is True
        assert reply.data["deal"]["offer"] is None
        assert reply.data["rev"] == before["rev"] + 1
        (told,) = t.told(code, 0)
        assert told == {"type": "lobby.update", "data": reply.data}
        assert t.get(code) == reply.data

    def test_cards_are_put_in_when_friends_join(self, four) -> None:
        t, code = four
        change(t, code, {"roles": {**CORE, "Villager": 2}})
        t.call("eve", "post", t.url(code, "lobby-join"))
        offer = t.get(code)["deal"]["offer"]
        assert offer == {"seats": None, "out": {}, "in": {"Villager": 1}}

        reply = use(t, code, offer)

        assert reply.data["settings"]["roles"] == {**CORE, "Villager": 3}
        assert reply.data["deal"]["ok"] is True

    def test_a_table_set_for_more_is_set_for_who_is_here(self, four) -> None:
        t, code = four
        change(t, code, {"seats": 6})
        offer = t.get(code)["deal"]["offer"]
        assert offer == {**TWO_OUT, "seats": 4}

        reply = use(t, code, offer)

        assert reply.data["settings"]["seats"] == 4
        assert reply.data["settings"]["roles"] == FOR_FOUR
        assert reply.data["deal"]["ok"] is True

    def test_practice_players_count_as_start_counts_them(self, four) -> None:
        t, code = four
        path = t.url(code, "lobby-practice")
        assert t.call("ana", "post", path, {"count": 1}).status_code == 200
        offer = t.get(code)["deal"]["offer"]
        assert offer == {**TWO_OUT, "out": {"Villager": 1}}

        assert use(t, code, offer).data["deal"]["ok"] is True

        started = t.call("ana", "post", url("onuw:game-start", code), {})
        assert started.status_code == 201, started.data
        assert Game.objects.get().player_roles.count() == 5


class TestNothingIsOffered:
    def test_with_the_automatic_deck(self, four) -> None:
        t, code = four
        change(t, code, {"deck": "auto"})
        assert t.get(code)["deal"]["offer"] is None
        assert answer(use(t, code, TWO_OUT)) == MOVED

    def test_fewer_than_the_automatic_decks_number(self, four) -> None:
        """... are offered its cards for them, and it stays automatic."""
        t, code = four
        change(t, code, {"deck": "auto", "deck_chip": "classic", "seats": 5})
        offer = t.get(code)["deal"]["offer"]
        gone = {"Drunk": 1, "Insomniac": 1}
        assert offer == {"seats": 4, "out": gone, "in": {"Villager": 1}}

        reply = use(t, code, offer)

        assert (reply.data["settings"]["deck"], reply.data["settings"]["seats"]) == (
            "auto",
            4,
        )
        assert not gone.keys() & reply.data["deck_cards"].keys()
        assert reply.data["deal"]["ok"] is True

    def test_the_cards_dealt_stay_noted_for_the_next_game(self, four) -> None:
        t, code = four
        change(t, code, {"deck": "auto"})
        shown = t.get(code)["deck_cards"]
        started = t.call("ana", "post", url("onuw:game-start", code), {})
        assert started.status_code == 201, started.data
        assert t.get(code)["settings"]["dealt"] == shown
        Lobby.objects.update(status=Lobby.Status.WAITING)
        change(t, code, {"deck_chip": "chaos"})
        assert t.get(code)["settings"]["dealt"] == shown

    @pytest.mark.parametrize(
        ("status", "refusal"),
        [("in_game", (409, "lobby_in_game")), ("finished", MOVED)],
    )
    def test_once_the_table_is_dealt(self, four, status: str, refusal: Any) -> None:
        t, code = four
        Lobby.objects.filter(code=code).update(status=status)
        assert t.get(code)["deal"]["offer"] is None
        assert answer(use(t, code, TWO_OUT)) == refusal


class TestRefused:
    @pytest.fixture(autouse=True)
    def nothing_changes(self, four) -> Any:
        """Whatever a test here sends, the table is as it was and hears nothing."""
        t, code = four
        yield
        lobby = Lobby.objects.get(code=code)
        assert lobby.settings["roles"] == FOR_SIX
        assert "roles" not in lobby.asked
        assert t.sent == []

    @pytest.mark.parametrize("who", ["ben", "eve"])
    def test_anyone_but_the_host(self, four, who: str) -> None:
        t, code = four
        assert use(t, code, TWO_OUT, who=who).status_code == 403

    def test_no_such_table(self, four) -> None:
        t, code = four
        other = "ZZZZZZ" if code != "ZZZZZZ" else "YYYYYY"
        assert answer(use(t, other, TWO_OUT)) == (404, "lobby_not_found")

    @pytest.mark.parametrize(
        "body",
        [
            None,
            [],
            {},
            {"offer": None},
            {"offer": "Villager"},
            {"offer": [TWO_OUT]},
            {"offer": TWO_OUT, "asked": "now"},
            {"offer": TWO_OUT, "asked": -1},
        ],
    )
    def test_a_bad_body(self, four, body: Any) -> None:
        t, code = four
        reply = t.call("ana", "post", t.url(code, "lobby-use-offer"), body)
        assert answer(reply) == (400, "bad_request")

    @pytest.mark.parametrize(
        "offer",
        [
            {},
            {"out": {"Villager": 2}},
            {**TWO_OUT, "seats": 4},
            {**TWO_OUT, "more": 1},
            {**TWO_OUT, "out": {"Villager": 1}},
            {**TWO_OUT, "out": {"Werewolf": 2}},
            {**TWO_OUT, "out": {"Villager": 1, "Insomniac": 1}},
        ],
    )
    def test_an_offer_the_game_does_not_make(self, four, offer: Any) -> None:
        t, code = four
        assert answer(use(t, code, offer)) == MOVED


class TestLateTaps:
    def test_a_tap_on_an_offer_that_a_leave_moved(self, four) -> None:
        t, code = four
        t.call("dev", "post", t.url(code, "lobby-leave"))
        before = t.get(code)

        assert answer(use(t, code, TWO_OUT)) == MOVED

        assert t.get(code) == before
        assert before["deal"]["offer"]["out"] == {"Villager": 3}

    @pytest.mark.parametrize("asked", [{}, {"asked": 50}])
    def test_the_same_tap_sent_again(self, four, asked: dict[str, Any]) -> None:
        t, code = four
        first = use(t, code, TWO_OUT, **asked)

        again = use(t, code, TWO_OUT, **asked)

        # Told when it was tapped, the server knows the copy; else it is a late tap.
        if asked:
            assert (again.status_code, again.data) == (200, first.data)
        else:
            assert answer(again) == MOVED
        assert t.get(code) == first.data
        assert len(t.told(code, 0)) == 1

    @pytest.mark.parametrize("move", ["lobby-leave", "lobby-join"])
    def test_a_copy_of_a_used_tap_when_the_same_offer_stands_again(
        self, four, move: str
    ) -> None:
        t, code = four
        change(t, code, {"roles": {**CORE, "Villager": 4}})
        if move == "lobby-leave":
            t.call("eve", "post", t.url(code, "lobby-join"))
        else:
            change(t, code, {"roles": {**CORE, "Insomniac": 1}})
        offer = t.get(code)["deal"]["offer"]
        assert use(t, code, offer, asked=50).status_code == 200
        t.call("eve", "post", t.url(code, move))
        before = t.get(code)
        assert before["deal"]["offer"] == offer

        again = use(t, code, offer, asked=50)

        assert (again.status_code, again.data) == (200, before)
        assert t.get(code) == before
        assert use(t, code, offer, asked=51).status_code == 200

    def test_an_older_change_arriving_after_it_cannot_undo_it(self, four) -> None:
        t, code = four
        change(t, code, {"seats": 6})
        applied = use(t, code, {**TWO_OUT, "seats": 4}, asked=50)
        assert applied.status_code == 200

        for late in ({"roles": FOR_SIX}, {"seats": 6}):
            assert answer(change(t, code, late, asked=49)) == STALE

        assert t.get(code) == applied.data
        assert change(t, code, {"roles": FOR_SIX}, asked=51).status_code == 200

    def test_an_older_change_of_a_key_it_left_alone_still_counts(self, four) -> None:
        t, code = four
        use(t, code, TWO_OUT, asked=50)
        assert change(t, code, {"seats": 6, "pace": "long"}, asked=49).data[
            "settings"
        ] == {"deck": "custom", "roles": FOR_FOUR, "seats": 6, "pace": "long"}

    @pytest.mark.parametrize("newer", [{"roles": FOR_SIX}, {"seats": 6}])
    def test_a_tap_older_than_a_change_of_the_same_settings(
        self, four, newer: dict[str, Any]
    ) -> None:
        t, code = four
        change(t, code, {"seats": 6})
        change(t, code, newer, asked=50)
        before = t.get(code)

        late = use(t, code, {**TWO_OUT, "seats": 4}, asked=49)

        assert answer(late) == STALE
        assert late.data["newest"] == 50
        assert t.get(code) == before


@pytest.mark.django_db(transaction=True)
class TestAtTheSameMoment:
    """Each on its own thread and connection, the one waiting for the other's table."""

    @pytest.fixture
    def table(self, settings) -> Table:
        settings.DEBUG = True
        table = Table(players=4, deck=FOR_SIX)
        assert table.lobby_body()["deal"]["offer"] == TWO_OUT
        return table

    @staticmethod
    def tap(table: Table) -> Any:
        path = url("core:lobby-use-offer", table.code)
        return table.host.post(path, {"offer": TWO_OUT}, format="json")

    @staticmethod
    def join(table: Table) -> int:
        guest = APIClient()
        made = guest.post(reverse("core:guest-create"), {}, format="json")
        guest.credentials(HTTP_AUTHORIZATION=f"Bearer {made.data['access']}")
        return guest.post(url("core:lobby-join", table.code)).status_code

    def test_a_join_first_moves_the_offer(self, table: Table) -> None:
        joined, tapped = beside(
            lambda: self.join(table), TABLE_ROW, lambda: self.tap(table)
        )
        assert (joined, answer(tapped)) == (200, MOVED)
        body = table.lobby_body()
        assert body["settings"]["roles"] == FOR_SIX
        assert body["deal"]["offer"]["out"] == {"Villager": 1}

    def test_a_join_after_the_tap_gets_an_offer_of_its_own(self, table: Table) -> None:
        tapped, joined = beside(
            lambda: self.tap(table), TABLE_ROW, lambda: self.join(table)
        )
        assert (tapped.status_code, joined) == (200, 200)
        body = table.lobby_body()
        assert body["settings"]["roles"] == FOR_FOUR
        assert body["deal"]["offer"]["in"] == {"Villager": 1}

    def test_two_taps_take_the_cards_out_once(self, table: Table) -> None:
        rev = table.lobby().rev
        first, second = beside(
            lambda: self.tap(table), TABLE_ROW, lambda: self.tap(table)
        )
        assert (first.status_code, answer(second)) == (200, MOVED)
        assert table.lobby().rev == rev + 1
        assert table.lobby().settings["roles"] == FOR_FOUR

    def test_a_start_after_the_tap_deals_the_new_set(self, table: Table) -> None:
        tapped, started = beside(
            lambda: self.tap(table), TABLE_ROW, lambda: table.start(SEED)
        )
        assert tapped.status_code == 200
        assert started.status_code == 201, started.data
        assert Game.objects.get().settings["roles"] == FOR_FOUR

    def test_a_start_first_is_refused_and_the_tap_counts(self, table: Table) -> None:
        """The set does not fit yet: the deal says so, and the tap mends it."""
        started, tapped = beside(
            lambda: table.start(SEED), TABLE_ROW, lambda: self.tap(table)
        )
        assert (started.status_code, tapped.status_code) == (400, 200)
        assert table.start(SEED).status_code == 201

    def test_a_start_that_deals_first_leaves_nothing_to_change(self, settings) -> None:
        settings.DEBUG = True
        table = Table(players=4, deck=FOR_FOUR)
        started, tapped = beside(
            lambda: table.start(SEED), TABLE_ROW, lambda: self.tap(table)
        )
        assert started.status_code == 201, started.data
        assert answer(tapped) == (409, "lobby_in_game")
        assert table.lobby().settings == {
            "roles": FOR_FOUR,
            "dealt": FOR_FOUR,
            **TIMERS_OFF,
        }
