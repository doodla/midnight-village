"""
Who a stage still waits on: ``progress.pending`` at the look, the talk and the vote.

The owner, 8 December 2026: "where readying is a thing or voting. I need everyone to
know who's pending." Every phone gets the same list of player ids, in seat order, in
``/me/``, in a tap's answer and in the table's ``progress`` event. Everyone looks,
readies and votes, so the list never depends on a card or on what anyone voted for.
Practice players and players gone past the grace period are never in it; the night
windows have no list at all.

All through the real API; seat order differs from user-id order (``Night``).
"""

from __future__ import annotations

from typing import Any

from django.urls import reverse

import pytest
from rest_framework import status

from apps.core.models import User
from apps.core.practice import USERNAME_PREFIX
from apps.onuw import night_flow, night_window, readiness
from apps.onuw.models import Phase, PlayerRole
from tests.onuw.pending import seated
from tests.onuw.stages import staged
from tests.onuw.test_night_windows import Night
from tests.onuw.test_presence import drop, fire_grace, to_voting

pytestmark = pytest.mark.integration

ROLES = {
    "wolf": "Werewolf",
    "seer": "Seer",
    "hunter": "Hunter",
    "robber": "Robber",
    "villager": "Villager",
}
CENTER = ["Villager", "Tanner", "Villager"]
OTHER_HAND = {
    "ann": "Villager",
    "bo": "Werewolf",
    "cy": "Tanner",
    "di": "Werewolf",
    "ed": "Seer",
}
OTHER_CENTER = ["Hunter", "Robber", "Villager"]


def me(night: Night, name: str) -> dict[str, Any]:
    night.client.force_authenticate(user=night.users[name])
    response = night.client.get(
        reverse("onuw:game-me", kwargs={"game_id": str(night.game.id)})
    )
    assert response.status_code == status.HTTP_200_OK
    return response.data


def post(night: Night, who: str, route: str, body: dict[str, Any]) -> Any:
    night.client.force_authenticate(user=night.users[who])
    with night.committed():
        return night.client.post(
            reverse(route, kwargs={"game_id": str(night.game.id)}),
            staged(night, body),
            format="json",
        )


def ready(night: Night, who: str, value: bool = True) -> Any:
    return post(night, who, "onuw:ready", {"ready": value})


def vote(night: Night, voter: str, target: str, *, lock: bool) -> Any:
    body = {"target_player_id": night.users[target].id, "lock": lock}
    return post(night, voter, "onuw:vote", body)


def pendings(night: Night) -> list[list[int]]:
    return [e["pending"] for e in night.broadcasts("progress")]


def every_view(night: Night) -> list[dict[str, Any]]:
    return [me(night, name)["progress"] for name in night.users]


def seats(night: Night, ids: list[int]) -> list[int]:
    seat_of = dict(
        PlayerRole.objects.filter(game=night.game).values_list("user_id", "seat")
    )
    return [seat_of[pid] for pid in ids]


def the_same_taps(make_night, hand: dict[str, str], center: list[str]) -> list[Any]:
    """Seats 1 and 3 ready in the talk; at the vote seat 2 picks, seats 0 and 4
    lock. Every list any phone got, as seats."""
    night = make_night(hand, center, discussion_seconds=300, voting_seconds=120)
    night.start()
    with night.committed():
        night_window.transition_to_discussion(night.game)
    night.refresh()
    at = list(hand)
    heard = [ready(night, at[s]).data["progress"]["pending"] for s in (1, 3)]
    heard += [view["pending"] for view in every_view(night)]
    to_voting(night)
    vote(night, at[2], at[0], lock=False)
    for s in (0, 4):
        heard.append(vote(night, at[s], at[2], lock=True).data["progress"]["pending"])
    heard += [view["pending"] for view in every_view(night)]
    heard += pendings(night)
    return [seats(night, ids) for ids in heard]


def make_practice(night: Night, name: str) -> None:
    User.objects.filter(id=night.users[name].id).update(
        username=f"{USERNAME_PREFIX}{name}"
    )


@pytest.fixture
def looking(make_night) -> Night:
    night = make_night(ROLES, CENTER, card_look_seconds=30, night_wave_seconds=60)
    with night.committed():
        night_flow.begin_night(night.game)
    night.refresh()
    assert (night.game.phase, night.game.current_wave) == (Phase.NIGHT, 0)
    return night


@pytest.fixture
def talking(make_night) -> Night:
    night = make_night(ROLES, CENTER, discussion_seconds=300, voting_seconds=120)
    night.start()
    with night.committed():
        night_window.transition_to_discussion(night.game)
    night.refresh()
    assert night.game.phase == Phase.DISCUSSION
    return night


@pytest.fixture
def voting(make_night) -> Night:
    night = make_night(ROLES, CENTER, voting_seconds=120)
    night.start()
    to_voting(night)
    return night


class TestTheLook:
    def test_the_stage_opens_waiting_on_everyone_in_seat_order(self, looking) -> None:
        night = looking

        assert pendings(night) == [seated(night, *ROLES)]
        assert me(night, "seer")["progress"]["pending"] == seated(night, *ROLES)

    def test_a_look_drops_off_the_list_for_every_phone(self, looking) -> None:
        night = looking

        answer = ready(night, "wolf")
        ready(night, "seer")

        left = seated(night, "hunter", "robber", "villager")
        assert answer.data["progress"]["pending"] == seated(
            night, "seer", "hunter", "robber", "villager"
        )
        assert pendings(night)[-1] == left
        assert every_view(night) == [
            {"stage": "look", "done": 2, "needed": 5, "pending": left, "gone": []}
        ] * len(ROLES)


class TestTheTalk:
    def test_ready_and_unready_move_a_player_off_and_back_on(self, talking) -> None:
        night = talking
        night.recorder.events.clear()

        ready(night, "seer")
        ready(night, "hunter")
        ready(night, "seer", False)

        assert pendings(night) == [
            seated(night, "wolf", "hunter", "robber", "villager"),
            seated(night, "wolf", "robber", "villager"),
            seated(night, "wolf", "seer", "robber", "villager"),
        ]
        assert {tuple(view["pending"]) for view in every_view(night)} == {
            tuple(seated(night, "wolf", "seer", "robber", "villager"))
        }

    def test_a_phone_gone_past_its_grace_leaves_every_list(self, talking) -> None:
        night = talking
        ready(night, "seer")
        drop(night, "hunter", seconds_ago=100_000)

        fire_grace(night, "hunter")

        left = seated(night, "wolf", "robber", "villager")
        assert pendings(night)[-1] == left
        assert every_view(night) == [
            {
                "stage": "talk",
                "done": 1,
                "needed": 4,
                "pending": left,
                "gone": seated(night, "hunter"),
            }
        ] * len(ROLES)

    def test_the_last_one_ready_gone_past_its_grace_ends_the_talk(
        self, talking
    ) -> None:
        night = talking
        for name in ("wolf", "seer", "robber", "villager"):
            ready(night, name)
        drop(night, "hunter", seconds_ago=100_000)

        fire_grace(night, "hunter")

        assert night.game.phase == Phase.VOTING


class TestTheVote:
    def test_only_a_locked_vote_leaves_the_list(self, voting) -> None:
        night = voting
        night.recorder.events.clear()

        vote(night, "robber", "seer", lock=False)
        assert me(night, "wolf")["progress"]["pending"] == seated(night, *ROLES)

        answer = vote(night, "robber", "seer", lock=True)

        left = seated(night, "wolf", "seer", "hunter", "villager")
        assert answer.data["progress"]["pending"] == left
        assert pendings(night) == [left]
        assert every_view(night) == [
            {"stage": "vote", "done": 1, "needed": 5, "pending": left, "gone": []}
        ] * len(ROLES)

    @pytest.mark.parametrize("target", ["seer", "wolf", "villager"])
    def test_the_list_never_says_whom_anyone_voted_for(self, voting, target) -> None:
        """The same seats locking in, whatever they chose: the same list."""
        night = voting

        vote(night, "robber", target, lock=True)
        vote(night, "hunter", target, lock=False)

        left = seated(night, "wolf", "seer", "hunter", "villager")
        assert every_view(night) == [
            {"stage": "vote", "done": 1, "needed": 5, "pending": left, "gone": []}
        ] * len(ROLES)

    def test_changing_a_locked_vote_changes_nothing_anyone_sees(self, voting) -> None:
        night = voting
        vote(night, "robber", "seer", lock=True)
        before = every_view(night)
        night.recorder.events.clear()

        vote(night, "robber", "wolf", lock=True)

        assert every_view(night) == before
        assert night.broadcasts("progress") == []


class TestNeverARole:
    def test_two_different_hands_making_the_same_taps_get_the_same_lists(
        self, make_night
    ) -> None:
        first = the_same_taps(make_night, ROLES, CENTER)
        second = the_same_taps(make_night, OTHER_HAND, OTHER_CENTER)

        assert first == second
        assert first[:2] == [[0, 2, 3, 4], [0, 2, 4]]
        assert first[-1] == [1, 2, 3]


class TestNeverListed:
    def test_a_practice_player_is_never_pending(self, voting) -> None:
        night = voting
        make_practice(night, "villager")

        progress = readiness.vote_progress(night.refresh())

        assert progress == {
            "stage": "vote",
            "done": 0,
            "needed": 5,
            "pending": seated(night, "wolf", "seer", "hunter", "robber"),
            "gone": [],
        }

    def test_a_player_gone_past_the_grace_period_is_not_waited_on(self, voting) -> None:
        night = voting
        drop(night, "hunter", seconds_ago=100_000)

        view = me(night, "wolf")["progress"]

        assert view["pending"] == seated(night, "wolf", "seer", "robber", "villager")
        assert view["needed"] == 4


class TestWhoLeft:
    def test_every_phone_is_told_who_left_in_seat_order(self, voting) -> None:
        night = voting
        drop(night, "villager", seconds_ago=100_000)
        drop(night, "seer", seconds_ago=100_000)
        drop(night, "robber", seconds_ago=1)

        views = every_view(night)

        assert {tuple(view["gone"]) for view in views} == {
            tuple(seated(night, "seer", "villager"))
        }
        assert views[0]["needed"] == 3

    def test_a_phone_inside_its_grace_has_not_left(self, voting) -> None:
        night = voting
        drop(night, "robber", seconds_ago=1)

        assert me(night, "wolf")["progress"]["gone"] == []


class TestTheNight:
    def test_a_night_window_has_no_list(self, make_night) -> None:
        night = make_night(ROLES, CENTER)
        night.start()
        assert night.game.phase == Phase.NIGHT

        assert {str(me(night, name)["progress"]) for name in ROLES} == {"None"}
        assert night.broadcasts("progress") == []
