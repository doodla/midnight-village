"""A tap costs the server the same at three seats as at ten, and no more than it did.

Every database query is a round trip to the database before the answer leaves, and
on the live server so is every socket message (Redis) and timer message (the queue).
So the cost of a tap is counted, not timed: ``tap_costs.play`` plays one whole game
the way the app does (seeded deal, frozen clock) at 3, 6 and 10 seats and measures
every request, timer and socket opening. Two rules:

1. **Nothing grows with the table.** A kind of request (its method, path and stage,
   and whether it closed the stage) makes the same number of round trips, holds its
   row lock as long, and sends as many messages at ten seats as at three. One query
   per player (an account read per member, say) fails here, whatever the budget.
2. **Nothing grows quietly.** At ten seats each kind of request costs exactly what
   ``tap_budget.json`` says, and none more than ``CEILING`` round trips (a leave that
   ends a stage: ``LAST_LEAVE_CEILING``). A change
   that adds a query fails with what grew; a change that removes one fails too, so
   the gain is written down and cannot be lost again unseen. Re-record with
   ``just tap-budget`` and review the diff, as with the contract samples.
"""

from __future__ import annotations

import json
import os
from pathlib import Path
from typing import Any

import pytest

from tests.contract.recorder import recording

from .tap_costs import LEAVE, ME, ONE_GONE, SIZES, Cost, play, worst

pytestmark = [pytest.mark.django_db, pytest.mark.uses_timers]

BUDGET_FILE = Path(__file__).with_name("tap_budget.json")
# No request, timer or socket opening makes more database round trips than this at
# a full table (the costliest today, a game socket opening and the night's close,
# are in the high thirties). Raising it is a decision, not a re-record.
CEILING = 40
# A leave that ends the stage is both in one transaction, once per goodbye.
LAST_LEAVE_CEILING = 56
MEASURES = ("queries", "lock_span", "sends", "redis_trips", "publishes", "own_views")
# One per person by design (each player's own view as a stage opens): held by its
# own rule below, not by "nothing grows with the table".
PER_PERSON = ("own_views",)
RERECORD = "Re-record with `just tap-budget` and review the diff of tap_budget.json."


def _leave_ends_a_stage(label: str) -> bool:
    return label.startswith(f"POST {LEAVE}") and label.endswith(" closes")


def _ceiling(label: str) -> int:
    return LAST_LEAVE_CEILING if _leave_ends_a_stage(label) else CEILING


def _played(capture: Any) -> dict[int, dict[str, Cost]]:
    with recording(capture) as run:
        return {players: worst(play(run, players)) for players in SIZES}


def _measures(cost: Cost) -> dict[str, int]:
    return {name: getattr(cost, name) for name in MEASURES}


def test_the_lock_span_is_the_longest_of_a_requests_transactions() -> None:
    look = ["SAVEPOINT a", "SELECT 1 FOR UPDATE", "RELEASE SAVEPOINT a"]
    change = ["SAVEPOINT b", "SELECT 1 FOR UPDATE", *["UPDATE x"] * 4]
    undone = ["SAVEPOINT c", "ROLLBACK TO SAVEPOINT c", "RELEASE SAVEPOINT c"]
    change += [*undone, "RELEASE SAVEPOINT b"]

    for sql in (look + change, change + look):
        cost = Cost("", 3, 200, sql, 0, 0, sends=0, publishes=0)
        assert cost.lock_span == 9


def test_no_request_costs_more_at_ten_seats_than_at_three(
    django_capture_on_commit_callbacks: Any,
) -> None:
    by_size = _played(django_capture_on_commit_callbacks)
    grows = []
    for label in by_size[SIZES[-1]]:
        seen = {n: by_size[n][label] for n in SIZES if label in by_size[n]}
        assert len(seen) == len(SIZES), f"{label} is not made at every table size"
        for name in MEASURES:
            if name in PER_PERSON:
                continue
            values = {n: getattr(cost, name) for n, cost in seen.items()}
            if len(set(values.values())) > 1:
                grows.append(f"{label}: {name} by seats {values}")
    assert not grows, (
        "A request costs more round trips at a bigger table (a query per player?):\n"
        + "\n".join(grows)
    )
    # Own views: exactly one per person when a stage opens (not for one whose leave
    # opened it), none otherwise (they ride in the stage's one batch, so they add no
    # Redis round trip).
    wrong = [
        f"{label} at {n}: {cost.own_views} own views"
        for n in SIZES
        for label, cost in by_size[n].items()
        if cost.own_views not in ((n - 1,) if _leave_ends_a_stage(label) else (0, n))
    ]
    assert not wrong, "A stage opening must tell each person once:\n" + "\n".join(wrong)


def test_a_player_who_is_gone_costs_the_others_nothing(
    django_capture_on_commit_callbacks: Any,
) -> None:
    """Once a dropped player's grace period is over and the table knows, a read or a
    beat costs what it costs with everyone here, in every stage: the same round
    trips, no lock, no timer planned again, nothing said again."""
    for players, costs in _played(django_capture_on_commit_callbacks).items():
        with_one_gone = {
            label: cost
            for label, cost in costs.items()
            if label.endswith(ONE_GONE) and label.startswith(("GET ", "socket beats"))
        }
        reads = [label for label in with_one_gone if label.startswith(f"GET {ME}")]
        beats = [label for label in with_one_gone if label.startswith("socket beats")]
        assert len(reads) == len(beats) == 4, "the look, the night, the talk, the vote"
        dearer = []
        for label, cost in with_one_gone.items():
            here = _measures(costs[label.removesuffix(ONE_GONE)])
            if _measures(cost) != here:
                dearer.append(f"{label}: {here} -> {_measures(cost)}")
        assert not dearer, f"At {players} seats:\n" + "\n".join(dearer)


def test_every_request_costs_what_its_budget_says(
    django_capture_on_commit_callbacks: Any,
) -> None:
    at_ten = _played(django_capture_on_commit_callbacks)[SIZES[-1]]
    measured = {label: _measures(at_ten[label]) for label in sorted(at_ten)}
    over = [
        f"{label}: {m['queries']} round trips, over {_ceiling(label)}"
        for label, m in measured.items()
        if m["queries"] > _ceiling(label)
    ]
    assert not over, "Over the ceiling of round trips:\n" + "\n".join(over)

    if os.environ.get("UPDATE_TAP_BUDGET"):
        BUDGET_FILE.write_text(
            json.dumps(
                {
                    "about": (
                        "What each request, timer and socket opening costs the "
                        f"server at {SIZES[-1]} seats (tests/perf/"
                        "test_tap_query_budget.py). Do not edit: run `just "
                        "tap-budget` and review the diff."
                    ),
                    "requests": measured,
                },
                indent=2,
            )
            + "\n",
            encoding="utf-8",
        )
        return

    budget = json.loads(BUDGET_FILE.read_text(encoding="utf-8"))["requests"]
    problems = []
    for label in sorted(budget.keys() | measured.keys()):
        if label not in measured:
            problems.append(f"{label}: no longer made")
        elif label not in budget:
            problems.append(f"{label}: new, {measured[label]}")
        else:
            for name in MEASURES:
                had, has = budget[label][name], measured[label][name]
                if has != had:
                    word = "GREW" if has > had else "shrank (write the gain down)"
                    problems.append(f"{label}: {name} {word}: {had} -> {has}")
    assert not problems, (
        "What a request costs the server changed:\n"
        + "\n".join(problems)
        + f"\n{RERECORD}"
    )
