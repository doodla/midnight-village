"""
A vote for no one, and a given vote that moves until the vote ends (issue #339).

``target_player_id: null`` is a vote for no one, from any player in any game. A given
vote (``lock: true``) is replaced by a later given vote until the vote ends (every
present player has given one, the deadline, the host); a change tells the table
nothing. A pick after the vote is given is refused, so the given vote is what counts.

All through the real API, five players, seat order different from user-id order.
"""

import threading
from typing import Any

from django.db import connections
from django.urls import reverse

import pytest
from rest_framework import status
from rest_framework.test import APIClient

from apps.onuw.models import Game, Phase, PlayerRole
from tests.onuw.pending import all_but
from tests.onuw.stages import current_stage
from tests.onuw.test_lock_in_voting import (
    fire_voting_deadline,
    lock,
    me,
    pick,
    post_vote,
    vote_night,
)

pytestmark = pytest.mark.integration

__all__ = ["vote_night"]


def for_no_one(night: Any, voter: str, *, given: bool, **extra: Any) -> Any:
    body = {"target_player_id": None, "lock": given, **extra}
    return post_vote(night, voter, body)


def held(night: Any, name: str) -> tuple[int | None, bool, bool]:
    pr = night.role_of(name)
    return pr.vote_target_id, pr.vote_no_one, pr.has_acted


def results_players(night: Any) -> dict[str, dict[str, Any]]:
    night.client.force_authenticate(user=night.host)
    body = night.client.get(
        reverse("onuw:results", kwargs={"game_id": str(night.game.id)})
    ).data
    names = {u.id: name for name, u in night.users.items()}
    by_seat = {p["seat"]: p for p in body["players"]}
    seats = {night.role_of(n).seat: n for n in names.values()}
    return {seats[s]: p for s, p in by_seat.items()}


class TestAVoteForNoOne:
    def test_a_werewolf_and_a_villager_get_the_same_answer(self, vote_night) -> None:
        night = vote_night

        wolf = for_no_one(night, "wolf", given=True)
        villager = for_no_one(night, "villager", given=True)

        assert wolf.status_code == villager.status_code == status.HTTP_200_OK
        assert wolf.data == {
            "status": "submitted",
            "target_player_id": None,
            "locked": True,
            "progress": {
                "stage": "vote",
                "done": 1,
                "needed": 5,
                "pending": all_but(night, "wolf"),
                "gone": [],
            },
        }
        assert villager.data == {
            **wolf.data,
            "progress": {
                **wolf.data["progress"],
                "done": 2,
                "pending": all_but(night, "wolf", "villager"),
                "gone": [],
            },
        }
        assert held(night, "wolf") == (None, True, True)
        assert me(night, "wolf")["my_vote"] == {
            "target_player_id": None,
            "locked": True,
        }

    def test_a_pick_of_no_one_is_held_and_counts_at_the_deadline(
        self, vote_night
    ) -> None:
        night = vote_night

        picked = for_no_one(night, "robber", given=False)

        assert picked.data == {"status": "picked", "target_player_id": None}
        assert me(night, "robber")["my_vote"] == {
            "target_player_id": None,
            "locked": False,
        }
        assert me(night, "robber")["progress"]["done"] == 0
        for_no_one(night, "seer", given=False)
        for_no_one(night, "villager", given=False)
        lock(night, "wolf", "seer")
        lock(night, "hunter", "seer")
        fire_voting_deadline(night)
        assert night.game.results["eliminated_players"] == []

    def test_a_pick_of_a_player_after_a_pick_of_no_one_clears_it(
        self, vote_night
    ) -> None:
        night = vote_night
        for_no_one(night, "robber", given=False)

        pick(night, "robber", "wolf")

        assert held(night, "robber") == (night.users["wolf"].id, False, False)


class TestCounting:
    def test_no_one_with_the_most_votes_kills_nobody(self, vote_night) -> None:
        night = vote_night
        for name in ("robber", "seer", "villager"):
            for_no_one(night, name, given=True)
        lock(night, "wolf", "seer")
        lock(night, "hunter", "seer")

        assert night.refresh().phase == Phase.RESULTS
        assert night.game.results["eliminated_players"] == []
        assert night.game.results["winning_teams"] == ["werewolf"]
        players = results_players(night)
        assert players["robber"]["voted_no_one"] is True
        assert players["robber"]["vote_target_id"] is None
        assert players["wolf"]["voted_no_one"] is False
        assert players["wolf"]["vote_target_id"] == night.users["seer"].id

    def test_a_tie_with_no_one_kills_the_tied_player(self, vote_night) -> None:
        night = vote_night
        for_no_one(night, "robber", given=True)
        for_no_one(night, "villager", given=True)
        lock(night, "seer", "wolf")
        lock(night, "hunter", "wolf")
        lock(night, "wolf", "seer")

        assert night.refresh().phase == Phase.RESULTS
        assert night.game.results["eliminated_players"] == [night.users["wolf"].id]
        assert night.game.results["winning_teams"] == ["village"]

    def test_a_hunter_who_voted_for_no_one_dies_alone(self, vote_night) -> None:
        night = vote_night
        for_no_one(night, "hunter", given=True)
        for name in ("wolf", "seer", "robber", "villager"):
            lock(night, name, "hunter")

        assert night.refresh().phase == Phase.RESULTS
        assert night.game.results["eliminated_players"] == [night.users["hunter"].id]

    def test_a_player_who_gave_nothing_is_not_a_vote_for_no_one(
        self, vote_night
    ) -> None:
        night = vote_night
        lock(night, "wolf", "seer")

        fire_voting_deadline(night)

        assert results_players(night)["robber"]["voted_no_one"] is False

    def test_a_row_naming_a_player_and_no_one_counts_once_for_the_player(
        self, vote_night
    ) -> None:
        night = vote_night
        seer = night.users["seer"].id
        for_no_one(night, "robber", given=True)
        PlayerRole.objects.filter(pk=night.role_of("robber").pk).update(
            vote_target_id=seer
        )

        assert me(night, "robber")["my_vote"] == {
            "target_player_id": seer,
            "locked": True,
        }
        lock(night, "villager", "seer")
        for_no_one(night, "wolf", given=True)
        for_no_one(night, "hunter", given=True)
        lock(night, "seer", "wolf")

        assert night.refresh().phase == Phase.RESULTS
        assert night.game.results["eliminated_players"] == [seer]
        robber = results_players(night)["robber"]
        assert (robber["vote_target_id"], robber["voted_no_one"]) == (seer, False)


class TestAGivenVoteMoves:
    def test_a_given_vote_moves_to_a_player_and_to_no_one(self, vote_night) -> None:
        night = vote_night
        seer, wolf = night.users["seer"].id, night.users["wolf"].id
        lock(night, "robber", "seer")
        night.recorder.events.clear()

        moved = lock(night, "robber", "wolf")
        assert moved.data == {
            "status": "submitted",
            "target_player_id": wolf,
            "locked": True,
            "progress": {
                "stage": "vote",
                "done": 1,
                "needed": 5,
                "pending": all_but(night, "robber"),
                "gone": [],
            },
        }
        assert held(night, "robber") == (wolf, False, True)
        assert for_no_one(night, "robber", given=True).status_code == 200
        assert held(night, "robber") == (None, True, True)
        assert lock(night, "robber", "seer").data["target_player_id"] == seer
        assert held(night, "robber") == (seer, False, True)
        # The table hears nothing: the count did not move, and nobody learns who moved.
        assert night.recorder.events == []
        assert night.refresh().phase == Phase.VOTING

    def test_the_moved_vote_is_the_one_counted(self, vote_night) -> None:
        night = vote_night
        lock(night, "robber", "seer")
        lock(night, "robber", "wolf")
        lock(night, "seer", "wolf")

        fire_voting_deadline(night)

        assert night.game.results["eliminated_players"] == [night.users["wolf"].id]

    def test_a_pick_after_the_vote_is_given_changes_nothing(self, vote_night) -> None:
        night = vote_night
        lock(night, "robber", "seer")

        for reply in (
            pick(night, "robber", "wolf"),
            for_no_one(night, "robber", given=False),
        ):
            assert reply.status_code == status.HTTP_409_CONFLICT
            assert reply.data["code"] == "vote_locked"
        assert held(night, "robber") == (night.users["seer"].id, False, True)

    def test_a_late_move_with_an_older_asked_is_stale(self, vote_night) -> None:
        night = vote_night
        lock(night, "robber", "seer", asked=2000)
        lock(night, "robber", "wolf", asked=3000)

        late = lock(night, "robber", "seer", asked=2500)
        again = lock(night, "robber", "wolf", asked=3000)

        assert late.status_code == status.HTTP_409_CONFLICT
        assert late.data["code"] == "stale_request"
        assert late.data["newest"] == 3000
        assert again.status_code == status.HTTP_200_OK
        assert held(night, "robber") == (night.users["wolf"].id, False, True)

    def test_a_move_after_the_last_vote_is_for_a_stage_that_is_over(
        self, vote_night
    ) -> None:
        night = vote_night
        token = current_stage(night.game.id)
        for name, target in (
            ("robber", "seer"),
            ("wolf", "seer"),
            ("seer", "wolf"),
            ("hunter", "wolf"),
        ):
            lock(night, name, target)
        lock(night, "villager", "wolf")
        before = dict(Game.objects.get(id=night.game.id).results)

        late = lock(night, "robber", "wolf", stage=token)

        assert late.status_code == status.HTTP_409_CONFLICT
        assert late.data["code"] == "wrong_stage"
        assert held(night, "robber") == (night.users["seer"].id, False, True)
        assert Game.objects.get(id=night.game.id).results == before

    @pytest.mark.django_db(transaction=True)
    def test_a_move_racing_the_last_vote_lands_before_or_is_refused(
        self, vote_night
    ) -> None:
        night = vote_night
        for name, target in (
            ("robber", "seer"),
            ("wolf", "seer"),
            ("seer", "wolf"),
            ("hunter", "wolf"),
        ):
            lock(night, name, target)
        url = reverse("onuw:vote", kwargs={"game_id": str(night.game.id)})
        token = current_stage(night.game.id)
        barrier = threading.Barrier(2)
        codes: dict[str, int] = {}

        def send(voter: str, target: str) -> None:
            try:
                client = APIClient()
                client.force_authenticate(user=night.users[voter])
                barrier.wait(timeout=10)
                body = {
                    "target_player_id": night.users[target].id,
                    "lock": True,
                    "stage": token,
                }
                codes[voter] = client.post(url, body, format="json").status_code
            finally:
                connections.close_all()

        threads = [
            threading.Thread(target=send, args=("villager", "wolf")),
            threading.Thread(target=send, args=("robber", "wolf")),
        ]
        for t in threads:
            t.start()
        for t in threads:
            t.join(timeout=30)

        assert codes["villager"] == status.HTTP_200_OK
        assert codes["robber"] in (status.HTTP_200_OK, status.HTTP_409_CONFLICT)
        assert night.refresh().phase == Phase.RESULTS
        moved = codes["robber"] == status.HTTP_200_OK
        robber = night.role_of("robber").vote_target_id
        assert robber == night.users["wolf" if moved else "seer"].id
        assert len(night.broadcasts("vote.reveal")) == 1
