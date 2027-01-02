"""
What every part of the game service stands on.

The table's lengths and their defaults, the one error a second action raises, the
helpers that run a side effect only after the transaction commits, the keys and
params of the night's timers, whether a clock ends the open stage and when
(``clock_ends_stages``, ``stage_ends_at``), and the engine's view of a stored game
(``build_game_state``). Nothing here moves a game on, and nothing here imports another
part of the service.
"""

from __future__ import annotations

import logging
from collections.abc import Callable, Iterable
from datetime import datetime, timedelta
from typing import Any

from django.utils import timezone

from apps.core import effects

from .engine.state import GameState
from .engine.validation import (
    LENGTH_DEFAULTS,
    as_played,
    host_moves_on,
    is_valid_timer_value,
    max_seconds_for,
)
from .models import Game, PlayerRole
from .protocol import W2, stage_name

logger = logging.getLogger(__name__)


class AlreadyActedError(Exception):
    """Raised when a player tries to act again after already submitting."""


# Default maximum length of a night window (seconds). 0 disables the timer.
DEFAULT_NIGHT_WAVE_SECONDS = LENGTH_DEFAULTS["night_wave_seconds"]


# Default minimum length of a night window (seconds). A window never closes
# sooner than this after it opened, so a fast window gives nothing away.
DEFAULT_NIGHT_MIN_WINDOW_SECONDS = LENGTH_DEFAULTS["night_min_window_seconds"]


# Exact length of window 1 (the Doppelganger's), whatever happens in it. 0
# turns the fixed length off: window 1 then behaves like any other window.
DEFAULT_NIGHT_DOPPELGANGER_WINDOW_SECONDS = LENGTH_DEFAULTS[
    "night_doppelganger_window_seconds"
]


DEFAULT_NIGHT_EXTRA_SECONDS = LENGTH_DEFAULTS["night_extra_seconds"]


# How long a player's phone may be disconnected before the game stops waiting
# for them at night and in the vote (0 turns the feature off, or is this default
# while the host moves the game on: ``as_played``).
DEFAULT_DISCONNECT_GRACE_SECONDS = LENGTH_DEFAULTS["disconnect_grace_seconds"]


# The talk and the vote when the table sets no length; no look stage unless set.
# Every default is the rule table's (``engine.validation.LENGTH_DEFAULTS``).
DEFAULT_DISCUSSION_SECONDS = LENGTH_DEFAULTS["discussion_seconds"]


DEFAULT_VOTING_SECONDS = LENGTH_DEFAULTS["voting_seconds"]


DEFAULT_CARD_LOOK_SECONDS = LENGTH_DEFAULTS["card_look_seconds"]


def get_timer_seconds(game: Game, key: str, default: int) -> int:
    """Read a timer duration from game settings.

    Returns default if the key is not set or the stored value is not a valid
    number of seconds (settings are validated on the way in, but a bad row must
    never be able to crash a window close).
    """
    return get_timer_value(game.settings, key, default)


def get_timer_value(settings: Any, key: str, default: int) -> int:
    """A timer duration from a settings dict (``get_timer_seconds``'s rule), as the
    table plays it (``as_played``)."""
    stored = settings.get(key, default) if isinstance(settings, dict) else default
    valid = is_valid_timer_value(stored, max_seconds_for(key))
    return as_played(settings, key, stored if valid else default, default)


def night_extra_seconds(game: Game) -> int:
    """The table's extra night time, as this game plays it and as phones are told."""
    return get_timer_seconds(game, "night_extra_seconds", DEFAULT_NIGHT_EXTRA_SECONDS)


def clock_ends_stages(game: Game) -> bool:
    """Whether a clock may end a stage of this game: not while the host moves it on
    (the table's switch ``host_moves_on``).

    The ONE place that knows. With the switch on, ``clock_zero`` and ``stage_ends_at``
    answer None as for a stage with no clock, so nothing arms, restores or rebuilds an
    end; the jobs of timers set all the same ask here (``services``).
    """
    return not host_moves_on(game.settings)


def clock_zero(game: Game) -> datetime | None:
    """When the shown clock reaches a zero that means something to the game, or None:
    no clock, or one that is only looked at. (Phones are shown ``phase_deadline``.)"""
    return game.phase_deadline if clock_ends_stages(game) else None


def stage_ends_at(game: Game) -> datetime | None:
    """When the clock really ends the stage ``game`` is in, or None: never.

    The ONE answer, for everything that arms, re-arms or judges a stage's end.
    ``phase_deadline`` is only the clock phones are shown: window 2 stays open the
    table's extra night time (``night_extra_seconds``) after it, every other stage
    ends at it, and with ``host_moves_on`` none does.
    """
    shown = clock_zero(game)
    if shown is None or stage_name(game) != W2:
        return shown
    return shown + timedelta(seconds=night_extra_seconds(game))


def seconds_to_end(game: Game, now: datetime | None = None) -> float | None:
    """Seconds from ``now`` until ``stage_ends_at`` (0 when it has passed), or None
    when no clock ends the stage. A stage that opens passes its own opening time."""
    ends_at = stage_ends_at(game)
    if ends_at is None:
        return None
    return max(0.0, (ends_at - (now or timezone.now())).total_seconds())


def _schedule_end_after_commit(
    game: Game,
    key: str,
    job: str,
    params: dict[str, Any],
    now: datetime | None = None,
) -> None:
    """Once the transaction commits, arm the timer that ends the open stage; none
    when no clock ends it."""
    delay = seconds_to_end(game, now)
    if delay is not None:
        _schedule_after_commit(key, delay, job, params)


def _window_timer_key(game: Game, window: int) -> str:
    return f"{game.id}:wave:{window}"


_after_commit = effects.after_commit


_send_after_commit = effects.send_after_commit


_schedule_after_commit = effects.schedule_after_commit


_schedule_all_after_commit = effects.schedule_all_after_commit


_cancel_after_commit = effects.cancel_after_commit


# Every person's own view of a game, each on their own group (``own_view``),
# plugged in when the app is ready (``apps.py``): it stands on the serializers,
# which this bottom layer cannot import.
own_views: (
    Callable[[Any, effects.Messages], tuple[effects.Messages, effects.Messages]] | None
) = None


def _send_stage_after_commit(
    game: Game, messages: list[tuple[str, dict[str, Any]]]
) -> None:
    """Tell the table a stage opened (``messages``, the group events) once the
    transaction commits, every person's own view FIRST in the same batch: a phone
    that holds the new stage when the group event comes reads nothing
    (``own_view``). Called by every stage opening after the deal: each night
    window, the talk, the vote, the results."""
    game_id = game.id

    def build(table: effects.Messages) -> tuple[effects.Messages, effects.Messages]:
        if own_views is None:
            logger.error("No own-view builder is plugged in: game %s", game_id)
            return [], table
        return own_views(game_id, table)

    effects.send_built_after_commit(build, messages, what="own views")


def _window_job_params(game: Game, window: int, *, deferred: bool = False) -> dict:
    return {"game_id": str(game.id), "wave": window, "deferred": deferred}


# The practice players' driver, plugged in when the app is ready (``apps.py``):
# ``practice`` stands on the whole service, so this bottom layer cannot import it.
practice_driver: Callable[[Any], None] | None = None


def _practice_after_commit(game: Game) -> None:
    """Once the transaction that opened a stage commits, the practice players act
    in it (``apps/onuw/practice.py``: the same requests a phone sends, at once).
    Called by every stage opening: the look, each night window, the talk, the
    vote."""
    game_id = game.id

    def run() -> None:
        if practice_driver is None:
            # the app plugs it in when it is ready: without it the practice
            # players would quietly stop acting
            logger.error("No practice driver is plugged in: game %s", game_id)
            return
        practice_driver(game_id)

    _after_commit(run)


def build_game_state(game: Game) -> GameState:
    """
    Build an engine GameState from DB models.

    Reads all PlayerRole rows for the game and constructs the immutable
    state snapshot the engine needs.
    """
    return game_state_from(game, game.player_roles.all())


def game_state_from(game: Game, prs: Iterable[PlayerRole]) -> GameState:
    """``build_game_state`` from rows the caller has just read (all of the game's)."""
    player_roles: dict[int, str] = {}
    original_roles: dict[int, str] = {}
    doppelganger_copied: dict[int, str] = {}

    for pr in prs:
        player_roles[pr.user_id] = pr.current_role
        original_roles[pr.user_id] = pr.original_role
        if pr.original_role == "Doppelganger" and pr.night_action_data.get(
            "copied_role"
        ):
            doppelganger_copied[pr.user_id] = pr.night_action_data["copied_role"]

    return GameState(
        player_roles=player_roles,
        center_cards=list(game.center_cards),
        original_roles=original_roles,
        doppelganger_copied_role=doppelganger_copied,
    )
