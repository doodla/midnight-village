"""Timers recorded instead of armed: the one stand-in for scheduling one or several."""

from __future__ import annotations

from collections.abc import Callable, Generator
from contextlib import contextmanager
from unittest.mock import patch

from apps.core import timers


@contextmanager
def scheduling(schedule: Callable[..., None]) -> Generator[None]:
    """Hand every timer to ``schedule(key, delay, job, params)``, whether the code
    schedules it alone or with others."""

    def schedule_all(plans: list[timers.Plan]) -> None:
        for plan in plans:
            schedule(*plan)

    with (
        patch("apps.core.timers.schedule", side_effect=schedule),
        patch("apps.core.timers.schedule_all", side_effect=schedule_all),
    ):
        yield
