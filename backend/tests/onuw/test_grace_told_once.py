"""A finished grace period is dealt with once (``recovery._drops_to_time``).

Once a dropped player's grace timer has fired and the table was told, a read or a
beat plans it no more and nothing is said again. What a lost timer leaves undone is
still repaired, a stage never waits for good, and another drop starts afresh.
Several players, seeded deals.
"""

from __future__ import annotations

from datetime import timedelta
from typing import Any
from unittest.mock import patch

from django.utils import timezone

import pytest

from apps.core.models import ScheduledTimer
from apps.onuw import game_presence, voting
from apps.onuw.consumers import GameConsumer
from apps.onuw.models import Game, Phase, PlayerRole
from tests.onuw.test_look_stage import deal
from tests.onuw.test_night_windows import Night
from tests.onuw.test_presence import connect, drop, fire_grace, grace_callbacks
from tests.onuw.test_queue_backend import night as queue_night  # noqa: F401 (fixture)
from tests.onuw.test_queue_backend import queue  # noqa: F401 (fixture)

pytestmark = pytest.mark.integration

ROLES = {
    "wolf": "Werewolf",
    "seer": "Seer",
    "robber": "Robber",
    "villager": "Villager",
}
GRACE = 30
STAGES = ("look", "night", "vote")
# The robber has a choice at night: each of these stages waits for that phone.
GONE = "robber"
HERE = ("wolf", "seer", "villager")
CHANNEL = "socket-of-the-oldest"


def _at(make_night: Any, stage: str) -> Night:
    """A table at ``stage``, untimed but for the look's backstop, all connected."""
    night = make_night(
        ROLES,
        card_look_seconds=60 if stage == "look" else 0,
        night_wave_seconds=0,
        voting_seconds=0,
        disconnect_grace_seconds=GRACE,
    )
    with night.committed():
        game_presence.register_connection(
            night.game.id, night.users["wolf"].id, CHANNEL
        )
    for name in ("seer", "villager", GONE):
        connect(night, name)
    if stage == "vote":
        Game.objects.filter(id=night.game.id).update(phase=Phase.DISCUSSION)
        with night.committed():
            voting.transition_to_voting(night.refresh())
    else:
        deal(night)
    return night


def _forget(night: Night) -> None:
    night.scheduled.clear()
    night.recorder.events.clear()


def _leave(night: Night) -> None:
    """The robber's phone drops and its grace period is over; its timer has not
    fired yet."""
    drop(night, GONE, seconds_ago=GRACE + 1)


def _read(night: Night) -> None:
    with night.committed():
        night.me("seer")


def _beat(night: Night) -> None:
    """One heartbeat of the game's oldest socket (the one that repairs)."""
    consumer = GameConsumer()
    consumer.game_id = str(night.game.id)
    consumer.user_id = night.users["wolf"].id
    consumer.channel_name = CHANNEL
    with night.committed():
        consumer._beat_work()


def _do_their_part(night: Night, stage: str) -> None:
    """Everyone still here has done their part, as stored; nothing closed the stage
    (what follows such a tap was lost)."""
    here = PlayerRole.objects.filter(
        game=night.game, user__in=[night.users[name] for name in HERE]
    )
    if stage == "look":
        here.update(phase_ready=True)
    elif stage == "vote":
        here.update(has_acted=True, vote_no_one=True)
    else:
        here.update(night_action_data={"chose_2": 1})


def _moved_on(night: Night, stage: str) -> bool:
    game = night.refresh()
    return {
        "look": game.current_wave == 2,
        "night": game.phase == Phase.DISCUSSION,
        "vote": game.phase == Phase.RESULTS,
    }[stage]


@pytest.mark.parametrize("ask", [_read, _beat])
@pytest.mark.parametrize("stage", STAGES)
def test_while_nothing_changes_a_finished_grace_timer_is_not_planned_again(
    make_night, stage: str, ask: Any
) -> None:
    night = _at(make_night, stage)
    _leave(night)
    fire_grace(night, GONE)
    _forget(night)

    for _ in range(3):
        ask(night)
        if grace_callbacks(night, GONE):
            fire_grace(night, GONE)

    assert grace_callbacks(night, GONE) == []
    assert night.recorder.events == []


@pytest.mark.parametrize("ask", [_read, _beat])
@pytest.mark.parametrize("stage", STAGES)
def test_a_lost_grace_timer_is_planned_again_until_it_has_fired(
    make_night, stage: str, ask: Any
) -> None:
    """Planned at each read or beat while it has not fired; then the table is told
    once who is gone (at night nothing is said), and that is the end of it."""
    night = _at(make_night, stage)
    _leave(night)
    for _ in range(2):
        _forget(night)
        ask(night)
        assert len(grace_callbacks(night, GONE)) == 1

    fire_grace(night, GONE)

    told = [event["gone"] for event in night.broadcasts("progress")]
    assert told == ([] if stage == "night" else [[night.users[GONE].id]])
    assert len(night.recorder.events) == len(told)
    _forget(night)
    ask(night)
    assert grace_callbacks(night, GONE) == []


@pytest.mark.parametrize("told", [False, True])
@pytest.mark.parametrize("ask", [_read, _beat])
@pytest.mark.parametrize("stage", STAGES)
def test_a_stage_that_waits_only_for_the_gone_ends_on_a_read_or_a_beat(
    make_night, stage: str, ask: Any, told: bool
) -> None:
    """Whether the grace timer was lost or had fired long before, and with every
    other timer of the stage still waiting for its own time."""
    night = _at(make_night, stage)
    _leave(night)
    if told:
        fire_grace(night, GONE)
    _do_their_part(night, stage)
    _forget(night)
    assert not _moved_on(night, stage)

    with patch(
        "apps.core.timers.is_scheduled", side_effect=lambda key: ":grace:" not in key
    ):
        ask(night)
    fire_grace(night, GONE)

    assert _moved_on(night, stage)


@pytest.mark.parametrize("stage", STAGES)
def test_a_second_drop_gets_a_full_grace_period_and_is_told_again(
    make_night, stage: str
) -> None:
    night = _at(make_night, stage)
    _leave(night)
    fire_grace(night, GONE)
    connect(night, GONE)
    _forget(night)

    drop(night, GONE)
    ((_, delay, _),) = [t for t in night.scheduled if ":grace:" in t[0]]
    assert delay == GRACE
    night.scheduled.clear()  # lost, while it still runs
    _read(night)
    ((_, delay, _),) = [t for t in night.scheduled if ":grace:" in t[0]]
    assert GRACE - 5 < delay <= GRACE

    PlayerRole.objects.filter(game=night.game, user=night.users[GONE]).update(
        disconnected_at=timezone.now() - timedelta(seconds=GRACE + 1)
    )
    fire_grace(night, GONE)
    if stage != "night":
        assert night.broadcasts("progress")[-1]["gone"] == [night.users[GONE].id]
    _forget(night)
    _read(night)
    assert grace_callbacks(night, GONE) == []


@pytest.mark.parametrize("stage", ["look", "vote"])
def test_a_count_that_could_not_be_sent_is_told_by_the_next_firing(
    make_night, stage: str
) -> None:
    night = _at(make_night, stage)
    _leave(night)
    with patch("apps.core.effects._deliver", side_effect=ConnectionError("down")):
        fire_grace(night, GONE)
    _forget(night)

    _read(night)
    fire_grace(night, GONE)

    (count,) = night.broadcasts("progress")
    assert count["gone"] == [night.users[GONE].id]


def test_the_note_keeps_the_phones_taps_and_is_not_made_for_a_player_who_is_back(
    make_night,
) -> None:
    night = _at(make_night, "vote")
    taps = {"vote": ["g:vote", 7], "ready": ["g:talk", 5]}
    PlayerRole.objects.filter(game=night.game).update(asked=taps)
    _leave(night)
    away = night.role_of(GONE)
    assert away.disconnected_at is not None
    fire_grace(night, GONE)
    assert night.role_of(GONE).asked == {
        **taps,
        "gone": away.disconnected_at.isoformat(),
    }
    assert night.role_of("seer").asked == taps

    PlayerRole.objects.filter(game=night.game).update(asked=taps)
    connect(night, GONE)
    game_presence._note_drop_told(away)
    assert night.role_of(GONE).asked == taps


@pytest.mark.uses_timers
@pytest.mark.django_db(transaction=True)
def test_a_grace_message_lost_in_the_talk_is_sent_again_and_tells_the_table(
    queue_night,  # noqa: F811
    queue,  # noqa: F811
) -> None:
    """The talk has no lazy repair of its own: the stored row is swept."""
    night = queue_night(disconnect_grace_seconds=GRACE, discussion_seconds=0)
    night.start()
    for name in ROLES:
        connect(night, name)
    night.rest_choose()
    assert night.refresh().phase == Phase.DISCUSSION
    key = f"{night.game.id}:grace:{night.users[GONE].id}"
    _leave(night)
    ScheduledTimer.objects.filter(key=key).update(
        due_at=timezone.now() - timedelta(seconds=120),
        published_at=timezone.now() - timedelta(seconds=120),
    )
    sent = len(queue.for_key(key))

    night.me("seer")

    assert len(queue.for_key(key)) == sent + 1
    assert queue.deliver(key) == "ran"
    game = night.refresh()
    assert night.role_of(GONE).asked["gone"]
    assert game.phase == Phase.DISCUSSION
    for _ in range(3):
        night.me("seer")
    assert len(queue.for_key(key)) == sent + 1
