"""Shared fixtures for the ONUW tests.

``make_night`` builds a ``Night`` (see test_night_windows.py) on a table seated by the
one game builder (``seat_game``, seating.py): a game driven through the real service
and API layers, with channel-layer sends and timer scheduling recorded
(``night.recorder``, ``night.scheduled``) instead of run, and every on-commit callback
run as it would be after a real commit.
"""

import functools
from typing import Any
from unittest.mock import patch

import pytest

from apps.core import timers
from apps.onuw.models import Phase
from tests.onuw.picking import CENTER, TABLE
from tests.onuw.scheduling import scheduling
from tests.onuw.seating import SEED
from tests.onuw.test_night_windows import Night, _Recorder


@pytest.fixture
def make_night(db, django_capture_on_commit_callbacks):
    """Factory for a Night; channel layer and timers are recorded, not run.
    ``phase``, ``wave`` and ``seed`` go to ``seat_game``, the rest are the game's
    settings."""
    recorder = _Recorder()
    scheduled: list[tuple[str, float, Any]] = []

    def fake_schedule(key, delay, job, params=None, *, unless_sooner=False):
        # Record the timer; calling the callback runs the job as a firing would.
        scheduled.append(
            (key, delay, functools.partial(timers.run_job_quietly, job, params))
        )

    mock_layer = type("Layer", (), {"group_send": recorder.group_send})()
    with (
        patch("apps.core.effects.get_channel_layer", return_value=mock_layer),
        patch("apps.core.effects.async_to_sync", side_effect=lambda f: f),
        scheduling(fake_schedule),
    ):

        def factory(
            roles: dict[str, str],
            center: list[str] | None = None,
            *,
            phase: str = Phase.NIGHT,
            wave: int = 0,
            seed: int = SEED,
            **settings: Any,
        ) -> Night:
            # Defaults: no minimum length and no fixed Doppelganger window, so
            # windows close as soon as every phone with a choice has chosen. Tests
            # of those rules set them explicitly.
            merged = {
                "roles": {},
                "night_min_window_seconds": 0,
                "night_doppelganger_window_seconds": 0,
                **settings,
            }
            return Night(
                roles,
                center or ["Villager", "Tanner", "Hunter"],
                merged,
                recorder,
                scheduled,
                django_capture_on_commit_callbacks,
                phase=phase,
                wave=wave,
                seed=seed,
            )

        yield factory


@pytest.fixture
def open_night(make_night):
    """A timed night whose first window is open (``picking.TABLE`` unless given roles):
    the Doppelganger's when her card is dealt."""

    def factory(roles: dict[str, str] = TABLE, **settings: Any) -> Night:
        merged = {
            "night_wave_seconds": 60,
            "night_doppelganger_window_seconds": 15,
            "discussion_seconds": 300,
            "voting_seconds": 120,
            **settings,
        }
        night = make_night(roles, CENTER, **merged)
        night.start()
        return night

    return factory
