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

from apps.onuw.models import SocketPresence
from tests.onuw.test_a_stage_without_a_clock import STEP, Slow, reach
from tests.onuw.test_first_one_back import part, table  # noqa: F401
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
