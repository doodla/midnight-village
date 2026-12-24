"""A stage without a clock never waits for good for a phone that is not there.

Three ways it did, each played here from the deal: a phone that read the game once and
died before its socket opened; a whole table whose phones slept through the grace period
and came back to a talk that was over; a grace timer that was lost during the talk.

Dealt through the real API. Time is moved in small steps: at each one the grace timers
that are due fire, and every 15 seconds the oldest socket's beat repairs the game.
"""

from __future__ import annotations

from collections.abc import Generator
from contextlib import contextmanager
from typing import Any
from unittest.mock import patch

from django.db import connection
from django.test.utils import CaptureQueriesContext
from django.utils import timezone

import pytest

from apps.core import games
from apps.onuw import game_presence, readiness, repair
from apps.onuw.models import Phase, PlayerRole
from tests.onuw.test_never_opened import GRACE, PEOPLE, SETTINGS, STAGES, Table

pytestmark = pytest.mark.integration

HERE = PEOPLE[:-1]
STEP = 5
BEAT = 15
STALE = 40
# The longest a table waits for a phone after its last read.
READER_GONE = STALE + BEAT + GRACE


class Slow(Table):
    """The table, with a clock that fires what is due."""

    def __init__(self, *args: Any) -> None:
        self.clock = 0
        self.armed: dict[str, tuple[float, Any]] = {}
        self.fired: list[str] = []
        super().__init__(*args)

    @contextmanager
    def committed(self) -> Generator[None]:
        def armed(key: str) -> bool:
            return ":grace:" not in key or key in self.armed

        with (
            patch("apps.core.timers.is_scheduled", side_effect=armed),
            super().committed(),
        ):
            yield
        for key, delay, job in self.scheduled:
            if ":grace:" in key:
                self.armed[key] = (self.clock + delay, job)
        self.scheduled.clear()

    def passes(self, seconds: int, *, reads: str = "") -> None:
        """``seconds`` pass; ``reads`` names a phone that reads at every step."""
        for _ in range(0, seconds, STEP):
            self.clock += STEP
            self.later(STEP)
            for key, (due, job) in list(self.armed.items()):
                if due <= self.clock:
                    del self.armed[key]
                    self.fired.append(key)
                    with self.committed():
                        job()
            if self.clock % BEAT == 0:
                with self.committed():
                    repair.repair_on_beat(self.gid)
            if reads:
                self.me(reads)

    def gone(self) -> list[int]:
        now, game = timezone.now(), self.refresh()
        prs = readiness._player_roles(game)
        return [pr.user_id for pr in prs if readiness._is_gone(game, pr, GRACE, now)]

    def told(self) -> list[dict[str, Any]]:
        return [e for _, e in self.recorder.events if e["type"] == "progress"]


@pytest.fixture
def table(db, django_capture_on_commit_callbacks) -> Any:
    def make(stage: str = "talk", **settings: Any) -> Slow:
        """No clock anywhere but the look's backstop, which never runs out here."""
        untimed = {
            "night_wave_seconds": 0,
            "discussion_seconds": 0,
            "voting_seconds": 0,
            "card_look_seconds": 60 if stage == "look" else 0,
        }
        t = Slow(
            django_capture_on_commit_callbacks,
            list(PEOPLE),
            {**SETTINGS, **untimed, **settings},
        )
        t.dealt()
        return t

    return make


def reach(t: Slow, stage: str) -> None:
    if stage in ("talk", "vote"):
        t.at(stage)
    assert t.stage() == STAGES[stage][0]


class TestAPhoneThatReadOnceAndDied:
    @pytest.mark.parametrize("stage", STAGES)
    def test_the_stage_waits_for_it_and_then_carries_on(
        self, table: Any, stage: str
    ) -> None:
        t = table(stage)
        t.open(*HERE)
        t.me("dov")
        reach(t, stage)
        t.everyone_else(stage)

        t.passes(STALE + GRACE)
        assert t.stage() == STAGES[stage][0], "went on too early"

        t.passes(READER_GONE - STALE - GRACE + STEP)
        assert t.stage() == STAGES[stage][1]

    @pytest.mark.parametrize("stage", STAGES)
    def test_a_slow_phone_whose_socket_opens_late_is_never_gone(
        self, table: Any, stage: str
    ) -> None:
        t = table(stage)
        t.open(*HERE)
        t.me("dov")
        reach(t, stage)
        t.everyone_else(stage)

        t.passes(STALE + GRACE)
        t.open("dov")
        t.passes(200)

        assert t.stage() == STAGES[stage][0]
        assert not [told for told in t.told() if told["gone"]]
        assert t.row("dov").disconnected_at is None

    def test_a_phone_that_goes_on_reading_is_here_until_it_stops(
        self, table: Any
    ) -> None:
        t = table()
        t.open(*HERE)
        reach(t, "talk")
        t.everyone_else("talk")

        t.passes(300, reads="dov")
        assert t.stage()[0] == Phase.DISCUSSION
        assert t.me("ana")["progress"]["pending"] == [t.dov]
        assert not [told for told in t.told() if told["gone"]]

        t.passes(READER_GONE + BEAT)
        assert t.stage()[0] == Phase.VOTING

    @pytest.mark.parametrize("stage", ["night", "talk", "vote"])
    def test_a_tap_is_a_sign_of_life_as_a_read_is(self, table: Any, stage: str) -> None:
        t = table(stage)
        t.open("ana", "ben")
        reach(t, stage)
        name = t.me("dov")["stage"]
        t.passes(STALE + GRACE)

        url, said = {
            "night": ("night-action", {"action_type": "choose", "picks": []}),
            "talk": ("ready", {"ready": True}),
            "vote": ("vote", {"target_player_id": t.people["ana"].id, "lock": True}),
        }[stage]
        extra = {"chosen": 0} if stage == "night" else {}
        sent = t.post("dov", t.url(url), {**said, **extra, "stage": name})
        assert sent.status_code in (200, 201), sent.data
        t.passes(STALE + GRACE)

        dov = t.row("dov")
        assert not readiness._is_gone(t.refresh(), dov, GRACE, timezone.now())

    def test_a_table_that_only_reads_closes_its_night_at_once(self, table: Any) -> None:
        t = table("night")
        for name in PEOPLE:
            t.me(name)
        t.everyone_else("night")
        assert t.stage() == STAGES["night"][0]

        t.choose("dov")

        assert t.stage() == STAGES["night"][1]

    def test_with_the_grace_period_off_it_is_waited_for(self, table: Any) -> None:
        t = table(disconnect_grace_seconds=0)
        t.open(*HERE)
        t.me("dov")
        reach(t, "talk")
        t.everyone_else("talk")

        t.passes(400)

        assert t.stage()[0] == Phase.DISCUSSION
        assert t.fired == []

    def test_its_grace_period_ends_once(self, table: Any) -> None:
        t = table()
        t.open(*HERE)
        t.me("dov")
        reach(t, "talk")
        t.recorder.events.clear()

        t.passes(400)

        assert t.fired.count(f"{t.gid}:grace:{t.dov}") == 1
        assert [told["gone"] for told in t.told()] == [[t.dov]]

    def test_a_read_says_nothing_about_who_hosts(self, table: Any) -> None:
        t = table()
        t.me("dov")
        t.passes(READER_GONE)
        assert games.hooks_for(t.lobby_row).disconnect_stamps(t.lobby_row) == {}

    def test_a_phone_that_reads_often_writes_once_a_beat(self, table: Any) -> None:
        t = table()
        t.me("dov")
        writes = 0
        for _ in range(12):
            t.passes(STEP)
            with CaptureQueriesContext(connection) as asked:
                t.me("dov")
            writes += sum(q["sql"].startswith("UPDATE") for q in asked)
        assert writes == 12 * STEP // BEAT

    def test_a_phone_whose_socket_opened_and_closed_is_not_here_by_reading(
        self, table: Any
    ) -> None:
        t = table()
        t.open(*HERE)
        t.me("dov")
        t.open("dov")
        reach(t, "talk")
        t.everyone_else("talk")
        t.drop("dov")

        t.passes(GRACE + STEP, reads="dov")

        assert t.stage()[0] == Phase.VOTING

    def test_the_mark_of_a_read_is_not_the_mark_of_a_later_drop(
        self, table: Any
    ) -> None:
        t = table()
        t.me("dov")
        assert readiness._only_read(t.row("dov"))
        t.open("dov")
        t.drop("dov")
        assert not readiness._only_read(t.row("dov"))
        dropped_at = t.row("dov").disconnected_at

        with t.committed():
            game_presence.opened_by_reading(t.refresh(), t.row("dov"))

        assert t.row("dov").disconnected_at == dropped_at


class TestAPhoneThatIsHereAndHasNotAnswered:
    """Its player is still thinking, or their tap was lost: the server cannot tell."""

    @pytest.mark.parametrize("stage", STAGES)
    def test_the_stage_waits_as_long_as_it_takes(self, table: Any, stage: str) -> None:
        t = table(stage)
        t.me("dov")
        t.open(*PEOPLE)
        reach(t, stage)
        t.everyone_else(stage)

        t.passes(600, reads="ana")

        assert t.stage() == STAGES[stage][0]
        assert t.dov not in t.gone()

    @pytest.mark.parametrize("stage", STAGES)
    def test_it_waits_while_the_others_leave_and_come_back(
        self, table: Any, stage: str
    ) -> None:
        t = table(stage)
        t.open(*PEOPLE)
        reach(t, stage)
        t.everyone_else(stage)

        for name in HERE:
            t.drop(name)
        t.passes(60)
        t.open("ana")
        t.passes(60)
        t.open("ben")
        t.passes(60)

        assert t.stage() == STAGES[stage][0]
        assert t.dov not in t.gone()

    @pytest.mark.parametrize("stage", STAGES)
    def test_a_grace_timer_of_an_earlier_drop_does_not_end_it(
        self, table: Any, stage: str
    ) -> None:
        t = table(stage)
        t.open(*PEOPLE)
        reach(t, stage)
        t.everyone_else(stage)
        t.drop("dov")
        left_over = dict(t.armed)
        assert left_over
        t.passes(GRACE - STEP)
        t.open("dov")
        t.armed.update(left_over)

        t.passes(100)

        assert t.stage() == STAGES[stage][0]
        assert t.dov not in t.gone()


class TestATableThatComesBack:
    def slept(self, table: Any, *ready: str) -> Slow:
        """Every phone is gone from the talk; ``ready`` had tapped Ready."""
        t = table()
        t.open(*PEOPLE)
        reach(t, "talk")
        for name in ready:
            t.ready(name)
        for name in PEOPLE:
            t.drop(name)
        t.passes(60)
        assert t.stage()[0] == Phase.DISCUSSION
        t.recorder.events.clear()
        return t

    def test_the_talk_ends_when_everyone_who_came_back_is_ready(
        self, table: Any
    ) -> None:
        t = self.slept(table, *HERE)
        t.open(*HERE)

        t.passes(GRACE - STEP)
        assert t.stage()[0] == Phase.DISCUSSION, "dov had no time to come back"

        t.passes(2 * STEP)
        assert t.stage()[0] == Phase.VOTING

    def test_a_friend_seconds_behind_goes_on_talking(self, table: Any) -> None:
        t = self.slept(table, "ana", "ben")
        t.open("ana")
        assert t.stage()[0] == Phase.DISCUSSION
        assert t.told()[-1]["pending"] == [t.people["cleo"].id, t.dov]
        t.passes(STEP)
        t.open("ben", "cleo", "dov")

        t.passes(100)
        assert t.stage()[0] == Phase.DISCUSSION
        assert t.told()[-1]["gone"] == []

        t.ready("cleo")
        t.ready("dov")
        assert t.stage()[0] == Phase.VOTING

    def test_it_ends_at_once_when_nobody_behind_has_more_to_say(
        self, table: Any
    ) -> None:
        """dov never opened the game; the others were ready before they slept."""
        t = table()
        t.open(*HERE)
        reach(t, "talk")
        t.everyone_else("talk")
        for name in HERE:
            t.drop(name)
        t.passes(60)
        assert t.stage()[0] == Phase.DISCUSSION

        t.open("ana")

        assert t.stage()[0] == Phase.VOTING
        t.vote("ana", t.people["ben"].id)
        assert t.stage()[0] == Phase.VOTING, "ben and cleo are seconds behind"
        assert t.me("ana")["progress"]["gone"] == [t.dov]

    def test_a_phone_that_comes_and_goes_does_not_keep_it_open(
        self, table: Any
    ) -> None:
        t = self.slept(table, *HERE)
        for _ in range(4):
            t.open("ana")
            t.passes(STEP)
            t.drop("ana")
            t.passes(STEP)

        assert t.stage()[0] == Phase.VOTING

    def test_the_first_one_back_who_is_not_ready_keeps_the_talk(
        self, table: Any
    ) -> None:
        t = self.slept(table, *HERE)
        t.open("dov")
        assert t.told()[-1]["pending"] == [t.dov]
        t.passes(100)
        assert t.stage()[0] == Phase.DISCUSSION


class TestAGraceTimerLostInTheTalk:
    def left(self, table: Any) -> Slow:
        t = table()
        t.open(*PEOPLE)
        reach(t, "talk")
        t.drop("dov")
        t.armed.clear()
        t.recorder.events.clear()
        return t

    def test_the_talk_ends_without_the_phone_that_left(self, table: Any) -> None:
        t = self.left(table)
        t.everyone_else("talk")

        t.passes(GRACE + BEAT)

        assert t.stage()[0] == Phase.VOTING

    def test_it_is_planned_until_it_has_fired_and_never_again(self, table: Any) -> None:
        t = self.left(table)
        t.passes(300)
        assert t.fired == [f"{t.gid}:grace:{t.dov}"]
        assert [told["gone"] for told in t.told()] == [[t.dov]]

    def test_a_talk_that_should_have_ended_is_ended_by_a_beat(self, table: Any) -> None:
        t = self.left(table)
        t.passes(GRACE + BEAT)
        PlayerRole.objects.filter(game=t.game).exclude(user_id=t.dov).update(
            phase_ready=True
        )

        t.passes(2 * BEAT)

        assert t.stage()[0] == Phase.VOTING
