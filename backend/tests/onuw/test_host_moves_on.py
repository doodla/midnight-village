"""The table's switch "the host moves the game on" (``host_moves_on``).

On, the clock is still shown and reaching zero ends nothing: a stage ends when
everybody present is done, or when the host moves on, and the Doppelganger's window
only when the host does. Off, every stage ends as it always did. Each stage is played
both ways. Several players, seeded deals; "zero has passed" is the stored clock moved
into the past.
"""

from __future__ import annotations

from collections.abc import Callable
from datetime import datetime, timedelta
from typing import Any

from django.urls import reverse
from django.utils import timezone

import pytest
from rest_framework.test import APIClient

from apps.core import host, timers
from apps.core.models import Lobby, LobbyMember, ScheduledTimer
from apps.onuw import recovery
from apps.onuw.engine.validation import host_moves_on, running_lengths
from apps.onuw.models import Game, Phase, PlayerRole, SocketPresence
from apps.onuw.protocol import stage_name
from tests.onuw.picking import code, pick
from tests.onuw.stages import staged
from tests.onuw.test_asks_hold import PACK, answered_but, asked_night, says
from tests.onuw.test_beat_repair import _beat, _socket
from tests.onuw.test_card_counts import WHOLE, _table
from tests.onuw.test_host_handover import (
    acting,
    fire_handover,
    game_socket,
    game_socket_closes,
    handover_timers,
    post_as,
)
from tests.onuw.test_night_extra_time import everyone_away
from tests.onuw.test_night_windows import Night
from tests.onuw.test_pick_counts import everything, undone
from tests.onuw.test_pick_races import confirm_body, phone, together
from tests.onuw.test_practice_players import (
    LENGTHS,
    PracticeTable,
    _deck,
)
from tests.onuw.test_presence import connect, drop, fire_grace, vote
from tests.onuw.test_resend import player, send, snapshot

pytestmark = pytest.mark.integration

KEY = "host_moves_on"
EXTRA_KEY = "night_extra_seconds"
EXTRA = 10
# The host is the first. Everyone in it who can choose has something to choose.
ROLES = {
    "wolf": "Werewolf",
    "dop": "Doppelganger",
    "seer": "Seer",
    "robber": "Robber",
    "villager": "Villager",
}
LENGTH_OF = {
    "card_look_seconds": 20,
    "night_doppelganger_window_seconds": 15,
    "night_wave_seconds": 30,
    "discussion_seconds": 60,
    "voting_seconds": 40,
}
# Each stage: the end of its timer's key, the job that ends it and its params.
JOBS: dict[str, tuple[str, str, dict[str, Any]]] = {
    "look": ("look", "card_look", {}),
    "w1": ("wave:1", "night_window", {"wave": 1, "deferred": False}),
    "w2": ("wave:2", "night_window", {"wave": 2, "deferred": False}),
    "talk": ("discussion", "discussion_deadline", {}),
    "vote": ("voting", "voting_deadline", {}),
}
STAGES = tuple(JOBS)
AFTER = {"look": "w1", "w1": "w2", "w2": "talk", "talk": "vote", "vote": None}
CLOSES = {
    Phase.NIGHT: "onuw:wave-advance",
    Phase.DISCUSSION: "onuw:end-discussion",
    Phase.VOTING: "onuw:reveal-votes",
}

each_stage = pytest.mark.parametrize("stage", STAGES)
on_and_off = pytest.mark.parametrize("on", [True, False], ids=["on", "off"])


def stage_of(night: Night) -> str | None:
    return stage_name(night.refresh())


def host_moves(night: Night, who: str = "wolf") -> Any:
    """``who`` sends the host's request for the stage that is open."""
    url = CLOSES[Phase(night.refresh().phase)]
    return post_as(night, who, reverse(url, kwargs={"game_id": str(night.game.id)}))


def at(make_night: Any, stage: str, on: bool, **settings: Any) -> Night:
    """The table in ``stage``, every phone on its socket, moved there by the host."""
    night = make_night(ROLES, **{**LENGTH_OF, KEY: on, **settings})
    for name in ROLES:
        _socket(night.game, night.users[name], f"here-{name}")
    night.begin()
    while stage_of(night) != stage:
        assert host_moves(night).status_code == 200
    return night


def zero(night: Night, seconds_ago: float = EXTRA + 1) -> datetime:
    """The shown clock of the open stage reached zero ``seconds_ago``: past the extra
    night time too, unless said."""
    game = night.refresh()
    assert game.phase_deadline is not None
    assert game.night_window_opened_at is not None
    length = game.phase_deadline - game.night_window_opened_at
    shown = timezone.now() - timedelta(seconds=seconds_ago)
    Game.objects.filter(id=game.id).update(
        phase_deadline=shown, night_window_opened_at=shown - length
    )
    night.refresh()
    return shown


def stage_timers(night: Night) -> list[tuple[str, float]]:
    """Every timer ever set that would end a stage."""
    ends = {f"{night.game.id}:{key}" for key, _, _ in JOBS.values()}
    return [(key, delay) for key, delay, _ in night.scheduled if key in ends]


def runs_for(delays: list[float], seconds: int) -> bool:
    """One timer was set, for ``seconds`` less the moment the test itself took."""
    return len(delays) == 1 and seconds - 4 < delays[0] <= seconds


def fires(night: Night, stage: str, **params: Any) -> None:
    """The timer job of ``stage`` runs, as any build may have set it."""
    _, job, given = JOBS[stage]
    with night.committed():
        timers.run_job_quietly(job, {"game_id": str(night.game.id), **given, **params})
    night.refresh()


def reads(night: Night, times: int = 3) -> None:
    """The clock is read again and again: every phone's ``/me/``, the oldest socket's
    beat, a server that starts."""
    for _ in range(times):
        for name in night.users:
            with night.committed():
                night.me(name)
        oldest = SocketPresence.objects.filter(game=night.game).order_by("id").first()
        if oldest is not None:
            _beat(night, oldest.channel_name)
        with night.committed():
            recovery.recover_timers()


def ready(night: Night, who: str) -> Any:
    return send(night, who, "onuw:ready", staged(night, {"ready": True}))


def everyone_done(night: Night, stage: str) -> None:
    if stage in ("w1", "w2"):
        night.rest_choose()
        return
    names = list(ROLES)
    for i, name in enumerate(names):
        if stage == "vote":
            told = vote(night, name, names[i - 1])
        else:
            told = ready(night, name)
        assert told.status_code == 200


MOVING = {
    "deadline",
    "stage_started_at",
    "server_time",
    "server_now",
    "at",
    KEY,
    EXTRA_KEY,
}


def timeless(value: Any) -> Any:
    """``value`` without the times, the switch and the extra time it answers."""
    if isinstance(value, dict):
        return {k: timeless(v) for k, v in value.items() if k not in MOVING}
    if isinstance(value, list | tuple):
        return [timeless(v) for v in value]
    return value


@pytest.mark.django_db
class TestTheSetting:
    def test_from_the_hosts_tap_to_every_phone(self) -> None:
        client, lobby = _table({"deck": "custom", "roles": WHOLE})
        path = f"/api/lobbies/{lobby.code}/"
        assert KEY not in client.get(path).data["settings"]

        told = client.patch(path, {"settings": {KEY: True}}, format="json")
        assert told.status_code == 200
        assert told.data["settings"][KEY] is True
        assert client.get(path).data["settings"][KEY] is True

        url = f"/api/onuw/lobbies/{lobby.code}/start/"
        dealt = client.post(url, {}, format="json")
        assert dealt.status_code == 201, dealt.data
        game = Game.objects.get(id=dealt.data["game_id"])
        assert game.settings[KEY] is True
        assert client.get(f"/api/onuw/games/{game.id}/me/").data[KEY] is True

    @pytest.mark.parametrize("value", [True, False])
    def test_a_table_can_be_made_with_it(self, value: bool) -> None:
        client, _ = _table({})
        body = {"game_type": "onuw", "settings": {KEY: value}}
        made = client.post("/api/lobbies/", body, format="json")
        assert made.status_code == 201
        assert made.data["settings"][KEY] is value

    @pytest.mark.parametrize("value", [1, 0, "true", None, [], {}])
    def test_only_true_and_false_are_taken(self, value: Any) -> None:
        client, lobby = _table({KEY: True})
        told = client.patch(
            f"/api/lobbies/{lobby.code}/", {"settings": {KEY: value}}, format="json"
        )
        assert told.status_code == 400
        lobby.refresh_from_db()
        assert lobby.settings[KEY] is True

    @pytest.mark.parametrize("stored", [{}, None, {KEY: 1}, {KEY: "yes"}, {KEY: None}])
    def test_absent_or_spoiled_it_is_off(self, stored: Any) -> None:
        assert host_moves_on(stored) is False

    @pytest.mark.parametrize("spoiled", ["yes", 1, None])
    def test_a_table_that_stored_it_spoiled_is_dealt_with_it_off(
        self, spoiled: Any
    ) -> None:
        client, lobby = _table({"deck": "custom", "roles": WHOLE, KEY: spoiled})
        assert client.get(f"/api/lobbies/{lobby.code}/").data["deal"]["ok"] is True

        url = f"/api/onuw/lobbies/{lobby.code}/start/"
        dealt = client.post(url, {}, format="json")

        assert dealt.status_code == 201, dealt.data
        game = Game.objects.get(id=dealt.data["game_id"])
        assert KEY not in game.settings
        assert client.get(f"/api/onuw/games/{game.id}/me/").data[KEY] is False

    @pytest.mark.parametrize("settings", [{KEY: True}, {KEY: False}, {}])
    def test_every_phone_reads_it_in_every_stage(
        self, make_night, settings: dict[str, bool]
    ) -> None:
        night = make_night(ROLES, **LENGTH_OF, **settings)
        night.begin()
        for stage in (*STAGES, None):
            assert stage_of(night) == stage
            said = [night.me(name)[KEY] for name in ROLES]
            assert said == [settings.get(KEY, False)] * len(ROLES)
            if stage is not None:
                host_moves(night)


@pytest.mark.django_db
class TestTheLengthsItChanges:
    def test_no_extra_night_time_is_told_or_given_and_the_hosts_stays(
        self, make_night
    ) -> None:
        night = at(make_night, "w2", True, **{EXTRA_KEY: 25})
        assert {night.me(name)[EXTRA_KEY] for name in ROLES} == {0}
        assert night.game.settings[EXTRA_KEY] == 25

    def test_off_the_extra_time_is_told_and_given(self, make_night) -> None:
        night = at(make_night, "w2", False, **{EXTRA_KEY: 25})
        assert {night.me(name)[EXTRA_KEY] for name in ROLES} == {25}
        assert night.timer_delays(2)[0] == 30 + 25

    def test_the_table_is_shown_what_will_run_and_keeps_what_it_set(self) -> None:
        stored = {
            EXTRA_KEY: 25,
            "disconnect_grace_seconds": 0,
            "host_handover_seconds": 0,
        }
        client, lobby = _table({**stored, "deck": "custom", "roles": WHOLE})
        path = f"/api/lobbies/{lobby.code}/"
        before = client.get(path).data["lengths"]
        assert {key: before[key] for key in stored} == stored

        client.patch(path, {"settings": {KEY: True}}, format="json")
        on = client.get(path).data
        assert {key: on["lengths"][key] for key in stored} == {
            EXTRA_KEY: 0,
            "disconnect_grace_seconds": 25,
            "host_handover_seconds": 60,
        }
        assert {key: on["settings"][key] for key in stored} == stored

        client.patch(path, {"settings": {KEY: False}}, format="json")
        assert client.get(path).data["lengths"] == before

    @on_and_off
    def test_every_other_length_runs_as_it_is_set(self, on: bool) -> None:
        lengths = {
            **LENGTH_OF,
            "night_min_window_seconds": 9,
            "disconnect_grace_seconds": 33,
        }
        ran = running_lengths({**lengths, KEY: on})
        assert {key: ran[key] for key in lengths} == lengths


class TestZero:
    @each_stage
    def test_on_nothing_ends_or_changes_however_often_the_clock_is_read(
        self, make_night, stage: str
    ) -> None:
        night = at(make_night, stage, True)
        shown = zero(night)
        before = snapshot(night)[:-1]
        views = {name: timeless(night.me(name)) for name in ROLES}
        said = len(night.recorder.events)

        reads(night)
        fires(night, stage)
        reads(night)

        assert stage_of(night) == stage
        assert snapshot(night)[:-1] == before
        assert night.game.phase_deadline == shown
        assert {name: timeless(night.me(name)) for name in ROLES} == views
        assert len(night.recorder.events) == said
        # Only what watches the open sockets themselves.
        assert {key.split(":")[0] for key, _, _ in night.scheduled} == {"presence"}

    @each_stage
    def test_off_the_same_moment_ends_it_and_a_read_puts_the_timer_back(
        self, make_night, stage: str
    ) -> None:
        night = at(make_night, stage, False)
        set_before = len(stage_timers(night))
        assert set_before
        zero(night)
        with night.committed():
            night.me("seer")
        assert len(stage_timers(night)) > set_before

        fires(night, stage)

        assert stage_of(night) == AFTER[stage]

    @each_stage
    def test_a_clock_about_to_run_out_is_given_no_new_time(
        self, make_night, stage: str
    ) -> None:
        night = at(make_night, stage, True)
        shown = zero(night, -3)
        reads(night, 1)
        assert night.refresh().phase_deadline == shown

    @each_stage
    def test_a_window_that_opens_shows_the_same_clock_either_way(
        self, make_night, stage: str
    ) -> None:
        night = make_night(ROLES, **LENGTH_OF, **{KEY: True})

        def length() -> timedelta:
            Game.objects.filter(id=night.game.id).update(settings=night.game.settings)
            night.begin()
            while stage_of(night) != stage:
                host_moves(night)
            game = night.refresh()
            assert game.phase_deadline is not None
            assert game.night_window_opened_at is not None
            return game.phase_deadline - game.night_window_opened_at

        on = undone(night, length)
        night.game.settings = {**night.game.settings, KEY: False}
        assert undone(night, length) == on

    def test_no_timer_is_set_from_the_deal_to_the_results(self, make_night) -> None:
        night = at(make_night, "vote", True)
        host_moves(night)
        assert night.refresh().phase == Phase.RESULTS
        assert stage_timers(night) == []


class TestTapsAfterZero:
    @on_and_off
    @pytest.mark.parametrize("stage", ["look", "talk"])
    def test_a_ready_counts(self, make_night, stage: str, on: bool) -> None:
        night = at(make_night, stage, on)
        zero(night, 1)
        assert ready(night, "seer").status_code == 200
        progress = night.me("robber")["progress"]
        assert (progress["done"], progress["needed"]) == (1, len(ROLES))

    @on_and_off
    def test_a_choose_and_a_tapped_card_count(self, make_night, on: bool) -> None:
        night = at(make_night, "w2", on)
        zero(night, 1)
        assert night.choose("seer", [player(night, "wolf")]).status_code == 200
        assert pick(night, "robber", [player(night, "wolf")]).status_code == 200
        assert stage_of(night) == "w2"

        host_moves(night)

        assert night.results("seer")[0]["revealed_info"]["role"] == "Werewolf"
        assert night.role_of("robber").current_role == "Werewolf"

    @on_and_off
    def test_the_doppelgangers_look_counts(self, make_night, on: bool) -> None:
        night = at(make_night, "w1", on)
        zero(night, 1)
        assert night.choose("dop", [player(night, "villager")]).status_code == 200
        host_moves(night)
        copied = night.role_of("dop").night_action_data["copied_role"]
        assert copied == "Villager"

    @on_and_off
    def test_a_vote_counts(self, make_night, on: bool) -> None:
        night = at(make_night, "vote", on)
        zero(night, 1)
        assert vote(night, "seer", "wolf").status_code == 200
        assert night.role_of("seer").vote_target_id == night.users["wolf"].id


class TestEverybodyDone:
    @on_and_off
    @pytest.mark.parametrize("past", [True, False], ids=["after zero", "before"])
    @pytest.mark.parametrize("stage", ["look", "w2", "talk", "vote"])
    def test_it_moves_on_at_once(
        self, make_night, stage: str, past: bool, on: bool
    ) -> None:
        night = at(make_night, stage, on)
        if past:
            zero(night, 1)
        everyone_done(night, stage)
        assert stage_of(night) == AFTER[stage]

    @on_and_off
    def test_the_minimum_length_is_unchanged(self, make_night, on: bool) -> None:
        night = at(make_night, "w2", on, night_min_window_seconds=8)
        night.scheduled.clear()
        everyone_done(night, "w2")
        assert stage_of(night) == "w2"
        assert runs_for([delay for _, delay in stage_timers(night)], 8)

        fires(night, "w2", deferred=True)

        assert stage_of(night) == "talk"


class TestTheHostsClose:
    def test_a_whole_game_ends_each_stage_as_zero_does(self, make_night) -> None:
        """One deal, played twice: the clock ends each stage, then the host does.
        The cards, the log, the results, every phone's view and every event agree."""
        night = make_night(ROLES, **LENGTH_OF, **{EXTRA_KEY: 0})
        for name in ROLES:
            _socket(night.game, night.users[name], f"here-{name}")

        def plays(on: bool) -> list[Any]:
            Game.objects.filter(id=night.game.id).update(
                settings={**night.game.settings, KEY: on}
            )
            night.refresh()
            from_here = len(night.recorder.events)
            seen = []
            night.begin()
            for stage in STAGES:
                assert stage_of(night) == stage
                if stage in ("look", "talk"):
                    ready(night, "seer")
                elif stage == "w1":
                    pick(night, "dop", [player(night, "robber")])
                elif stage == "w2":
                    night.choose("seer", [player(night, "wolf")])
                    pick(night, "robber", [player(night, "villager")])
                else:
                    vote(night, "seer", "wolf")
                zero(night)
                if on:
                    assert host_moves(night).status_code == 200
                else:
                    fires(night, stage)
                seen.append(timeless(everything(night)))
            seen.append(timeless(night.refresh().results))
            return [seen, timeless(night.recorder.events[from_here:])]

        by_zero = undone(night, lambda: plays(False))
        by_host = undone(night, lambda: plays(True))

        assert by_zero[0][-1], "the game has results"
        assert by_host == by_zero

    @on_and_off
    @each_stage
    def test_before_zero_the_host_may_move_on_as_today(
        self, make_night, stage: str, on: bool
    ) -> None:
        night = at(make_night, stage, on)
        assert host_moves(night).status_code == 200
        assert stage_of(night) == AFTER[stage]

    @each_stage
    def test_nobody_else_may(self, make_night, stage: str) -> None:
        night = at(make_night, stage, True)
        zero(night)
        assert host_moves(night, "seer").status_code == 403
        assert stage_of(night) == stage


def dealt(night: Night) -> None:
    """Nobody has chosen; her card is in a hand."""


def in_the_middle(night: Night) -> None:
    game = night.refresh()
    PlayerRole.objects.filter(game=game, user=night.users["dop"]).update(
        original_role="Tanner", current_role="Tanner"
    )
    Game.objects.filter(id=game.id).update(
        center_cards=["Doppelganger", *game.center_cards[1:]]
    )
    night.refresh()


def done(night: Night) -> None:
    night.choose("dop", [player(night, "robber")])
    night.choose("dop", [player(night, "villager")])
    assert not night.turn_open("dop")


def gone(night: Night) -> None:
    drop(night, "dop", seconds_ago=100)
    fire_grace(night, "dop")


class TestTheDoppelgangersWindow:
    """It waits for the host whatever became of her: its end tells nothing."""

    CASES: dict[str, tuple[Callable[[Night], None], ...]] = {
        "dealt": (dealt,),
        "in the middle": (in_the_middle,),
        "done": (done,),
    }
    AWAY: dict[str, tuple[Callable[[Night], None], ...]] = {
        "gone": (gone,),
        "done and gone": (done, gone),
        "in the middle, that phone gone": (in_the_middle, gone),
    }

    def seen(self, night: Night, steps: tuple[Callable[[Night], None], ...]) -> Any:
        """What the table and the host are told from the opening to the host's close,
        and every timer that was set, when ``steps`` happened in the window."""

        def plays() -> Any:
            for step in steps:
                if step is in_the_middle:
                    step(night)
            from_here = len(night.recorder.events)
            timers_here = len(stage_timers(night))
            night.start()
            for step in steps:
                if step is not in_the_middle:
                    step(night)
            zero(night)
            reads(night, 2)
            fires(night, "w1")
            fires(night, "w1", deferred=True)
            reads(night, 1)
            assert stage_of(night) == "w1", steps
            assert len(stage_timers(night)) == timers_here, steps
            waiting = timeless([night.me("wolf"), night.me("villager")])
            told = host_moves(night)
            assert told.status_code == 200
            assert stage_of(night) == "w2"
            own = f"game_{night.game.id}_player_"
            events = [e for e in night.recorder.events[from_here:] if own not in e[0]]
            return timeless([waiting, told.data, events])

        return undone(night, plays)

    @pytest.mark.parametrize("cases", [CASES, AWAY], ids=["her phone here", "away"])
    def test_it_waits_for_the_host_and_looks_the_same_in_every_case(
        self, make_night, cases
    ) -> None:
        night = make_night(ROLES, **LENGTH_OF, **{KEY: True})
        for name in ROLES:
            _socket(night.game, night.users[name], f"here-{name}")
        views = {name: self.seen(night, steps) for name, steps in cases.items()}
        first, *others = views
        assert views[first][2], "the table was told something"
        for name in others:
            assert views[name] == views[first], name

    def test_it_waits_when_its_fixed_length_is_switched_off(self, make_night) -> None:
        night = at(make_night, "w1", True, night_doppelganger_window_seconds=0)
        done(night)
        reads(night, 1)
        assert stage_of(night) == "w1"
        assert stage_timers(night) == []

    def test_off_it_ends_at_its_length_and_not_before(self, make_night) -> None:
        night = at(make_night, "w1", False)
        done(night)
        assert stage_of(night) == "w1"
        assert night.timer_delays(1) == [15]
        zero(night, 0)
        fires(night, "w1")
        assert stage_of(night) == "w2"


class TestPhonesThatAreAway:
    @on_and_off
    @pytest.mark.parametrize("stage", ["w2", "vote"])
    def test_a_phone_that_drops_and_returns_after_zero_is_waited_for(
        self, make_night, stage: str, on: bool
    ) -> None:
        night = at(make_night, stage, on)
        zero(night, 1)
        drop(night, "seer", seconds_ago=3)
        for name in ROLES:
            if name == "seer":
                continue
            if stage == "vote":
                vote(night, name, "seer" if name == "wolf" else "wolf")
            elif night.turn_open(name):
                night.choose(name)
        reads(night, 1)
        assert stage_of(night) == stage
        assert bool(stage_timers(night)) is not on

        connect(night, "seer")
        assert stage_of(night) == stage
        if stage == "vote":
            vote(night, "seer", "wolf")
        else:
            night.choose("seer")
        assert stage_of(night) == AFTER[stage]

    @pytest.mark.parametrize("away", [2, 30], ids=["a blip", "past the default"])
    @pytest.mark.parametrize("stage", ["look", "w2", "talk", "vote"])
    def test_a_grace_period_stored_as_0_is_the_default_one(
        self, make_night, stage: str, away: int
    ) -> None:
        """A phone away for a moment keeps its choice, a dead one is let go."""
        night = at(make_night, stage, True, disconnect_grace_seconds=0)
        zero(night, 1)
        drop(night, "seer", seconds_ago=away)
        for name in ROLES:
            if name == "seer" or stage_of(night) != stage:
                continue
            if stage == "w2":
                if night.turn_open(name):
                    night.choose(name)
            elif stage == "vote":
                vote(night, name, "robber" if name == "wolf" else "wolf")
            else:
                ready(night, name)
        assert stage_of(night) == (stage if away == 2 else AFTER[stage])
        assert night.game.settings["disconnect_grace_seconds"] == 0

    @on_and_off
    @pytest.mark.parametrize(
        ("stored", "away", "shown_on", "shown_off"),
        [(0, 10, True, False), (0, 40, False, False), (5, 10, False, False)],
    )
    def test_the_table_shows_a_phone_as_here_for_the_grace_period_it_plays(
        self, db, stored: int, away: int, shown_on: bool, shown_off: bool, on: bool
    ) -> None:
        client, lobby = _table({"disconnect_grace_seconds": stored, KEY: on})
        gone = LobbyMember.objects.get(lobby=lobby, user__username="cc_b")
        gone.disconnected_at = timezone.now() - timedelta(seconds=away)
        gone.save()
        players = client.get(f"/api/lobbies/{lobby.code}/").data["players"]
        [shown] = [p["connected"] for p in players if p["user"]["id"] == gone.user_id]
        assert shown is (shown_on if on else shown_off)

    def test_off_a_grace_period_of_0_waits_for_the_dead_phone(self, make_night) -> None:
        night = at(make_night, "w2", False, disconnect_grace_seconds=0)
        drop(night, "seer", seconds_ago=100)
        for name in ("wolf", "robber", "dop"):
            if night.turn_open(name):
                night.choose(name)
        assert stage_of(night) == "w2"

    def test_an_early_close_that_no_longer_holds_leaves_no_timer(
        self, make_night
    ) -> None:
        """Set while a gone Seer was not waited for; she is back when it fires, after
        zero: the window stays open for her, with nothing to end it but her or the
        host."""
        night = at(make_night, "w2", True, night_min_window_seconds=30)
        drop(night, "seer", seconds_ago=100)
        for name in ("wolf", "robber", "dop"):
            if night.turn_open(name):
                night.choose(name)
        fire_grace(night, "seer")
        assert len(stage_timers(night)) >= 1
        connect(night, "seer")
        zero(night, 1)
        night.scheduled.clear()

        fires(night, "w2", deferred=True)

        assert stage_of(night) == "w2"
        assert stage_timers(night) == []
        night.choose("seer")
        assert stage_of(night) == "talk"

    @pytest.mark.parametrize("since_zero", [1, -5], ids=["after zero", "before"])
    def test_everyone_away_sets_no_timer_and_a_return_closes(
        self, make_night, since_zero: int
    ) -> None:
        """Every choice is made, the minimum length is over and every phone dropped a
        moment ago: nobody is there to be told, so it waits, and no read makes a timer
        that would do nothing."""
        night = at(make_night, "w2", True, night_min_window_seconds=20)
        everyone_done(night, "w2")
        zero(night, since_zero)
        everyone_away(night, 3)
        night.scheduled.clear()

        for _ in range(3):
            recovery.ensure_timers(night.refresh())
        fires(night, "w2", deferred=True)
        assert stage_of(night) == "w2"
        assert stage_timers(night) == []

        connect(night, "villager")
        assert stage_of(night) == "talk"

    @each_stage
    def test_the_host_leaves_after_zero_and_the_next_one_moves_on(
        self, make_night, stage: str
    ) -> None:
        """Both periods stored as 0, which alone would leave the table waiting."""
        off = {"disconnect_grace_seconds": 0, "host_handover_seconds": 0}
        night = at(make_night, stage, True, **off)
        Lobby.objects.filter(pk=night.game.lobby_id).update(
            settings={"roles": {}, KEY: True, **off}
        )
        for name in ROLES:
            game_socket(night, name)
        SocketPresence.objects.filter(channel_name__startswith="here-").delete()
        zero(night)

        game_socket_closes(night, "wolf", seconds_ago=70)
        assert runs_for([delay for delay, _ in handover_timers(night)], 60)
        fire_handover(night)

        assert acting(night) == night.users["dop"].id
        assert stage_of(night) == stage
        assert host_moves(night, "dop").status_code == 200
        assert stage_of(night) == AFTER[stage]
        lobby = Lobby.objects.get(pk=night.game.lobby_id)
        assert lobby.settings["host_handover_seconds"] == 0

    @on_and_off
    @pytest.mark.parametrize(("stored", "used"), [(0, 60), (1, 1), (90, 90)])
    def test_a_handover_period_of_0_is_the_default_one_only_while_on(
        self, db, stored: int, used: int, on: bool
    ) -> None:
        _, lobby = _table({"host_handover_seconds": stored, KEY: on})
        assert host.handover_seconds(lobby) == (used if on else stored)


class TestWhosWithYou:
    def asked(self, make_night: Any, on: bool) -> Night:
        """Everyone who chooses has chosen; the wolf is still at the question."""
        night = asked_night(make_night, PACK, host_moves_on=on)
        answered_but(night, "wolf")
        night.scheduled.clear()
        night.choose("seer")
        assert stage_of(night) == "w2"
        return night

    def test_on_it_holds_the_window_past_zero_until_the_answer(
        self, make_night
    ) -> None:
        night = self.asked(make_night, True)
        assert stage_timers(night) == []
        zero(night)
        reads(night)
        fires(night, "w2")
        fires(night, "w2", deferred=True)
        assert stage_of(night) == "w2"
        assert stage_timers(night) == []

        assert says(night, "wolf", False).status_code == 200

        assert stage_of(night) == "talk"

    def test_on_a_phone_gone_past_its_grace_lets_it_go(self, make_night) -> None:
        night = self.asked(make_night, True)
        connect(night, "seer")
        zero(night)
        drop(night, "wolf", seconds_ago=30)
        fire_grace(night, "wolf")
        assert stage_of(night) == "talk"

    def test_on_the_host_ends_it(self, make_night) -> None:
        night = self.asked(make_night, True)
        zero(night)
        assert host_moves(night).status_code == 200
        assert stage_of(night) == "talk"

    def test_off_it_holds_only_to_the_visible_zero(self, make_night) -> None:
        night = self.asked(make_night, False)
        assert runs_for([delay for _, delay in stage_timers(night)], 30)
        zero(night, 0)
        fires(night, "w2", deferred=True)
        assert stage_of(night) == "talk"


class TestTimersOfAnotherBuild:
    @each_stage
    @on_and_off
    def test_a_stored_timer_is_spent_and_ends_only_what_a_clock_ends(
        self, make_night, stage: str, on: bool
    ) -> None:
        """An older build set it without asking about the switch."""
        night = at(make_night, stage, on)
        zero(night)
        end, job, params = JOBS[stage]
        key = f"{night.game.id}:{end}"
        ScheduledTimer.objects.create(
            key=key,
            token="old",
            due_at=timezone.now() - timedelta(seconds=1),
            job=job,
            params={"game_id": str(night.game.id), **params},
        )

        with night.committed():
            timers.fire(key, "old")

        assert not ScheduledTimer.objects.filter(key=key).exists()
        assert stage_of(night) == (stage if on else AFTER[stage])

    def test_an_early_close_set_at_the_visible_zero_still_waits(
        self, make_night
    ) -> None:
        """An older build holds an open question only to zero, and sets that close."""
        night = asked_night(make_night, PACK, host_moves_on=True)
        answered_but(night, "wolf")
        night.choose("seer")
        night.scheduled.clear()
        zero(night, 0)
        fires(night, "w2", deferred=True)
        assert stage_of(night) == "w2"
        assert stage_timers(night) == []

    @on_and_off
    def test_a_job_with_the_fewest_params_does_not_fail(
        self, make_night, on: bool
    ) -> None:
        night = at(make_night, "w2", on)
        zero(night)
        with night.committed():
            timers.run_job("night_window", {"game_id": str(night.game.id), "wave": 2})
        assert stage_of(night) == ("w2" if on else "talk")


class TestAPracticeTable:
    def test_the_person_ends_every_stage_after_zero(
        self, db, django_capture_on_commit_callbacks
    ) -> None:
        t = PracticeTable(
            django_capture_on_commit_callbacks,
            ["Ana"],
            {
                **LENGTHS,
                "night_wave_seconds": 30,
                "discussion_seconds": 60,
                "voting_seconds": 40,
                KEY: True,
                **_deck(Seer=1, Robber=1, Werewolf=1, Villager=3),
            },
        )
        t.practice(count=2)
        ana, robber, wolf = [t.host.pk, *t.practice_ids()]
        t.deal(
            {ana: "Seer", robber: "Robber", wolf: "Werewolf"},
            ["Villager", "Villager", "Villager"],
        )

        def past_zero() -> None:
            Game.objects.filter(id=t.refresh().id).update(
                phase_deadline=timezone.now() - timedelta(seconds=20)
            )
            before = t.snapshot()
            for _ in range(3):
                assert t.me("Ana")[KEY] is True
            assert t.snapshot() == before

        past_zero()
        t.ready("Ana")
        assert stage_name(t.refresh()) == "w2"
        past_zero()
        t.choose("Ana")
        assert stage_name(t.refresh()) == "talk"
        past_zero()
        t.ready("Ana")
        assert stage_name(t.refresh()) == "vote"
        past_zero()
        t.vote("Ana", wolf)
        assert t.refresh().phase == Phase.RESULTS
        ends = tuple(f":{end}" for end, _, _ in JOBS.values())
        assert [key for key, _, _ in t.scheduled if key.endswith(ends)] == []


@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize("_round", range(6))
def test_the_hosts_close_beside_the_last_choice(make_night, _round) -> None:
    """One of them closes the window, the other is taken before it or told the stage
    is over; the table hears of one close."""
    night = at(make_night, "w2", True)
    for name in ("wolf", "robber", "dop"):
        if night.turn_open(name):
            night.choose(name)
    zero(night)
    last = confirm_body(night, "seer", [player(night, "wolf")])
    token = staged(night, {})

    def closes() -> tuple[int, str | None]:
        client = APIClient()
        client.force_authenticate(user=night.host)
        url = reverse("onuw:wave-advance", kwargs={"game_id": str(night.game.id)})
        return code(client.post(url, token, format="json"))

    chose, closed = together(phone(night, "seer", last), closes)

    assert (chose, closed) in (
        ((200, None), (200, None)),
        ((200, None), (409, "wrong_stage")),
        ((409, "wrong_stage"), (200, None)),
    )
    assert stage_of(night) == "talk"
    assert len(night.broadcasts("phase.change")) == 1
    [hers] = [
        entry["action_type"]
        for entry in night.game.night_actions_log
        if entry["player_id"] == night.users["seer"].id
    ]
    assert hers == ("peek_player" if chose == (200, None) else "skip")
