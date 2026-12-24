"""A player dealt in who never opens the game.

Their phone died, or stays in a pocket, as the cards go round. Every stage waits for
them for the table's ``disconnect_grace_seconds``, counted from the deal, and then
carries on without them as it does for a phone that dropped. Reading the game or
opening its socket is opening it; the lobby's socket says nothing.

Dealt through the real API; time is moved by moving the deal back.
"""

from __future__ import annotations

from collections import Counter
from collections.abc import Callable, Generator
from contextlib import contextmanager
from datetime import timedelta
from typing import Any
from unittest.mock import patch

from django.db import connection
from django.db.models import F
from django.test.utils import CaptureQueriesContext
from django.utils import timezone

import pytest

from apps.core import games
from apps.onuw import game_presence, night_window, readiness, repair, voting
from apps.onuw.models import Game, Phase, PlayerRole
from tests.onuw.test_practice_players import PracticeTable

pytestmark = pytest.mark.integration

GRACE = 25
CENTER = ["Villager", "Tanner", "Hunter"]
HAND = ("Seer", "Robber", "Villager", "Werewolf")
PEOPLE = ("ana", "ben", "cleo", "dov")  # dov never opens the game
SETTINGS = {
    "disconnect_grace_seconds": GRACE,
    "night_wave_seconds": 60,
    "night_min_window_seconds": 0,
    "night_doppelganger_window_seconds": 0,
    "discussion_seconds": 300,
    "voting_seconds": 120,
}


class Table(PracticeTable):
    """Four people; ``dov``'s phone never opens the game unless a test does it."""

    @property
    def dov(self) -> int:
        return self.people["dov"].id

    @property
    def gid(self) -> str:
        return str(self.refresh().id)

    def dealt(self, *hand: str) -> Table:
        ids = [self.people[name].id for name in PEOPLE] + self.practice_ids()
        hand = hand or HAND
        lobby = self.lobby_row
        lobby.settings = {**lobby.settings, "roles": Counter([*hand, *CENTER])}
        lobby.save(update_fields=["settings"])
        self.deal(dict(zip(ids, hand, strict=True)), CENTER)
        return self

    def row(self, name: str) -> PlayerRole:
        return PlayerRole.objects.get(game=self.game, user=self.people[name])

    def drop(self, name: str) -> None:
        with self.committed():
            game_presence.unregister_connection(self.gid, self.people[name].id)

    def told_gone(self) -> list[list[int]]:
        """Who is gone, each time the table was told the count."""
        return [e["gone"] for _, e in self.recorder.events if e["type"] == "progress"]

    def open(self, *names: str) -> None:
        for name in names:
            with self.committed():
                game_presence.register_connection(self.gid, self.people[name].id)

    def later(self, seconds: float) -> None:
        """``seconds`` pass since the deal, for the phones not here."""
        back = timedelta(seconds=seconds)
        Game.objects.filter(id=self.gid).update(created_at=F("created_at") - back)
        PlayerRole.objects.filter(game=self.game).update(
            disconnected_at=F("disconnected_at") - back
        )

    def grace_ends(self) -> None:
        self.later(GRACE)
        self.fire(":grace:deal")

    def at(self, stage: str) -> None:
        with self.committed():
            night_window.transition_to_discussion(self.refresh())
        if stage == "vote":
            with self.committed():
                voting.transition_to_voting(self.refresh())

    def everyone_else(self, stage: str) -> None:
        for name in PEOPLE[:-1]:
            if stage == "vote":
                self.vote(name, self.people["ben" if name == "ana" else "ana"].id)
            elif stage != "night":
                self.ready(name)
            elif self.me(name)["action_prompt"]["chooses_left"]:
                self.choose(name)

    def stage(self) -> tuple[str, int]:
        game = self.refresh()
        return game.phase, game.current_wave


@pytest.fixture
def table(db, django_capture_on_commit_callbacks) -> Any:
    def make(**settings: Any) -> Table:
        return Table(
            django_capture_on_commit_callbacks, list(PEOPLE), {**SETTINGS, **settings}
        )

    return make


STAGES = {
    "look": ((Phase.NIGHT, 0), (Phase.NIGHT, 2)),
    "night": ((Phase.NIGHT, 2), (Phase.DISCUSSION, 0)),
    "talk": ((Phase.DISCUSSION, 0), (Phase.VOTING, 0)),
    "vote": ((Phase.VOTING, 0), (Phase.RESULTS, 0)),
}


def waiting(table: Any, stage: str, **settings: Any) -> Table:
    """A table where everyone but dov has done their part in ``stage``."""
    look = {"card_look_seconds": 60} if stage == "look" else {}
    t = table(**look, **settings).dealt()
    t.open("ana", "ben", "cleo")
    if stage in ("talk", "vote"):
        t.at(stage)
    t.everyone_else(stage)
    assert t.stage() == STAGES[stage][0]
    return t


class TestEveryStageCarriesOn:
    @pytest.mark.parametrize("stage", STAGES)
    def test_it_waits_for_the_grace_period_and_no_longer(
        self, table: Any, stage: str
    ) -> None:
        t = waiting(table, stage)
        before, after = STAGES[stage]
        t.later(GRACE - 2)
        t.fire(":grace:deal")
        assert t.stage() == before, "ended inside the grace period"
        assert not (t.me("ana").get("progress") or {}).get("gone")

        t.later(2)
        t.fire(":grace:deal")

        assert t.stage() == after

    @pytest.mark.parametrize("stage", ["talk", "vote"])
    def test_an_untimed_stage_does_not_wait_for_good(
        self, table: Any, stage: str
    ) -> None:
        t = waiting(table, stage, discussion_seconds=0, voting_seconds=0)
        assert t.refresh().phase_deadline is None

        t.grace_ends()

        assert t.stage()[0] == STAGES[stage][1][0]

    def test_a_stage_that_opens_later_never_waits_for_them(self, table: Any) -> None:
        t = table().dealt()
        t.open("ana", "ben", "cleo")
        t.grace_ends()
        t.at("talk")
        assert t.me("ana")["progress"]["gone"] == [t.dov]

        t.everyone_else("talk")
        assert t.stage()[0] == Phase.VOTING
        t.everyone_else("vote")
        assert t.stage()[0] == Phase.RESULTS

    def test_the_table_is_told_when_the_grace_period_ends(self, table: Any) -> None:
        t = table().dealt()
        t.open("ana", "ben", "cleo")
        t.at("talk")
        t.recorder.events.clear()

        t.grace_ends()

        told = [e for _, e in t.recorder.events if e["type"] == "progress"]
        assert [(e["needed"], e["gone"]) for e in told] == [(3, [t.dov])]

    @pytest.mark.parametrize("held", ["Seer", "Villager"])
    def test_what_the_table_hears_is_the_same_whatever_card_they_hold(
        self, table: Any, held: str
    ) -> None:
        hand = [r for r in HAND if r != held]
        t = table(card_look_seconds=60).dealt(*hand, held)
        t.open("ana", "ben", "cleo")
        t.recorder.events.clear()

        t.grace_ends()

        group = f"game_{t.gid}"
        assert [e for g, e in t.recorder.events if g == group] == [
            {
                "type": "progress",
                "stage": "look",
                "done": 0,
                "needed": 3,
                "pending": [t.people[n].id for n in PEOPLE[:-1]],
                "gone": [t.dov],
            }
        ]


class TestOpening:
    @pytest.mark.parametrize("how", ["socket", "read"])
    def test_a_slow_phone_that_opens_in_time_is_waited_for(
        self, table: Any, how: str
    ) -> None:
        t = waiting(table, "vote")
        t.later(GRACE - 1)
        t.open("dov") if how == "socket" else t.me("dov")

        t.grace_ends()

        assert t.stage()[0] == Phase.VOTING
        assert t.me("ana")["progress"]["pending"] == [t.dov]
        t.vote("dov", t.people["ana"].id)
        assert t.stage()[0] == Phase.RESULTS

    @pytest.mark.parametrize("how", ["socket", "read"])
    def test_a_phone_that_opens_late_is_back_and_the_table_is_told(
        self, table: Any, how: str
    ) -> None:
        t = table().dealt()
        t.open("ana", "ben", "cleo")
        t.at("talk")
        t.grace_ends()
        t.recorder.events.clear()

        t.open("dov") if how == "socket" else t.me("dov")

        told = [e for _, e in t.recorder.events if e["type"] == "progress"]
        assert [(e["needed"], e["gone"]) for e in told] == [(4, [])]
        assert t.me("dov")["progress"]["gone"] == []
        t.everyone_else("talk")
        assert t.stage()[0] == Phase.DISCUSSION, "dov is waited for again"

    def test_only_the_first_read_writes(self, table: Any) -> None:
        t = table().dealt()
        t.me("dov")
        with CaptureQueriesContext(connection) as again:
            t.me("dov")
        assert not [q for q in again if q["sql"].startswith("UPDATE")]

    def test_a_phone_that_opened_and_then_dropped_has_its_own_grace_period(
        self, table: Any
    ) -> None:
        t = waiting(table, "vote")
        t.open("dov")
        t.later(GRACE)
        with t.committed():
            game_presence.unregister_connection(t.gid, t.dov)

        t.fire(":grace:deal")

        assert t.stage()[0] == Phase.VOTING

    def test_a_phone_that_drops_as_the_game_is_dealt_did_open_it(
        self, table: Any
    ) -> None:
        t = table().dealt()
        t.open("dov")
        with (
            t.committed(),
            patch("django.utils.timezone.now", return_value=t.refresh().created_at),
        ):
            game_presence.unregister_connection(t.gid, t.dov)

        assert [key for key, _, _ in t.scheduled if ":grace:" in key] == [
            f"{t.gid}:grace:deal",
            f"{t.gid}:grace:{t.dov}",
        ]
        pr = PlayerRole.objects.get(game=t.game, user_id=t.dov)
        assert not readiness._never_opened(t.refresh(), pr)


@contextmanager
def around_the_write(
    *, before: Callable[[], None] | None = None, after: Callable[[], None] | None = None
) -> Generator[None]:
    """Run ``before`` / ``after`` right around the next write of a player's row."""
    met = False

    def wrapper(execute, sql, params, many, context):
        nonlocal met
        if met or not sql.startswith(f'UPDATE "{PlayerRole._meta.db_table}"'):
            return execute(sql, params, many, context)
        met = True
        if before is not None:
            before()
        result = execute(sql, params, many, context)
        if after is not None:
            after()
        return result

    with connection.execute_wrapper(wrapper):
        yield
    assert met, "no player's row was written"


class TestTheReadAndTheTimerTogether:
    @pytest.mark.parametrize("order", ["before", "after"])
    def test_the_table_never_keeps_a_player_who_came_as_gone(
        self, table: Any, order: str
    ) -> None:
        t = table().dealt()
        t.open("ana", "ben", "cleo")
        t.at("talk")
        t.later(GRACE - 1)
        t.recorder.events.clear()
        over = timezone.now() + timedelta(seconds=2)
        clock = patch("django.utils.timezone.now", return_value=over)

        def grace_ends() -> None:
            clock.start()
            t.fire(":grace:deal")

        try:
            with around_the_write(**{order: grace_ends}):
                t.me("dov")
        finally:
            clock.stop()

        assert ([t.dov] in t.told_gone()) == (order == "before")
        assert not t.told_gone() or t.told_gone()[-1] == []

    @pytest.mark.parametrize("how", ["socket", "read"])
    @pytest.mark.parametrize("first", ["ready", "arrival"])
    def test_the_last_ready_and_an_arrival_together_have_one_outcome(
        self, table: Any, how: str, first: str
    ) -> None:
        """The talk went on without dov; cleo's Ready is the last it waits for, and
        dov's phone opens at that moment. Ready first: the vote, with dov in it.
        Dov first: the talk waits for him. A socket opens under the Game lock a Ready
        takes, so one is over before the other begins; a read's write is not."""
        t = table().dealt()
        t.open("ana", "ben", "cleo")
        t.at("talk")
        t.grace_ends()
        t.ready("ana")
        t.ready("ben")
        stage = t.me("cleo")["stage"]

        def last_ready() -> None:
            said = {"ready": True, "stage": stage}
            assert t.post("cleo", t.url("ready"), said).status_code == 200

        if how == "read":
            when = "before" if first == "ready" else "after"
            with around_the_write(**{when: last_ready}):
                t.me("dov")
        elif first == "ready":
            last_ready()
            t.open("dov")
        else:
            t.open("dov")
            last_ready()

        assert t.told_gone()[-1] == []
        for name in ("ana", "dov"):
            progress = t.me(name)["progress"]
            assert (progress["needed"], progress["gone"]) == (4, [])
        if first == "ready":
            assert t.stage()[0] == Phase.VOTING
            t.everyone_else("vote")
            assert t.stage()[0] == Phase.VOTING, "dov's vote is waited for"
            t.vote("dov", t.people["ana"].id)
            assert t.stage()[0] == Phase.RESULTS
        else:
            assert t.stage()[0] == Phase.DISCUSSION
            assert t.me("ana")["progress"]["pending"] == [t.dov]
            t.ready("dov")
            assert t.stage()[0] == Phase.VOTING

    def test_a_read_that_comes_late_does_not_erase_a_real_drop(
        self, table: Any
    ) -> None:
        t = table().dealt()
        read_before = t.row("dov")
        t.open("dov")
        t.drop("dov")
        dropped_at = t.row("dov").disconnected_at
        assert dropped_at is not None

        with t.committed():
            game_presence.opened_by_reading(t.refresh(), read_before)

        assert t.row("dov").disconnected_at == dropped_at


class TestTheRepair:
    @pytest.mark.parametrize("how", ["read", "beat"])
    def test_it_asks_no_more_the_more_phones_are_missing(
        self, table: Any, how: str
    ) -> None:
        def queries(missing: int) -> int:
            t = table().dealt()
            t.open(*PEOPLE[missing:])
            with CaptureQueriesContext(connection) as asked:
                t.me("ana") if how == "read" else repair.repair_on_beat(t.gid)
            return len(asked)

        assert queries(missing=4) == queries(missing=2)


class TestTheDeal:
    def graces(self, t: Table) -> list[tuple[str, float]]:
        return [(k, delay) for k, delay, _ in t.scheduled if ":grace:" in k]

    def test_one_timer_for_the_whole_table(self, table: Any) -> None:
        t = table().dealt()
        assert self.graces(t) == [(f"{t.gid}:grace:deal", GRACE)]

    def test_a_table_with_the_grace_period_off_waits_as_it_did(
        self, table: Any
    ) -> None:
        t = waiting(table, "vote", disconnect_grace_seconds=0)
        assert self.graces(t) == []
        t.later(1000)
        assert t.me("ana")["progress"]["pending"] == [t.dov]
        assert t.stage()[0] == Phase.VOTING

    def test_a_practice_player_is_never_away(self, table: Any) -> None:
        t = table(roles={})
        t.practice(on=True)
        t.practice(count=1)
        t.dealt(*HAND, "Villager")
        t.open("ana", "ben", "cleo")
        t.at("talk")

        t.grace_ends()

        assert t.me("ana")["progress"]["gone"] == [t.dov]

    def test_the_deal_says_nothing_about_who_hosts(self, table: Any) -> None:
        t = table().dealt()
        assert games.hooks_for(t.lobby_row).disconnect_stamps(t.lobby_row) == {}
        t.open("dov")
        with t.committed():
            game_presence.unregister_connection(t.gid, t.dov)
        assert list(games.hooks_for(t.lobby_row).disconnect_stamps(t.lobby_row)) == [
            t.dov
        ]

    def test_a_game_the_build_before_dealt_goes_on_as_it_did(self, table: Any) -> None:
        t = waiting(table, "vote")
        PlayerRole.objects.filter(game=t.game).update(disconnected_at=None)

        t.grace_ends()

        assert t.me("ana")["progress"]["pending"] == [t.dov]
        assert t.stage()[0] == Phase.VOTING

    def test_its_timer_is_not_about_a_phone_that_dropped(self, table: Any) -> None:
        t = table().dealt()
        t.open("ana", "ben", "cleo")
        t.at("talk")
        t.later(GRACE)
        t.drop("ana")
        t.recorder.events.clear()

        t.fire(":grace:deal")

        assert t.told_gone() == [[t.dov]]

    def test_a_night_nobody_has_opened_yet_still_ends_at_its_shortest(
        self, table: Any
    ) -> None:
        t = table(night_min_window_seconds=20).dealt(
            "Werewolf", "Werewolf", "Insomniac", "Villager"
        )
        assert t.stage() == (Phase.NIGHT, 2)
        closes = [delay for key, delay, _ in t.scheduled if key.endswith(":wave:2")]
        assert closes[-1] == pytest.approx(20, abs=1)

    def test_a_lost_timer_is_put_back_once(self, table: Any) -> None:
        t = table().dealt()
        t.open("ana")
        t.scheduled.clear()
        t.later(5)

        t.me("ana")

        ((key, delay),) = self.graces(t)
        assert key == f"{t.gid}:grace:deal"
        assert GRACE - 7 < delay <= GRACE - 5


@pytest.mark.parametrize("stage", ["look", "night", "vote"])
def test_two_who_never_open_are_told_once_together(table, stage):
    """One timer stands for both, so its one firing must mark both as told."""
    t = table(card_look_seconds=60 if stage == "look" else 0).dealt()
    t.open("ana", "ben")
    if stage == "vote":
        t.at("vote")
    t.later(GRACE + 1)
    t.scheduled.clear()
    t.me("ana")
    assert [x[0] for x in t.scheduled if ":grace:" in x[0]] == [f"{t.gid}:grace:deal"]

    t.fire(":grace:deal")

    assert PlayerRole.objects.filter(game=t.game, asked__has_key="gone").count() == 2
    t.scheduled.clear()
    t.recorder.events.clear()
    t.me("ana")
    assert [x[0] for x in t.scheduled if ":grace:" in x[0]] == []
    assert t.recorder.events == []


def test_one_phone_opening_leaves_the_deals_timer_for_the_others(table):
    """The deal's timer is the whole table's: cancelled by one phone, it would leave
    an untimed talk waiting for good for the one who never opens the game."""
    t = table().dealt()
    with patch.object(game_presence.basics, "_cancel_after_commit") as cancel:

        def ended() -> set[str]:
            return {c.args[0] for c in cancel.call_args_list if ":grace:" in c.args[0]}

        t.open("ana", "ben", "cleo")
        assert ended() == set()

        t.drop("ana")
        t.open("ana")
        assert ended() == {readiness._grace_timer_key(t.gid, t.people["ana"].id)}
