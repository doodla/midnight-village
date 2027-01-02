"""
Rebuilding the timers of running games.

A timer can be lost: the memory backend's with the process, a queue message with a
failed send. ``ensure_timers`` puts back what one game should have now (called from
``GET /me/``, so a phone that is looking repairs its own game); ``recover_timers`` does
it for every running game at start-up. Both work out the plan from the game's state
alone: what should be scheduled, for when.

This module uses the game's rules from the service's layers (each such call is
written ``<module>.<name>``), and opens a night that never started through
``night_flow``; no layer depends on this module
(``tests/onuw/test_module_directions.py``).
"""

from __future__ import annotations

import logging
import threading
from datetime import timedelta
from typing import Any

from django.conf import settings as django_settings
from django.db import DatabaseError
from django.db.models.functions import Now
from django.utils import timezone

from apps.core import host, timers

from . import (
    basics,
    look_stage,
    night_asks,
    night_flow,
    night_window,
    presence,
    readiness,
    voting,
)
from .models import Game, Phase, PlayerRole
from .protocol import NIGHT_WINDOWS, in_look_stage

logger = logging.getLogger(__name__)

# Phases that run on a clock (and so need a timer to move on).
TIMED_PHASES = (Phase.NIGHT, Phase.DISCUSSION, Phase.VOTING)

# After a restart no phone is connected yet. A rebuilt timer ends its stage no sooner
# than this from now, so phones can reconnect before the vote is revealed or the night
# closes; a shown clock with less than this left is moved to this long from now, one
# that has run out never is.
RECOVERY_RECONNECT_ALLOWANCE_SECONDS = 15


def _grant_reconnect_allowance(game: Game) -> None:
    """Give a rebuilt timer room for phones to reconnect.

    If the game's deadline is closer than the allowance, move it to
    now + RECOVERY_RECONNECT_ALLOWANCE_SECONDS and persist it (so clients show
    the right countdown), updating ``game`` in place. A deadline that has passed
    stays: phones show zero, and a clock at zero never goes back up (the timer alone
    is late, ``_seconds_to_rebuilt_end``). The extension depends only
    on the clock and the stored deadline, never on what any player did, so it is
    the same for every game state (including the fixed Doppelganger window,
    whose length therefore still says nothing about her). Compare-and-set: if
    another worker already moved it, take its value. A clock that ends nothing is left
    alone.
    """
    deadline = basics.clock_zero(game)
    if deadline is None:
        return
    now = timezone.now()
    floor = now + timedelta(seconds=RECOVERY_RECONNECT_ALLOWANCE_SECONDS)
    if deadline <= now or deadline >= floor:
        return
    moved = Game.objects.filter(
        id=game.id,
        phase=game.phase,
        current_wave=game.current_wave,
        phase_deadline=deadline,
    ).update(phase_deadline=floor, updated_at=now)
    if moved:
        game.phase_deadline = floor
    else:
        game.phase_deadline = (
            Game.objects.filter(id=game.id)
            .values_list("phase_deadline", flat=True)
            .first()
        )


def _seconds_to_rebuilt_end(game: Game) -> float | None:
    """How long a rebuilt timer waits before it ends the open stage: until its real
    end, and never less than phones need to reconnect. None: no clock ends it."""
    ends_in = basics.seconds_to_end(game)
    if ends_in is None:
        return None
    return max(ends_in, float(RECOVERY_RECONNECT_ALLOWANCE_SECONDS))


# A night still at window 0 after this long has not "just started": it is stuck.
NIGHT_START_STUCK_SECONDS = 15


def _night_start_is_stuck(game: Game) -> bool:
    """True if the game was created more than NIGHT_START_STUCK_SECONDS ago (by
    the database clock) and its night still has no window."""
    return Game.objects.filter(
        pk=game.pk,
        phase=Phase.NIGHT,
        current_wave=0,
        created_at__lt=Now() - timedelta(seconds=NIGHT_START_STUCK_SECONDS),
    ).exists()


def timer_prefixes(game: Game) -> tuple[str, ...]:
    """Key prefixes of every timer belonging to a game or its lobby, whose host may go
    while every phone is in the game (for a scoped sweep)."""
    lobby = host.timer_prefixes(game.lobby_id)
    return (f"{game.id}:", f"presence:game:{game.id}:", *lobby)


def _night_timer_plan(game: Game) -> tuple[float, dict[str, Any]] | None:
    """(delay, callback) for the open night window's one timer, or None.

    Normally the window's end (``_seconds_to_rebuilt_end``). If everyone it waits
    for is done and the window may close, the close is due at its minimum length
    instead, or at the visible zero while a question is open (that is what the lost
    "deferred close" timer was for; it re-checks when it fires); a window whose
    minimum has passed is due at once. Once the shown clock has run out, or while no
    clock ends the window, phones that have just dropped count as dropped: the early
    close's re-check would put back an end due before they return, or nothing at all,
    at every read. The Doppelganger's window only ever has its deadline. A window with
    no end and nothing to close has no timer: only the host moves it.
    """
    window = game.current_wave
    end_delay = _seconds_to_rebuilt_end(game)
    shown = game.phase_deadline
    ran_out = not basics.clock_ends_stages(game) or (
        shown is not None and shown <= timezone.now()
    )
    ready_delay: float | None = None
    if night_window.closes_when_done(game, window):
        prs = readiness._player_roles(game)
        if readiness._night_ready_to_close(game, prs, ignore_recent_drops=not ran_out):
            ready_delay = night_asks.early_close_delay(game, prs)
    delays = [d for d in (end_delay, ready_delay) if d is not None]
    if not delays:
        return None
    delay = min(delays)
    # The early (minimum-length) close re-checks readiness when it fires; the
    # end's timer closes unconditionally.
    closes_early = ready_delay is not None and (
        end_delay is None or ready_delay < end_delay
    )
    return delay, basics._window_job_params(game, window, deferred=closes_early)


def _phase_timer_plan(
    game: Game,
) -> tuple[str, float, str, dict[str, Any]] | None:
    """(key, delay, job, params) for the timer the game's stored state calls for.

    Only asked for when the timer is missing (after a restart, or lost), so a
    nearly due deadline is first given the reconnect allowance.
    """
    _grant_reconnect_allowance(game)
    if game.phase == Phase.NIGHT and game.current_wave in NIGHT_WINDOWS:
        key = basics._window_timer_key(game, game.current_wave)
        plan = _night_timer_plan(game)
        return None if plan is None else (key, plan[0], "night_window", plan[1])
    delay = _seconds_to_rebuilt_end(game)
    if delay is None:
        return None
    if in_look_stage(game):
        return (
            look_stage._look_timer_key(game),
            delay,
            "card_look",
            {"game_id": str(game.id)},
        )
    if game.phase == Phase.DISCUSSION:
        return (
            f"{game.id}:discussion",
            delay,
            "discussion_deadline",
            {"game_id": str(game.id)},
        )
    if game.phase == Phase.VOTING:
        return (
            f"{game.id}:voting",
            delay,
            "voting_deadline",
            {"game_id": str(game.id)},
        )
    return None


def _stage_can_end(game: Game, prs: list[PlayerRole]) -> bool:
    """Nothing holds the open stage any more, so it should have ended already."""
    if game.phase == Phase.VOTING:
        return readiness._votes_ready(game, prs)
    if in_look_stage(game):
        return voting._counted_ready(game, readiness.look_progress(game, prs), prs)
    if game.phase == Phase.DISCUSSION:
        return voting._counted_ready(game, readiness.talk_progress(game, prs), prs)
    return (
        night_window.closes_when_done(game, game.current_wave)
        and night_asks.early_close_delay(game, prs) == 0
        and readiness._night_ready_to_close(game, prs)
    )


def _drops_to_time(game: Game, prs: list[PlayerRole]) -> list[PlayerRole]:
    """The dropped players whose grace timer still has something to do.

    A drop already evaluated and told (``readiness.drop_is_told``) has none: while
    nothing changes it is not timed again. The exception is a stage that should
    have ended and has not: the firing ends it, whoever else has just dropped.
    A phone heard lately without a socket has none yet. Asks the database nothing
    unless a timer is due: a player with a stamp has no socket.
    """
    now = timezone.now()
    dropped = [
        pr
        for pr in prs
        if pr.disconnected_at is not None and not readiness.heard_lately(pr, now)
    ]
    if not dropped or readiness._grace_seconds(game) <= 0:
        return []
    # One held is due as soon as somebody is there (not a read beside a dead socket): its
    # time starts again then, not when the next tap asks whether the stage can end.
    somebody = len(dropped) < len(prs)
    due = [
        pr
        for pr in dropped
        if not readiness.drop_is_told(pr) or (somebody and readiness.is_held(pr))
    ]
    if len(due) < len(dropped):
        for pr in prs:
            # The attribute presence.annotate sets on a row.
            pr.is_connected = pr.disconnected_at is None  # ty: ignore[missing-attribute]
            # Somebody reads or beats: the timer this plans asks again, under the lock.
            pr.is_silent = False  # ty: ignore[missing-attribute]
        if _stage_can_end(game, prs):
            due = dropped
    return presence.annotate(due, game.id) if due else []


def ensure_timers(game: Game, player_roles: list[PlayerRole] | None = None) -> None:
    """Make sure the timers the game's stored state calls for are registered.

    Re-creates, if missing: the phase / night-window timer (an overdue end
    fires within the reconnect allowance, not never), the deferred "everyone has
    acted but the minimum length has not passed" close, and the grace timers of
    dropped players that still have something to do (``_drops_to_time``). Cheap when the
    timers are already registered: no database access beyond ``player_roles`` if
    given. (A night that never opened its first window is only repaired by
    recover_timers at start-up, never lazily.)
    """
    if game.phase not in TIMED_PHASES:
        return
    looking = in_look_stage(game)
    if game.phase == Phase.NIGHT and game.current_wave not in NIGHT_WINDOWS:
        # A committed night whose first window never opened (the instance died
        # between creating the game and opening it): open it, once the game has
        # had time to open on its own. start_night_phase is idempotent under
        # the Game lock, so a race with the starter is harmless. A night in the
        # look stage (it has a deadline) is not stuck: it is waiting for the taps.
        if not looking:
            if game.current_wave == 0 and _night_start_is_stuck(game):
                night_flow.start_night_phase(game)
            return

    if looking:
        plan_key = look_stage._look_timer_key(game)
    elif game.phase == Phase.NIGHT:
        plan_key = basics._window_timer_key(game, game.current_wave)
    else:
        plan_key = f"{game.id}:{game.phase}"
    if not timers.is_scheduled(plan_key):
        if looking and voting._stage_is_ready(game):
            # Everyone present had looked (a grace period ended while nothing was
            # running): the stage is over, not waiting for a timer.
            night_flow.start_night_phase(game)
            return
        plan = _phase_timer_plan(game)
        if plan is not None:
            key, delay, job, params = plan
            timers.schedule(key, delay, job, params)

    if game.phase in readiness.GRACE_PHASES:
        prs = (
            player_roles if player_roles is not None else readiness._player_roles(game)
        )
        for user_id, delay in readiness._grace_timer_plan(
            game, _drops_to_time(game, prs), include_expired=True
        ):
            key = readiness._grace_timer_key(game.id, user_id)
            if not timers.is_scheduled(key):
                timers.schedule(
                    key,
                    delay,
                    "grace_expired",
                    {"game_id": str(game.id), "user_id": user_id},
                )


def recover_timers() -> int:
    """Rebuild every running game's timers after a server start (memory backend
    only). Returns the number of games looked at.

    Presence is NOT reset: socket rows left by the dead process go stale (no
    heartbeat) and the presence checks re-armed from the table notice them, so
    a player whose phone reconnects within seconds is never marked gone. Each
    game in night / discussion / voting gets its timers back via ensure_timers
    (a night stuck before its first window is opened), then whatever else is
    stored but not armed in this process is re-armed from the table.
    """
    logger.info(
        "Start-up recovery (memory timer backend): re-arming timers from the "
        "database. Presence is not reset; socket rows that went stale are noticed "
        "by their presence checks. Only ONE server process is supported with this "
        "backend: its timers live in this process (use ONUW_TIMER_BACKEND="
        "vercel_queue for several instances)."
    )
    from apps.core import host

    host.ensure_timers_after_restart()
    count = 0
    for game in Game.objects.filter(phase__in=TIMED_PHASES):
        count += 1
        try:
            if (
                game.phase == Phase.NIGHT
                and game.current_wave == 0
                and not in_look_stage(game)
            ):
                # Crashed between creating the game and opening its first
                # window: open it now (a no-op if another worker already did).
                # A look stage is not that: ensure_timers rebuilds its backstop.
                night_flow.start_night_phase(game)
            else:
                ensure_timers(game)
        except Exception:
            logger.exception("Could not recover timers for game %s", game.id)
    # Whatever else is stored but not armed in this process (presence checks,
    # timers of games that are no longer running: their jobs are no-ops).
    timers.rearm_from_table()
    return count


def run_startup_recovery() -> None:
    """Recover timers once, at real server start (called from the ASGI module).

    Skipped when ONUW_RECOVER_TIMERS_ON_START is False (the test settings), and
    never allowed to stop the server from starting: an unmigrated or
    unreachable database just means there is nothing to recover yet.

    The work runs in a short-lived thread that is joined here. An ASGI server
    may import the application inside a running event loop, where Django
    refuses synchronous database access (SynchronousOnlyOperation); a plain
    thread has no running loop, so this works the same either way. The thread's
    own database connections are closed when it ends.
    """
    if not getattr(django_settings, "ONUW_RECOVER_TIMERS_ON_START", True):
        return
    if timers.backend() == timers.BACKEND_QUEUE:
        # No process owns timers there: a queue message fires each one, and
        # any instance starting or stopping at any time must change nothing.
        return

    def _run() -> None:
        from django.db import connections

        try:
            recovered = recover_timers()
        except DatabaseError:
            logger.warning("Timer recovery skipped: database not ready.", exc_info=True)
        except Exception:
            logger.exception("Timer recovery failed.")
        else:
            logger.info("Timer recovery looked at %d running game(s).", recovered)
        finally:
            connections.close_all()

    thread = threading.Thread(target=_run, name="onuw-timer-recovery", daemon=True)
    thread.start()
    thread.join(timeout=60)
    if thread.is_alive():
        logger.warning("Timer recovery is still running after 60 seconds; carrying on.")
