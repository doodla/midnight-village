"""
Who is here, who is gone, who is done.

The reads that decide whether a stage may move on: a player's connection and how
long it has been down, whether the night's window or the vote still waits for
anyone, how far a stage has got (``stage_progress``), and when a dropped player's
grace timer is due. Everything here reads, but for scheduling those grace timers after commit
and giving the grace period again (``_wait_again_for_those_behind``).
"""

from __future__ import annotations

import logging
from collections.abc import Callable
from datetime import datetime, timedelta
from typing import Any

from django.utils import timezone

from apps.core import timers
from apps.core.practice import is_practice
from apps.onuw import presence

from . import basics, turns
from .engine.state import GameState
from .models import Game, Phase, PlayerRole
from .protocol import (
    in_look_stage,
)

logger = logging.getLogger(__name__)

# Where a dropped phone's grace period running out changes what the table sees
# (the count and who is pending), and may end the stage.
GRACE_PHASES = (Phase.NIGHT, Phase.DISCUSSION, Phase.VOTING)

# ``PlayerRole.asked[GONE_TOLD]``: the ``disconnected_at`` of the drop whose grace
# period is over, evaluated and told. Another drop has another stamp, so it never
# matches an older mark.
GONE_TOLD = "gone"

# ``PlayerRole.asked[ONLY_READ]``: the ``disconnected_at`` a read or a tap gave a phone
# that has not opened its socket. A real drop has another stamp, so it never matches.
ONLY_READ = "read"

# ``PlayerRole.asked[LEFT]``: ``[disconnected_at, when the phone left]`` of a drop whose
# grace period was started again (``wait_again``).
LEFT = "left"

# ``PlayerRole.asked[TIMES]``: how often it was, for that drop. ``MOST_TIMES`` ends the
# wait at a table where one phone looks in now and then and nobody else comes back.
TIMES = "times"
MOST_TIMES = 3

# ``PlayerRole.asked[HELD]``: the ``disconnected_at`` of a drop whose grace period ran
# out while nobody was there to go on. It starts again once somebody is (``settle``).
HELD = "held"

# Who a grace timer is for when it is not one dropped player: the people who have not
# opened the game and whose phone was away from the table at the deal, or was there:
# at the table is a socket on the lobby or on any game of it (``with_at_the_table``).
# No account has these ids: a build that does not know them finds nobody to time.
AWAY_AT_DEAL = 0
HERE_AT_DEAL = -1
DEAL_GROUPS = {AWAY_AT_DEAL: "deal", HERE_AT_DEAL: "deal-here"}


def drop_mark(dropped_at: datetime) -> dict[str, str]:
    """The entry of ``PlayerRole.asked`` that says this drop is dealt with."""
    return {GONE_TOLD: dropped_at.isoformat()}


def drop_is_told(pr: PlayerRole) -> bool:
    """The grace timer of the drop ``pr`` is in has done its work."""
    return (
        pr.disconnected_at is not None
        and pr.asked.get(GONE_TOLD) == drop_mark(pr.disconnected_at)[GONE_TOLD]
    )


def _only_read(pr: PlayerRole) -> bool:
    """The player's phone has read this game (or tapped in it) and not opened a socket."""
    return (
        pr.disconnected_at is not None
        and pr.asked.get(ONLY_READ) == pr.disconnected_at.isoformat()
    )


def heard_lately(pr: PlayerRole, now: datetime) -> bool:
    """A phone without a socket that read a moment ago: its wait has not begun."""
    return (
        _only_read(pr) and pr.disconnected_at is not None and pr.disconnected_at > now
    )


def waited_again(pr: PlayerRole) -> bool:
    """The grace period ``pr`` is in, or has used up, was started again since it left."""
    again, _ = pr.asked.get(LEFT, (None, None))
    return pr.disconnected_at is not None and again == pr.disconnected_at.isoformat()


def _times_again(pr: PlayerRole) -> int:
    return int(pr.asked.get(TIMES, 1)) if waited_again(pr) else 0


def left_at(pr: PlayerRole) -> datetime | None:
    """When the player's phone left, however often a stage has waited for it again."""
    if not waited_again(pr):
        return pr.disconnected_at
    return datetime.fromisoformat(pr.asked[LEFT][1])


def wait_again(pr: PlayerRole, now: datetime) -> None:
    """Set on ``pr`` that its grace period starts again now. ``asked`` goes on saying
    what the stamp is: whether of a phone that only reads, and since when it is away."""
    left = left_at(pr)
    if left is None:
        return
    marks: dict[str, Any] = {
        LEFT: [now.isoformat(), left.isoformat()],
        TIMES: _times_again(pr) + 1,
    }
    if _only_read(pr):
        marks[ONLY_READ] = now.isoformat()
    pr.asked = {**pr.asked, **marks}
    pr.disconnected_at = now


def note_life(game: Game, pr: PlayerRole) -> list[str]:
    """A phone with no socket yet was heard (a read, or a tap every player makes): set
    on ``pr`` when it counts as away if nothing more is heard, and return the fields to
    save (none when there is nothing to write).

    A read counts as a socket's beat does: silent for the stale timeout, it is away,
    and its grace period starts. Written at most once a beat, so a beat is added: no
    phone gets less than that after its last read. Not in window 1, where only the
    Doppelganger's phone reads after its choice: a read counts there once the one
    before has run out, whatever the card. A night choice is no sign of life either: only
    some cards have one, and the table is told who is gone."""
    if pr.disconnected_at is None or not _no_socket_yet(game, pr):
        return []
    now = timezone.now()
    if game.phase == Phase.NIGHT and game.current_wave == 1 and heard_lately(pr, now):
        return []
    beat = timedelta(seconds=presence.heartbeat_seconds())
    away_at = now + timedelta(seconds=presence.stale_seconds()) + beat
    if _only_read(pr) and away_at - pr.disconnected_at < beat:
        return []
    return away_from(pr, away_at)


def away_from(pr: PlayerRole, away_at: datetime) -> list[str]:
    """Set on ``pr``, whose phone has no socket yet, that it is away from ``away_at`` on
    if it reads no more; the fields to save."""
    pr.disconnected_at = away_at
    pr.asked = {**pr.asked, ONLY_READ: away_at.isoformat()}
    return ["disconnected_at", "asked"]


def _progress(
    game: Game,
    stage: str,
    is_done: Callable[[PlayerRole], bool],
    prs: list[PlayerRole] | None = None,
) -> dict[str, Any]:
    """``{"stage", "done", "needed", "pending", "gone"}``, and ``"left"`` when somebody
    did: ``needed`` is the players not gone, ``done`` how many of them ``is_done``,
    ``pending`` the ids of the others in seat order, practice players left out, ``gone``
    the ids of those no longer waited for in seat order, ``left`` those of them with no
    seat at the table any more. Everyone looks, readies and votes,
    so who is pending tells nothing of a card or a vote, and leaving is seen by the
    whole table; the night has no progress at all. ``prs``: the game's rows as ``_player_roles`` read them (seat
    order, ``user`` loaded), when the caller has."""
    if prs is None:
        prs = _player_roles(game)
    grace = _grace_seconds(game)
    now = timezone.now()
    gone = {pr.user_id for pr in prs if _is_gone(game, pr, grace, now)}
    present = [pr for pr in prs if pr.user_id not in gone]
    left = [pr.user_id for pr in prs if pr.has_left]
    return {
        "stage": stage,
        "done": sum(1 for pr in present if is_done(pr)),
        "needed": len(present),
        "pending": [
            pr.user_id for pr in present if not is_done(pr) and not is_practice(pr.user)
        ],
        "gone": [pr.user_id for pr in prs if pr.user_id in gone],
        **({"left": left} if left else {}),
    }


def vote_progress(game: Game, prs: list[PlayerRole] | None = None) -> dict[str, Any]:
    """The vote's count: players who have LOCKED in (a pick is not counted)."""
    return _progress(game, "vote", lambda pr: bool(pr.has_acted), prs)


def talk_progress(game: Game, prs: list[PlayerRole] | None = None) -> dict[str, Any]:
    """The talk's count: players who are ready to vote."""
    return _progress(game, "talk", lambda pr: bool(pr.phase_ready), prs)


def look_progress(game: Game, prs: list[PlayerRole] | None = None) -> dict[str, Any]:
    """The look stage's count: players who have looked at their card."""
    return _progress(game, "look", lambda pr: bool(pr.phase_ready), prs)


def stage_progress(
    game: Game, prs: list[PlayerRole] | None = None
) -> dict[str, Any] | None:
    """The count for whichever stage the game is in (``/me/`` ``progress``), or
    None outside the stages that have one (look, talk, vote)."""
    if game.phase == Phase.VOTING:
        return vote_progress(game, prs)
    if game.phase == Phase.DISCUSSION:
        return talk_progress(game, prs)
    if in_look_stage(game):
        return look_progress(game, prs)
    return None


def _grace_seconds(game: Game) -> int:
    return basics.get_timer_seconds(
        game, "disconnect_grace_seconds", basics.DEFAULT_DISCONNECT_GRACE_SECONDS
    )


def _pr_connected(pr: PlayerRole) -> bool:
    """Is the player connected now? Uses ``pr.is_connected`` when the caller
    annotated it (presence.annotate), else asks the database."""
    known = getattr(pr, "is_connected", None)
    if known is None:
        known = presence.fresh_rows(game_id=pr.game_id, user_id=pr.user_id).exists()
        # The attribute presence.annotate sets on a row.
        pr.is_connected = known  # ty: ignore[missing-attribute]
    return bool(known)


def _player_roles(game: Game) -> list[PlayerRole]:
    """The game's PlayerRoles in seat order, ``user`` loaded, with ``is_connected``
    set (one extra query)."""
    return presence.annotate(list(game.player_roles.select_related("user")), game.id)


def deal_stamp(game: Game, group: int) -> datetime:
    """The ``disconnected_at`` the deal gives a person of this group. Moments before
    the game was created, when no phone can have dropped from it: no drop is mistaken
    for one, and which it is does not hang on a setting."""
    return game.created_at - timedelta(microseconds=1 if group == AWAY_AT_DEAL else 2)


def deal_stamps(game: Game) -> dict[datetime, int]:
    return {deal_stamp(game, group): group for group in DEAL_GROUPS}


def _never_opened(game: Game, pr: PlayerRole) -> bool:
    """True while the player's phone has not opened this game since the deal."""
    return pr.disconnected_at in deal_stamps(game)


def _no_socket_yet(game: Game, pr: PlayerRole) -> bool:
    """True while the player's phone has opened no socket since the deal, whether or
    not it has read the game."""
    return _never_opened(game, pr) or _only_read(pr)


def seconds_away(game: Game, stamp: datetime, now: Any) -> float:
    """Seconds a phone with this ``disconnected_at`` counts as away; below 0 while a
    phone that was there at the deal may still be finding out that its line is dead,
    and while one without a socket was heard lately (``note_life``)."""
    away = (now - stamp).total_seconds()
    if stamp == deal_stamp(game, HERE_AT_DEAL):
        # ONUW_PRESENCE_STALE_SECONDS (config/settings/base.py): what a phone that
        # drops in a game gets before its grace period starts.
        away -= presence.stale_seconds()
    return away


def grace_is_over(game: Game, stamp: datetime | None) -> bool:
    """Whether a phone with this ``disconnected_at`` had stopped being waited for."""
    grace = _grace_seconds(game)
    return (
        stamp is not None
        and grace > 0
        and seconds_away(game, stamp, timezone.now()) >= grace
    )


def was_away(game: Game, pr: PlayerRole) -> bool:
    """Whether the player's phone has left the table (as it opens a socket: had left):
    gone past the grace period, or dropped inside it. One that has opened no socket yet is waited
    for as if it were here, until its wait is over."""
    return pr.disconnected_at is not None and (
        grace_is_over(game, pr.disconnected_at) or not _no_socket_yet(game, pr)
    )


def _seconds_disconnected(game: Game, pr: PlayerRole, now: Any) -> float | None:
    """``seconds_away`` of a player with no open socket, or None if connected /
    never seen disconnected."""
    if pr.disconnected_at is None or _pr_connected(pr):
        return None
    return seconds_away(game, pr.disconnected_at, now)


def _is_gone(game: Game, pr: PlayerRole, grace: int, now: Any) -> bool:
    """True once the player has been disconnected for at least the grace period, and
    for one who left the table at once, whatever the grace period is."""
    if pr.has_left:
        return True
    if grace <= 0:
        return False
    away = _seconds_disconnected(game, pr, now)
    return away is not None and away >= grace


def _is_recently_dropped(game: Game, pr: PlayerRole, grace: int, now: Any) -> bool:
    """True while a phone that was here is disconnected but still inside the grace
    period. One that has not opened its socket yet did not drop."""
    if grace <= 0 or _no_socket_yet(game, pr):
        return False
    away = _seconds_disconnected(game, pr, now)
    return away is not None and away < grace


def _grace_timer_key(game_id: Any, who: int) -> str:
    """A dropped player's timer (their id), or the one timer of everyone in a group of
    the deal (``DEAL_GROUPS``), whose waits all end together."""
    return f"{game_id}:grace:{DEAL_GROUPS.get(who, who)}"


def deal_grace_timers(game: Game, dealt: list[PlayerRole]) -> list[timers.Plan]:
    """At the deal: the timers of the phones that never open the game, one for each
    group that has anyone in it. ``dealt``: the rows just dealt."""
    grace = _grace_seconds(game)
    if grace <= 0:
        return []
    stamped = {pr.disconnected_at for pr in dealt}
    return [
        timers.Plan(
            _grace_timer_key(game.id, group),
            grace - seconds_away(game, stamp, now=stamp),
            "grace_expired",
            {"game_id": str(game.id), "user_id": group},
        )
        for stamp, group in deal_stamps(game).items()
        if stamp in stamped
    ]


def ready_to_close(
    game: Game, state: GameState, prs: list[PlayerRole], grace: int, now: Any
) -> bool:
    """Every present phone with a choice has sent its choose (``turn_open`` is false
    for it), so the stage ends the moment everyone has done their part. A phone with
    nothing to choose is never waited for, nor is one gone past the grace period.
    (Window 1 is fixed-length; this is only asked of it when its length was switched
    off, in development, and then a Doppelganger who copied a role that chooses in
    window 1 is also waited for until she has sent her follow-up.)"""
    return all(
        not turns.turn_open(state, pr, game.current_wave)
        or _is_gone(game, pr, grace, now)
        for pr in prs
    )


def _night_ready_to_close(
    game: Game,
    prs: list[PlayerRole] | None = None,
    *,
    ignore_recent_drops: bool = False,
) -> bool:
    """True when the open night window has nothing left to wait for.

    Every phone with a choice has chosen (``ready_to_close``); a phone
    with nothing to choose is never waited for, and a phone gone past the grace
    period is treated as a timeout (through the normal close path, so the minimum
    window length still applies). A phone with a choice still inside its grace
    period holds the window open; so does a table where every phone is away (gone,
    or dropped and still inside its grace period): nobody is there to be told, so
    only a phone coming back, the window's end (``basics.stage_ends_at``) or the host
    closes it.

    ``ignore_recent_drops`` is for rebuilding timers after a restart, where
    every player has just been stamped disconnected only because no socket
    survived: that is not a real drop and must not defer a close that was
    already due. ``prs``: the game's rows as ``_player_roles`` read them, when the
    caller has.
    """
    if prs is None:
        prs = _player_roles(game)
    grace = _grace_seconds(game)
    now = timezone.now()
    window = game.current_wave
    state = basics.game_state_from(game, prs)  # the same rows, read once
    if not ignore_recent_drops and any(
        _is_recently_dropped(game, pr, grace, now)
        and turns.turn_open(state, pr, window)
        for pr in prs
    ):
        return False
    if prs and all(_is_gone(game, pr, grace, now) for pr in prs):
        return False
    if not ignore_recent_drops and all(
        _is_gone(game, pr, grace, now) or _is_recently_dropped(game, pr, grace, now)
        for pr in prs
    ):
        return False  # every phone is away: nobody is there to be told yet
    if any(_is_gone(game, pr, grace, now) for pr in prs) and nobody_here(game, prs):
        return False  # as above, the last line not given up yet
    return ready_to_close(game, state, prs, grace, now)


def nobody_here(game: Game, prs: list[PlayerRole] | None = None) -> bool:
    """Whether every person's phone is away, one inside its grace period too, and one
    whose line is silent but not given up yet: lines that die together are noticed a
    beat apart. A stage does not go on without a friend then: the last phone to drop may
    be one that had done its part, and the others are seconds from coming back."""
    if prs is None:
        prs = _player_roles(game)
    people = [pr for pr in prs if not (is_practice(pr.user) or pr.has_left)]
    return bool(people) and _all_away(game, people)


def _all_away(game: Game, people: list[PlayerRole]) -> bool:
    """The ONE answer to "is any of them here", for holding a stage and for waiting
    again. Asks the database only about those no stamp says it of."""
    now = timezone.now()
    if any(heard_lately(pr, now) for pr in people):
        return False
    open_lines = [pr for pr in people if pr.disconnected_at is None]
    if any(not hasattr(pr, "is_silent") for pr in open_lines):
        open_lines = presence.with_silent(
            game.player_roles.filter(pk__in=[pr.pk for pr in open_lines])
        )
    return all(pr.is_silent for pr in open_lines)  # ty: ignore[missing-attribute]


def _votes_ready(game: Game, prs: list[PlayerRole] | None = None) -> bool:
    """True when the vote can be revealed: everyone has voted, or everyone the
    vote still waits for has (a player gone past the grace period is a non-voter,
    exactly as at the voting deadline). Not while ``nobody_here``.
    ``prs``: the game's rows as ``_player_roles`` read them, when the caller has."""
    if prs is None:
        prs = _player_roles(game)
    if all(pr.has_acted for pr in prs):
        return True
    grace = _grace_seconds(game)
    now = timezone.now()
    present = [pr for pr in prs if not _is_gone(game, pr, grace, now)]
    return (
        bool(present)
        and all(pr.has_acted for pr in present)
        and not nobody_here(game, prs)
    )


def _grace_timer_plan(
    game: Game, prs: list[PlayerRole], *, include_expired: bool
) -> list[tuple[int, float]]:
    """(user_id, delay) for each disconnected player who needs a grace timer, and
    (group, delay) once for each group of the deal that has not opened the game
    (``_grace_timer_key``).

    A player still inside their grace period is timed for the rest of it. One
    already past it is timed for "now" when include_expired is set, so a lost
    timer cannot leave the game waiting for someone it has stopped waiting for.
    """
    grace = _grace_seconds(game)
    if grace <= 0 or game.phase not in GRACE_PHASES:
        return []
    now = timezone.now()
    stamps = deal_stamps(game)
    plan: dict[int, float] = {}
    dropped = [pr for pr in prs if pr.disconnected_at is not None]
    if any(not hasattr(pr, "is_connected") for pr in dropped):
        presence.annotate(dropped, game.id)
    for pr in dropped:
        away = _seconds_disconnected(game, pr, now)
        if away is None or pr.disconnected_at is None:
            continue
        who = stamps.get(pr.disconnected_at, pr.user_id)
        remaining = grace - away
        if remaining > 0:
            plan[who] = remaining
        elif include_expired:
            plan[who] = 0.0
    return list(plan.items())


def _schedule_grace_timers_after_commit(game: Game) -> None:
    """Time the grace period of every player who is already disconnected.

    Used when voting opens, so the vote times every phone still away, and when a
    stage waits again for phones that were gone (``game_presence``).
    """
    prs = list(game.player_roles.filter(disconnected_at__isnull=False))
    for user_id, delay in _grace_timer_plan(game, prs, include_expired=False):
        basics._schedule_after_commit(
            _grace_timer_key(game.id, user_id),
            delay,
            "grace_expired",
            {"game_id": str(game.id), "user_id": user_id},
        )


def _nobody_else_here(game: Game, user_id: int, prs: list[PlayerRole]) -> bool:
    """Whether every other person's phone is away, one that left a moment ago too: a
    table lays its phones down one after another."""
    others = [
        pr
        for pr in prs
        if pr.user_id != user_id and not (is_practice(pr.user) or pr.has_left)
    ]
    return bool(others) and _all_away(game, others)


def _wait_again_for_those_behind(
    game: Game, *, once: bool = False, held: bool = False
) -> bool:
    """Start the grace period again for everyone away whose phone had opened the game,
    one whose period is still running too: ``MOST_TIMES`` since it left, or ``once``.
    ``held``: only for those who wait for somebody to be there. Returns whether there
    was anyone."""
    if _grace_seconds(game) <= 0:
        return False  # This table lets nobody go: there is no wait to renew.
    now = timezone.now()
    behind = [
        pr
        for pr in game.player_roles.select_for_update().order_by("pk")
        if not pr.has_left
        and not _never_opened(game, pr)
        and pr.disconnected_at is not None
        and not heard_lately(pr, now)
        and (is_held(pr) or not held)
        and _times_again(pr) < (1 if once else MOST_TIMES)
    ]
    if behind:
        for pr in behind:
            wait_again(pr, now)
        PlayerRole.objects.bulk_update(behind, ["disconnected_at", "asked"])
        _schedule_grace_timers_after_commit(game)
    return bool(behind)


def is_held(pr: PlayerRole) -> bool:
    """This drop's grace period ran out with nobody there, and may still start again."""
    return (
        pr.disconnected_at is not None
        and _times_again(pr) < MOST_TIMES
        and pr.asked.get(HELD) == pr.disconnected_at.isoformat()
    )


def settle(game: Game, prs: list[PlayerRole]) -> list[PlayerRole]:
    """Before a stage is asked whether it can end: those whose grace period ran out
    with nobody there are waited for again if somebody is there now, however that one
    came back (a socket, a read, a beat of a line that had gone silent) and whoever
    owes what. Returns the game's rows, ``prs`` if nothing changed. Caller holds the
    Game lock."""
    if not any(is_held(pr) for pr in prs) or nobody_here(game, prs):
        return prs
    return _player_roles(game) if _wait_again_for_those_behind(game, held=True) else prs


def first_one_back(game: Game, user_id: int, *, once: bool) -> None:
    """A tap is the first thing heard from a phone that was away, its socket not open
    yet: with nobody else here, those gone are waited for again before the tap is
    counted, as when it reads or opens its socket. ``once`` as there, for one that was
    away inside its own grace period. Caller holds the Game lock."""
    if _nobody_else_here(game, user_id, _player_roles(game)):
        _wait_again_for_those_behind(game, once=once)
