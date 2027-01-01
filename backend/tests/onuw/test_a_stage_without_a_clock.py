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
from datetime import timedelta
from typing import Any
from unittest.mock import patch

from django.db import connection
from django.test.utils import CaptureQueriesContext
from django.utils import timezone

import pytest

from apps.core import games, host
from apps.onuw import game_presence, readiness, repair
from apps.onuw.engine.roles import ROLE_REGISTRY
from apps.onuw.models import Phase, PlayerRole
from tests.onuw.test_never_opened import CENTER, GRACE, PEOPLE, SETTINGS, STAGES, Table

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
    def make(stage: str = "talk", cards: tuple[str, ...] = (), **settings: Any) -> Slow:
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
        t.dealt(*cards[:4], center=list(cards[4:]) or CENTER)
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

    @pytest.mark.parametrize("stage", ["talk", "vote"])
    def test_a_tap_is_a_sign_of_life_as_a_read_is(self, table: Any, stage: str) -> None:
        t = table(stage)
        t.open("ana", "ben")
        reach(t, stage)
        name = t.me("dov")["stage"]
        t.passes(STALE + GRACE)

        url, said = {
            "talk": ("ready", {"ready": True}),
            "vote": ("vote", {"target_player_id": t.people["ana"].id, "lock": True}),
        }[stage]
        sent = t.post("dov", t.url(url), {**said, "stage": name})
        assert sent.status_code == 200, sent.data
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

    def test_a_timer_that_finds_it_reading_is_not_planned_again(
        self, table: Any
    ) -> None:
        t = table("vote")
        t.open(*HERE)
        t.me("dov")
        reach(t, "vote")
        t.everyone_else("vote")
        own = f"{t.gid}:grace:{t.dov}"
        assert own in t.armed, "the opening vote times everyone away"

        t.passes(600, reads="dov")
        assert t.fired.count(own) == 1
        assert t.stage()[0] == Phase.VOTING

        t.passes(READER_GONE)
        assert t.fired.count(own) == 2
        assert t.stage()[0] == Phase.RESULTS

    def test_a_read_that_crosses_a_tap_keeps_the_tap(self, table: Any) -> None:
        t = table()
        reach(t, "talk")
        name = t.me("dov")["stage"]
        as_the_read_saw_it = t.row("dov")
        t.post("dov", t.url("ready"), {"ready": True, "stage": name, "asked": 7})
        assert t.row("dov").disconnected_at == as_the_read_saw_it.disconnected_at

        later = timezone.now() + timedelta(seconds=BEAT + 1)
        with t.committed(), patch.object(timezone, "now", return_value=later):
            game_presence.opened_by_reading(t.refresh(), as_the_read_saw_it)

        dov = t.row("dov")
        assert dov.disconnected_at != t.row("ana").disconnected_at
        assert readiness.heard_lately(dov, later)
        assert dov.asked["ready"] == [name, 7]


class TestWhenTheTableIsToldTellsNoCard:
    def told_at(
        self, table: Any, held: str, *spare: str, **settings: Any
    ) -> tuple[bool, int]:
        """Whether dov, dealt ``held``, had a choice to send; and when the table was
        told he is gone. He reads at 0 and 10 s, sends it at 15 s (the Doppelganger's
        phone then reads for its next turn), and is not heard again; the talk opens at
        20 s."""
        waits = "Seer" if held == "Robber" else "Robber"
        rest = ["Villager", "Villager", "Werewolf", "Werewolf", "Tanner", "Hunter"]
        if held in rest:
            rest.remove(held)
        if held == "Mason":
            rest[0] = "Mason"  # a pair, or none
        center = (*rest[2:5], *spare)[-3:]
        t = table("night", (waits, *rest[:2], held, *center), **settings)
        t.open(*HERE)
        t.me("dov")
        t.passes(10)
        me = t.me("dov")
        t.passes(STEP)
        prompt = me["action_prompt"]
        if prompt["chooses_left"]:
            sent = t.post(
                "dov",
                t.url("night-action"),
                {
                    "action_type": "choose",
                    "picks": [],
                    "chosen": prompt["chosen"],
                    "stage": me["stage"],
                },
            )
            assert sent.status_code in (200, 201), sent.data
        if held == "Doppelganger":
            assert t.me("dov")["stage"] == me["stage"], "still the first window"
        t.passes(STEP)
        t.at("talk")
        while not any(t.dov in told["gone"] for told in t.told()):
            assert t.clock < 300
            t.passes(STEP)
        return bool(prompt["chooses_left"]), t.clock

    def test_it_is_the_same_moment_whatever_card_the_phone_holds(
        self, table: Any
    ) -> None:
        """Only some cards have a choice to send, or a read after it."""
        told = {held: self.told_at(table, held) for held in ROLE_REGISTRY}

        assert {chose for chose, _ in told.values()} == {True, False}
        assert len({clock for _, clock in told.values()}) == 1, told

    def test_one_deck_tells_the_same_whoever_was_dealt_the_doppelganger(
        self, table: Any
    ) -> None:
        length = {"night_doppelganger_window_seconds": 30}
        hers = self.told_at(table, "Doppelganger", **length)
        in_the_center = self.told_at(table, "Villager", "Doppelganger", **length)

        assert hers[0]
        assert not in_the_center[0]
        assert hers[1] == in_the_center[1]

    def test_a_phone_that_reads_through_a_long_first_window_is_never_gone(
        self, table: Any
    ) -> None:
        t = table("night", ("Doppelganger", "Seer", "Villager", "Werewolf"))
        t.open(*HERE)
        t.me("dov")

        for _ in range(20):
            t.passes(BEAT)
            assert t.gone() == []
            t.me("dov")
        assert t.refresh().current_wave == 1

        t.passes(READER_GONE + STEP)
        assert t.gone() == [t.dov]


class TestAPickByAPlayerWhoWasGone:
    def gone_from_the_vote(self, table: Any) -> tuple[Slow, str]:
        t = table("vote")
        t.open(*HERE)
        reach(t, "vote")
        name = t.me("dov")["stage"]
        t.passes(READER_GONE + STEP)
        assert t.gone() == [t.dov]
        t.recorder.events.clear()
        return t, name

    def vote_by_dov(
        self, t: Slow, name: str, target: str, *, lock: bool, **asked: int
    ) -> dict[str, Any]:
        said = {"target_player_id": t.people[target].id, "lock": lock, "stage": name}
        sent = t.post("dov", t.url("vote"), {**said, **asked})
        assert sent.status_code == 200, sent.data
        return sent.data

    @pytest.mark.parametrize("how", ["a pick", "a read"])
    def test_the_table_is_told_they_are_back_and_nothing_else(
        self, table: Any, how: str
    ) -> None:
        t, name = self.gone_from_the_vote(table)

        if how == "a pick":
            self.vote_by_dov(t, name, "ana", lock=False)
        else:
            t.me("dov")

        assert t.recorder.events == [
            (
                f"game_{t.gid}",
                {
                    "type": "progress",
                    "stage": "vote",
                    "done": 0,
                    "needed": 4,
                    "pending": [t.people[n].id for n in PEOPLE],
                    "gone": [],
                },
            )
        ]

    def test_the_next_pick_tells_nothing(self, table: Any) -> None:
        t, name = self.gone_from_the_vote(table)
        self.vote_by_dov(t, name, "ana", lock=False)
        t.recorder.events.clear()

        t.passes(BEAT + STEP)
        self.vote_by_dov(t, name, "ben", lock=False)

        assert t.recorder.events == []

    def test_a_changed_vote_tells_it_too(self, table: Any) -> None:
        t = table("vote")
        t.open(*HERE)
        reach(t, "vote")
        name = t.me("dov")["stage"]
        self.vote_by_dov(t, name, "ana", lock=True)
        t.passes(READER_GONE + STEP)
        assert t.told()[-1]["gone"] == [t.dov]
        t.recorder.events.clear()

        self.vote_by_dov(t, name, "ben", lock=True)

        assert [(told["done"], told["gone"]) for told in t.told()] == [(1, [])]

    def gave_and_left(self, table: Any) -> tuple[Slow, str]:
        t = table("vote")
        t.open(*HERE)
        reach(t, "vote")
        name = t.me("dov")["stage"]
        self.vote_by_dov(t, name, "ana", lock=True, asked=1000)
        t.passes(READER_GONE + STEP)
        assert t.told()[-1]["gone"] == [t.dov]
        t.recorder.events.clear()
        return t, name

    def test_the_same_vote_tapped_again_tells_it_too(self, table: Any) -> None:
        t, name = self.gave_and_left(table)

        answer = self.vote_by_dov(t, name, "ana", lock=True, asked=3000)

        assert answer["progress"]["gone"] == t.gone() == []
        assert [(told["done"], told["gone"]) for told in t.told()] == [(1, [])]
        self.vote_by_dov(t, name, "ana", lock=True, asked=4000)
        assert len(t.recorder.events) == 1  # here already: nobody hears of it

    @pytest.mark.parametrize("asked", [{"asked": 1000}, {}])
    def test_a_copy_of_the_same_tap_is_no_sign_of_life(
        self, table: Any, asked: dict[str, int]
    ) -> None:
        t, name = self.gave_and_left(table)

        answer = self.vote_by_dov(t, name, "ana", lock=True, **asked)

        assert answer["progress"]["gone"] == t.gone() == [t.dov]
        assert t.recorder.events == []

    def test_a_pick_does_not_bring_back_a_phone_whose_socket_dropped(
        self, table: Any
    ) -> None:
        """Its socket does, as before: the count is the same, so nothing is told."""
        t = table("vote")
        t.open(*PEOPLE)
        reach(t, "vote")
        name = t.me("dov")["stage"]
        t.drop("dov")
        t.passes(GRACE + STEP)
        assert t.gone() == [t.dov]
        t.recorder.events.clear()

        self.vote_by_dov(t, name, "ana", lock=False)

        assert t.gone() == [t.dov]
        assert t.recorder.events == []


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
    def slept(self, table: Any, *ready: str, **settings: Any) -> Slow:
        """Every phone is gone from the talk; ``ready`` had tapped Ready."""
        t = table(**settings)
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

    def test_a_grace_period_shorter_than_a_beat_is_kept_to(self, table: Any) -> None:
        t = self.slept(table, *HERE, disconnect_grace_seconds=STEP)
        t.open(*HERE)
        assert t.stage()[0] == Phase.DISCUSSION

        t.passes(STEP)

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

    def only_read(self, table: Any, *readers: str) -> Slow:
        """``slept`` with ``HERE`` ready, and no socket ever opened by ``readers``."""
        t = table()
        t.open(*(name for name in PEOPLE if name not in readers))
        for name in readers:
            t.me(name)
        reach(t, "talk")
        for name in HERE:
            t.ready(name)
        t.passes(STALE + BEAT)
        for name in PEOPLE:
            t.drop(name)
        t.passes(GRACE + STEP)
        assert t.stage()[0] == Phase.DISCUSSION
        assert len(t.gone()) == len(PEOPLE)
        t.recorder.events.clear()
        return t

    @pytest.mark.parametrize("readers", [("dov",), ("ana",), PEOPLE])
    def test_a_friend_whose_phone_only_reads_is_waited_for_as_well(
        self, table: Any, readers: tuple[str, ...]
    ) -> None:
        t = self.only_read(table, *readers)
        t.me("ana") if "ana" in readers else t.open("ana")
        t.passes(STEP)
        assert t.stage()[0] == Phase.DISCUSSION, "dov is five seconds behind"

        t.me("dov") if "dov" in readers else t.open("dov")
        t.passes(200, reads="dov")

        assert t.stage()[0] == Phase.DISCUSSION
        assert t.dov not in t.told()[-1]["gone"]

    @pytest.mark.parametrize("readers", [("dov",), ("ana",), PEOPLE])
    def test_a_talk_does_not_wait_for_good_for_one_that_only_read(
        self, table: Any, readers: tuple[str, ...]
    ) -> None:
        t = self.only_read(table, *readers)
        t.me("ana") if "ana" in readers else t.open("ana")

        t.passes(GRACE + BEAT)

        assert t.stage()[0] == Phase.VOTING

    def test_waiting_again_does_not_put_off_a_new_host(self, table: Any) -> None:
        """The owner has been away the whole time, however often a talk waits."""
        t = self.slept(table, *HERE)
        owner = t.people["ana"].id
        for name, slept in (("ben", 60), ("cleo", 90)):
            t.open(name)
            assert t.stage()[0] == Phase.DISCUSSION
            assert owner not in t.gone(), "waited for again"
            away = host._Presence(t.lobby_row).away_seconds(owner, timezone.now())
            assert away is not None and slept <= away < slept + GRACE
            t.drop(name)
            t.passes(30)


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
