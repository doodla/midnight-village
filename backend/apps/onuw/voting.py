"""
The talk and the vote.

Ending the discussion, taking and changing votes, "ready" for a stage, moving a
stage on when everyone present is ready, and revealing the votes: who died, who won.
"""

from __future__ import annotations

import logging
from datetime import timedelta
from typing import Any

from django.db import transaction
from django.db.models import Exists, F
from django.utils import timezone

from apps.core import asked as ask
from apps.core import timers
from apps.core.models import Lobby
from apps.core.wire import wire_time

from . import basics, night_asks, night_flow, readiness
from .engine.voting import apply_hunter, count_votes, determine_elimination
from .engine.win_conditions import evaluate_winner
from .models import Game, Phase, PlayerRole
from .protocol import (
    LOOK,
    TALK,
    VOTE,
    WrongStageError,
    in_look_stage,
    require_stage,
)

logger = logging.getLogger(__name__)

# ── Discussion & Voting ────────────────────────────────────────────────────


def _auto_transition_to_voting(game: Game) -> None:
    """Auto-transition to voting when discussion timer expires."""
    transition_to_voting(game)


def _auto_reveal_votes(game: Game) -> None:
    """Auto-reveal votes when the voting timer expires."""
    reveal_votes(game)


def transition_to_voting(game: Game) -> None:
    """Transition from discussion to voting phase."""
    from .engine.phases import validate_phase_transition

    if not validate_phase_transition(game.phase, Phase.VOTING):
        msg = f"Cannot transition from {game.phase} to voting."
        raise ValueError(msg)

    voting_seconds = basics.get_timer_seconds(
        game, "voting_seconds", basics.DEFAULT_VOTING_SECONDS
    )

    with transaction.atomic():
        game.phase = Phase.VOTING
        opened_at = timezone.now()
        game.night_window_opened_at = opened_at  # the vote's open time
        if voting_seconds > 0:
            game.phase_deadline = opened_at + timedelta(seconds=voting_seconds)
        else:
            game.phase_deadline = None
        game.save(
            update_fields=[
                "phase",
                "phase_deadline",
                "night_window_opened_at",
                "updated_at",
            ]
        )

        # Reset has_acted for all players (tracks vote submission)
        game.player_roles.update(has_acted=False, vote_target=None, vote_no_one=False)

    basics._schedule_end_after_commit(
        game,
        f"{game.id}:voting",
        "voting_deadline",
        {"game_id": str(game.id)},
        now=opened_at,
    )

    # A phone that dropped during the talk is already on the clock: the vote
    # stops waiting for it when its grace period ends.
    readiness._schedule_grace_timers_after_commit(game)

    # Broadcast phase change to all players, each player's own view first
    basics._send_stage_after_commit(
        game,
        [
            (
                f"game_{game.id}",
                {
                    "type": "phase.change",
                    "phase": "voting",
                    "deadline": wire_time(game.phase_deadline)
                    if game.phase_deadline
                    else None,
                },
            ),
            (f"game_{game.id}", {"type": "progress", **readiness.vote_progress(game)}),
        ],
    )
    basics._practice_after_commit(game)


def end_discussion(game: Game) -> None:
    """End discussion early (host action). Transitions to voting."""
    basics._cancel_after_commit(f"{game.id}:discussion")
    game.phase_deadline = None
    transition_to_voting(game)


VOTE_SELF = "You cannot vote for yourself."


VOTE_BAD_TARGET = "Invalid vote target."


VOTE_NOT_A_PLAYER = "You are not a player in this game."


VOTE_GIVEN = "Your vote is given: give another to change it."


VOTE_ERROR_CODES = {
    VOTE_SELF: "invalid_target",
    VOTE_BAD_TARGET: "invalid_target",
    VOTE_NOT_A_PLAYER: "not_a_player",
}


def submit_vote(
    game: Game,
    voter_id: int,
    target_player_id: int | None,
    *,
    lock: bool = True,
    stage: str | None = None,
    asked: int | None = None,
    told: dict[str, Any] | None = None,
) -> list[str]:
    """
    Pick (``lock=False``) or give (``lock=True``) a vote for a player, or for no
    one (``target_player_id`` None). Returns the list of errors (empty = success);
    ``VOTE_ERROR_CODES`` maps each to its API code. A given vote puts the count in
    ``told["progress"]`` (when ``told`` is given), for the answer: the tapper's
    phone needs no read.

    A vote is *picked* (changeable, never announced, counted at the reveal if
    nothing is given) and then *given* (``has_acted``). A given vote is replaced
    by a later given vote until the vote ends; a pick after it raises
    ``AlreadyActedError`` (the given vote is what counts). Everything happens in
    ONE transaction taking the Game row lock first and the voter's PlayerRole
    second (the project's lock order), so the phase cannot change between the
    check and the write and two last votes cannot both reveal.

    Validates: the game is in VOTING (re-read under the lock), the voter plays in
    it, does not vote for themselves, and the target plays in it.

    A pick sends nothing, and neither does moving a given vote (the count is the
    same, and nobody learns who moved), unless its player was gone: the table is told
    the count again, as when their phone reads the game. A first given vote sends
    ``progress`` (the count and who is still pending, never whom) after the commit and reveals the
    vote when everyone being waited for has given one (``_votes_ready``). The
    request names its
    ``stage`` (compared under the Game lock: a vote for a stage that is over, a
    move after the reveal, raises ``WrongStageError`` and stores nothing), and a
    given vote that repeats the stored one succeeds again: with a newer ``asked`` it
    is a tap like a moved vote (noted, a sign of life), else a copy that writes
    nothing. ``asked`` (the phone's tap time,
    ``apps.core.asked``) is checked after every other refusal, under the same locks:
    a vote tapped before the newest one judged in this stage, a repeated one too,
    raises ``StaleRequestError`` and stores nothing.
    """
    no_one = target_player_id is None
    with transaction.atomic():
        game = Game.objects.select_for_update().get(id=game.id)
        require_stage(game, stage, expected=(VOTE,))  # the vote stage: VOTING

        try:
            # Test the target in the voter's query, without locking the
            # target or loading the whole table while the game lock is held.
            voters = PlayerRole.objects.select_for_update()
            if not no_one:
                target = PlayerRole.objects.filter(game=game, user_id=target_player_id)
                voters = voters.annotate(target_in_game=Exists(target))
            voter_pr = voters.get(game=game, user_id=voter_id)
        except PlayerRole.DoesNotExist:
            return [VOTE_NOT_A_PLAYER]

        given = voter_pr.has_acted
        if given and not lock:
            raise basics.AlreadyActedError(VOTE_GIVEN)
        stored = (voter_pr.vote_target_id, voter_pr.votes_for_no_one)
        repeated = given and stored == (target_player_id, no_one)
        if not repeated:
            if voter_id == target_player_id:
                return [VOTE_SELF]
            if not no_one and not voter_pr.target_in_game:  # ty: ignore[missing-attribute]
                return [VOTE_BAD_TARGET]
        newest = ask.newer(voter_pr.asked, "vote", stage, asked)
        if newest is not None:
            raise ask.StaleRequestError(newest)
        entries = ask.noted(voter_pr.asked, ["vote"], stage, asked)
        if repeated and entries == voter_pr.asked:
            if told is not None:  # the same answer: the vote and the count
                told["progress"] = readiness.vote_progress(game)
            return []
        # A raced HTTP copy of a pick can still be a sign of life.
        # Skip its UPDATE only if neither the pick nor presence changed.
        same_pick = (
            not lock
            and asked is not None
            and entries == voter_pr.asked
            and stored == (target_player_id, no_one)
        )
        voter_pr.vote_target_id = target_player_id
        voter_pr.vote_no_one = no_one
        voter_pr.asked = entries
        voter_pr.has_acted = lock
        noted = [] if asked is None else ["asked"]
        was_gone = readiness.grace_is_over(game, voter_pr.disconnected_at)
        was_away = readiness.was_away(game, voter_pr)
        heard = readiness.note_life(game, voter_pr)
        if same_pick and not heard:
            return []
        noted += heard
        voter_pr.save(update_fields=["vote_target", "vote_no_one", "has_acted", *noted])
        if (was_gone and heard) or (was_away and not was_gone and lock):
            readiness.first_one_back(game, voter_id, once=not was_gone)
        if not lock or given:
            # Nobody hears of a pick or a changed vote. That a player who was gone is
            # back, the table is told, as when their phone reads.
            if given and told is not None:
                told["progress"] = readiness.vote_progress(game)
            if was_gone and heard:
                count = readiness.vote_progress(game)
                basics._send_after_commit(
                    [(f"game_{game.id}", {"type": "progress", **count})]
                )
            return []

        # Every row once, after the write: the count, the reveal check and the
        # reveal itself read the same rows.
        prs = readiness.settle(game, readiness._player_roles(game))
        progress = readiness.vote_progress(game, prs)
        if told is not None:
            told["progress"] = progress
        basics._send_after_commit(
            [(f"game_{game.id}", {"type": "progress", **progress})]
        )
        # Reveal once everyone has given a vote, or everyone still being waited
        # for has (a player gone past the grace period is a non-voter at the
        # deadline too).
        if readiness._votes_ready(game, prs):
            reveal_votes(game, prs)

    return []


def _stage_is_ready(game: Game) -> bool:
    """True when every player the current "ready" stage (the look, the talk) waits
    for has tapped: all who are not gone past the grace period, and at least one.

    The ONE readiness rule. ``set_ready`` (a tap), ``_evaluate_presence`` (a grace
    period ended, a phone came back) and ``ensure_timers`` (the look timer was lost)
    all ask it, so what "everyone is ready" means cannot differ between them.
    """
    return _counted_ready(game, readiness.stage_progress(game))


def _counted_ready(
    game: Game,
    progress: dict[str, Any] | None,
    prs: list[PlayerRole] | None = None,
) -> bool:
    """``_stage_is_ready`` from a count already made (``readiness.stage_progress``).
    It goes on without those who are gone only while somebody is here."""
    if progress is None or progress["stage"] == "vote":
        return False
    if progress["needed"] < 1 or progress["done"] != progress["needed"]:
        return False
    return not (progress["gone"] and readiness.nobody_here(game, prs))


def _advance_if_counted_ready(
    game: Game,
    progress: dict[str, Any] | None,
    prs: list[PlayerRole] | None = None,
) -> bool:
    """Move past the look stage (open the night) or the talk (open the vote) if the
    count says ``_stage_is_ready``. The caller holds the Game lock and made the count
    under it, after its own write. Returns whether it did."""
    if not _counted_ready(game, progress, prs):
        return False
    if game.phase == Phase.DISCUSSION:
        end_discussion(game)
    else:
        night_flow.start_night_phase(game)
    return True


def set_ready(
    game: Game,
    user_id: int,
    ready: bool,
    stage: str | None = None,
    asked: int | None = None,
    told: dict[str, Any] | None = None,
    *,
    asks: bool = False,
) -> None:
    """Mark the caller ready, or not any more, at the stage that asks for it. The
    count it sends goes in ``told["progress"]`` too (when ``told`` is given), for the
    answer: the tapper's phone needs no read.

    Two stages ask: the look at the card (night, window 0) and the talk. When every
    player not gone past the grace period is ready, the look opens the night and the
    talk ends with the function the host's button uses. One transaction, Game lock
    then PlayerRole lock, the stage re-checked, so a tap racing the host, the
    backstop, the talk's deadline or a taken-back Ready moves on once or not at all.
    Every tap recounts ``needed`` and sends the count. The request names its
    ``stage`` (compared under the lock: a tap for a stage that is over raises
    ``WrongStageError``). ``asked`` (the phone's tap time, ``apps.core.asked``) is
    checked last, under the same locks: a tap made before the newest one judged in
    this stage raises ``StaleRequestError``.
    ``asks``: the phone will ask "Who's with you?" in the night; kept with a look at
    the card (``night_asks``), nothing in the talk; a taken-back Ready leaves it.
    """
    with transaction.atomic():
        game = Game.objects.select_for_update().get(id=game.id)
        require_stage(game, stage, expected=(LOOK, TALK))
        looking = in_look_stage(game)
        if not looking and game.phase != Phase.DISCUSSION:
            # A night at window 0 with no look deadline is opening its first window,
            # not asking for taps: the same refusal as any stage that does not.
            raise WrongStageError
        # The caller is known to play in this game (the view checked), so the row
        # exists; it is locked after the Game row as everywhere.
        pr = PlayerRole.objects.select_for_update().get(game=game, user_id=user_id)
        newest = ask.newer(pr.asked, "ready", stage, asked)
        if newest is not None:
            raise ask.StaleRequestError(newest)

        changed = ["phase_ready"] if pr.phase_ready != ready else []
        noted = ask.noted(pr.asked, ["ready"], stage, asked)
        if looking and asks:
            noted = night_asks.noted(noted, True)
        if asked is not None or noted != pr.asked:
            changed.append("asked")
        if changed:
            pr.phase_ready = ready
            pr.asked = noted
            was_gone = readiness.grace_is_over(game, pr.disconnected_at)
            was_away = readiness.was_away(game, pr)
            heard = readiness.note_life(game, pr)
            pr.save(update_fields=[*changed, *heard])
            if (was_gone and heard) or (was_away and not was_gone and ready):
                readiness.first_one_back(game, user_id, once=not was_gone)
        prs = readiness.settle(game, readiness._player_roles(game))
        progress = readiness.stage_progress(game, prs)
        if progress is not None:  # looking or in the talk: both have a count
            if told is not None:
                told["progress"] = progress
            basics._send_after_commit(
                [(f"game_{game.id}", {"type": "progress", **progress})]
            )
        _advance_if_counted_ready(game, progress, prs)


def reveal_votes(game: Game, prs: list[PlayerRole] | None = None) -> None:
    """
    Reveal all votes simultaneously, compute win conditions, and
    transition to results.

    Collects all votes (None for abstainers and for a vote for no one, which
    is counted apart: it can save the most voted, and a Hunter's takes nobody).
    Broadcasts vote_reveal event with full vote data.
    Computes elimination and win conditions.
    Stores results in game.results.
    Transitions game to RESULTS phase.
    Broadcasts game_results event.
    """
    # Cancel the voting timer — covers both the host force-reveal and
    # the all-voted path (double-cancel is safe). After commit, like every
    # other side effect, so a rollback leaves the vote running.
    basics._cancel_after_commit(f"{game.id}:voting")

    # Collect vote data (``prs``: every row, read by the caller under the lock).
    player_roles_qs = prs if prs is not None else game.player_roles.all()
    votes_broadcast: dict[str, int | None] = {}
    votes_dict: dict[int, int | None] = {}
    current_roles: dict[int, str] = {}
    doppelganger_copied: dict[int, str] = {}
    no_one = 0

    for pr in player_roles_qs:
        no_one += pr.votes_for_no_one
        votes_broadcast[str(pr.user_id)] = pr.vote_target_id
        votes_dict[pr.user_id] = pr.vote_target_id
        current_roles[pr.user_id] = pr.current_role
        if pr.original_role == "Doppelganger" and pr.night_action_data.get(
            "copied_role"
        ):
            doppelganger_copied[pr.user_id] = pr.night_action_data["copied_role"]

    messages: list[tuple[str, dict[str, Any]]] = [
        (f"game_{game.id}", {"type": "vote.reveal", "votes": votes_broadcast})
    ]

    # Compute elimination
    vote_counts = count_votes(votes_dict)
    vote_eliminated = determine_elimination(vote_counts, no_one)

    # Apply Hunter chain — adds hunter targets on top of vote-eliminated
    eliminated = apply_hunter(
        vote_eliminated, current_roles, votes_dict, doppelganger_copied
    )

    # Build elimination_reasons: vote for vote-eliminated, hunter_chain for the rest
    vote_eliminated_set = set(vote_eliminated)
    elimination_reasons: dict[str, str] = {}
    for pid in eliminated:
        elimination_reasons[str(pid)] = (
            "vote" if pid in vote_eliminated_set else "hunter_chain"
        )

    # Compute win conditions
    result = evaluate_winner(eliminated, current_roles, doppelganger_copied)

    # Transition to results phase, store results, and finalize the lobby
    # atomically so game and lobby state are always consistent.
    with transaction.atomic():
        game.phase = Phase.RESULTS
        game.phase_deadline = None
        game.results = {
            "winning_teams": result.winning_teams,
            "reason": result.reason,
            "eliminated_players": result.eliminated_players,
            "elimination_reasons": elimination_reasons,
            "player_outcomes": {str(k): v for k, v in result.player_outcomes.items()},
        }
        game.save(update_fields=["phase", "phase_deadline", "results", "updated_at"])

        # The table's body changed (``status``): a higher ``rev`` (``Lobby.rev``).
        Lobby.objects.filter(id=game.lobby_id).update(
            status=Lobby.Status.FINISHED, updated_at=timezone.now(), rev=F("rev") + 1
        )

    # Clean up all remaining timers for this game (safety net — individual
    # timers are cancelled at each phase transition, but this catches any
    # that were missed due to unusual flow, and the grace timers).
    game_id = str(game.id)
    basics._after_commit(lambda: timers.cancel_all_for_game(game_id))

    # Broadcast the reveal, then the results, once the transition has committed.
    messages.append(
        (
            f"game_{game.id}",
            {
                "type": "game.results",
                "data": {
                    "winning_teams": result.winning_teams,
                    "reason": result.reason,
                    "eliminated_players": result.eliminated_players,
                },
            },
        )
    )
    # Each player's own view of the results (and the results) first.
    basics._send_stage_after_commit(game, messages)
