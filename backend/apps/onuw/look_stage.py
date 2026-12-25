"""
The look stage: everyone reads their own card before the night's first window.

Its length, its clock and its start (the deal's last step, ``night_flow.begin_night``).
It ends when everyone has looked (``voting.set_ready``), when its backstop timer fires
or when the host moves on: each opens the first window (``night_flow``).
"""

from __future__ import annotations

from datetime import timedelta

from django.utils import timezone

from apps.core import timers
from apps.core.practice import is_practice

from . import basics, readiness
from .models import Game, PlayerRole


def _look_timer_key(game: Game) -> str:
    return f"{game.id}:look"


def look_seconds(game: Game) -> int:
    """How long the table looks at its cards before the night (0: no look stage)."""
    return basics.get_timer_seconds(
        game, "card_look_seconds", basics.DEFAULT_CARD_LOOK_SECONDS
    )


def set_look_clock(game: Game) -> None:
    """Set the look stage's clock, if the game has one, on a game about to be stored:
    it is stored with it."""
    seconds = look_seconds(game)
    if seconds > 0:
        opened_at = timezone.now()
        # ``night_window_opened_at`` is the open time of whichever stage is open
        # (look, a night window, talk, vote): ``/me/`` ``stage_started_at``.
        game.night_window_opened_at = opened_at
        game.phase_deadline = opened_at + timedelta(seconds=seconds)


def _start_look_stage(
    game: Game, dealt: list[PlayerRole], deal_timers: list[timers.Plan]
) -> None:
    """Hold the night at window 0 until everyone has looked at their card, or the
    backstop fires, or the host moves on. Shows nothing about roles. The clock is
    already stored (``set_look_clock``). ``dealt``: the game's rows as
    ``_player_roles`` reads them; ``deal_timers`` are scheduled with the backstop."""
    ends_in = basics.seconds_to_end(game, now=game.night_window_opened_at)
    look = (
        []
        if ends_in is None
        else [
            timers.Plan(
                _look_timer_key(game), ends_in, "card_look", {"game_id": str(game.id)}
            )
        ]
    )
    basics._schedule_all_after_commit([*look, *deal_timers])
    progress = readiness.look_progress(game, dealt)
    basics._send_after_commit([(f"game_{game.id}", {"type": "progress", **progress})])
    if any(is_practice(pr.user) for pr in dealt):
        basics._practice_after_commit(game)
