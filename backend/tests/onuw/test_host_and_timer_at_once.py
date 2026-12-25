"""
The host's button and the stage's own timer at the same moment: the stage moves on once.

Two threads with a database connection each, in both orders. ``at_once`` has the first
read the game's row and keep still until Postgres shows the second waiting for it, or
the second has read it too, when no lock held it back. A second that waited then does
nothing: nothing stored, told or planned.

Three guards in ``night_flow.py`` can each go alone and this stays green, as another
stands behind; with both gone it is red:
- the window check in ``_open_night_after_look``, behind it the one in
  ``start_night_phase``, and the other way round;
- the row lock in ``start_night_phase``, behind it the one its caller holds.
"""

import logging
import threading
import time
from collections import Counter
from collections.abc import Callable
from typing import Any
from unittest.mock import patch

from django.db import connection, transaction
from django.urls import reverse

import pytest
from rest_framework import status
from rest_framework.test import APIClient

from apps.core.models import Lobby, LobbyMember
from apps.onuw.models import Game, PlayerRole
from apps.onuw.protocol import stage_name
from tests.onuw.stages import current_stage
from tests.onuw.test_night_windows import Night
from tests.own_connection import PATIENCE, OwnConnection, postgres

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
THE_ROW = 'FROM "onuw_game" WHERE'
# In the order they are played: the stage, its timer, the host's button in it.
STAGES = [
    ("look", "look", "wave-advance"),
    ("w1", "wave:1", "wave-advance"),
    ("w2", "wave:2", "wave-advance"),
    ("talk", "discussion", "end-discussion"),
    ("vote", "voting", "reveal-votes"),
]
NAMES = [stage for stage, _, _ in STAGES]
# How often Postgres is asked again who waits; what ends the wait is its answer.
ASK_AGAIN = 0.005


class Side(OwnConnection):
    """The button or the timer. ``then`` runs in it right after it has got the game's
    row."""

    def __init__(self, does: Callable[[], None], then: Callable[[], object]) -> None:
        super().__init__()
        self._does, self._then = does, then
        self.has_read = False
        self.read_or_ended, self.ended = threading.Event(), threading.Event()

    def act(self) -> None:
        try:
            with connection.execute_wrapper(self._watch):
                self._does()
        finally:
            self.ended.set()
            self.read_or_ended.set()

    def _watch(self, execute: Any, sql: str, params: Any, many: bool, ctx: Any) -> Any:
        result = execute(sql, params, many, ctx)
        if THE_ROW in sql and not self.has_read and ctx["cursor"].rowcount > 0:
            self.has_read = True
            self._then()
        return result

    def waits_for(self, other: Side, *, before: threading.Event) -> bool:
        """Whether Postgres shows it waiting for ``other`` before the event comes."""
        who_waits = "SELECT %s::int = ANY(pg_blocking_pids(%s::int))"
        end = time.monotonic() + PATIENCE
        while not before.wait(ASK_AGAIN):
            if postgres(who_waits, other.backend, self.backend):
                return True
            assert time.monotonic() < end, "it neither waited nor went on"
        return False


def at_once(
    first: Callable[[], None], second: Callable[[], None], look: Callable[[], Any]
) -> Any:
    """``first`` gets the game's row and moves on only when ``second`` waits for it or
    has got it too. One that waited gets it at ``first``'s commit, before ``first`` does
    anything more, and moves on only when ``first`` has ended. Returns what ``look`` saw
    then, or None if ``second`` did not wait."""
    let_go = threading.Event()
    seen: list[Any] = []
    too_soon: list[bool] = []

    def hold() -> None:
        one.read_or_ended.set()
        let_go.wait()
        transaction.on_commit(lambda: two.read_or_ended.wait(PATIENCE))

    def follow() -> None:
        waited = let_go.is_set()
        two.read_or_ended.set()
        if waited:
            too_soon.append(one.waits_for(two, before=one.ended))
            seen.append(look())

    one, two = Side(first, hold), Side(second, follow)
    try:
        one.start()
        assert one.read_or_ended.wait(PATIENCE), "the first never got the game's row"
        assert one.has_read, "the first never read the game's row to move it on"
        two.start()
        waited = two.waits_for(one, before=two.read_or_ended)
        assert waited or two.has_read, (
            "the second neither waited for the row nor got it"
        )
    finally:
        let_go.set()
        ended = [side.end() for side in (one, two) if side.ident is not None]
    assert ended == [True, True], "one of the two never ended"
    assert not any(too_soon), "the first let the row go before it was done"
    if not waited:
        return None
    assert seen, "the second waited for the row and never got it"
    return seen[0]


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
    game, lobby = night.game.id, night.game.lobby_id
    return [
        *Lobby.objects.filter(id=lobby).values(),
        *LobbyMember.objects.filter(lobby_id=lobby).order_by("id").values(),
        *Game.objects.filter(id=game).values(),
        *PlayerRole.objects.filter(game_id=game).order_by("id").values(),
    ]


@pytest.mark.parametrize("first", ["button", "timer"])
@pytest.mark.parametrize(("stage", "timer", "button"), STAGES, ids=NAMES)
def test_the_hosts_button_and_the_timer_at_once_move_the_stage_on_once(
    make_night: Any, caplog: Any, stage: str, timer: str, button: str, first: str
) -> None:
    night = played_to(make_night, stage)
    host = APIClient(raise_request_exception=False)
    host.force_authenticate(user=night.host)
    url = reverse(f"onuw:{button}", kwargs={"game_id": str(night.game.id)})
    body = {"stage": current_stage(night.game.id)}
    answers: list[Any] = []
    cancelled: list[str] = []

    def press() -> None:
        answers.append(host.post(url, body, format="json"))

    def run_out() -> None:
        ring(night, timer)

    def table() -> dict[str, list[Any]]:
        return {
            "stored": rows(night),
            "told": [*night.recorder.events],
            "timers set": [*night.scheduled],
            "timers cancelled": [*cancelled],
        }

    in_order = (press, run_out) if first == "button" else (run_out, press)
    with patch("apps.core.timers.cancel", side_effect=cancelled.append):
        left_by_the_first = at_once(*in_order, look=table)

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
    if left_by_the_first is not None:
        now = table()
        changed = [what for what in now if now[what] != left_by_the_first[what]]
        assert not changed, f"the later one, which waited, changed: {changed}"
