# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""The phase machine under random long games (phase_machine.py says what holds after each move).

A plain run leaves this tier out (tests/tiers.py); ``just test-phase-machine`` runs it, and
so does its own GitHub job that "Backend Checks" needs. Its time budget: ``TABLES`` tests
(side by side under xdist), each ``EXAMPLES`` tables of ``STEPS`` moves or more, every
table played twice (the twin deal); about three seconds a table.

Hypothesis draws from a seed taken from ``random``, which pytest-randomly reseeds before
every test from the run's seed (printed as ``shuffled: replay with --randomly-seed=N``), so
that seed plays the same games again. A failure prints the moves that make it, shrunk
(shrinking may take minutes: hence the longer timeout). Nothing is kept between runs (no
example database).
"""

from __future__ import annotations

import random

import pytest
from hypothesis import HealthCheck, Phase, settings
from hypothesis import seed as with_seed
from hypothesis.stateful import run_state_machine_as_test

from tests.onuw.phase_machine import PhaseMachine
from tests.onuw.phase_table import reachable

TABLES = 4
EXAMPLES = 10
STEPS = 60


@pytest.mark.phase_machine
@pytest.mark.timeout(600)
@pytest.mark.parametrize("part", range(TABLES))
def test_random_games_keep_every_phase_rule_and_tell_a_seat_nothing_it_cannot_see(
    part, db, django_capture_on_commit_callbacks
):
    drawn = random.getrandbits(64) + part
    machine = type(
        "TablePlayedAtRandom",
        (PhaseMachine,),
        {"capture": staticmethod(django_capture_on_commit_callbacks)},
    )
    run_state_machine_as_test(
        with_seed(drawn)(machine),
        settings=settings(
            max_examples=EXAMPLES,
            stateful_step_count=STEPS,
            deadline=None,
            database=None,
            phases=(Phase.generate, Phase.shrink, Phase.explain),
            suppress_health_check=(HealthCheck.too_slow, HealthCheck.data_too_large),
        ),
    )


@pytest.mark.parametrize(
    ("before", "after", "allowed"),
    [
        ("night", "night", True),
        ("night", "discussion", True),
        ("night", "results", True),
        ("voting", "results", True),
        ("discussion", "night", False),
        ("results", "voting", False),
        ("voting", "discussion", False),
    ],
)
def test_a_phase_may_only_move_forward_along_the_engines_transitions(
    before, after, allowed
):
    assert reachable(before, after) is allowed
