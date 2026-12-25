"""
The cards the game offers to take out of an own set, or to put in, when it no longer
fits the players (``apps/onuw/engine/offer.py``).

Pure: no table, no database. The sweep draws seeded sets and holds every offer to the
deal's own check (``validate_onuw_settings``).
"""

from __future__ import annotations

import copy
import random
from collections import Counter
from typing import Any

import pytest

from apps.onuw.engine.decks import DECK_CHIPS, DECK_TABLE
from apps.onuw.engine.offer import (
    IN_ORDER,
    OUT_ORDER,
    exactly,
    offer_for,
    with_by_hand,
    with_offer,
)
from apps.onuw.engine.roles import ROLE_REGISTRY
from apps.onuw.engine.validation import cards_in, validate_onuw_settings

pytestmark = pytest.mark.unit

SEED = 20261225
SIZES = range(3, 11)
CORE = {"Werewolf": 2, "Seer": 1, "Robber": 1, "Troublemaker": 1}


def own(roles: Any, seats: int | None = None) -> dict[str, Any]:
    return {"deck": "custom", "roles": roles, "seats": seats}


def out(cards: dict[str, int], seats: int | None = None) -> dict[str, Any]:
    return {"seats": seats, "out": cards, "in": {}}


def put_in(cards: dict[str, int], seats: int | None = None) -> dict[str, Any]:
    return {"seats": seats, "out": {}, "in": cards}


def one_by_one(roles: dict[str, int], sizes: range, way: str) -> list[str]:
    """The card each offer moves as the table goes through ``sizes``, one at a time."""
    settings, moved = own(roles), []
    for here in sizes:
        offer = offer_for(settings, here)
        assert offer is not None, (here, settings)
        ((role, count),) = offer[way].items()
        assert count == 1
        moved.append(role)
        settings = {**settings, **with_offer(settings, offer)}
    return moved


class TestOneFriendAtATime:
    def test_leaving_takes_villagers_then_the_extra_roles(self) -> None:
        no_seer = {role: 1 for role in OUT_ORDER if role not in ("Seer", "Mason")}
        roles = {**no_seer, "Werewolf": 2, "Villager": 3}
        assert one_by_one(roles, range(9, 2, -1), "out") == [
            *["Villager"] * 3,
            *["Hunter", "Drunk", "Insomniac", "Tanner"],
        ]

    def test_leaving_keeps_the_seer_longest_and_never_one_mason(self) -> None:
        roles = {role: 1 for role in OUT_ORDER if role != "Villager"}
        roles |= {"Werewolf": 2, "Mason": 2}
        assert one_by_one(roles, range(9, 2, -1), "out") == [
            *["Hunter", "Drunk", "Insomniac", "Tanner", "Minion", "Doppelganger"],
            "Troublemaker",  # one card too many: not the pair
        ]

    def test_joining_puts_in_villagers_then_the_extra_roles(self) -> None:
        roles = {**CORE, "Villager": 1}
        assert one_by_one(roles, range(4, 11), "in") == [
            *["Villager"] * 2,
            *["Insomniac", "Drunk", "Hunter", "Minion", "Tanner"],
        ]

    def test_joining_a_set_without_the_core_roles(self) -> None:
        roles = {"Werewolf": 2, "Villager": 3, "Insomniac": 1}
        assert one_by_one(roles, range(4, 11), "in") == [
            *["Drunk", "Hunter", "Minion", "Tanner"],
            *["Robber", "Seer", "Troublemaker"],
        ]


class TestEverySize:
    @pytest.mark.parametrize("chip", DECK_CHIPS)
    @pytest.mark.parametrize("was", SIZES)
    @pytest.mark.parametrize("here", SIZES)
    def test_any_number_may_leave_or_join(self, chip: str, was: int, here: int) -> None:
        settings = own(DECK_TABLE[was, chip])

        offer = offer_for(settings, here)

        if was == here:
            assert offer is None
            return
        assert offer is not None
        moved, other = ("out", "in") if here < was else ("in", "out")
        assert (offer["seats"], offer[other]) == (None, {})
        assert sum(offer[moved].values()) == abs(was - here)
        after = {**settings, **with_offer(settings, offer)}
        assert validate_onuw_settings(after, here) == []

    def test_several_leave_at_once(self) -> None:
        roles = {**CORE, "Drunk": 1, "Hunter": 1, "Villager": 3}
        assert offer_for(own(roles), 4) == out({"Villager": 3})
        assert offer_for(own(roles), 3) == out({"Villager": 3, "Hunter": 1})

    def test_several_join_at_once(self) -> None:
        assert offer_for(own({**CORE, "Villager": 1}), 7) == put_in(
            {"Villager": 2, "Insomniac": 1, "Drunk": 1}
        )


class TestExactOrNothing:
    def test_only_masons_left_to_take(self) -> None:
        assert exactly(2, OUT_ORDER, {"Mason": 2}) == {"Mason": 2}
        assert exactly(1, OUT_ORDER, {"Mason": 2}) is None

    def test_a_single_card_makes_way_for_the_pair(self) -> None:
        left = {"Villager": 1, "Mason": 2}
        assert exactly(3, OUT_ORDER, left) == {"Villager": 1, "Mason": 2}
        assert exactly(2, OUT_ORDER, left) == {"Mason": 2}
        assert exactly(1, OUT_ORDER, left) == {"Villager": 1}

    @pytest.mark.parametrize("wolves", [1, 2, 8])
    def test_only_werewolves_left(self, wolves: int) -> None:
        assert exactly(1, OUT_ORDER, {"Werewolf": wolves}) is None
        assert offer_for(own({"Werewolf": 8}), 3) is None

    def test_a_pair_of_masons_is_put_in_when_two_are_missing(self) -> None:
        """Ten players and one werewolf: every single card is one too few."""
        singles = {role: 1 for role in IN_ORDER if role != "Mason"}
        assert offer_for(own({**singles, "Werewolf": 1, "Villager": 2}), 10) == put_in(
            {"Mason": 2}
        )
        assert offer_for(own({**singles, "Werewolf": 1, "Villager": 3}), 10) is None

    def test_one_mason_in_the_set_is_never_made_a_pair_or_taken(self) -> None:
        assert offer_for(own({**CORE, "Mason": 1}), 4) is None
        assert offer_for(own({**CORE, "Mason": 1, "Villager": 1}), 3) is None


class TestTheTablesNumber:
    SIX = {**CORE, "Insomniac": 1, "Villager": 3}

    def test_fewer_came_the_offer_is_for_who_is_here(self) -> None:
        settings = own(self.SIX, seats=6)
        offer = offer_for(settings, 4)
        assert offer == out({"Villager": 2}, seats=4)
        after = {**settings, **with_offer(settings, offer)}
        assert after["seats"] == 4
        assert validate_onuw_settings(after, 4) == []

    def test_a_set_that_fits_who_is_here_needs_no_card(self) -> None:
        assert offer_for(own({**CORE, "Villager": 2}, seats=6), 4) is None

    def test_too_few_here_to_play_the_cards_are_for_the_tables_number(self) -> None:
        assert offer_for(own(self.SIX, seats=6), 2) is None
        assert offer_for(own(self.SIX, seats=5), 2) == out({"Villager": 1})
        assert offer_for(own(self.SIX, seats=7), 1) == put_in({"Drunk": 1})

    def test_everyone_is_here(self) -> None:
        assert offer_for(own(self.SIX, seats=6), 6) is None
        assert offer_for(own(self.SIX, seats=5), 5) == out({"Villager": 1})

    @pytest.mark.parametrize("here", [0, 1, 2, 11])
    def test_an_open_table_nobody_can_play_at(self, here: int) -> None:
        assert offer_for(own(self.SIX), here) is None


class TestWhichSets:
    def test_the_automatic_deck_follows_an_open_table_by_itself(self) -> None:
        settings = {**own({**CORE, "Villager": 3}), "deck": "auto"}
        assert offer_for(settings, 4) is None

    @pytest.mark.parametrize("chip", DECK_CHIPS)
    @pytest.mark.parametrize("seats", SIZES)
    def test_the_automatic_deck_for_fewer_shows_what_goes(
        self, chip: str, seats: int
    ) -> None:
        settings = {"deck": "auto", "deck_chip": chip, "seats": seats}
        for here in range(1, 11):
            offer = offer_for(settings, here)
            if not 3 <= here < seats:
                assert offer is None
                continue
            assert offer is not None and offer["out"]
            cards = Counter(DECK_TABLE[seats, chip])
            cards.subtract(offer["out"])
            cards.update(offer["in"])
            assert +cards == Counter(DECK_TABLE[here, chip])
            assert with_offer(settings, offer) == {"seats": here}

    def test_a_table_that_names_no_deck_has_its_own_set(self) -> None:
        assert offer_for({"roles": {**CORE, "Villager": 3}}, 4) == out({"Villager": 1})

    @pytest.mark.parametrize("roles", [None, [], "Seer", {"Wizard": 1, **CORE}])
    def test_no_set_or_one_the_deal_refuses(self, roles: Any) -> None:
        assert offer_for(own(roles), 4) is None

    @pytest.mark.parametrize("count", [-1, 1.5, "1", None])
    def test_a_count_the_deal_refuses(self, count: Any) -> None:
        assert offer_for(own({**CORE, "Villager": 3, "Drunk": count}), 4) is None

    def test_another_setting_the_deal_refuses(self) -> None:
        settings = {**own({**CORE, "Villager": 3}), "pace": "asleep"}
        assert offer_for(settings, 4) is None

    def test_what_is_applied_names_only_the_keys_it_changes(self) -> None:
        settings = own({**CORE, "Villager": 1, "Hunter": 1, "Drunk": 0}, seats=4)
        before = copy.deepcopy(settings)
        assert with_offer(settings, out({"Villager": 1})) == {
            "roles": {**CORE, "Hunter": 1, "Drunk": 0}
        }
        assert with_offer(settings, put_in({"Drunk": 1}, seats=3)) == {
            "roles": {**CORE, "Villager": 1, "Hunter": 1, "Drunk": 1},
            "seats": 3,
        }
        assert settings == before


def _drawn(rng: random.Random) -> dict[str, int]:
    roles = {
        name: rng.randint(0, role.max_count) for name, role in ROLE_REGISTRY.items()
    }
    roles["Mason"] = rng.choice([0, 2])
    return roles


def test_every_offer_is_a_legal_set_and_takes_no_werewolf_or_single_mason() -> None:
    rng = random.Random(SEED)  # noqa: S311 (seeded test data, not secret)
    offers = 0
    for _ in range(4000):
        roles = _drawn(rng)
        here = rng.randint(1, 10)
        seats = rng.choice([None, rng.randint(max(3, here), 10)])
        settings = own(roles, seats)
        fewer = seats is not None and 3 <= here < seats
        size = here if fewer or seats is None else seats

        offer = offer_for(settings, here)

        assert offer == offer_for(copy.deepcopy(settings), here)
        surplus = sum(cards_in(roles).values()) - (size + 3)
        if offer is None:
            assert surplus == 0 or size < 3 or not _possible(roles, surplus), settings
            continue
        offers += 1
        assert offer["seats"] == (here if fewer else None)
        assert bool(offer["out"]) == (surplus > 0)
        assert bool(offer["in"]) == (surplus < 0)
        for cards in (offer["out"], offer["in"]):
            assert "Werewolf" not in cards
            assert cards.get("Mason", 2) == 2
            assert all(count > 0 for count in cards.values())
        after = {**settings, **with_offer(settings, offer)}
        assert validate_onuw_settings(after, size) == []
        assert offer_for(after, here) is None
    assert offers > 1000


def _possible(roles: dict[str, int], surplus: int) -> bool:
    """Whether single cards, with or without the Mason pair, can add up to it."""
    order = OUT_ORDER if surplus > 0 else IN_ORDER
    room = {
        role: roles[role]
        if surplus > 0
        else ROLE_REGISTRY[role].max_count - roles[role]
        for role in order
    }
    singles = sum(room.values()) - room["Mason"]
    return any(pair <= abs(surplus) <= pair + singles for pair in {0, room["Mason"]})


class TestCardsPutInByHand:
    """A card the host chose goes last (a host whose own two went first: "Nobody asked
    me")."""

    MARIT = {**CORE, "Mason": 2, "Drunk": 1, "Insomniac": 1}

    def test_the_others_go_before_them(self) -> None:
        settings = {**own(self.MARIT, 6), "by_hand": {"Drunk": 1, "Insomniac": 1}}
        assert offer_for(settings, 4) == out({"Mason": 2}, seats=4)
        assert offer_for(own(self.MARIT, 6), 4) == out(
            {"Drunk": 1, "Insomniac": 1}, seats=4
        )

    def test_the_seer_stays_longer_than_a_card_chosen(self) -> None:
        chosen = {"Drunk": 1, "Insomniac": 1, "Mason": 2}
        settings = {**own(self.MARIT, 6), "by_hand": chosen}
        assert offer_for(settings, 5) == out({"Drunk": 1}, seats=5)

    def test_a_villager_is_nobodys_choice(self) -> None:
        roles = {**CORE, "Villager": 2, "Hunter": 1}
        settings = {**own(roles), "by_hand": {"Hunter": 1}}
        assert offer_for(settings, 3) == out({"Villager": 2})

    def test_a_card_more_is_noted_and_one_taken_back_is_not(self) -> None:
        before = {**CORE, "Villager": 3}
        first = with_by_hand(own({**before, "Drunk": 1, "Villager": 2}), before)
        assert first["by_hand"] == {"Drunk": 1}
        cards = first["roles"]
        then = with_by_hand({**first, "roles": {**cards, "Tanner": 1}}, cards)
        assert then["by_hand"] == {"Drunk": 1, "Tanner": 1}
        back = with_by_hand({**then, "roles": before}, then["roles"])
        assert "by_hand" not in back
        assert "by_hand" not in with_by_hand({**then, "deck": "auto"}, cards)
