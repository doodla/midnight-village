"""
The host's button and the stage's own timer at the same moment: the stage moves on once.

``the_timer_wins`` runs the timer right after the button has read the game and before it
locks the row. A button that then trusts what it read moves the stage a second time.
"""

from collections import Counter
from contextlib import AbstractContextManager
from typing import Any

from django.urls import reverse

import pytest
from rest_framework import status
from rest_framework.test import APIClient

from apps.onuw.protocol import WRONG_STAGE_CODE, stage_name
from tests.onuw.stages import current_stage
from tests.onuw.test_leave_at_once import around, nothing
from tests.onuw.test_night_windows import Night

pytestmark = pytest.mark.integration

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
THE_BUTTON_READS = ('FROM "onuw_game"', 'JOIN "core_lobby"')
# In the order they are played: the stage, its timer, the host's button in it.
STAGES = [
    ("look", "look", "wave-advance"),
    ("w1", "wave:1", "wave-advance"),
    ("w2", "wave:2", "wave-advance"),
    ("talk", "discussion", "end-discussion"),
    ("vote", "voting", "reveal-votes"),
]
NAMES = [stage for stage, _, _ in STAGES]


def ring(night: Night, timer: str) -> None:
    key = f"{night.game.id}:{timer}"
    [job, *_] = [job for k, _, job in reversed(night.scheduled) if k == key]
    job()


def the_timer_wins(night: Night, timer: str) -> AbstractContextManager[None]:
    return around(THE_BUTTON_READS, nothing, lambda: ring(night, timer))


def played_to(make_night: Any, stage: str) -> Night:
    night = make_night(ROLES, **LENGTHS)
    night.begin()
    for earlier, timer, _ in STAGES[: NAMES.index(stage)]:
        assert stage_name(night.refresh()) == earlier
        with night.committed():
            ring(night, timer)
    assert stage_name(night.refresh()) == stage
    night.recorder.events.clear()
    return night


@pytest.mark.parametrize(("stage", "timer", "button"), STAGES, ids=NAMES)
def test_the_hosts_button_and_the_timer_at_once_move_the_stage_on_once(
    make_night: Any, stage: str, timer: str, button: str
) -> None:
    night = played_to(make_night, stage)
    host = APIClient()
    host.force_authenticate(user=night.host)
    url = reverse(f"onuw:{button}", kwargs={"game_id": str(night.game.id)})
    body = {"stage": current_stage(night.game.id)}

    with night.committed(), the_timer_wins(night, timer):
        answer = host.post(url, body, format="json")

    after = [*NAMES, None][NAMES.index(stage) + 1]
    assert stage_name(night.refresh()) == after
    told = Counter(event["type"] for event in night.broadcasts())
    assert set(told.values()) == {1}, f"the table was told twice: {told}"
    assert answer.status_code == status.HTTP_409_CONFLICT
    assert answer.json()["code"] == WRONG_STAGE_CODE
