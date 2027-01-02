"""Every phone drops in the middle of a stage: nobody's vote, look or Ready is lost.

Two ways it was, found at a played table: the stage ended while no phone was there
(the last to drop had done its part, and the others' grace periods ran out first),
and the first one back gave no time to a friend whose grace period was still running.
"""

from __future__ import annotations

from datetime import timedelta
from typing import Any

from django.db.models.functions import Now

import pytest

from apps.onuw import game_presence, readiness
from apps.onuw.models import SocketPresence
from tests.onuw.test_a_stage_without_a_clock import BEAT, STEP, Slow, reach
from tests.onuw.test_first_one_back import Kept, back, part, table  # noqa: F401
from tests.onuw.test_leave_a_game import comes_back, leaves
from tests.onuw.test_never_opened import GRACE, PEOPLE, STAGES

pytestmark = pytest.mark.integration

COUNTED = ["look", "talk", "vote"]


def laid_down(table: Any, stage: str, *done: str, last: str | None = None) -> Slow:  # noqa: F811
    """``done`` did their part, then every phone dropped, ``last`` a moment later."""
    t = table(stage)
    t.open(*PEOPLE)
    reach(t, stage)
    part(t, stage, *done)
    for name in PEOPLE:
        if name != last:
            t.drop(name)
    if last:
        t.passes(STEP)
        t.drop(last)
    return t


@pytest.mark.parametrize("stage", COUNTED)
def test_the_stage_does_not_end_while_no_phone_is_there(
    table: Any,  # noqa: F811
    stage: str,
) -> None:
    t = laid_down(table, stage, "ana", last="ana")

    t.passes(3 * GRACE)
    assert t.stage() == STAGES[stage][0], "ended with nobody there"

    t.open(*PEOPLE)
    part(t, stage, *PEOPLE[1:-1])
    assert t.stage() == STAGES[stage][0]
    part(t, stage, PEOPLE[-1])
    assert t.stage() == STAGES[stage][1]


@pytest.mark.parametrize("stage", [*COUNTED, "night"])
def test_lines_that_die_together_are_noticed_one_after_another(
    table: Any,  # noqa: F811
    stage: str,
) -> None:
    """A grace period shorter than a beat ends while the last dead line still counts."""
    t = table(stage, disconnect_grace_seconds=10)
    t.open(*PEOPLE)
    reach(t, stage)
    part(t, stage, "ana")
    for name in PEOPLE[1:]:
        t.drop(name)
    SocketPresence.objects.filter(game_id=t.gid).update(
        last_seen=Now() - timedelta(seconds=31)
    )

    t.passes(10)

    assert t.stage() == STAGES[stage][0], "ended with nobody there"


@pytest.mark.parametrize("stage", COUNTED)
def test_the_one_back_after_it_ends_the_wait_one_grace_period_later(
    table: Any,  # noqa: F811
    stage: str,
) -> None:
    t = laid_down(table, stage, "ana", last="ana")
    t.passes(2 * GRACE)

    t.open("ana")
    t.passes(GRACE - STEP)
    assert t.stage() == STAGES[stage][0], "the others had no time to come back"

    t.passes(2 * STEP)
    assert t.stage() == STAGES[stage][1]


@pytest.mark.parametrize("stage", COUNTED)
def test_everyone_done_and_gone_ends_it_all_the_same(
    table: Any,  # noqa: F811
    stage: str,
) -> None:
    t = laid_down(table, stage, *PEOPLE[:-1], last="dov")
    part(t, stage, "dov")  # the tap arrives while every socket is down
    assert t.stage() == STAGES[stage][1]


@pytest.mark.parametrize("stage", [*COUNTED, "night"])
def test_the_first_one_back_renews_a_wait_that_is_still_running(
    table: Any,  # noqa: F811
    stage: str,
) -> None:
    t = laid_down(table, stage)
    t.passes(GRACE - 2 * STEP)

    t.open("cleo")
    part(t, stage, "cleo")
    t.passes(GRACE - STEP)
    assert t.stage() == STAGES[stage][0], "the others had no time to come back"

    t.passes(2 * STEP)
    assert t.stage() != STAGES[stage][0]


@pytest.mark.parametrize("stage", COUNTED)
def test_coming_and_going_renews_it_once(
    table: Any,  # noqa: F811
    stage: str,
) -> None:
    t = laid_down(table, stage)
    part_done = False
    for _ in range(4):
        t.passes(STEP)
        t.open("cleo")
        if not part_done:
            part(t, stage, "cleo")
            part_done = True
        t.passes(STEP)
        t.drop("cleo")
    t.open("cleo")

    t.passes(GRACE)

    assert t.stage() != STAGES[stage][0]


def silent(t: Slow, name: str, seconds: int) -> None:
    """This phone's line gave its last sign of life ``seconds`` ago."""
    SocketPresence.objects.filter(game_id=t.gid, user_id=t.people[name].id).update(
        last_seen=Now() - timedelta(seconds=seconds)
    )


def held(table: Any, stage: str) -> Slow:  # noqa: F811
    """ana and ben are done; everyone drops, but ana's line only falls silent."""
    t = table(stage)
    t.open(*PEOPLE)
    reach(t, stage)
    part(t, stage, "ana", "ben")
    for name in PEOPLE[1:]:
        t.drop(name)
    silent(t, "ana", 32)
    t.passes(GRACE)
    assert t.stage() == STAGES[stage][0], "ended with nobody there"
    return t


def gives_the_others_their_time(t: Slow, stage: str) -> None:
    assert t.stage() == STAGES[stage][0], "ended at once"
    t.passes(GRACE - 2 * STEP)
    assert t.stage() == STAGES[stage][0], "the others had no time to come back"
    t.passes(GRACE)
    assert t.stage() != STAGES[stage][0]


@pytest.mark.parametrize("stage", COUNTED)
class TestWhoeverIsBackFirstAndHowever:
    def test_beside_a_line_that_is_silent(self, table: Any, stage: str) -> None:  # noqa: F811
        t = held(table, stage)
        t.open("ben")
        gives_the_others_their_time(t, stage)

    @pytest.mark.parametrize("again", ["a new socket", "a beat"])
    def test_a_line_that_was_silent_speaks_again(
        self,
        table: Any,  # noqa: F811
        stage: str,
        again: str,
    ) -> None:
        t = held(table, stage)
        if again == "a beat":
            silent(t, "ana", 0)
        else:
            with t.committed():
                game_presence.register_connection(t.gid, t.people["ana"].id, "new")
        t.passes(BEAT)
        assert t.stage() == STAGES[stage][0], "ended on the first beat"
        t.passes(GRACE + STEP)
        assert t.stage() != STAGES[stage][0]

    @pytest.mark.parametrize("how", ["socket", "read"])
    def test_one_without_a_socket_inside_its_own_grace(
        self,
        table: Any,  # noqa: F811
        stage: str,
        how: str,
    ) -> None:
        t = table(stage)
        t.open(*PEOPLE[1:])
        t.me("ana")
        reach(t, stage)
        part(t, stage, "ana")
        t.passes(35)
        for name in PEOPLE[1:]:
            t.drop(name)
        t.passes(GRACE + STEP)
        assert t.stage() == STAGES[stage][0], "ended with nobody there"
        back(t, "ana", how)
        t.passes(STEP)
        gives_the_others_their_time(t, stage)

    def test_beside_one_without_a_socket_that_has_stopped_reading(
        self,
        table: Any,  # noqa: F811
        stage: str,
    ) -> None:
        t = table(stage)
        t.open("ana", "ben", "cleo")
        t.me("dov")
        reach(t, stage)
        part(t, stage, "ana", "dov")
        t.passes(35)
        t.drop("ben")
        t.drop("cleo")
        t.passes(STEP)
        t.drop("ana")
        t.passes(GRACE)
        t.open("ana")
        t.passes(STEP)
        gives_the_others_their_time(t, stage)

    def test_one_who_looks_in_now_and_then_does_not_hold_it_for_ever(
        self,
        table: Any,  # noqa: F811
        stage: str,
    ) -> None:
        t = laid_down(table, stage, *PEOPLE[:-1])
        visits = 0
        while t.stage() == STAGES[stage][0] and visits < 9:
            visits += 1
            t.passes(GRACE + STEP)
            t.open("ana")
            t.passes(2 * STEP)
            t.drop("ana")
        assert visits == readiness.MOST_TIMES + 1

    def test_people_taken_for_silent_by_mistake_go_on(
        self,
        table: Any,  # noqa: F811
        stage: str,
    ) -> None:
        t = table(stage)
        t.open(*PEOPLE)
        reach(t, stage)
        part(t, stage, *PEOPLE[:-1])
        t.drop("dov")
        for name in PEOPLE[:-1]:
            silent(t, name, 32)
        t.passes(GRACE)
        for name in PEOPLE[:-1]:
            silent(t, name, 0)
        t.passes(GRACE + BEAT + STEP)
        assert t.stage() == STAGES[stage][1]


@pytest.mark.parametrize("stage", COUNTED)
class TestOneLongGoneIsNotWaitedForAtTheNextTap:
    """The time they are given again runs from when somebody is there, not from when
    somebody next does their part."""

    def test_when_the_others_were_silent_for_a_moment(
        self,
        table: Any,  # noqa: F811
        stage: str,
    ) -> None:
        t = table(stage)
        t.open(*PEOPLE)
        reach(t, stage)
        t.drop("dov")
        for name in PEOPLE[:-1]:
            silent(t, name, 32)
        t.passes(GRACE)
        for name in PEOPLE[:-1]:
            silent(t, name, 0)
        t.passes(GRACE + BEAT + STEP)
        assert t.gone() == [t.dov]
        t.fired.clear()
        t.passes(60)
        assert t.fired == [], "no timer is planned for him again"

        part(t, stage, *PEOPLE[:-1])

        assert t.stage() == STAGES[stage][1]

    def test_when_the_first_one_back_had_no_socket_before(
        self,
        table: Any,  # noqa: F811
        stage: str,
    ) -> None:
        t = table(stage)
        t.open(*PEOPLE[1:])
        t.me("ana")
        reach(t, stage)
        t.passes(35)
        for name in PEOPLE[1:]:
            t.drop(name)
        t.passes(GRACE + STEP)
        t.open("ana")
        t.passes(GRACE + BEAT + STEP)

        part(t, stage, "ana")

        assert t.stage() == STAGES[stage][1]


@pytest.mark.parametrize("visits", [0, 1, 5])
@pytest.mark.parametrize("stage", [*COUNTED, "night"])
def test_a_table_everybody_left_for_good_plans_nothing_again(
    table: Any,  # noqa: F811
    stage: str,
    visits: int,
) -> None:
    """Without a clock, so that the database can rest."""
    t = laid_down(table, stage)
    t.scheduled = planned = Kept()
    for _ in range(visits):
        t.passes(GRACE + STEP)
        t.open("ana")
        t.passes(STEP)
        t.drop("ana")
    t.passes(3 * GRACE)
    assert t.armed == {}
    planned.all.clear()
    t.fired.clear()

    t.passes(900)

    assert (planned.all, t.fired) == ([], [])


@pytest.mark.parametrize("stage", ["talk", "vote"])
def test_one_who_left_and_is_back_is_here_by_reading_alone(
    table: Any,  # noqa: F811
    stage: str,
) -> None:
    """Their phone cannot open a socket: it counted as here before, and does again."""
    t = table(stage)
    t.open(*PEOPLE[:-1])
    t.me("dov")
    reach(t, stage)
    leaves(t, "dov")
    comes_back(t, "dov")
    part(t, stage, *PEOPLE[:-1])

    t.passes(60, reads="dov")

    assert t.stage() == STAGES[stage][0]
    t.passes(GRACE + 2 * BEAT + 30)  # and silent, they are waited for no longer
    assert t.stage() != STAGES[stage][0]
