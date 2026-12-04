"""
A Doppelganger always copies.

The card game's Doppelganger MUST look at another player's card and become it
(``docs/specs/onuw/roles.md``, the Doppelganger). So whenever window 1 closes and
she has not looked (her time ran out, the host closed it, her phone was gone past
the grace period), and whenever her look's choose holds no other player (the app's
"Skip", her own card, a centre card, nothing), the server looks for her at another
player picked from the game seed, logged ``made_by_server``, exactly as it swaps
for a Drunk. She is shown whom she copied (with ``nothing_chosen``); any follow-up
she then owes follows that role's own out-of-time rule. Nobody else learns anything.
"""

import json
from typing import Any

from django.urls import reverse

import pytest
from rest_framework import status

from apps.onuw import night_results, night_window
from apps.onuw.models import Phase, PlayerRole
from tests.onuw.stages import staged
from tests.onuw.test_night_windows import Night
from tests.onuw.test_presence import drop

pytestmark = pytest.mark.integration

SEED = 42  # what Night gives every game
CENTER = ["Villager", "Tanner", "Hunter"]
TABLE = {
    "d": "Doppelganger",
    "seer": "Seer",
    "wolf": "Werewolf",
    "minion": "Minion",
    "drunk": "Drunk",
    "villager": "Villager",
}


def uid(night: Night, name: str) -> int:
    return night.users[name].id


def seeded_target(night: Night, seed: int = SEED, her: str = "d") -> int:
    others = [u.id for n, u in night.users.items() if n != her]
    return night_window.doppelganger_timeout_player_id(seed, uid(night, her), others)


def name_of(night: Night, user_id: int) -> str:
    return next(n for n, u in night.users.items() if u.id == user_id)


def deal_target(night: Night, role: str, her: str = "d") -> str:
    """Swap dealt cards so the player the server would pick for her holds ``role``;
    returns that player's name."""
    target = name_of(night, seeded_target(night, her=her))
    holder = next(n for n in night.users if night.role_of(n).original_role == role)
    if holder != target:
        old = night.role_of(target).original_role
        for name, card in ((target, role), (holder, old)):
            PlayerRole.objects.filter(game=night.game, user=night.users[name]).update(
                original_role=card, current_role=card
            )
    return target


def holder(night: Night, role: str) -> str:
    """Who was dealt ``role`` (after ``deal_target``), other than her."""
    return next(
        n for n in night.users if n != "d" and night.role_of(n).original_role == role
    )


def her_log(night: Night) -> list[dict[str, Any]]:
    night.refresh()
    return [
        e for e in night.game.night_actions_log if e["player_id"] == uid(night, "d")
    ]


@pytest.fixture
def table(make_night):
    def factory(**settings: Any) -> Night:
        merged = {
            "night_wave_seconds": 60,
            "night_doppelganger_window_seconds": 15,
            **settings,
        }
        return make_night(TABLE, CENTER, **merged)

    return factory


class TestTheSeededPick:
    def test_the_same_seed_and_player_always_give_the_same_player(self) -> None:
        picks = {
            night_window.doppelganger_timeout_player_id(7, 3, [9, 1, 5, 4])
            for _ in range(20)
        }
        assert len(picks) == 1

    def test_the_order_the_others_are_listed_in_changes_nothing(self) -> None:
        first = night_window.doppelganger_timeout_player_id(7, 3, [9, 1, 5, 4])
        assert night_window.doppelganger_timeout_player_id(7, 3, [4, 5, 1, 9]) == first

    def test_it_is_always_another_player_and_reaches_every_one(self) -> None:
        others = [11, 12, 13, 14, 15]
        picks = {
            night_window.doppelganger_timeout_player_id(seed, 10, others)
            for seed in range(80)
        }
        assert picks == set(others)


class TestHerTimeRunsOut:
    def test_window_one_ending_gives_her_a_look_at_the_seeded_player(
        self, table
    ) -> None:
        night = table()
        night.start()
        target = seeded_target(night)

        night.fire_timer(1)

        assert night.refresh().current_wave == 2
        look = her_log(night)[0]
        assert look["role_acting_as"] == "Doppelganger"
        assert look["action_type"] == "peek_player"
        assert look["targets"] == {"player_id": target}
        assert look["made_by_server"] is True
        copied = night.role_of(name_of(night, target)).original_role
        assert night.role_of("d").night_action_data["copied_role"] == copied

    def test_she_is_shown_whom_she_copied_and_that_the_server_chose(
        self, table
    ) -> None:
        night = table()
        night.start()
        target = name_of(night, seeded_target(night))

        night.host_close_window()

        role = night.role_of(target).original_role
        assert night.results("d")[0] == {
            "wave": 1,
            "action_type": "peek_player",
            "revealed_info": {
                "target_name": night.display_name(target),
                "role": role,
                "copied_role": role,
                "nothing_chosen": True,
            },
        }

    def test_a_phone_gone_past_the_grace_period_is_given_the_same_look(
        self, make_night
    ) -> None:
        night = make_night(TABLE, CENTER, night_wave_seconds=60)
        drop(night, "d", seconds_ago=600)
        target = seeded_target(night)

        night.start()  # window 1 has nobody left to wait for

        assert night.refresh().current_wave == 2
        assert her_log(night)[0]["targets"] == {"player_id": target}
        assert her_log(night)[0]["made_by_server"] is True

    @pytest.mark.parametrize("seed", [3, 8, 21])
    def test_the_pick_comes_from_the_games_own_seed(self, make_night, seed) -> None:
        night = make_night(TABLE, CENTER, seed=seed, night_wave_seconds=60)
        night.start()

        night.host_close_window()

        target = her_log(night)[0]["targets"]["player_id"]
        assert target == seeded_target(night, seed)

    def test_the_end_board_shows_whom_she_copied(self, table) -> None:
        night = table()
        night.start()
        target = seeded_target(night)
        night.fire_timer(1)
        night.fire_timer(2)
        assert night.refresh().phase == Phase.DISCUSSION

        rows = list(night.game.player_roles.order_by("seat"))
        timeline = night_results.night_timeline_for(night.game, rows)
        assert timeline is not None
        copy = next(s for s in timeline["steps"] if s["action"] == "copy")
        assert copy["actors"] == [uid(night, "d")]
        assert copy["made_by_server"] is True
        assert copy["looked_at"][0]["player_id"] == target
        assert (
            copy["copied_role"] == night.role_of(name_of(night, target)).original_role
        )


class TestTheFollowUpSheThenOwes:
    def test_a_copied_drunk_is_swapped_by_the_server_too(self, table) -> None:
        night = table()
        deal_target(night, "Drunk")
        night.start()
        index = night_window.drunk_timeout_center_index(SEED, uid(night, "d"), 3)

        night.fire_timer(1)

        look, swap = her_log(night)
        assert look["made_by_server"] is True
        assert swap["role_acting_as"] == "Drunk"
        assert swap["targets"] == {"center_index": index}
        assert swap["made_by_server"] is True
        assert night.role_of("d").current_role == CENTER[index]

    def test_a_copied_minion_still_sees_the_werewolves(self, table) -> None:
        night = table()
        deal_target(night, "Minion")
        night.start()

        night.fire_timer(1)

        look, team = her_log(night)
        assert look["made_by_server"] is True
        assert team["role_acting_as"] == "Minion"
        assert team["action_type"] == "see_team"
        assert team["result"]["werewolves"] == [uid(night, holder(night, "Werewolf"))]

    def test_a_copied_seer_who_never_chose_looks_at_nothing(self, table) -> None:
        night = table()
        deal_target(night, "Seer")
        night.start()

        night.fire_timer(1)

        assert [e["action_type"] for e in her_log(night)] == ["peek_player", "skip"]

    def test_a_copied_werewolf_wakes_with_the_werewolves(self, table) -> None:
        night = table()
        deal_target(night, "Werewolf")
        night.start()
        night.fire_timer(1)

        assert night.prompt("d")["role_acting_as"] == "Werewolf"
        night.fire_timer(2)

        team = night.results("d")[-1]
        assert team["wave"] == 2
        wolf = night.display_name(holder(night, "Werewolf"))
        assert team["revealed_info"]["teammate_names"] == [wolf]


class TestALookThatHoldsNoOtherPlayer:
    @pytest.mark.parametrize(
        "picks",
        [[], [{"self": True}], [{"center_index": 1}]],
        ids=["nothing", "her-own-card", "a-centre-card"],
    )
    def test_the_server_looks_for_her_at_once(self, table, picks) -> None:
        night = table()
        night.start()
        target = seeded_target(night)

        response = night.choose("d", picks)

        assert response.status_code == status.HTTP_200_OK
        assert night.refresh().current_wave == 1
        (look,) = response.data["night_results"]
        assert look["revealed_info"]["nothing_chosen"] is True
        assert look["revealed_info"]["target_name"] == night.display_name(
            name_of(night, target)
        )
        assert her_log(night)[0]["made_by_server"] is True

    def test_she_then_chooses_her_follow_up_herself(self, table) -> None:
        night = table()
        deal_target(night, "Seer")
        night.start()

        night.choose("d", [{"self": True}])
        prompt = night.prompt("d")
        assert prompt["role_acting_as"] == "Seer"
        assert prompt["chooses_left"] == 1

        night.choose("d", [{"player_id": uid(night, holder(night, "Werewolf"))}])
        night.fire_timer(1)

        assert night.results("d")[1]["revealed_info"]["role"] == "Werewolf"


class TestNoCopyIsLost:
    def test_a_look_sent_after_window_one_closed_is_refused_and_she_has_copied(
        self, table
    ) -> None:
        night = table()
        night.start()
        stale = staged(
            night,
            {"action_type": "choose", "picks": [{"player_id": uid(night, "wolf")}]},
        )
        night.fire_timer(1)

        night.client.force_authenticate(user=night.users["d"])
        with night.committed():
            response = night.client.post(
                reverse("onuw:night-action", kwargs={"game_id": str(night.game.id)}),
                {**stale, "chosen": 0},
                format="json",
            )

        assert response.status_code == status.HTTP_409_CONFLICT
        assert "copied_role" in night.role_of("d").night_action_data


class TestNobodyElseLearnsIt:
    def test_the_others_see_and_hear_what_they_would_after_a_chosen_look(
        self, make_night
    ) -> None:
        def play(chosen: bool, tag: str) -> str:
            # No Drunk: the server's swap for one is seeded by player id.
            table = {
                f"{name}{tag}": "Robber" if role == "Drunk" else role
                for name, role in TABLE.items()
            }
            night = make_night(table, CENTER, night_wave_seconds=60)
            her = night.users[f"d{tag}"].id
            target = uid(night, deal_target(night, "Werewolf", her=f"d{tag}"))
            before = len(night.recorder.events)
            night.start()
            if chosen:
                night.choose(f"d{tag}", [{"player_id": target}])
            if night.refresh().current_wave == 1:
                night.host_close_window()
            assert night.refresh().current_wave == 2
            heard = [
                e["type"]
                for g, e in night.recorder.events[before:]
                if not g.endswith(f"_{her}")
            ]
            # Each player by the card they were dealt: the seeded pick differs.
            dealt = {n: night.role_of(n).original_role for n in night.users}
            seen = {
                dealt[n]: night.results(n)
                for n in night.users
                if dealt[n] != "Doppelganger"
            }
            said = json.dumps([heard, seen], sort_keys=True)
            for name in sorted(dealt, key=len, reverse=True):
                said = said.replace(night.display_name(name), dealt[name])
            return said

        assert play(chosen=False, tag="Q") == play(chosen=True, tag="Z")
