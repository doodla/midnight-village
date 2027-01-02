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

from django.db.models import Value
from django.utils import timezone

import pytest

from apps.core import timers
from apps.core.models import ScheduledTimer
from apps.onuw import game_presence, readiness, recovery, voting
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


def _plans(night: Night) -> dict[str, float]:
    """Whose grace timer the last read planned, and for when."""
    names = {str(user.id): name for name, user in night.users.items()}
    return {
        names[key.rsplit(":", 1)[1]]: delay
        for key, delay, _ in night.scheduled
        if ":grace:" in key
    }


@pytest.mark.parametrize("done", [False, True])
@pytest.mark.parametrize("stage", STAGES)
def test_a_new_drop_does_not_delay_the_end_of_a_stage_that_should_have_ended(
    make_night, stage: str, done: bool
) -> None:
    """One is gone and told, another has just dropped. Only when the stage waits
    for nobody any more does a read plan the first one's timer, for now."""
    night = _at(make_night, stage)
    _leave(night)
    fire_grace(night, GONE)
    if done:
        _do_their_part(night, stage)
    drop(night, "seer")
    _forget(night)

    with (
        patch(
            "apps.core.timers.is_scheduled",
            side_effect=lambda key: ":grace:" not in key,
        ),
        night.committed(),
    ):
        night.me("villager")

    plans = _plans(night)
    assert GRACE - 5 < plans.pop("seer") <= GRACE
    assert plans == ({GONE: 0} if done else {})
    if done:
        fire_grace(night, GONE)
        assert _moved_on(night, stage)


@pytest.mark.parametrize("stage", STAGES)
def test_with_two_gone_the_one_not_told_yet_is_still_planned_and_told(
    make_night, stage: str
) -> None:
    night = _at(make_night, stage)
    _leave(night)
    fire_grace(night, GONE)
    drop(night, "seer", seconds_ago=GRACE + 1)
    _forget(night)

    with night.committed():
        night.me("villager")
    assert _plans(night) == {"seer": 0}

    fire_grace(night, "seer")
    if stage != "night":
        gone = night.broadcasts("progress")[-1]["gone"]
        assert set(gone) == {night.users[GONE].id, night.users["seer"].id}
    _forget(night)
    with night.committed():
        night.me("villager")
    assert _plans(night) == {}


@pytest.mark.parametrize("stage", ["look", "vote"])
def test_a_second_firing_for_the_same_drop_does_not_repeat_the_count(
    make_night, stage: str
) -> None:
    night = _at(make_night, stage)
    _leave(night)
    fire_grace(night, GONE)
    night.recorder.events.clear()

    fire_grace(night, GONE)

    assert night.recorder.events == []


def test_a_read_in_the_fixed_first_window_does_not_show_that_its_player_has_chosen(
    make_night,
) -> None:
    """The window keeps its length, so nothing is planned for the gone player after
    the Doppelganger's choice that was not planned before it."""
    night = make_night(
        {**ROLES, "dop": "Doppelganger"},
        card_look_seconds=0,
        night_wave_seconds=0,
        night_doppelganger_window_seconds=60,
        disconnect_grace_seconds=GRACE,
    )
    for name in night.users:
        connect(night, name)
    night.start()
    assert night.refresh().current_wave == 1
    _leave(night)
    fire_grace(night, GONE)

    _forget(night)
    _read(night)
    assert _plans(night) == {}

    chosen = night.choose("dop", [{"player_id": night.users["villager"].id}])
    assert chosen.status_code == 200, chosen.data
    assert not night.turn_open("dop")
    _forget(night)
    _read(night)
    assert _plans(night) == {}
    assert night.refresh().current_wave == 1


def test_a_read_before_the_windows_minimum_length_does_not_show_that_all_have_chosen(
    make_night,
) -> None:
    """Everyone here has chosen but the window may not close yet: nothing is planned
    for the gone player until it may."""
    night = make_night(
        ROLES,
        card_look_seconds=0,
        night_wave_seconds=0,
        night_min_window_seconds=20,
        disconnect_grace_seconds=GRACE,
    )
    for name in night.users:
        connect(night, name)
    night.start()
    _leave(night)
    fire_grace(night, GONE)
    _do_their_part(night, "night")

    _forget(night)
    _read(night)
    assert _plans(night) == {}

    Game.objects.filter(id=night.game.id).update(
        night_window_opened_at=timezone.now() - timedelta(seconds=20)
    )
    _read(night)
    assert _plans(night) == {GONE: 0}


@pytest.mark.parametrize(
    ("delay", "left"), [(0, GRACE), (3, GRACE - 3), (GRACE + 1, 0)]
)
def test_grace_counts_from_the_drop_even_if_delivery_is_slow(
    make_night, delay: int, left: int
) -> None:
    night = _at(make_night, "vote")
    _forget(night)
    user_id = night.users[GONE].id
    dropped = timezone.now()
    with patch.object(timezone, "now", return_value=dropped) as clock:
        with night.committed():
            game_presence.unregister_connection(night.game.id, user_id)
            clock.return_value = dropped + timedelta(seconds=delay)

    key = f"{night.game.id}:grace:{user_id}"
    assert [wait for k, wait, _ in night.scheduled if k == key] == [left]


@pytest.mark.parametrize("stage", STAGES)
def test_a_second_drop_gets_a_full_grace_period_and_is_told_again(
    make_night, stage: str
) -> None:
    night = _at(make_night, stage)
    _leave(night)
    fire_grace(night, GONE)
    connect(night, GONE)
    _forget(night)

    with patch.object(timezone, "now", return_value=timezone.now()):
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
    game_presence._note_drop(away, readiness.GONE_TOLD)
    assert night.role_of(GONE).asked == taps


@pytest.mark.uses_timers
@pytest.mark.django_db(transaction=True)
def test_a_grace_timer_repaired_during_the_broadcast_keeps_its_message(
    queue_night,  # noqa: F811
    queue,  # noqa: F811
) -> None:
    n = queue_night(disconnect_grace_seconds=8)
    n.start()
    user = n.users["seer"].id
    key = f"{n.game.id}:grace:{user}"
    game_presence.register_connection(n.game.id, user, "seer")
    dropped = timezone.now()
    repaired = []

    def read_during_send(*_):
        clock.return_value = dropped + timedelta(seconds=3)
        recovery.ensure_timers(n.game)
        repaired.extend(queue.for_key(key))

    with (
        patch.object(timezone, "now", return_value=dropped) as clock,
        patch("apps.core.effects._deliver", side_effect=read_during_send),
    ):
        game_presence.unregister_connection(n.game.id, user, "seer")

    ((payload, delay),) = repaired
    assert delay == 5
    assert queue.for_key(key) == repaired
    assert ScheduledTimer.objects.get(key=key).token == payload["token"]


@pytest.mark.uses_timers
@pytest.mark.django_db(transaction=True)
def test_a_refused_personal_grace_message_is_repaired_after_publication_grace(
    queue_night,  # noqa: F811
    queue,  # noqa: F811
) -> None:
    night = queue_night(disconnect_grace_seconds=GRACE)
    night.start()
    connect(night, GONE)
    key = f"{night.game.id}:grace:{night.users[GONE].id}"
    with patch.object(timers, "send_message", side_effect=ConnectionError):
        _leave(night)

    row = ScheduledTimer.objects.get(key=key)
    assert row.published_at is None
    cutoff = row.scheduled_at + timedelta(seconds=timers.PUBLISH_GRACE_SECONDS)
    with patch.object(timers, "Now", return_value=Value(cutoff)) as clock:
        assert timers.sweep((key,)) == 0
        clock.return_value = Value(cutoff + timedelta(seconds=1))
        assert timers.sweep((key,)) == 1

    ((payload, _),) = queue.for_key(key)
    assert payload["token"] == row.token
    queue.make_due(key)
    assert queue.deliver(key) == "ran"
    assert night.role_of(GONE).asked["gone"]
    assert queue.deliver(key) == "stale"


@pytest.mark.uses_timers
@pytest.mark.django_db(transaction=True)
def test_a_grace_message_lost_in_the_talk_is_sent_again_and_tells_the_table(
    queue_night,  # noqa: F811
    queue,  # noqa: F811
) -> None:
    """Its stored row is still there, so it is not planned anew: the sweep sends it."""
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
