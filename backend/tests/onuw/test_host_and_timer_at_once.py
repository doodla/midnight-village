"""
The host's button and the stage's own timer at the same moment: the stage moves on once.

Two threads with a database connection each, in both orders. ``at_once`` has the first
read the game's row and keep still until Postgres shows the second waiting for it, or
the second has read it too, when no lock held it back.
"""

import logging
import threading
import time
from collections import Counter
from collections.abc import Callable
from typing import Any

from django.db import connection, connections
from django.urls import reverse

import pytest
from rest_framework import status
from rest_framework.test import APIClient

from apps.onuw.models import Game, PlayerRole
from apps.onuw.protocol import stage_name
from tests.onuw.stages import current_stage
from tests.onuw.test_leave_at_once import PATIENCE, around, nothing
from tests.onuw.test_night_windows import Night

pytestmark = [pytest.mark.integration, pytest.mark.django_db(transaction=True)]

ROLES = {
    "doppelganger": "Doppelganger",
    "wolf": "Werewolf",
    "seer": "Seer",
    "robber": "Robber",
    "villager": "Villager",
}
LENGTHS = {
    "card_look_seconds": 30,
    "night_wave_seconds": 60,
    "night_doppelganger_window_seconds": 30,
    "discussion_seconds": 300,
    "voting_seconds": 120,
}
# The read a stage is moved on from. The button's first one, which only finds the game
# and its host, joins the lobby and is not it.
THE_ROW = ('FROM "onuw_game" WHERE',)
# In the order they are played: the stage, its timer, the host's button in it.
STAGES = [
    ("look", "look", "wave-advance"),
    ("w1", "wave:1", "wave-advance"),
    ("w2", "wave:2", "wave-advance"),
    ("talk", "discussion", "end-discussion"),
    ("vote", "voting", "reveal-votes"),
]
NAMES = [stage for stage, _, _ in STAGES]
EVERY_STAGE = pytest.mark.parametrize(("stage", "timer", "button"), STAGES, ids=NAMES)
# How often Postgres is asked again who waits; what ends the wait is its answer.
ASK_AGAIN = 0.005


def postgres(question: str, *about: int | None) -> Any:
    with connection.cursor() as cursor:
        cursor.execute(question, about)
        [[answer]] = cursor.fetchall()
    return answer


class Side(threading.Thread):
    """The button or the timer, on its own thread and database connection. ``then``
    runs in it right after it has read the game's row."""

    def __init__(self, act: Callable[[], None], then: Callable[[], object]) -> None:
        super().__init__(daemon=True)
        self._act, self._then = act, then
        self.backend: int | None = None
        self.has_read = False
        self.read_or_ended = threading.Event()

    def run(self) -> None:
        try:
            self.backend = postgres("SELECT pg_backend_pid()")
            with around(THE_ROW, nothing, self._read):
                self._act()
        finally:
            self.read_or_ended.set()
            connections.close_all()

    def _read(self) -> None:
        self.has_read = True
        self.read_or_ended.set()
        self._then()

    def waits_for(self, other: Side) -> bool:
        who_waits = "SELECT %s::int = ANY(pg_blocking_pids(%s::int))"
        return bool(postgres(who_waits, other.backend, self.backend))


def at_once(
    first: Callable[[], None], second: Callable[[], None], then: Callable[[], object]
) -> bool:
    """``first`` reads the game's row and moves on only when ``second`` waits for it or
    has read it too. ``then`` runs right after ``second`` has read it. Returns whether
    ``second`` had to wait."""
    let_go = threading.Event()
    one, two = Side(first, let_go.wait), Side(second, then)
    try:
        one.start()
        assert one.read_or_ended.wait(PATIENCE), "the first never got the game's row"
        assert one.has_read, "the first never read the game's row to move it on"
        two.start()
        end = time.monotonic() + PATIENCE
        waited = False
        while not (waited or two.read_or_ended.wait(ASK_AGAIN)):
            assert time.monotonic() < end, "the second neither waited nor went past"
            waited = two.waits_for(one)
    finally:
        let_go.set()
        for side in (one, two):
            if side.ident is not None:
                side.join(PATIENCE)
    assert not one.is_alive(), "the first never ended"
    assert not two.is_alive(), "the second never ended"
    return waited


def ring(night: Night, timer: str) -> None:
    key = f"{night.game.id}:{timer}"
    [job, *_] = [job for k, _, job in reversed(night.scheduled) if k == key]
    job()


def played_to(make_night: Any, stage: str) -> Night:
    night = make_night(ROLES, **LENGTHS)
    night.begin()
    for earlier, timer, _ in STAGES[: NAMES.index(stage)]:
        assert stage_name(night.refresh()) == earlier
        ring(night, timer)
    assert stage_name(night.refresh()) == stage
    night.recorder.events.clear()
    return night


def rows(night: Night) -> list[dict[str, Any]]:
    """The game and its players as they are stored now."""
    seats = PlayerRole.objects.filter(game_id=night.game.id).order_by("id")
    return [*Game.objects.filter(id=night.game.id).values(), *seats.values()]


@EVERY_STAGE
@pytest.mark.parametrize("first", ["button", "timer"])
def test_the_hosts_button_and_the_timer_at_once_move_the_stage_on_once(
    make_night: Any, caplog: Any, stage: str, timer: str, button: str, first: str
) -> None:
    night = played_to(make_night, stage)
    host = APIClient(raise_request_exception=False)
    host.force_authenticate(user=night.host)
    url = reverse(f"onuw:{button}", kwargs={"game_id": str(night.game.id)})
    body = {"stage": current_stage(night.game.id)}
    answers: list[Any] = []
    found: list[dict[str, Any]] = []

    def press() -> None:
        answers.append(host.post(url, body, format="json"))

    def run_out() -> None:
        ring(night, timer)

    in_order = (press, run_out) if first == "button" else (run_out, press)
    waited = at_once(*in_order, then=lambda: found.extend(rows(night)))

    assert stage_name(night.refresh()) == [*NAMES, None][NAMES.index(stage) + 1]
    assert night.broadcasts(), "the table was told nothing"
    told = Counter((group, event["type"]) for group, event in night.recorder.events)
    again = sorted({kind for (_, kind), times in told.items() if times > 1})
    assert not again, f"told more than once: {again}"
    failed = [r.getMessage() for r in caplog.records if r.levelno >= logging.ERROR]
    assert not failed, "the later one must end quietly"
    [answer] = answers
    if first == "button":
        assert answer.status_code == status.HTTP_200_OK
    else:
        assert answer.status_code == status.HTTP_409_CONFLICT, "the timer was first"
        assert answer.json()["code"] == "wrong_stage"
    # One that did not wait read the rows before the first had moved the stage.
    if waited:
        assert rows(night) == found, "the later one changed what the first had left"
