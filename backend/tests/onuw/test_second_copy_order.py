"""A tap and its second copy, in any order, and a changed tap between them
(``apps/core/second_copy.py``, ``apps/core/asked.py``).

The fault these hold off: a vote hangs on a dead line, the player changes it, and the
first vote's copy arrives late. The older one may never win. Both copies of one tap
carry the same ``asked`` and the same body; the later tap a higher ``asked``. Each tap
goes by the usual road (``first_of``) and as a plain copy (``copy_of``).
"""

from __future__ import annotations

import itertools
import random
from typing import Any

from django.test import override_settings

import pytest

from apps.onuw.models import Game, Phase
from tests.onuw.picking import close, code, pick, pick_body
from tests.onuw.second_copies import (
    ACTION,
    APP,
    READY,
    VOTE,
    by_key,
    copy_of,
    first_of,
    key_of,
    plain,
    ready_body,
    route,
    told,
    vote_body,
    wrapped,
)
from tests.onuw.test_asked import stale
from tests.onuw.test_night_windows import Night
from tests.onuw.test_pick_races import ROUNDS, together
from tests.onuw.test_resend import (
    DOPPEL_ROBBER,
    LONE,
    choose_body,
    pid,
    player,
    snapshot,
    to_talk,
    to_vote,
)

pytestmark = pytest.mark.integration

ROADS = [first_of, copy_of]
TWICE = [(first_of, copy_of), (copy_of, first_of), (copy_of, copy_of)]
TIMED = {"night_wave_seconds": 60, "discussion_seconds": 300, "voting_seconds": 120}


@pytest.fixture(autouse=True)
def second_copy_on():
    with override_settings(
        SECOND_COPY=True, CORS_ALLOWED_ORIGINS=[APP], CORS_ALLOW_ALL_ORIGINS=False
    ):
        yield


@pytest.fixture
def talking(make_night) -> Night:
    night = make_night(LONE, **TIMED)
    night.start()
    to_talk(night)
    return night


@pytest.fixture
def voting(make_night) -> Night:
    night = make_night(LONE, **TIMED)
    night.start()
    to_vote(night)
    return night


def standing(night: Night, who: str) -> int | None:
    return night.role_of(who).vote_target_id


@pytest.mark.parametrize("roads", TWICE)
@pytest.mark.parametrize("lock", [True, False])
def test_a_vote_and_its_copy_are_one_vote(voting, roads, lock) -> None:
    body = vote_body(voting, "wolf", 1000, lock=lock)
    first, second = roads

    one = first(voting, "seer", VOTE, body)
    before, events = snapshot(voting), len(voting.recorder.events)
    two = second(voting, "seer", VOTE, body)

    assert told(one) == told(two) == (200, None)
    assert one.content == two.content
    if lock:
        assert two.json()["progress"]["done"] == 1
    assert snapshot(voting) == before
    assert len(voting.recorder.events) == events


@pytest.mark.parametrize("roads", TWICE)
@pytest.mark.parametrize("ready", [True, False])
def test_a_ready_and_its_copy_are_one_ready(talking, roads, ready) -> None:
    first_of(talking, "seer", READY, ready_body(talking, not ready, 10))
    body = ready_body(talking, ready, 1000)

    one, two = (road(talking, "seer", READY, body) for road in roads)

    assert told(one) == told(two) == (200, None)
    assert one.content == two.content
    assert two.json()["progress"]["done"] == int(ready)
    assert talking.role_of("seer").phase_ready is ready


@pytest.mark.parametrize("roads", TWICE)
@pytest.mark.parametrize("kind", ["choose", "pick"])
def test_a_night_choice_and_its_copy_are_one(open_night, roads, kind) -> None:
    night = open_night()
    body = pick_body(night, "robber", [player(night, "wolf")])
    body["action_type"] = kind

    one = roads[0](night, "robber", ACTION, body)
    before = snapshot(night)
    two = roads[1](night, "robber", ACTION, body)

    assert told(one) == told(two) == (200, None)
    assert one.content == two.content
    assert snapshot(night) == before
    close(night, "host")
    assert night.role_of("robber").current_role == "Werewolf"


@pytest.mark.parametrize("roads", TWICE)
def test_the_doppelgangers_look_and_its_copy_never_make_her_second_choice(
    make_night, roads
) -> None:
    """Her copied look must not be read as the follow-up of the role she copied."""
    night = make_night(
        DOPPEL_ROBBER, **{**TIMED, "night_doppelganger_window_seconds": 15}
    )
    night.start()
    look = {**choose_body(night, "dop", [player(night, "robber")]), "asked": 1000}

    for road in roads:
        assert told(road(night, "dop", ACTION, look)) == (200, None)
    follow = {**choose_body(night, "dop", [player(night, "wolf")]), "asked": 2000}
    assert follow["chosen"] == 1
    assert told(copy_of(night, "dop", ACTION, follow)) == (200, None)
    assert told(copy_of(night, "dop", ACTION, look)) == (200, None)

    assert night.chosen("dop") == 2
    close(night, "host")
    assert night.role_of("dop").current_role == "Werewolf"


@pytest.mark.parametrize("road", ROADS)
@pytest.mark.parametrize("locks", list(itertools.product([True, False], repeat=2)))
def test_the_older_votes_copy_never_wins_over_the_changed_vote(
    voting, road, locks
) -> None:
    """THE fault: the vote for the Robber hangs, the player changes to the Werewolf by
    the usual road, then the Robber vote's copy arrives, and at last its first."""
    older = vote_body(voting, "robber", 1000, lock=locks[0])
    newer = vote_body(voting, "wolf", 2000, lock=locks[1])
    assert told(first_of(voting, "seer", VOTE, newer)) == (200, None)
    before, events = snapshot(voting), len(voting.recorder.events)

    for late in (road, copy_of, first_of):
        answer = late(voting, "seer", VOTE, older)
        assert answer.status_code == 409
        if locks[1] and not locks[0]:
            assert answer.json()["code"] == "vote_locked"
        else:
            assert answer.json() == stale(2000)

    assert standing(voting, "seer") == pid(voting, "wolf")
    assert voting.role_of("seer").has_acted is locks[1]
    assert snapshot(voting) == before
    assert len(voting.recorder.events) == events


ORDERS = sorted(set(itertools.permutations(["A", "A copy", "B", "B copy"])))


@pytest.mark.parametrize("order", ORDERS, ids=" ".join)
@pytest.mark.parametrize("newer", ["wolf", None])
def test_every_order_of_two_votes_and_their_copies_leaves_the_newer(
    voting, order, newer
) -> None:
    bodies = {
        "A": vote_body(voting, "robber", 1000),
        "B": vote_body(voting, newer, 2000),
    }
    for sent in order:
        road = copy_of if sent.endswith("copy") else first_of
        answer = road(voting, "seer", VOTE, bodies[sent[0]])
        assert answer.status_code in (200, 409)
        if sent[0] == "B":
            assert answer.status_code == 200

    row = voting.role_of("seer")
    assert (row.vote_target_id, row.has_acted) == (newer and pid(voting, newer), True)
    assert voting.refresh().phase == Phase.VOTING


@pytest.mark.parametrize("order", ORDERS, ids=" ".join)
@pytest.mark.parametrize("newer", [True, False])
def test_every_order_of_ready_and_un_ready_leaves_the_newer(
    talking, order, newer
) -> None:
    bodies = {
        "A": ready_body(talking, not newer, 1000),
        "B": ready_body(talking, newer, 2000),
    }
    for sent in order:
        road = copy_of if sent.endswith("copy") else first_of
        answer = road(talking, "seer", READY, bodies[sent[0]])
        assert answer.status_code in (200, 409)
        if sent[0] == "B":
            assert answer.status_code == 200

    assert talking.role_of("seer").phase_ready is newer


def test_an_old_readys_copy_does_not_end_the_talk(talking) -> None:
    for name in ("wolf", "seer", "robber", "hunter"):
        first_of(talking, name, READY, ready_body(talking, True, 10))
    older = ready_body(talking, True, 1000)
    first_of(talking, "villager", READY, ready_body(talking, False, 2000))

    assert copy_of(talking, "villager", READY, older).json() == stale(2000)
    assert talking.refresh().phase == Phase.DISCUSSION


@pytest.mark.parametrize("order", ORDERS, ids=" ".join)
def test_every_order_of_two_tapped_cards_leaves_the_newer(open_night, order) -> None:
    night = open_night()
    bodies = {
        "A": pick_body(night, "robber", [player(night, "seer")], 1000),
        "B": pick_body(night, "robber", [player(night, "wolf")], 2000),
    }
    for sent in order:
        road = copy_of if sent.endswith("copy") else first_of
        assert road(night, "robber", ACTION, bodies[sent[0]]).status_code in (200, 409)

    assert night.prompt("robber")["picks"] == [player(night, "wolf")]
    close(night, "timer")
    assert night.role_of("robber").current_role == "Werewolf"


@pytest.mark.parametrize("road", ROADS)
def test_an_old_choice_does_not_replace_a_card_tapped_after_it(
    open_night, road
) -> None:
    """Its first copy too, crawling out of the dead line last."""
    night = open_night()
    older = {**choose_body(night, "robber", [player(night, "seer")]), "asked": 1000}
    pick(night, "robber", [player(night, "wolf")], 2000)
    before = snapshot(night)

    late = road(night, "robber", ACTION, older)

    assert late.status_code == 409
    assert late.json() == stale(2000)
    assert snapshot(night) == before
    close(night, "timer")
    assert night.role_of("robber").current_role == "Werewolf"


def test_a_choice_without_asked_replaces_any_tapped_card(open_night) -> None:
    night = open_night()
    pick(night, "robber", [player(night, "wolf")], 2**53 - 1)
    choice = choose_body(night, "robber", [player(night, "seer")])
    assert "asked" not in choice

    assert told(first_of(night, "robber", ACTION, choice)) == (200, None)

    close(night, "host")
    assert night.role_of("robber").current_role == "Seer"


@pytest.mark.parametrize("road", ROADS)
def test_a_phone_whose_clock_is_behind_chooses_above_newest(open_night, road) -> None:
    """A player's second phone: its newest tap is older than the first phone's card."""
    night = open_night()
    pick(night, "robber", [player(night, "wolf")], 5000)
    choice = choose_body(night, "robber", [player(night, "seer")])
    lost = road(night, "robber", ACTION, {**choice, "asked": 1000})
    assert lost.status_code == 409

    again = {**choice, "asked": lost.json()["newest"] + 1}

    assert told(road(night, "robber", ACTION, again)) == (200, None)
    close(night, "host")
    assert night.role_of("robber").current_role == "Seer"


@pytest.mark.parametrize("road", ROADS)
@pytest.mark.parametrize("bad", [None, True, -1, "7", 1.5, 2**53])
def test_a_choice_whose_asked_cannot_be_read_is_refused(open_night, road, bad) -> None:
    night = open_night()
    choice = choose_body(night, "robber", [player(night, "seer")])

    refused = road(night, "robber", ACTION, {**choice, "asked": bad})

    assert told(refused) == (400, "bad_request")
    assert night.role_of("robber").has_acted is False


@pytest.mark.parametrize("road", ROADS)
@pytest.mark.parametrize("asked", [2000, 2001])
def test_a_choice_not_older_than_the_tapped_card_is_taken(
    open_night, asked, road
) -> None:
    night = open_night()
    pick(night, "robber", [player(night, "wolf")], 2000)
    choice = choose_body(night, "robber", [player(night, "seer")])

    taken = road(night, "robber", ACTION, {**choice, "asked": asked})

    assert told(taken) == (200, None)
    after = pick(night, "robber", [player(night, "wolf")], 3000, chosen=0)
    assert code(after) == (409, "already_chosen")
    close(night, "host")
    assert night.role_of("robber").current_role == "Seer"


@pytest.mark.parametrize("road", ROADS)
def test_a_choice_that_was_taken_is_final_whichever_copy_comes_after(
    open_night, road
) -> None:
    """The night's own rule (contract, section 5), the same on both roads."""
    night = open_night()
    chosen = {**choose_body(night, "robber", [player(night, "wolf")]), "asked": 2000}
    other = {**chosen, "picks": [player(night, "seer")], "asked": 1000}
    first_of(night, "robber", ACTION, chosen)
    before = snapshot(night)

    assert told(road(night, "robber", ACTION, other)) == (200, None)

    assert snapshot(night) == before
    close(night, "host")
    assert night.role_of("robber").current_role == "Werewolf"


@pytest.mark.parametrize("seed", range(8))
def test_many_changed_votes_and_all_their_copies_shuffled(voting, seed) -> None:
    rng = random.Random(seed)  # noqa: S311 (seeded test data, not secret)
    names = list(LONE)
    taps, newest = [], {}
    for who in names[:4]:  # the fifth never votes: the stage stays open
        for asked in (100, 200, 300):
            target = rng.choice([n for n in names if n != who])
            body = vote_body(voting, target, asked)
            taps += [(road, who, body) for road in (first_of, copy_of)]
            newest[who] = pid(voting, target)
    rng.shuffle(taps)

    for road, who, body in taps:
        assert road(voting, who, VOTE, body).status_code in (200, 409)

    assert {who: standing(voting, who) for who in newest} == newest


@pytest.mark.parametrize("roads", TWICE)
def test_the_last_vote_ends_the_vote_and_its_copy_changes_nothing(
    voting, roads
) -> None:
    names = list(LONE)
    for name in names[:-1]:
        target = "wolf" if name != "wolf" else "seer"
        first_of(voting, name, VOTE, vote_body(voting, target, 10))
    last = vote_body(voting, "wolf", 1000)
    older = vote_body(voting, "robber", 500)

    assert told(roads[0](voting, names[-1], VOTE, last)) == (200, None)
    assert voting.refresh().phase == Phase.RESULTS
    before, events = snapshot(voting), len(voting.recorder.events)

    for body in (last, older):
        assert told(roads[1](voting, names[-1], VOTE, body)) == (409, "wrong_stage")
    assert snapshot(voting) == before
    assert len(voting.recorder.events) == events


@pytest.mark.parametrize("roads", TWICE)
def test_the_last_ready_opens_the_vote_and_its_copy_changes_nothing(
    talking, roads
) -> None:
    names = list(LONE)
    for name in names[:-1]:
        first_of(talking, name, READY, ready_body(talking, True, 10))
    last = ready_body(talking, True, 1000)

    assert told(roads[0](talking, names[-1], READY, last)) == (200, None)
    assert talking.refresh().phase == Phase.VOTING
    before = snapshot(talking)

    assert told(roads[1](talking, names[-1], READY, last)) == (409, "wrong_stage")
    assert snapshot(talking) == before


@pytest.mark.parametrize("roads", TWICE)
def test_the_night_closes_between_the_two_copies(open_night, roads) -> None:
    night = open_night()
    body = {**choose_body(night, "robber", [player(night, "wolf")]), "asked": 1000}
    assert told(roads[0](night, "robber", ACTION, body)) == (200, None)
    close(night, "host")
    before = snapshot(night)

    assert told(roads[1](night, "robber", ACTION, body)) == (409, "wrong_stage")
    assert snapshot(night) == before


def sender(night: Night, who: str, name: str, body: Any, *, copy: bool) -> Any:
    url, key = route(night, name), key_of(night.users[who])

    def send() -> tuple[int, str | None]:
        if copy:
            return told(plain(url, wrapped(key, body)))
        return told(by_key(url, key, body))

    return send


@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize("_round", ROUNDS)
def test_a_changed_vote_and_the_older_ones_copies_at_once(voting, _round) -> None:
    older = vote_body(voting, "robber", 1000)
    newer = vote_body(voting, "wolf", 2000)

    answers = together(
        sender(voting, "seer", VOTE, older, copy=False),
        sender(voting, "seer", VOTE, older, copy=True),
        sender(voting, "seer", VOTE, newer, copy=False),
        sender(voting, "seer", VOTE, newer, copy=True),
    )

    assert answers[2:] == [(200, None)] * 2
    assert set(answers[:2]) <= {(200, None), (409, "stale_request")}
    assert standing(voting, "seer") == pid(voting, "wolf")


@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize("_round", ROUNDS)
def test_the_last_vote_and_its_copy_at_once_end_the_vote_once(voting, _round) -> None:
    names = list(LONE)
    for name in names[:-1]:
        target = "wolf" if name != "wolf" else "seer"
        by_key(
            route(voting, VOTE),
            key_of(voting.users[name]),
            vote_body(voting, target, 10),
        )
    last = vote_body(voting, "wolf", 1000)

    answers = together(
        *(sender(voting, names[-1], VOTE, last, copy=c) for c in (False, True))
    )

    assert sorted(answers, key=str) == [(200, None), (409, "wrong_stage")]
    game = Game.objects.get(id=voting.game.id)
    assert game.phase == Phase.RESULTS
    assert len(voting.broadcasts("vote.reveal")) == 1
    assert len(voting.broadcasts("game.results")) == 1


@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize("_round", ROUNDS)
def test_a_night_choice_and_its_copy_at_once_are_one(open_night, _round) -> None:
    night = open_night()
    body = {**choose_body(night, "robber", [player(night, "wolf")]), "asked": 1000}

    answers = together(
        *(sender(night, "robber", ACTION, body, copy=c) for c in (False, True))
    )

    assert answers == [(200, None)] * 2
    assert night.chosen("robber") == 1
    close(night, "host")
    assert night.role_of("robber").current_role == "Werewolf"
