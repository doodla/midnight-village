"""
Phones coming and going during a game.

Registering a socket, noticing one that left (cleanly or silently), the grace
period for a dropped player, and what the game does when someone is gone for good:
the night's window, the talk or the vote stops waiting for them.
"""

from __future__ import annotations

import logging
import uuid
from collections.abc import Callable
from datetime import timedelta
from typing import Any

from django.db import transaction
from django.db.models import F, JSONField, Value
from django.db.models.expressions import CombinedExpression
from django.db.models.functions import Now
from django.utils import timezone

from apps.core import timers
from apps.onuw import presence

from . import basics, night_flow, readiness, voting
from .models import LEFT_THE_TABLE, Game, Phase, PlayerRole, SocketPresence
from .protocol import (
    NIGHT_WINDOWS,
    in_look_stage,
)

logger = logging.getLogger(__name__)


class NoSeatError(Exception):
    """The player left the table during this game: no socket of theirs is counted."""


def _evaluate_presence(
    game: Game,
    *,
    announce: bool = True,
    then: Callable[[], None] | None = None,
    prs: list[PlayerRole] | None = None,
) -> None:
    """Re-check whether the look stage / the night window / the talk / the vote can
    now proceed.

    The caller holds the Game row lock. Called when a grace period ends, and when
    a phone comes back. If the stage stays open, ``announce`` tells the table the
    count again (``needed`` and who is pending may have changed). ``then`` runs
    after the commit, once whatever there was to tell is sent. ``prs``: the game's
    rows as ``_player_roles`` read them, when the caller has.
    """
    if prs is None:
        prs = readiness._player_roles(game)
    prs = readiness.settle(game, prs)
    count = None
    if game.phase == Phase.NIGHT and game.current_wave in NIGHT_WINDOWS:
        night_flow._advance_if_ready(game, prs)
    elif in_look_stage(game) or game.phase == Phase.DISCUSSION:
        progress = readiness.stage_progress(game, prs)
        if not voting._advance_if_counted_ready(game, progress, prs):
            count = progress
    elif game.phase == Phase.VOTING:
        if readiness._votes_ready(game, prs):
            voting.reveal_votes(game, prs)
        else:
            count = readiness.vote_progress(game, prs)
    basics._send_after_commit(
        [(f"game_{game.id}", {"type": "progress", **count})]
        if count and announce
        else [],
        then=then,
    )


def _asked_with(entry: dict[str, str]) -> CombinedExpression:
    """``asked`` with ``entry`` added by the database: the phone's taps stay."""
    return CombinedExpression(
        F("asked"),
        "||",
        Value(entry, output_field=JSONField()),
        output_field=JSONField(),
    )


def _note_drop(pr: PlayerRole, mark: str) -> None:
    """Remember of this drop that its grace period is dealt with (``GONE_TOLD``), so
    ``ensure_timers`` does not plan its timer again, or ran out with nobody there
    (``HELD``). One statement on one row, no Game lock: it adds
    its key and leaves the phone's taps in ``asked``, and writes nothing when the
    player came back meanwhile."""
    if pr.disconnected_at is None:
        return
    PlayerRole.objects.filter(pk=pr.pk, disconnected_at=pr.disconnected_at).update(
        asked=_asked_with({mark: pr.disconnected_at.isoformat()})
    )


def _note_drops_told(drops: list[PlayerRole]) -> None:
    for pr in drops:
        _note_drop(pr, readiness.GONE_TOLD)


def _grace_expired(game_id: Any, user_id: int) -> None:
    """Timer callback: a dropped player's grace period has run out, or (a group of
    ``readiness.DEAL_GROUPS``) that of its people who have not opened the game."""
    try:
        with transaction.atomic():
            try:
                game = Game.objects.select_for_update().get(id=game_id)
            except Game.DoesNotExist:
                return
            if game.phase not in readiness.GRACE_PHASES:
                return
            rows = PlayerRole.objects.filter(game=game)
            drops = list(
                rows.filter(disconnected_at=readiness.deal_stamp(game, user_id))
                if user_id in readiness.DEAL_GROUPS
                else rows.filter(user_id=user_id)
            )
            if not drops:
                return
            pr = drops[0]
            now = timezone.now()
            if readiness.heard_lately(pr, now):
                return  # It reads: ``ensure_timers`` times it once it has stopped.
            away = readiness._seconds_disconnected(game, pr, now)
            if away is None:
                return  # Reconnected (or never dropped): keep waiting for them.
            remaining = readiness._grace_seconds(game) - away
            if remaining > 0:
                # Fired a hair early (timer and wall clocks differ): try again.
                basics._schedule_after_commit(
                    readiness._grace_timer_key(game_id, user_id),
                    remaining,
                    "grace_expired",
                    {"game_id": str(game_id), "user_id": user_id},
                )
                return
            prs = readiness._player_roles(game)
            if readiness.nobody_here(game, prs):
                for drop in drops:
                    if not readiness._never_opened(game, drop):
                        _note_drop(drop, readiness.HELD)
            untold = [pr for pr in drops if not readiness.drop_is_told(pr)]
            _evaluate_presence(
                game,
                announce=bool(untold),
                prs=prs,
                then=lambda: _note_drops_told(untold),
            )
    except Exception:
        logger.exception(
            "Grace-period callback failed for game %s player %s", game_id, user_id
        )
        raise  # the timer job: fire() rolls back and keeps the row for a retry


def _lock_game_and_player(
    game_id: Any, user_id: int
) -> tuple[Game | None, PlayerRole | None]:
    """Lock the Game row, then the player's row (the order used everywhere)."""
    game = Game.objects.select_for_update().filter(id=game_id).first()
    if game is None:
        return None, None
    pr = (
        PlayerRole.objects.select_for_update()
        .filter(game=game, user_id=user_id)
        .first()
    )
    return game, pr


def _new_channel_name() -> str:
    """A unique stand-in for a channel name (callers without a real socket)."""
    return f"direct.{uuid.uuid4().hex}"


def register_connection(
    game_id: Any, user_id: int, channel_name: str | None = None
) -> bool:
    """A game socket opened for this player (sync; call from the consumer).

    Inserts the socket's row under row locks. If the player had no fresh row
    before, this is "coming back": it cancels any grace timer, tells the table
    the player is back, and re-checks whether the game can now proceed (at night
    the player no longer holds the window open by being inside their grace period;
    in the talk only one who was away). The first one back at
    a table nobody was at gives everyone else their grace period again
    (``readiness._wait_again_for_those_behind``). Also makes sure a presence check is pending for
    this player. Returns True if the player just went from offline to online. Raises
    NoSeatError, with nothing changed, for one who left the table during this game.
    """
    channel_name = channel_name or _new_channel_name()
    with transaction.atomic():
        game, pr = _lock_game_and_player(game_id, user_id)
        if game is None or pr is None:
            return False
        if pr.has_left:
            raise NoSeatError
        newest = presence.sweep(
            SocketPresence.objects.filter(game=game, user_id=user_id)
        )
        # A reconnect should not hold the vote's game lock through a
        # lookup, nested savepoints and an insert. Channel names are unique.
        SocketPresence.objects.bulk_create(
            [
                SocketPresence(
                    channel_name=channel_name,
                    user_id=user_id,
                    game=game,
                    connected_at=Now(),
                    last_seen=Now(),
                )
            ],
            update_conflicts=True,
            unique_fields=["channel_name"],
            update_fields=["user", "game", "connected_at", "last_seen"],
        )
        basics._after_commit(
            lambda: presence.ensure_check_timer("game", game_id, user_id)
        )
        if newest is not None:
            if newest > presence.silent_seconds():  # back before it was missed
                _go_on_with(game, user_id, was_gone=False, was_away=True)
            return False

        was_gone = readiness.grace_is_over(game, pr.disconnected_at)
        was_away = readiness.was_away(game, pr)
        # A timer of the deal's is for everyone in its group: it stays.
        own_timer = not readiness._never_opened(game, pr)
        if pr.disconnected_at is not None:
            pr.disconnected_at = None
            pr.save(update_fields=["disconnected_at"])
        if own_timer:
            basics._cancel_after_commit(readiness._grace_timer_key(game_id, user_id))
        basics._send_after_commit(
            [
                (
                    f"game_{game_id}",
                    {
                        "type": "player.presence",
                        "player_id": user_id,
                        "connected": True,
                    },
                )
            ]
        )
        _go_on_with(game, user_id, was_gone=was_gone, was_away=was_away)
        return True


def _go_on_with(game: Game, user_id: int, *, was_gone: bool, was_away: bool) -> None:
    """What the open stage makes of a phone whose socket just opened. Caller holds the
    Game lock. A failure never costs the connect."""
    if game.phase not in readiness.GRACE_PHASES or (
        game.phase == Phase.DISCUSSION and not was_away
    ):
        return
    try:
        with transaction.atomic():  # a savepoint
            if game.phase == Phase.DISCUSSION and was_gone:
                _back_at_the_talk(game, user_id)
            else:
                _back_at_a_stage(game, user_id, was_gone=was_gone, was_away=was_away)
    except Exception:
        logger.exception("Presence check failed for game %s", game.id)


def _back_at_a_stage(
    game: Game, user_id: int, *, was_gone: bool, was_away: bool
) -> None:
    """A phone is back at the look, the night or the vote, or at the talk inside its own
    grace period: go on if nothing holds the stage any more. Caller holds the Game lock.

    At a table where nobody else was here, everyone gone who had opened the game is
    waited for again first, whether or not anyone owes anything: at night that would
    tell of a card. One back inside its own grace period gives that once, so a phone
    that comes and goes does not hold a stage without a clock for good."""
    prs = readiness._player_roles(game)
    waits = (
        was_away
        and readiness._nobody_else_here(game, user_id, prs)
        and readiness._wait_again_for_those_behind(game, once=not was_gone)
    )
    if waits:
        prs = readiness._player_roles(game)
    _evaluate_presence(game, announce=was_gone or waits, prs=prs)


def _back_at_the_talk(game: Game, user_id: int) -> None:
    """A phone that was gone from the talk is back: end it if everyone it waits for is
    ready, else tell the table the count. Caller holds the Game lock."""
    count, _ = _count_for_one_back(game, user_id, readiness._player_roles(game))
    if not voting._advance_if_counted_ready(game, count):
        basics._send_after_commit([(f"game_{game.id}", {"type": "progress", **count})])


def _count_for_one_back(
    game: Game, user_id: int, prs: list[PlayerRole]
) -> tuple[dict[str, Any], list[PlayerRole]]:
    """The talk's count as a phone that was gone comes back, and the game's rows
    (``prs``, read again if they changed).

    The first phone back at a talk every phone had left may already be ready, or tap
    Ready at once, with the others seconds behind it. So everyone gone who had opened the
    game gets one more grace period first, and so they do whenever this return would end
    the talk: it waits for those who are not ready, and a vote that opens for them all."""
    count = readiness.talk_progress(game, prs)
    if (
        voting._counted_ready(game, count, prs)
        or readiness._nobody_else_here(game, user_id, prs)
    ) and readiness._wait_again_for_those_behind(game):
        prs = readiness._player_roles(game)
        count = readiness.talk_progress(game, prs)
    return count, prs


def opened_by_reading(game: Game, pr: PlayerRole) -> list[PlayerRole] | None:
    """The player's phone read the game (``GET /me/``) and has not opened its socket: it
    is here for now, as after a socket's beat (``readiness.note_life``); its socket ends
    the wait. If the table had stopped waiting for them, they are back
    (``_back_by_reading``), and the game's rows are returned when that read them.

    The write of one still waited for takes no Game lock, so the grace timer can run
    around it. Whether they were gone is therefore asked again AFTER the write: a timer
    that still saw them away saw it before the write, when their grace was over."""
    stamp = pr.disconnected_at
    if stamp is None:
        return None
    if readiness.grace_is_over(game, stamp):
        if readiness._no_socket_yet(game, pr):
            return _back_by_reading(game, pr)
        return None
    if _note_read(game, pr) and readiness.grace_is_over(game, stamp):
        return _back_by_reading(game, pr, noted=True)
    return None


def _note_read(game: Game, pr: PlayerRole) -> bool:
    """Store that this phone read. False when there is nothing to store, or its socket
    or another read came first."""
    stamp = pr.disconnected_at
    if not readiness.note_life(game, pr):
        return False
    return bool(
        PlayerRole.objects.filter(id=pr.id, disconnected_at=stamp).update(
            disconnected_at=pr.disconnected_at,
            asked=_asked_with({readiness.ONLY_READ: pr.asked[readiness.ONLY_READ]}),
        )
    )


def _back_by_reading(
    game: Game, pr: PlayerRole, *, noted: bool = False
) -> list[PlayerRole] | None:
    """A phone that was gone is back by a read (stored already if ``noted``): the same
    wait for those behind as when a socket opens, and the table is told the count. A
    stage that can end now is ended by its timer, not inside this read. Returns the
    game's rows.

    The Game lock comes before the write, so no timer finds this phone back and the
    others not waited for yet."""
    with transaction.atomic():
        locked = Game.objects.select_for_update().filter(id=game.id).first()
        if locked is None:
            return None
        prs = list(presence.with_silent(locked.player_roles.select_related("user")))
        for row in prs:
            # Under the Game lock a row with a stamp has no socket.
            row.is_connected = row.disconnected_at is None
        mine = next((row for row in prs if row.pk == pr.pk), None)
        if mine is None or mine.has_left:
            return None
        was_gone = noted or readiness.grace_is_over(locked, mine.disconnected_at)
        heard = noted or _note_read(locked, mine)
        pr.disconnected_at, pr.asked = mine.disconnected_at, mine.asked
        if not (was_gone and heard):
            return prs
        if locked.phase == Phase.DISCUSSION:
            count, prs = _count_for_one_back(locked, pr.user_id, prs)
        else:
            if (
                locked.phase in readiness.GRACE_PHASES
                and readiness._nobody_else_here(locked, pr.user_id, prs)
                and readiness._wait_again_for_those_behind(locked)
            ):
                prs = readiness._player_roles(locked)
            count = readiness.stage_progress(locked, prs)
        if count is not None:
            basics._send_after_commit(
                [(f"game_{game.id}", {"type": "progress", **count})]
            )
        return prs


def _game_went_offline(game: Game, pr: PlayerRole, user_id: int) -> None:
    """The player has no fresh socket left: stamp it, tell the table, start the
    grace timer. The ONE code path for a clean last-socket disconnect and for a
    silent death noticed by the presence check. Caller holds the locks."""
    dropped_at = timezone.now()
    pr.disconnected_at = dropped_at
    pr.save(update_fields=["disconnected_at"])
    _tell_gone(game, user_id)
    grace = readiness._grace_seconds(game)
    if game.phase in readiness.GRACE_PHASES and grace > 0:

        def start_grace() -> None:
            # Commit and the presence broadcast can take time. A reader may
            # even have repaired the timer while the broadcast was in flight.
            elapsed = max(0.0, (timezone.now() - dropped_at).total_seconds())
            timers.schedule(
                readiness._grace_timer_key(game.id, user_id),
                max(0.0, grace - elapsed),
                "grace_expired",
                {"game_id": str(game.id), "user_id": user_id},
                unless_sooner=True,
            )

        basics._after_commit(start_grace)


def _tell_gone(game: Game, user_id: int) -> None:
    gone = {"type": "player.presence", "player_id": user_id, "connected": False}
    basics._send_after_commit([(f"game_{game.id}", gone)])


def leave_the_game(game: Game, pr: PlayerRole) -> None:
    """The player left the table: gone at once, as if their grace period had just run
    out and been told. The caller holds the locks, then calls ``_evaluate_presence``."""
    # A timer of the deal's is for everyone in its group: it stays.
    if not readiness._never_opened(game, pr):
        basics._cancel_after_commit(readiness._grace_timer_key(game.id, pr.user_id))
    gone_since = timezone.now() - timedelta(seconds=readiness._grace_seconds(game))
    pr.disconnected_at = gone_since
    pr.asked = {**pr.asked, LEFT_THE_TABLE: True, **readiness.drop_mark(gone_since)}
    pr.save(update_fields=["disconnected_at", "asked"])
    _tell_gone(game, pr.user_id)


def back_in_the_game(game: Game, pr: PlayerRole) -> list[timers.Plan]:
    """One who left the table sits there again: waited for from now on, as one whose
    phone was gone and dropped again just now, and here by its reads until its socket
    opens, as after the deal. Returns the timer of that wait, where a
    stage can wait for them: theirs alone, as the leave cancelled the one before. Caller
    holds the locks."""
    now = timezone.now()
    pr.asked = {k: v for k, v in pr.asked.items() if k != LEFT_THE_TABLE}
    pr.save(update_fields=readiness.away_from(pr, now))
    grace = readiness._grace_seconds(game)
    timed = game.phase in readiness.GRACE_PHASES and grace > 0
    if game.phase == Phase.DISCUSSION:
        _back_at_the_talk(game, pr.user_id)
    elif game.phase in readiness.GRACE_PHASES:
        _back_at_a_stage(game, pr.user_id, was_gone=True, was_away=True)
    if not timed:
        return []
    key = readiness._grace_timer_key(game.id, pr.user_id)
    params = {"game_id": str(game.id), "user_id": pr.user_id}
    return [timers.Plan(key, grace, "grace_expired", params)]


def unregister_connection(
    game_id: Any, user_id: int, channel_name: str | None = None
) -> bool:
    """A game socket closed for this player (sync; call from the consumer).

    Deletes the socket's row (``channel_name``; without one, the player's
    newest row). When no fresh row is left, runs the went-offline path: stamps
    disconnected_at, tells the table, and (at night, in the talk or in the vote)
    starts the grace timer. Returns True if the player just went from online to
    offline.
    """
    with transaction.atomic():
        game, pr = _lock_game_and_player(game_id, user_id)
        if game is None or pr is None:
            return False
        rows = SocketPresence.objects.filter(game=game, user_id=user_id)
        counted, age = presence.take_out(rows, channel_name)
        if not counted:
            return False  # rejected, or already cleaned up
        if age is not None:
            presence.look_again("game", game.id, user_id, age)
            return False
        basics._cancel_after_commit(presence.check_key("game", game.id, user_id))
        _game_went_offline(game, pr, user_id)
        return True


def forget_connection(channel_name: str) -> None:
    """The socket of a player taken off the table closed: no drop to stamp or tell. Its
    row went with the take-off, unless a beat wrote it again meanwhile."""
    SocketPresence.objects.filter(channel_name=channel_name).delete()


def refresh_connection(game_id: Any, user_id: int, channel_name: str) -> bool:
    """Heartbeat of a game socket: bump ``last_seen`` and make sure a presence
    check is pending. A socket whose row was already removed (a long pause let
    the check clean it up) is re-registered, which is a real "coming back"
    (returns True then). Closes this thread's database connection: nothing is
    held open between beats."""
    try:
        updated = SocketPresence.objects.filter(channel_name=channel_name).update(
            last_seen=Now()
        )
        if not updated:
            return register_connection(game_id, user_id, channel_name)
        presence.ensure_check_timer("game", game_id, user_id)
        return False
    except NoSeatError:
        return False
    finally:
        timers.release_connections()


def check_game_presence(game_id: Any, user_id: int) -> bool:
    """The durable presence check of a (game, player) fired.

    A fresh socket row: all is well, re-arm for when it would go stale (no
    Game lock is taken). Only stale rows: the socket died silently, so (under
    the usual Game then PlayerRole locks, re-checking) delete them and run the
    same went-offline path as a clean disconnect. Returns True if the player
    went offline; the caller runs host handover AFTER committing.
    """

    rows = SocketPresence.objects.filter(game_id=game_id, user_id=user_id)
    age = presence.seconds_since_newest(rows)
    if age is None:
        return False  # a clean disconnect already dealt with it
    if age <= presence.stale_seconds():
        presence.look_again("game", game_id, user_id, age)
        return False
    with transaction.atomic():
        game, pr = _lock_game_and_player(game_id, user_id)
        if game is None or pr is None:
            return False
        rows = SocketPresence.objects.filter(game=game, user_id=user_id)
        age = min((row.age for row in presence.locked(rows)), default=None)
        if age is None:
            return False
        if age <= presence.stale_seconds():  # reconnected meanwhile
            presence.look_again("game", game_id, user_id, age)
            return False
        rows.delete()
        _game_went_offline(game, pr, user_id)
        return True


def make_idempotent_callback(
    game_id: Any,
    expected_phase: str,
    action: Callable[[Any], None],  # action receives Game instance
    *,
    reraise: bool = False,
) -> Callable[[], None]:
    """
    Wrap a phase-transition action so it is a no-op if the phase has already changed.

    Uses select_for_update() to serialise concurrent callbacks — if two timer threads
    race, only one proceeds. The other will find the phase already changed and return.

    Exceptions are always logged (with the game id and phase). A failed callback
    rolls its own transaction back, so the game is left exactly as it was and the
    host can still advance it. With ``reraise`` the exception then propagates (the
    timer jobs do this, so ``fire`` keeps the timer row for a retry); without it
    the callback swallows it (the original behaviour).
    """

    def _callback() -> None:
        # Import inside function to avoid circular imports at module load time.
        from django.db import transaction

        from apps.onuw.models import Game

        try:
            with transaction.atomic():
                try:
                    game = Game.objects.select_for_update().get(id=game_id)
                except Game.DoesNotExist:
                    return  # Game was deleted — nothing to do.
                if game.phase != expected_phase:
                    return  # Phase already advanced — stale callback, skip.
                action(game)
        except Exception:
            logger.exception(
                "Timer callback failed for game %s (expected phase %s)",
                game_id,
                expected_phase,
            )
            if reraise:
                raise

    return _callback
