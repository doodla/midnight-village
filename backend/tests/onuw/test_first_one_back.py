"""The first phone back at a table every phone had left does not end the stage for all.

Everybody lays the phone down for longer than the grace period. The first one back owes
nothing: everyone else who had opened the game gets the grace period once more, so the
stage waits for those among them who still owe their part, and then goes on without them.

``Slow`` moves the time and fires the grace timers; the stage's own clock is fired by hand
(``zero``). The races run on real threads and real timer rows.
"""

from __future__ import annotations

import threading
from collections.abc import Callable
from datetime import timedelta
from itertools import product
from typing import Any

from django.db import connection, connections, transaction
from django.test.utils import CaptureQueriesContext
from django.utils import timezone

import pytest

from apps.core import timers
from apps.onuw import game_presence, me, readiness, voting
from apps.onuw.engine.roles import ROLE_REGISTRY
from apps.onuw.models import Game, Phase, PlayerRole
from apps.onuw.protocol import stage_token
from tests.onuw.seating import Seated, seat_game
from tests.onuw.test_a_stage_without_a_clock import BEAT, STALE, STEP, Slow, reach
from tests.onuw.test_leave_a_game import leaves
from tests.onuw.test_lock_order import _against, _Sent
from tests.onuw.test_never_opened import (
    CENTER,
    GRACE,
    HAND,
    PEOPLE,
    SETTINGS,
    STAGES,
)
from tests.onuw.test_queue_backend import Queue

pytestmark = pytest.mark.integration

HERE = PEOPLE[:-1]  # dov owes his part in every stage: he is the lone Werewolf
BEHIND = PEOPLE[1:]
WAITS = ["look", "night", "vote"]  # the talk has its own rule, tested beside its clock
HOW = ["socket", "read"]
WINDOW_ONE = {"night_doppelganger_window_seconds": 30}
ZERO = {
    "look": ("card_look", {}),
    "night": ("night_window", {"wave": 2, "deferred": False}),
    "talk": ("discussion_deadline", {}),
    "vote": ("voting_deadline", {}),
}


class Kept(list):
    """What was scheduled, kept when ``Slow`` clears its own list."""

    def __init__(self) -> None:
        super().__init__()
        self.all: list[tuple[str, float]] = []

    def append(self, planned: Any) -> None:
        self.all.append((planned[0], planned[1]))
        super().append(planned)


@pytest.fixture
def table(db, django_capture_on_commit_callbacks) -> Any:
    def make(
        stage: str, hand: tuple[str, ...] = HAND, practice: int = 0, **settings: Any
    ) -> Slow:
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
        if practice:
            t.practice(count=practice)
        t.dealt(*hand, *["Villager", "Minion"][:practice], center=CENTER)
        return t

    return make


def part(t: Slow, stage: str, *names: str) -> None:
    """These players do what ``stage`` asks of them."""
    for name in names:
        if stage == "vote":
            t.vote(name, t.people["ben" if name == "ana" else "ana"].id)
        elif stage != "night":
            t.ready(name)
        elif (asked := t.me(name)["action_prompt"]) and asked["chooses_left"]:
            t.choose(name)


def slept(
    table: Any, stage: str, *done: str, reads: tuple[str, ...] = (), **settings: Any
) -> Slow:
    """Every phone is gone from ``stage``; ``done`` had done their part, and the phones
    of ``reads`` never opened a socket."""
    t = table(stage, **settings)
    t.open(*(name for name in PEOPLE if name not in reads))
    for name in reads:
        t.me(name)
    reach(t, stage)
    part(t, stage, *done)
    if reads:
        t.passes(STALE + BEAT)
    for name in PEOPLE:
        t.drop(name)
    t.passes(60)
    assert t.stage() == STAGES[stage][0]
    assert len(t.gone()) == len(PEOPLE)
    t.recorder.events.clear()
    return t


def back(t: Slow, name: str, how: str) -> None:
    t.me(name) if how == "read" else t.open(name)


class TestATapBeforeTheSocketOfOneAwayForAMoment:
    """Everyone else is gone; the last one dropped seconds ago, and its tap arrives
    before its socket is open again."""

    TAPPED = ["look", "talk", "vote"]  # a choice at night waits for the socket anyway

    def tapped(self, table: Any, stage: str, *done: str, **settings: Any) -> Slow:
        t = table(stage, **settings)
        t.open(*PEOPLE)
        reach(t, stage)
        part(t, stage, *done)
        for name in BEHIND:
            t.drop(name)
        t.passes(60)
        t.drop("ana")
        t.passes(STEP)
        t.recorder.events.clear()
        part(t, stage, "ana")
        return t

    @pytest.mark.parametrize("stage", TAPPED)
    def test_the_stage_waits_one_grace_period_for_the_others(
        self, table: Any, stage: str
    ) -> None:
        t = self.tapped(table, stage)
        assert t.stage() == STAGES[stage][0], "ended without the others"
        assert t.told()[-1]["gone"] == []

        t.open("ana")
        t.passes(GRACE - STEP)
        assert t.stage() == STAGES[stage][0]

        t.passes(2 * STEP)
        assert t.stage() == STAGES[stage][1]

    @pytest.mark.parametrize("stage", TAPPED)
    def test_a_friend_who_comes_back_in_time_has_their_say(
        self, table: Any, stage: str
    ) -> None:
        t = self.tapped(table, stage, "ben", "cleo")
        t.open("ana", "dov")
        t.passes(100)
        assert t.stage() == STAGES[stage][0]

        part(t, stage, "dov")

        assert t.stage() == STAGES[stage][1]

    def test_coming_and_going_with_a_tap_each_time_gives_it_once(
        self, table: Any
    ) -> None:
        t = self.tapped(table, "talk")
        for ready in (False, True, False, True):
            t.open("ana")
            t.passes(STEP)
            t.drop("ana")
            sent = {"ready": ready, "stage": stage_token(t.refresh())}
            assert t.post("ana", t.url("ready"), sent).status_code == 200
        t.passes(2 * STEP)
        assert t.clock >= GRACE
        t.open("ana")  # she has to be there too: it goes on once her friends had time
        t.passes(GRACE + STEP)
        assert t.stage() == STAGES["talk"][1]

    def test_the_night_waits_as_well(self, table: Any) -> None:
        """Ana (who chooses) is heard before her socket; dov still owes his choice."""
        t = self.tapped(table, "night", "ben", "cleo")
        assert t.stage() == STAGES["night"][0]
        t.open("ana")
        t.passes(GRACE - STEP)
        assert t.stage() == STAGES["night"][0]


class TestTheFirstOneBack:
    @pytest.mark.parametrize("how", HOW)
    @pytest.mark.parametrize("stage", STAGES)
    def test_owing_nothing_it_waits_one_grace_period_for_the_others(
        self, table: Any, stage: str, how: str
    ) -> None:
        t = slept(table, stage, *HERE, reads=("ana",) if how == "read" else ())

        back(t, "ana", how)
        assert t.stage() == STAGES[stage][0], "ended for everyone"
        assert t.gone() == []
        t.passes(GRACE - STEP)
        assert t.stage() == STAGES[stage][0], "dov had no time to come back"

        t.passes(2 * STEP)
        assert t.stage() == STAGES[stage][1]

    @pytest.mark.parametrize("how", HOW)
    @pytest.mark.parametrize("stage", WAITS)
    def test_owing_something_the_others_still_get_theirs(
        self, table: Any, stage: str, how: str
    ) -> None:
        t = slept(table, stage, reads=("dov",) if how == "read" else ())
        back(t, "dov", how)

        t.open("dov")
        part(t, stage, "dov")
        assert t.stage() == STAGES[stage][0], "ended for everyone"

        t.passes(GRACE + STEP)
        assert t.stage() == STAGES[stage][1]

    @pytest.mark.parametrize("stage", WAITS)
    def test_the_stage_waits_for_it_as_long_as_it_takes(
        self, table: Any, stage: str
    ) -> None:
        t = slept(table, stage, *HERE)
        t.open("dov")
        t.passes(200)
        assert t.stage() == STAGES[stage][0]

        part(t, stage, "dov")

        assert t.stage() == STAGES[stage][1]

    @pytest.mark.parametrize("how", HOW)
    @pytest.mark.parametrize("stage", ["look", "vote"])
    def test_the_table_is_told_once_that_nobody_is_gone(
        self, table: Any, stage: str, how: str
    ) -> None:
        t = slept(table, stage, *HERE, reads=("ana",) if how == "read" else ())
        back(t, "ana", how)

        told = [(e["done"], e["needed"], e["pending"], e["gone"]) for e in t.told()]
        assert told == [(3, 4, [t.dov], [])]

    @pytest.mark.parametrize("stage", WAITS)
    def test_one_that_never_opened_the_game_gets_no_more_time(
        self, table: Any, stage: str
    ) -> None:
        t = table(stage)
        t.open(*HERE)
        reach(t, stage)
        part(t, stage, *HERE[:2])
        for name in HERE:
            t.drop(name)
        t.passes(60)
        assert t.stage() == STAGES[stage][0]

        t.open("ana")

        # cleo holds nothing to choose: at night only dov could have been waited for
        ended = 1 if stage == "night" else 0
        assert t.stage() == STAGES[stage][ended]
        assert t.gone() == [t.dov]
        t.passes(GRACE + STEP)
        assert t.stage() == STAGES[stage][1]

    @pytest.mark.parametrize("how", HOW)
    @pytest.mark.parametrize("stage", STAGES)
    def test_one_who_left_the_table_gets_no_more_time(
        self, table: Any, stage: str, how: str
    ) -> None:
        t = slept(table, stage, *HERE, reads=("ana",) if how == "read" else ())
        leaves(t, "cleo")
        cleo, before = t.people["cleo"].id, t.row("cleo")
        t.recorder.events.clear()
        t.fired.clear()

        back(t, "ana", how)

        assert t.stage() == STAGES[stage][0]
        assert t.gone() == [cleo]
        now = t.row("cleo")
        assert (now.disconnected_at, now.asked) == (
            before.disconnected_at,
            before.asked,
        )
        timed = {int(key.rsplit(":", 1)[1]) for key in t.armed}
        assert cleo not in timed
        assert timed >= {t.people["ben"].id, t.dov}
        t.passes(GRACE + STEP)
        assert t.stage() == STAGES[stage][1]
        assert not [key for key in t.fired if key.endswith(f":{cleo}")]
        assert all(cleo in e["gone"] for e in t.told())
        about = [e for _, e in t.recorder.events if e.get("player_id") == cleo]
        assert about == []


class TestATapIsTheFirstThingHeard:
    """The phone's tap overtakes its read and its socket (one is still registering)."""

    def taps(self, t: Slow, stage: str, *, lock: bool = True) -> None:
        said: dict[str, Any] = {"stage": stage_token(Game.objects.get(id=t.gid))}
        if stage == "vote":
            said |= {"target_player_id": t.people["ben"].id, "lock": lock}
        else:
            said |= {"ready": True}
        sent = t.post("ana", t.url("vote" if stage == "vote" else "ready"), said)
        assert sent.status_code == 200, sent.data

    @pytest.mark.parametrize("stage", ["look", "talk", "vote"])
    def test_the_others_still_get_their_time(self, table: Any, stage: str) -> None:
        t = slept(table, stage, reads=("ana",))

        self.taps(t, stage)
        assert t.stage() == STAGES[stage][0], "ended for everyone"
        assert t.gone() == []
        t.passes(GRACE - STEP)
        assert t.stage() == STAGES[stage][0], "the others had no time to come back"

        t.passes(2 * STEP)
        assert t.stage() == STAGES[stage][1]

    def test_a_pick_gives_it_too(self, table: Any) -> None:
        t = slept(table, "vote", reads=("ana",))
        self.taps(t, "vote", lock=False)
        assert t.gone() == []

    @pytest.mark.parametrize("stage", ["look", "talk", "vote"])
    def test_beside_someone_who_is_here_it_gives_nothing(
        self, table: Any, stage: str
    ) -> None:
        t = slept(table, stage, reads=("ana",))
        t.open("ben")
        t.passes(GRACE + STEP)
        away = [t.people[name].id for name in ("cleo", "dov")]
        assert sorted(t.gone()) == sorted([t.people["ana"].id, *away])

        self.taps(t, stage)

        assert sorted(t.gone()) == sorted(away)


class TestReadyRightAfterComingBackToTheTalk:
    @pytest.mark.parametrize("how", HOW)
    def test_the_others_still_get_their_time(self, table: Any, how: str) -> None:
        t = slept(table, "talk", reads=("ana",) if how == "read" else ())
        back(t, "ana", how)

        t.ready("ana")
        assert t.stage() == STAGES["talk"][0], "ended for everyone"
        t.passes(GRACE - STEP)
        assert t.stage() == STAGES["talk"][0], "the others had no time to come back"

        t.passes(2 * STEP)
        assert t.stage() == STAGES["talk"][1]

    def test_one_away_for_a_moment_waits_for_them_too(self, table: Any) -> None:
        t = table("talk")
        t.open(*PEOPLE)
        reach(t, "talk")
        for name in BEHIND:
            t.drop(name)
        t.passes(60)
        t.drop("ana")
        t.passes(10)

        t.open("ana")
        t.ready("ana")
        assert t.stage() == STAGES["talk"][0], "ended for everyone"

        t.passes(GRACE + STEP)
        assert t.stage() == STAGES["talk"][1]


class TestTheOthersFollow:
    @pytest.mark.parametrize("stage", WAITS)
    def test_the_second_one_back_starts_nothing_anew(
        self, table: Any, stage: str
    ) -> None:
        t = slept(table, stage, *HERE)
        t.open("ana")
        t.passes(GRACE - 2 * STEP)
        t.open("ben")
        t.passes(STEP)
        assert t.stage() == STAGES[stage][0]

        t.passes(2 * STEP)

        assert t.stage() == STAGES[stage][1], "dov's time began again with ben"

    @pytest.mark.parametrize("stage", WAITS)
    def test_a_friend_seconds_behind_ends_it_by_doing_their_part(
        self, table: Any, stage: str
    ) -> None:
        t = slept(table, stage, *HERE)
        t.open("ana")
        t.passes(STEP)
        t.open("dov")
        t.passes(200)
        assert t.stage() == STAGES[stage][0], "dov is back and is waited for"

        part(t, stage, "dov")

        assert t.stage() == STAGES[stage][1]

    @pytest.mark.parametrize("stage", WAITS)
    def test_with_everybody_back_only_what_they_owe_is_waited_for(
        self, table: Any, stage: str
    ) -> None:
        t = slept(table, stage)
        t.open(*PEOPLE)
        part(t, stage, *HERE)
        assert t.stage() == STAGES[stage][0]
        part(t, stage, "dov")
        assert t.stage() == STAGES[stage][1]


class TestTheOneBackLeavesAgain:
    @pytest.mark.parametrize("stage", WAITS)
    def test_the_stage_goes_on_when_nobody_came(self, table: Any, stage: str) -> None:
        t = slept(table, stage, *HERE)
        t.open("ana")
        t.passes(STEP)
        t.drop("ana")
        t.passes(GRACE)
        assert t.stage() == STAGES[stage][0], "ended with nobody there"
        t.passes(100)
        assert t.stage() == STAGES[stage][0], "ended with nobody there"
        t.open("ana")
        assert t.stage() == STAGES[stage][0], "every phone was gone again"
        t.passes(GRACE + STEP)
        assert t.stage() == STAGES[stage][1]

    @pytest.mark.parametrize("reads", [(), ("dov",)])
    @pytest.mark.parametrize("stage", WAITS)
    def test_a_phone_that_comes_and_goes_does_not_keep_it_open(
        self, table: Any, stage: str, reads: tuple[str, ...]
    ) -> None:
        t = slept(table, stage, *HERE, reads=reads)
        for _ in range(4):
            t.open("ana")
            t.passes(STEP)
            t.drop("ana")
            t.passes(STEP)

        assert t.stage() == STAGES[stage][1]

    def test_one_away_for_a_moment_finds_the_others_gone(self, table: Any) -> None:
        """ana left last and is back inside her own grace period."""
        t = table("night")
        t.open(*PEOPLE)
        part(t, "night", *HERE)
        for name in BEHIND:
            t.drop(name)
        t.passes(GRACE - 2 * STEP)
        t.drop("ana")
        t.passes(4 * STEP)
        assert t.stage() == STAGES["night"][0]

        t.open("ana")
        assert t.stage() == STAGES["night"][0], "ended for everyone"

        t.passes(GRACE + STEP)
        assert t.stage() == STAGES["night"][1]

    @pytest.mark.parametrize("stage", WAITS)
    def test_the_same_phone_a_few_seconds_at_a_time(
        self, table: Any, stage: str
    ) -> None:
        """Away again each time the others' new time ends, never past its own."""
        t = slept(table, stage, *HERE)
        for _ in range(8):
            t.open("ana")
            t.passes(STEP)
            t.drop("ana")
            t.passes(2 * STEP)

        assert t.stage() == STAGES[stage][1]


class TestLaidDownOneAfterAnother:
    def test_the_last_one_away_is_still_in_its_grace(self, table: Any) -> None:
        t = table("night")
        t.open(*PEOPLE)
        part(t, "night", *HERE)
        for name in ("dov", "cleo", "ana", "ben"):
            t.drop(name)
            t.passes(STEP)
        t.passes(GRACE - 2 * STEP)
        assert t.gone() == [t.people["ana"].id, t.people["cleo"].id, t.dov]

        t.open("ana")
        assert t.stage() == STAGES["night"][0], "ended for everyone"

        t.passes(GRACE + STEP)
        assert t.stage() == STAGES["night"][1]


class TestTheStagesOwnClock:
    def zero(self, t: Slow, stage: str) -> None:
        job, params = ZERO[stage]
        with t.committed():
            timers.run_job_quietly(job, {"game_id": t.gid, **params})

    @pytest.mark.parametrize("how", HOW)
    @pytest.mark.parametrize("stage", WAITS)
    def test_it_ends_the_stage_inside_the_wait_and_is_not_moved(
        self, table: Any, stage: str, how: str
    ) -> None:
        t = slept(
            table,
            stage,
            *HERE,
            reads=("ana",) if how == "read" else (),
            card_look_seconds=60 if stage == "look" else 0,
            night_wave_seconds=60,
            voting_seconds=120,
        )
        deadline = t.refresh().phase_deadline
        assert deadline is not None
        t.scheduled = kept = Kept()
        back(t, "ana", how)
        assert t.refresh().phase_deadline == deadline
        assert kept.all
        assert all(":grace:" in key for key, _ in kept.all), kept.all
        t.passes(2 * STEP)
        assert t.stage() == STAGES[stage][0]

        self.zero(t, stage)
        assert t.stage() == STAGES[stage][1]

        t.passes(60)
        assert t.stage() == STAGES[stage][1], "the grace timers ended the next one"

    @pytest.mark.parametrize("how", HOW)
    def test_the_first_window_keeps_its_length(self, table: Any, how: str) -> None:
        hand = ("Seer", "Robber", "Villager", "Doppelganger")
        reads = ("ana",) if how == "read" else ()
        t = table("night", hand, **WINDOW_ONE)
        t.open(*(name for name in PEOPLE if name not in reads))
        for name in reads:
            t.me(name)
        t.passes(STALE + BEAT)
        for name in PEOPLE:
            t.drop(name)
        t.passes(60)
        t.recorder.events.clear()
        t.scheduled = kept = Kept()

        back(t, "ana", how)
        t.passes(100)

        assert t.stage() == (Phase.NIGHT, 1)
        assert not [key for key, _ in kept.all if ":wave:" in key]
        assert {e["type"] for _, e in t.recorder.events} <= {"player.presence"}

    def test_time_given_in_the_first_window_counts_on_in_the_second(
        self, table: Any
    ) -> None:
        hand = ("Villager", "Robber", "Seer", "Doppelganger")
        t = table("night", hand, **WINDOW_ONE)
        t.open(*PEOPLE)
        for name in PEOPLE:
            t.drop(name)
        t.passes(60)
        t.open("ana")
        t.passes(2 * STEP)
        with t.committed():
            timers.run_job_quietly(
                "night_window", {"game_id": t.gid, "wave": 1, "deferred": False}
            )
        assert t.stage() == (Phase.NIGHT, 2), "ended for ben and cleo"
        t.passes(2 * STEP)
        assert t.stage() == (Phase.NIGHT, 2)
        t.passes(2 * STEP)
        assert t.stage()[0] == Phase.DISCUSSION


class TestWhatStays:
    @pytest.mark.parametrize("stage", WAITS)
    def test_a_table_that_lets_nobody_go_waits_for_all(
        self, table: Any, stage: str
    ) -> None:
        t = table(stage, disconnect_grace_seconds=0)
        t.open(*PEOPLE)
        reach(t, stage)
        part(t, stage, *HERE)
        for name in PEOPLE:
            t.drop(name)
        t.passes(60)
        left = t.row("dov").disconnected_at

        t.open("ana")
        t.passes(200)

        assert t.stage() == STAGES[stage][0]
        assert t.fired == []
        assert t.row("dov").disconnected_at == left - timedelta(seconds=200)
        part(t, stage, "dov")
        assert t.stage() == STAGES[stage][1]

    @pytest.mark.parametrize("stage", WAITS)
    def test_practice_players_are_neither_here_nor_waited_for(
        self, table: Any, stage: str
    ) -> None:
        """ana, who owes her part, is the only one the table still waits for."""
        t = table(stage, practice=2)
        t.open(*PEOPLE)
        reach(t, stage)
        for name in BEHIND:
            t.drop(name)
        t.passes(GRACE - 2 * STEP)
        t.drop("ana")
        t.passes(4 * STEP)
        assert t.stage() == STAGES[stage][0]
        t.open("ana")
        part(t, stage, "ana")
        assert t.stage() == STAGES[stage][0], "the friends behind her had no time"
        t.passes(GRACE + STEP)
        assert t.stage() == STAGES[stage][1]

    @pytest.mark.parametrize("comes", [False, True])
    def test_a_card_tapped_by_one_still_gone_is_played_at_the_end(
        self, table: Any, comes: bool
    ) -> None:
        t = table("night")
        t.open(*PEOPLE)
        part(t, "night", "ana", "dov")
        seen = t.me("ben")
        tapped = t.post(
            "ben",
            t.url("night-action"),
            {
                "action_type": "pick",
                "picks": [{"player_id": t.people["cleo"].id}],
                "chosen": seen["action_prompt"]["chosen"],
                "stage": seen["stage"],
                "asked": 1000,
            },
        )
        assert tapped.status_code == 200, tapped.data
        for name in PEOPLE:
            t.drop(name)
        t.passes(60)
        t.open("ana")
        assert t.stage() == STAGES["night"][0]
        t.passes(STEP)
        if comes:
            t.open("ben")
            t.passes(100)
            assert t.stage() == STAGES["night"][0], "ben is back and is waited for"
            t.choose("ben")
            assert t.row("ben").current_role == "Robber"
        else:
            t.passes(GRACE)
            assert t.row("ben").current_role == "Villager"
        assert t.stage() == STAGES["night"][1]

    @pytest.mark.parametrize("back_at", ["never", "in time", "too late"])
    @pytest.mark.parametrize("alone", [True, False])
    def test_a_card_tapped_before_a_drop_is_played_once(
        self, table: Any, alone: bool, back_at: str
    ) -> None:
        """Whoever else is here, and whatever the phone sends again on coming back."""
        t = table("night")
        t.open(*PEOPLE)
        seen = t.me("ben")
        tap = {
            "action_type": "pick",
            "picks": [{"player_id": t.people["cleo"].id}],
            "chosen": seen["action_prompt"]["chosen"],
            "stage": seen["stage"],
            "asked": 1000,
        }

        def sends(action: str) -> int:
            body = {**tap, "action_type": action}
            return t.post("ben", t.url("night-action"), body).status_code

        def swaps() -> list[str]:
            log = t.refresh().night_actions_log
            return [e["action_type"] for e in log if e["role_acting_as"] == "Robber"]

        assert sends("pick") == 200
        for name in PEOPLE if alone else ("ben",):
            t.drop(name)
        if back_at == "in time":
            t.passes(STEP)
            t.open("ben")
            assert sends("pick") == 200
            t.drop("ben")
        if alone:
            t.passes(60)
            t.open("ana", "dov")
        part(t, "night", "ana", "dov")
        assert t.stage() == STAGES["night"][0], "ben still has time"
        assert swaps() == []
        t.passes(GRACE + STEP)

        assert t.stage() == STAGES["night"][1]
        assert swaps() == ["swap_with_player"]
        if back_at == "too late":
            t.open("ben")
            assert sends("pick") == 409
            assert sends("choose") == 409
        assert swaps() == ["swap_with_player"]
        assert t.row("ben").current_role == "Villager"
        assert t.row("cleo").current_role == "Robber"

    @pytest.mark.parametrize("how", HOW)
    @pytest.mark.parametrize("stage", WAITS)
    def test_a_return_beside_someone_who_is_here_gives_nothing(
        self, table: Any, stage: str, how: str
    ) -> None:
        reads = ("ana",) if how == "read" else ()
        t = table(stage)
        t.open(*(name for name in PEOPLE if name not in reads))
        for name in reads:
            t.me(name)
        reach(t, stage)
        t.passes(STALE + BEAT)
        for name in HERE:
            t.drop(name)
        t.passes(60)
        ben = t.row("ben").disconnected_at

        back(t, "ana", how)

        assert t.row("ben").disconnected_at == ben
        assert t.gone() == [t.people["ben"].id, t.people["cleo"].id]

    # What each cost before a return asked whether anyone is here.
    STEPS = {
        ("look", "socket"): 21,
        ("night", "socket"): 19,
        ("vote", "socket"): 21,
        ("look", "read"): 12,
        ("night", "read"): 9,
        ("vote", "read"): 12,
    }

    @pytest.mark.parametrize(("stage", "how"), STEPS)
    def test_it_asks_the_database_no_more_than_it_did(
        self, table: Any, stage: str, how: str
    ) -> None:
        reads = ("ana",) if how == "read" else ()
        t = table(stage)
        t.open(*(name for name in PEOPLE if name not in reads))
        for name in reads:
            t.me(name)
        reach(t, stage)
        t.passes(STALE + BEAT)
        t.drop("ana")
        t.passes(60)
        with CaptureQueriesContext(connection) as asked:
            back(t, "ana", how)
        assert len(asked) <= self.STEPS[stage, how]


class TestTheNightTellsNoCard:
    """Every pair of cards: the one back (ana) and one still away (dov)."""

    def played(self, t: Slow, how: str, hers: str, his: str) -> dict[str, Any]:
        """What the return does and shows, on a copy of the table that is undone."""
        with transaction.atomic():
            for name, card in (("ana", hers), ("dov", his)):
                PlayerRole.objects.filter(game=t.game, user=t.people[name]).update(
                    original_role=card, current_role=card
                )
            t.recorder.events.clear()
            t.scheduled = kept = Kept()
            with CaptureQueriesContext(connection) as asked:
                back(t, "ana", how)
            now = timezone.now()
            seen = {
                "events": list(t.recorder.events),
                "timers": sorted((key, round(delay)) for key, delay in kept.all),
                "steps": len(asked),
                "stage": t.stage(),
                "gone": t.gone(),
                "waited for": [
                    (pr.user_id, round((now - pr.disconnected_at).total_seconds()))
                    for pr in PlayerRole.objects.filter(game=t.game).order_by("seat")
                    if pr.disconnected_at is not None
                ],
                "players": t.get("ben", t.url("player-list")).json(),
            }
            transaction.set_rollback(True)
        t.armed = {}
        return seen

    @pytest.mark.parametrize("how", HOW)
    @pytest.mark.parametrize("window", [1, 2])
    def test_the_same_is_done_and_told_for_every_pair(
        self, table: Any, window: int, how: str
    ) -> None:
        """In window 2 ben, a Robber, still owes his choice, as in every pair."""
        hand = (
            "Seer",
            "Robber",
            "Villager",
            "Doppelganger" if window == 1 else "Drunk",
        )
        reads = ("ana",) if how == "read" else ()
        t = table("night", hand, **(WINDOW_ONE if window == 1 else {}))
        t.open(*(name for name in PEOPLE if name not in reads))
        for name in reads:
            t.me(name)
        t.passes(STALE + BEAT)
        for name in PEOPLE:
            t.drop(name)
        t.passes(60)
        assert t.stage() == (Phase.NIGHT, window)

        first = self.played(t, how, "Villager", "Villager")
        assert first["stage"] == (Phase.NIGHT, window)
        assert first["gone"] == []
        assert len([key for key, _ in first["timers"] if ":grace:" in key]) >= 3
        for hers, his in product(ROLE_REGISTRY, repeat=2):
            assert self.played(t, how, hers, his) == first, (hers, his)

    @pytest.mark.parametrize("hers", ["Seer", "Villager"])
    @pytest.mark.parametrize("his", ["Troublemaker", "Minion"])
    def test_the_wait_ends_at_the_same_moment(
        self, table: Any, hers: str, his: str
    ) -> None:
        t = slept(table, "night", hand=(hers, "Robber", "Villager", his))
        t.open("ana")
        part(t, "night", "ana")
        waited = 0
        while t.stage() == STAGES["night"][0]:
            t.passes(STEP)
            waited += STEP
            assert waited < 100
        assert waited == GRACE


ROLES = dict(zip(PEOPLE, HAND, strict=True))
PATIENCE = 20
LOCKS = 'FROM "onuw_game"'
threads = [
    pytest.mark.uses_timers,
    pytest.mark.django_db(transaction=True),
]


@pytest.fixture
def queue(settings):
    settings.ONUW_TIMER_BACKEND = "vercel_queue"
    previous = timers.set_queue_sender(Queue())
    yield
    timers.set_queue_sender(previous)


def asleep(stage: str, *, reads: tuple[str, ...] = ()) -> Seated:
    """Every phone left a minute ago, and all but dov had done their part."""
    phase, wave = STAGES[stage][0]
    lengths = {"disconnect_grace_seconds": GRACE, "night_min_window_seconds": 0}
    seated = seat_game(
        ROLES,
        phase=phase,
        wave=wave,
        settings={
            "roles": {},
            "discussion_seconds": 0,
            "voting_seconds": 0,
            "night_wave_seconds": 0,
            **lengths,
        },
        night_window_opened_at=timezone.now() - timedelta(seconds=90),
    )
    left = timezone.now() - timedelta(seconds=60)
    for name, user in seated.users.items():
        PlayerRole.objects.filter(game=seated.game, user=user).update(
            disconnected_at=left,
            has_acted=name != "dov",
            vote_no_one=stage == "vote" and name != "dov",
            asked={readiness.ONLY_READ: left.isoformat()} if name in reads else {},
        )
    return seated


def rows(seated: Seated) -> dict[str, PlayerRole]:
    found = {pr.user_id: pr for pr in PlayerRole.objects.filter(game=seated.game)}
    return {name: found[user.id] for name, user in seated.users.items()}


def opens(seated: Seated, name: str) -> Callable[[], Any]:
    user = seated.users[name].id
    return lambda: game_presence.register_connection(seated.game.id, user, name)


def read(seated: Seated, name: str) -> Callable[[], Any]:
    return lambda: me.read_me(seated.game.id, seated.users[name])


def grace_timer(seated: Seated, name: str) -> Callable[[], Any]:
    user = seated.users[name].id
    return lambda: game_presence._grace_expired(seated.game.id, user)


def held(seated: Seated, stage: str) -> None:
    game = Game.objects.get(id=seated.game.id)
    assert (game.phase, game.current_wave) == STAGES[stage][0]


@pytest.mark.usefixtures("queue")
@pytest.mark.parametrize("stage", ["night", "vote"])
class TestAtTheSameMoment:
    pytestmark = threads

    def test_everybody_is_back_at_once(self, stage: str) -> None:
        seated = asleep(stage)
        start = threading.Barrier(len(PEOPLE))
        failed: list[Exception] = []

        def comes(name: str) -> None:
            try:
                start.wait(PATIENCE)
                assert opens(seated, name)()
            except Exception as error:
                failed.append(error)
            finally:
                connections.close_all()

        phones = [threading.Thread(target=comes, args=(name,)) for name in PEOPLE]
        for phone in phones:
            phone.start()
        for phone in phones:
            phone.join(PATIENCE)
            assert not phone.is_alive()

        assert failed == []
        held(seated, stage)
        assert {pr.disconnected_at for pr in rows(seated).values()} == {None}

    def test_two_return_side_by_side(self, stage: str) -> None:
        seated = asleep(stage)
        ana, ben = _Sent(opens(seated, "ana"), LOCKS), _Sent(opens(seated, "ben"))

        _against(ana, ben)

        assert (ana.answer, ben.answer) == (True, True)
        held(seated, stage)
        now = rows(seated)
        assert now["ana"].disconnected_at is now["ben"].disconnected_at is None
        assert not readiness.grace_is_over(seated.game, now["dov"].disconnected_at)

    @pytest.mark.parametrize("how", HOW)
    @pytest.mark.parametrize("first", ["the return", "the timer"])
    def test_a_return_beside_a_grace_timer(
        self, stage: str, first: str, how: str
    ) -> None:
        seated = asleep(stage, reads=("ana",) if how == "read" else ())
        comes = (read if how == "read" else opens)(seated, "ana")
        fires = grace_timer(seated, "dov")
        if first == "the return":
            returned, timer = _Sent(comes, LOCKS + " WHERE"), _Sent(fires)
            if how == "read":
                returned.step = 'UPDATE "onuw_playerrole"'
            _against(returned, timer)
        else:
            timer, returned = _Sent(fires, LOCKS), _Sent(comes)
            _against(timer, returned)

        assert timer.answer is None
        assert not isinstance(returned.answer, Exception), returned.answer
        held(seated, stage)
        dov = rows(seated)["dov"].disconnected_at
        assert not readiness.grace_is_over(seated.game, dov)


@pytest.mark.usefixtures("queue")
@pytest.mark.parametrize("first", ["the return", "the other"])
@pytest.mark.parametrize("other", ["the last vote", "the clock"])
class TestBesideTheEnd:
    pytestmark = threads

    def test_the_vote_ends_once(self, other: str, first: str) -> None:
        seated = asleep("vote")
        ends: dict[str, Callable[[], Any]] = {
            "the last vote": lambda: voting.submit_vote(
                seated.game,
                seated.users["dov"].id,
                None,
                stage=stage_token(seated.game),
            ),
            "the clock": lambda: timers.run_job(
                "voting_deadline", {"game_id": str(seated.game.id)}
            ),
        }
        if first == "the return":
            sent = _Sent(opens(seated, "ana"), LOCKS), _Sent(ends[other])
        else:
            sent = _Sent(ends[other], LOCKS), _Sent(opens(seated, "ana"))
        _against(*sent)

        assert not [s.answer for s in sent if isinstance(s.answer, Exception)]
        game = Game.objects.get(id=seated.game.id)
        assert game.phase == Phase.RESULTS
        assert rows(seated)["ana"].disconnected_at is None
