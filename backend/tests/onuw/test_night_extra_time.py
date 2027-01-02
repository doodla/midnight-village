"""The table's extra night time (``night_extra_seconds``).

Window 2 may stay open that long after the clock phones are shown has run out, while
somebody present still has a choice. The clock itself, window 1 and every other stage
are untouched, and nothing a phone is told says that a window is in its extra time.
Several players, seeded deals; "the clock has run out" is the stored deadline moved
into the past.
"""

from __future__ import annotations

import threading
from collections.abc import Iterator
from datetime import datetime, timedelta
from typing import Any
from unittest.mock import patch

from django.db import connections
from django.urls import reverse
from django.utils import timezone

import pytest
from rest_framework import status
from rest_framework.test import APIClient

from apps.core import timers
from apps.core.models import ScheduledTimer
from apps.onuw import beat, recovery
from apps.onuw.debug import fire_timer
from apps.onuw.engine.validation import (
    LENGTH_DEFAULTS,
    clamp_night_timing,
    length_errors,
    length_ranges,
    running_lengths,
)
from apps.onuw.models import Game, Phase, PlayerRole, SocketPresence
from apps.onuw.protocol import stage_token
from tests.onuw.test_beat_repair import _beat, _socket
from tests.onuw.test_card_counts import WHOLE, _table
from tests.onuw.test_night_windows import Night, _Recorder
from tests.onuw.test_practice_players import LENGTHS, PracticeTable, _deck
from tests.onuw.test_presence import connect, drop, fire_grace, me

pytestmark = pytest.mark.integration

KEY = "night_extra_seconds"
WAVE = 30
EXTRA = 10
ALLOWANCE = recovery.RECOVERY_RECONNECT_ALLOWANCE_SECONDS
ROLES = {
    "wolf": "Werewolf",
    "seer": "Seer",
    "robber": "Robber",
    "villager": "Villager",
}
WITH_CHOICE = ("wolf", "seer", "robber")


@pytest.fixture
def clock_held() -> Iterator[None]:
    """No time passes in the test, however slow the machine: the delays are exact."""
    with patch("django.utils.timezone.now", return_value=timezone.now()):
        yield


def open_window_two(make_night: Any, **settings: Any) -> Night:
    night = make_night(ROLES, **{"night_wave_seconds": WAVE, **settings})
    night.start()
    assert night.game.current_wave == 2
    return night


def clock_ran_out(night: Night, seconds_ago: float) -> datetime:
    """The shown clock reached zero ``seconds_ago`` (the window opened before it)."""
    deadline = timezone.now() - timedelta(seconds=seconds_ago)
    Game.objects.filter(id=night.game.id).update(
        phase_deadline=deadline,
        night_window_opened_at=deadline - timedelta(seconds=WAVE),
    )
    night.refresh()
    return deadline


def window_timers(night: Night, window: int = 2) -> list[tuple[float, Any]]:
    key = f"{night.game.id}:wave:{window}"
    return [(delay, cb) for k, delay, cb in night.scheduled if k == key]


def everyone_here(night: Night) -> None:
    for name in ROLES:
        _socket(night.game, night.users[name], f"here-{name}")


def everyone_away(night: Night, seconds_ago: float) -> None:
    SocketPresence.objects.filter(game=night.game).delete()
    PlayerRole.objects.filter(game=night.game).update(
        disconnected_at=timezone.now() - timedelta(seconds=seconds_ago)
    )


class TestTheSetting:
    def test_it_is_ten_seconds_when_the_table_sets_none_and_0_to_60(self) -> None:
        assert LENGTH_DEFAULTS[KEY] == 10
        assert running_lengths({})[KEY] == 10
        for untimed in (True, False):
            assert length_ranges({}, allow_untimed=untimed)[KEY] == [0, 60]

    @pytest.mark.parametrize("value", [0, 1, 60])
    def test_a_whole_number_in_its_range_is_taken(self, value: int) -> None:
        assert length_errors({KEY: value}, {KEY}, allow_untimed=False) == []
        assert running_lengths({KEY: value})[KEY] == value

    @pytest.mark.parametrize("value", [-1, 61, 1.5, "10", True, None])
    def test_anything_else_is_refused_and_a_stored_one_falls_back(
        self, value: Any
    ) -> None:
        assert length_errors({KEY: value}, {KEY}, allow_untimed=False)
        assert KEY not in clamp_night_timing({KEY: value}, allow_untimed=False)
        assert running_lengths({KEY: value})[KEY] == 10


class TestWindowTwoCloses:
    @pytest.mark.parametrize(
        ("settings", "extra"), [({}, 10), ({KEY: 0}, 0), ({KEY: 25}, 25)]
    )
    def test_the_clock_is_the_tables_length_and_the_close_comes_the_extra_later(
        self, make_night, settings: dict[str, int], extra: int
    ) -> None:
        night = open_window_two(make_night, **settings)

        opened, deadline = night.game.night_window_opened_at, night.game.phase_deadline
        assert opened is not None
        assert deadline == opened + timedelta(seconds=WAVE)
        assert night.timer_delays(2) == [WAVE + extra]

    def test_nobody_else_chooses_it_closes_with_the_usual_defaults(
        self, make_night
    ) -> None:
        night = make_night(
            {**ROLES, "drunk": "Drunk"}, night_wave_seconds=WAVE, **{KEY: EXTRA}
        )
        night.start()
        clock_ran_out(night, EXTRA)

        night.fire_timer(2)

        assert night.game.phase == Phase.DISCUSSION
        log = {
            entry["player_id"]: entry["action_type"]
            for entry in night.game.night_actions_log
        }
        assert log[night.users["drunk"].id] == "swap_with_center"
        assert night.role_of("robber").current_role == "Robber"

    def test_the_last_choice_after_zero_closes_it_at_once(self, make_night) -> None:
        night = open_window_two(make_night)
        night.post("wolf", "skip")
        night.post("robber", "skip")
        clock_ran_out(night, 4)
        assert night.refresh().phase == Phase.NIGHT

        response = night.post(
            "seer", "peek_player", {"player_id": night.users["wolf"].id}
        )

        assert response.status_code == status.HTTP_200_OK
        assert night.refresh().phase == Phase.DISCUSSION
        assert night.results("seer")[0]["revealed_info"]["role"] == "Werewolf"

    def test_everyone_done_before_zero_closes_it_then(self, make_night) -> None:
        night = open_window_two(make_night)
        for name in WITH_CHOICE:
            night.post(name, "skip")
        assert night.refresh().phase == Phase.DISCUSSION

    @pytest.mark.usefixtures("clock_held")
    def test_an_early_close_that_no_longer_holds_goes_back_to_the_real_end(
        self, make_night
    ) -> None:
        """Put off to the minimum length without a gone player; she is back when it
        fires, just after zero: the window still has its extra time for her."""
        night = open_window_two(make_night, night_min_window_seconds=WAVE)
        drop(night, "seer", seconds_ago=30)
        night.post("wolf", "skip")
        night.post("robber", "skip")
        fire_grace(night, "seer")
        early = window_timers(night)[-1][1]
        connect(night, "seer")
        clock_ran_out(night, 1)
        night.scheduled.clear()

        with night.committed():
            early()

        assert night.refresh().phase == Phase.NIGHT
        assert night.timer_delays(2) == [EXTRA - 1]
        clock_ran_out(night, EXTRA)
        with night.committed():
            early()
        assert night.refresh().phase == Phase.DISCUSSION

    def test_an_untimed_window_has_no_extra_time_and_no_timer(self, make_night) -> None:
        night = open_window_two(make_night, night_wave_seconds=0)
        assert night.game.phase_deadline is None
        assert window_timers(night) == []


class TestPhonesThatAreAway:
    def test_a_phone_inside_its_grace_period_holds_it_only_to_the_real_end(
        self, make_night
    ) -> None:
        night = open_window_two(make_night)
        everyone_here(night)
        drop(night, "seer", seconds_ago=2)
        clock_ran_out(night, 1)
        night.post("wolf", "skip")
        night.post("robber", "skip")
        assert night.refresh().phase == Phase.NIGHT

        night.fire_timer(2)

        assert night.game.phase == Phase.DISCUSSION

    def test_a_grace_period_that_ends_in_the_extra_time_closes_it(
        self, make_night
    ) -> None:
        night = open_window_two(make_night)
        everyone_here(night)
        drop(night, "seer", seconds_ago=2)
        clock_ran_out(night, 1)
        night.post("wolf", "skip")
        night.post("robber", "skip")
        PlayerRole.objects.filter(game=night.game, user=night.users["seer"]).update(
            disconnected_at=timezone.now() - timedelta(seconds=26)
        )

        fire_grace(night, "seer")

        assert night.game.phase == Phase.DISCUSSION

    def test_a_gone_phone_and_one_with_nothing_to_choose_hold_nothing(
        self, make_night
    ) -> None:
        night = open_window_two(make_night)
        everyone_here(night)
        drop(night, "seer", seconds_ago=60)
        clock_ran_out(night, 1)
        night.post("wolf", "skip")
        assert night.refresh().phase == Phase.NIGHT
        night.post("robber", "skip")
        assert night.refresh().phase == Phase.DISCUSSION
        assert night.chosen("villager") == 0

    def test_with_every_phone_away_it_closes_at_the_real_end(self, make_night) -> None:
        night = open_window_two(make_night)
        everyone_away(night, 60)
        clock_ran_out(night, EXTRA)
        night.fire_timer(2)
        assert night.game.phase == Phase.DISCUSSION


class TestAPracticeTable:
    """The computer-filled players choose at once: only the person is waited for."""

    @pytest.fixture
    def t(self, db, django_capture_on_commit_callbacks) -> PracticeTable:
        t = PracticeTable(
            django_capture_on_commit_callbacks,
            ["Ana"],
            {
                **LENGTHS,
                "night_wave_seconds": WAVE,
                **_deck(Seer=1, Robber=1, Werewolf=1, Villager=3),
            },
        )
        t.practice(count=2)
        ana, robber, wolf = [t.host.pk, *t.practice_ids()]
        t.deal(
            {ana: "Seer", robber: "Robber", wolf: "Werewolf"},
            ["Villager", "Villager", "Villager"],
        )
        t.ready("Ana")
        assert t.refresh().current_wave == 2
        assert [d for k, d, _ in t.scheduled if k.endswith(":wave:2")] == [WAVE + EXTRA]
        Game.objects.filter(id=t.refresh().id).update(
            phase_deadline=timezone.now() - timedelta(seconds=1)
        )
        assert t.refresh().phase == Phase.NIGHT
        return t

    def test_the_person_choosing_after_zero_closes_it_at_once(self, t) -> None:
        assert t.choose("Ana").status_code == status.HTTP_200_OK
        assert t.refresh().phase == Phase.DISCUSSION

    def test_the_person_who_never_chooses_is_skipped_at_the_real_end(self, t) -> None:
        t.fire(":wave:2")
        assert t.refresh().phase == Phase.DISCUSSION
        assert [e["action_type"] for e in t.log_of(t.host.pk)] == ["skip"]


class TestTheHarness:
    def test_a_driven_game_stays_without_clocks(self, make_night) -> None:
        """``tools/game_driver.py`` turns every length off and leaves this one out."""
        night = open_window_two(make_night, night_wave_seconds=0)
        assert KEY not in night.game.settings
        assert window_timers(night) == []
        assert night.host_close_window().status_code == status.HTTP_200_OK
        assert night.refresh().phase == Phase.DISCUSSION

    def test_the_fire_timer_hook_closes_it_in_its_extra_time(self, make_night) -> None:
        night = open_window_two(make_night)
        clock_ran_out(night, 1)
        ScheduledTimer.objects.create(
            key=f"{night.game.id}:wave:2",
            token="t",
            due_at=timezone.now() + timedelta(seconds=EXTRA - 1),
            job="night_window",
            params={"game_id": str(night.game.id), "wave": 2, "deferred": False},
        )

        with night.committed():
            fired, _ = fire_timer(night.game, "current")

        assert fired is True
        assert night.refresh().phase == Phase.DISCUSSION


class TestNoOtherStageHasExtraTime:
    @pytest.mark.parametrize("acts", [True, False])
    @pytest.mark.parametrize("dealt", [True, False])
    def test_the_doppelgangers_window_is_exact_in_all_four_cases(
        self, make_night, dealt: bool, acts: bool
    ) -> None:
        """In a hand or in the middle; everyone who can choose done or nobody."""
        first, middle = (
            ("Doppelganger", "Tanner") if dealt else ("Tanner", "Doppelganger")
        )
        night = make_night(
            {"d": first, "s": "Seer", "w": "Werewolf", "v": "Villager"},
            ["Robber", middle, "Hunter"],
            night_doppelganger_window_seconds=10,
            night_wave_seconds=WAVE,
            **{KEY: 60},
        )
        night.start()
        if acts:
            night.rest_choose()

        opened, deadline = night.game.night_window_opened_at, night.game.phase_deadline
        assert night.refresh().current_wave == 1
        assert opened is not None
        assert deadline == opened + timedelta(seconds=10)
        assert night.timer_delays(1) == [10]
        night.fire_timer(1)
        assert night.game.current_wave == 2
        assert night.timer_delays(2) == [WAVE + 60]

    @pytest.mark.usefixtures("clock_held")
    def test_a_lost_timer_of_the_doppelgangers_window_gets_no_extra(
        self, make_night
    ) -> None:
        night = make_night(
            {"d": "Doppelganger", "s": "Seer", "w": "Werewolf", "v": "Villager"},
            night_doppelganger_window_seconds=40,
            **{KEY: 60},
        )
        night.start()
        night.scheduled.clear()
        me(night, "s")
        assert night.timer_delays(1) == [40]

    def test_the_look_the_talk_and_the_vote_end_at_their_clock(
        self, make_night
    ) -> None:
        night = make_night(
            ROLES,
            card_look_seconds=20,
            discussion_seconds=70,
            voting_seconds=50,
            night_wave_seconds=WAVE,
            **{KEY: 60},
        )
        night.begin()
        assert night.timer_delays_for("look") == [20]
        night.start()
        night.fire_timer(2)
        assert night.timer_delays_for("discussion") == [70]
        with night.committed():
            [cb for k, _, cb in night.scheduled if k.endswith(":discussion")][-1]()
        assert night.timer_delays_for("voting") == [50]


class TestALostTimer:
    @pytest.mark.usefixtures("clock_held")
    def test_before_zero_it_is_mended_for_the_real_end(self, make_night) -> None:
        night = open_window_two(make_night)
        deadline = night.game.phase_deadline
        night.scheduled.clear()

        me(night, "seer")

        assert night.timer_delays(2) == [WAVE + EXTRA]
        assert night.refresh().phase_deadline == deadline

    @pytest.mark.usefixtures("clock_held")
    def test_close_to_zero_the_clock_gets_the_reconnect_time_as_before(
        self, make_night
    ) -> None:
        night = open_window_two(make_night)
        clock_ran_out(night, -3)  # 3 s left
        night.scheduled.clear()

        me(night, "seer")

        shown = night.refresh().phase_deadline
        assert shown is not None
        left = (shown - timezone.now()).total_seconds()
        assert ALLOWANCE - 1 < left <= ALLOWANCE
        assert night.timer_delays(2) == [ALLOWANCE + EXTRA]

    @pytest.mark.usefixtures("clock_held")
    @pytest.mark.parametrize(
        ("ago", "extra", "closes_in"),
        [(3, 10, ALLOWANCE), (3, 60, 57), (300, 10, ALLOWANCE), (3, 0, ALLOWANCE)],
    )
    def test_after_zero_the_clock_stays_and_phones_get_time_to_reconnect(
        self, make_night, ago: int, extra: int, closes_in: int
    ) -> None:
        night = open_window_two(make_night, **{KEY: extra})
        everyone_here(night)
        deadline = clock_ran_out(night, ago)
        night.scheduled.clear()

        body = me(night, "seer")

        assert night.refresh().phase_deadline == deadline
        assert datetime.fromisoformat(body["deadline"]) <= timezone.now()
        assert night.timer_delays(2) == [closes_in]

    @pytest.mark.usefixtures("clock_held")
    def test_after_a_restart_past_zero_nobody_is_closed_out_before_reconnecting(
        self, make_night
    ) -> None:
        """Everyone had chosen, and the restart cut every phone off: the window waits
        for a phone to come back, then closes at once."""
        night = open_window_two(make_night, night_min_window_seconds=WAVE)
        for name in WITH_CHOICE:
            night.post(name, "skip")
        everyone_away(night, 1)
        clock_ran_out(night, 2)
        night.scheduled.clear()

        with night.committed():
            recovery.recover_timers()

        assert night.timer_delays(2) == [ALLOWANCE]
        connect(night, "seer")
        connect(night, "wolf")
        connect(night, "robber")
        connect(night, "villager")
        assert night.refresh().phase == Phase.DISCUSSION

    def test_everyone_done_and_here_past_zero_is_due_at_once(self, make_night) -> None:
        night = open_window_two(make_night, night_min_window_seconds=WAVE)
        everyone_here(night)
        for name in WITH_CHOICE:
            night.post(name, "skip")
        clock_ran_out(night, 2)
        night.scheduled.clear()

        me(night, "seer")

        assert night.timer_delays(2) == [0]

    @pytest.mark.uses_timers
    def test_reads_and_beats_after_zero_set_one_timer_and_never_move_the_clock(
        self, db, django_capture_on_commit_callbacks
    ) -> None:
        night = Night(
            ROLES,
            ["Villager", "Tanner", "Hunter"],
            {"roles": {}, "night_wave_seconds": WAVE, "night_min_window_seconds": 0},
            _Recorder(),
            [],
            django_capture_on_commit_callbacks,
            wave=2,
        )
        everyone_here(night)
        deadline = clock_ran_out(night, 3)
        key = f"{night.game.id}:wave:2"
        assert not timers.is_scheduled(key)

        me(night, "seer")
        first = timers._live_token(key)
        for name in ROLES:
            me(night, name)
            _beat(night, "here-wolf")

        assert first is not None
        assert timers._live_token(key) == first
        assert night.refresh().phase_deadline == deadline
        assert night.game.phase == Phase.NIGHT
        timers.cancel_all_for_game(str(night.game.id))

    @pytest.mark.parametrize("phase", [Phase.DISCUSSION, Phase.VOTING])
    def test_the_talk_and_the_vote_keep_a_clock_at_zero_too(
        self, make_night, phase: str
    ) -> None:
        night = make_night(ROLES, phase=phase)
        deadline = clock_ran_out(night, 5)
        night.scheduled.clear()

        me(night, "seer")

        assert night.refresh().phase_deadline == deadline
        (delay,) = night.timer_delays_for(phase)
        assert ALLOWANCE - 1 < delay <= ALLOWANCE


class TestEveryPhoneHasTheTablesNumber:
    @pytest.mark.parametrize(
        ("stored", "played"),
        [({}, 10), ({KEY: 0}, 0), ({KEY: 25}, 25), ({KEY: 61}, 10), ({KEY: "x"}, 10)],
    )
    def test_it_is_the_same_for_every_seat_in_every_stage(
        self, make_night, stored: dict[str, Any], played: int
    ) -> None:
        """Whatever a seat holds, and before and after it has chosen."""
        seats = {"d": "Doppelganger", "s": "Seer", "w": "Werewolf", "v": "Villager"}
        night = make_night(
            seats,
            card_look_seconds=20,
            night_doppelganger_window_seconds=10,
            night_wave_seconds=WAVE,
            discussion_seconds=70,
            voting_seconds=50,
        )
        Game.objects.filter(id=night.game.id).update(
            settings={**night.game.settings, **stored}
        )
        night.refresh()
        stages: list[tuple[str, int]] = []

        def all_told() -> None:
            night.refresh()
            stages.append((night.game.phase, night.game.current_wave))
            assert [me(night, name)[KEY] for name in seats] == [played] * len(seats)

        def clock_ends(stage: str) -> None:
            with night.committed():
                [cb for k, _, cb in night.scheduled if k.endswith(f":{stage}")][-1]()

        night.begin()
        all_told()
        night.start()
        all_told()
        night.fire_timer(1)
        all_told()
        night.post("s", "skip")
        all_told()
        assert night.timer_delays(2)[0] == WAVE + played
        night.fire_timer(2)
        all_told()
        clock_ends("discussion")
        all_told()
        clock_ends("voting")
        all_told()
        assert stages == [
            (Phase.NIGHT, 0),
            (Phase.NIGHT, 1),
            (Phase.NIGHT, 2),
            (Phase.NIGHT, 2),
            (Phase.DISCUSSION, stages[4][1]),
            (Phase.VOTING, stages[5][1]),
            (Phase.RESULTS, stages[6][1]),
        ]


@pytest.mark.django_db
def test_what_the_host_sets_is_kept_told_to_the_table_and_dealt() -> None:
    client, lobby = _table({"deck": "custom", "roles": WHOLE})
    path = f"/api/lobbies/{lobby.code}/"

    told = client.patch(path, {"settings": {KEY: 25}}, format="json")
    assert told.status_code == 200
    assert told.data["settings"][KEY] == 25
    assert client.get(path).data["lengths"][KEY] == 25

    dealt = client.post(f"/api/onuw/lobbies/{lobby.code}/start/", {}, format="json")
    assert dealt.status_code == 201, dealt.data
    assert client.get(f"/api/onuw/games/{dealt.data['game_id']}/me/").data[KEY] == 25


class TestPhonesAreToldNothing:
    def test_nothing_is_sent_and_no_body_changes_when_the_clock_runs_out(
        self, make_night
    ) -> None:
        night = open_window_two(make_night)
        everyone_here(night)
        night.post("wolf", "skip")
        before = {name: me(night, name) for name in ROLES}
        said = len(night.recorder.events)

        deadline = clock_ran_out(night, 4)
        after = {name: me(night, name) for name in ROLES}

        moving = {"deadline", "stage_started_at", "server_time", "rev"}
        for name in ROLES:
            assert set(after[name]) == set(before[name])
            same = set(after[name]) - moving
            assert {k: after[name][k] for k in same} == {
                k: before[name][k] for k in same
            }
        assert len({after[name]["deadline"] for name in ROLES}) == 1
        assert datetime.fromisoformat(after["seer"]["deadline"]) == pytest.approx(
            deadline, abs=timedelta(milliseconds=1)
        )
        assert len(night.recorder.events) == said

    @pytest.mark.parametrize("missing", WITH_CHOICE)
    def test_the_open_window_looks_the_same_whoever_is_missing(
        self, make_night, missing: str
    ) -> None:
        """The sleeper's whole body and every event of the extra time, whoever's
        choice is missing: only that the window is open can be seen."""
        night = open_window_two(make_night)
        everyone_here(night)
        clock_ran_out(night, 4)
        said = len(night.recorder.events)
        for name in WITH_CHOICE:
            if name != missing:
                night.post(name, "skip")

        body = me(night, "villager")

        assert night.game.phase == Phase.NIGHT
        assert night.recorder.events[said:] == []
        assert body["phase"] == "night"
        assert body["night_results"] == []
        assert [k for k in body if "extra" in k or "waiting" in k] == [KEY]
        assert body[KEY] == EXTRA
        assert beat.token(night.game.id) == {
            "phase": "night",
            "window": 2,
            "moved_on": False,
        }


@pytest.mark.django_db(transaction=True)
class TestClosersAtTheSameMoment:
    @pytest.mark.parametrize("ago", [0, EXTRA])
    def test_the_last_choice_and_the_timer_end_it_once(
        self, make_night, ago: int
    ) -> None:
        night = open_window_two(make_night)
        everyone_here(night)
        for name in ("wolf", "robber"):
            night.post(name, "skip")
        clock_ran_out(night, ago)
        token = stage_token(night.game)
        callback = window_timers(night)[-1][1]
        barrier = threading.Barrier(3)
        out: list[tuple[int, str | None]] = []

        def last_choice() -> None:
            try:
                client = APIClient()
                client.force_authenticate(user=night.users["seer"])
                barrier.wait(timeout=10)
                reply = client.post(
                    reverse(
                        "onuw:night-action", kwargs={"game_id": str(night.game.id)}
                    ),
                    {"action_type": "choose", "picks": [], "chosen": 0, "stage": token},
                    format="json",
                )
                out.append((reply.status_code, reply.data.get("code")))
            finally:
                connections.close_all()

        def closes() -> None:
            try:
                barrier.wait(timeout=10)
                callback()
            finally:
                connections.close_all()

        threads = [threading.Thread(target=t) for t in (last_choice, closes, closes)]
        for thread in threads:
            thread.start()
        for thread in threads:
            thread.join(timeout=30)

        assert out in ([(200, None)], [(409, "wrong_stage")])
        assert night.refresh().phase == Phase.DISCUSSION
        assert len(night.broadcasts("phase.change")) == 1
        assert len(night.timer_delays_for("discussion")) == 1


@pytest.mark.usefixtures("clock_held")
def test_a_missing_key_in_a_running_game_reads_as_the_default(make_night) -> None:
    night = open_window_two(make_night)
    assert KEY not in night.game.settings
    night.scheduled.clear()
    with patch("apps.core.timers.is_scheduled", return_value=False):
        me(night, "villager")
    assert night.timer_delays(2) == [WAVE + 10]
