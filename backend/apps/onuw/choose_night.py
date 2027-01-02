"""The night: every phone with a choice sends a ``choose``, and before it its ``pick``s.

The phone-facing half of the night lives here (choose storage, the close rule, the
prompt, the one group event), behind a narrow set of entry points that ``services``
calls; ``services`` resolves the windows through the engine.

The rules this module keeps:

* A request does the SAME work for every role. ``submit_choose`` checks the stage,
  validates the shape of the picks against the table, builds the game state, looks up
  the caller's acting role, stores the picks and counts them, and checks whether the
  window can close: the same queries in the same order for every caller, whatever
  they hold. The ONE role-dependent step is the Doppelganger's look, which resolves in
  her request the moment she chooses (she needs the copied role to choose her
  follow-up). That extra work is small and visible only to someone timing the network:
  the phone changes what others can see at once on tap, never on the response.
* Window 1 (when the Doppelganger card is in the deck) is ONE stage of fixed length,
  ``night_doppelganger_window_seconds``, whatever that setting is. A phone chooses
  once; only the Doppelganger sends a second (her follow-up), but the server accepts a
  second choose from anyone (the simpler rule, and the same answer for every phone;
  only hers is ever read). Her FIRST choose is her look whatever it holds; if it holds
  no other player the server looks for her at a seeded player (she always copies).
* Every choose names the prompt it answers: ``chosen``, the count the prompt showed
  (``GET /me/``'s ``action_prompt.chosen``). Under the Game lock a request whose
  ``chosen`` is LOWER than the stored count is a resend of a choose already taken (its
  answer was lost and the phone sent the same request again): it gets the same
  ``200 {"status": "submitted"}`` and stores nothing. Without this a resent look was
  counted as the Doppelganger's second choose and read as her follow-up (as Robber
  she robbed the player she had looked at), and her real follow-up was refused. A
  ``chosen`` above the stored count names a prompt the server never showed: 400.
* ``GET /me/``'s prompt carries ``shapes`` (``engine.choose.pick_shapes``): which picks
  would do something for the caller, as data, so a phone can keep a player from
  wasting a turn without holding any rule. The server's reading stays the authority.
* A phone with nothing to choose (its prompt's ``kind`` is ``none``) sends no choose:
  its prompt says ``chooses_left`` 0 from the start. Window 2 closes when every
  present phone WITH a choice has chosen, never before the minimum length, else at
  its end (``basics.stage_ends_at``); a sleeper is waited for only at "Who's with
  you?" (below). Who taps is an
  accepted tell (first time play spec, section 8). A choose from a sleeper is still
  taken (the same answer as anyone's) and does nothing.
* A ``pick`` tells the server what is tapped before it is confirmed (``submit_pick``).
  It is no choose: nothing waits for it or counts it. A window that closes on one
  takes it as the choose it would have been (``night_picks``).
* A phone's "Who's with you?" is open or answered (``submit_asks``): the same work for
  every card, and the early end of window 2 waits for those who have a team
  (``night_asks``).
* Every request names the stage it was aimed at (``protocol``): a request for a stage
  that is over is refused with ``WrongStageError`` under the Game lock and stores
  nothing.

Lock order: Game, then PlayerRole (as everywhere).
"""

from __future__ import annotations

import logging
from typing import Any

from django.contrib.postgres.expressions import ArraySubquery
from django.db import transaction

from apps.core import asked as ask
from apps.core.wire import public_name

from . import (
    basics,
    night_asks,
    night_flow,
    night_picks,
    night_results,
    night_window,
    readiness,
    settled,
    turns,
)
from .engine.choose import (
    build_choose_prompt,
    chooses_left,
    max_chooses,
    parse_picks,
)
from .engine.state import GameState
from .models import Game, Phase, PlayerRole
from .protocol import (
    LOOK,
    NIGHT_CHOOSE_STAGES,
    WrongStageError,
    require_stage,
    stage_name,
)

logger = logging.getLogger(__name__)

CHOOSE_BAD_PICKS = "Invalid picks."
CHOOSE_ALREADY = "You have already chosen."
CHOOSE_BAD_COUNT = "chosen is ahead of the choices you have made."
# The only refusals a ``choose`` can get (and ``wrong_stage``, 409, from the stage
# check). None names a role or depends on one.
CHOOSE_ERROR_CODES = {
    CHOOSE_BAD_PICKS: "bad_request",
    CHOOSE_BAD_COUNT: "bad_request",
}


# ── what a phone sends ──────────────────────────────────────────────────────


def submit_choose(
    game: Game,
    user_id: int,
    raw_picks: object,
    stage: str,
    answered: int,
    *,
    answer: bool = True,
) -> tuple[list[str], dict[str, Any]]:
    """A phone's ``choose``. Returns the list of errors (empty = success: stored, or
    a resend of a choose already taken) and, on success, what the answer carries
    (``answer_for``: the caller's own ``night_results`` and ``chooses_left`` as
    ``GET /me/`` would show them now); ``CHOOSE_ERROR_CODES`` maps the errors to
    codes (``answer=False``: a practice player, nobody reads it, an empty dict). A
    phone that has used its chooses in the window raises
    ``basics.AlreadyActedError``; a request aimed at a stage that is over raises
    ``WrongStageError``.

    ``answered`` is the request's ``chosen``: the count the prompt it answers showed.
    Lower than the stored count = a resend (the first answer was lost): success,
    nothing stored; it gets the answer the first one did. Equal = a new choose.
    Higher = 400.

    The choose is ONE transaction (``_take_choose``), Game lock then the player's
    row. The answer is read AFTER it commits, outside the lock (other phones are not
    kept waiting for it), and can never undo a choose: if it cannot be built the
    choose still stands and the answer is the bare ``{"status": "submitted"}`` (the
    phone then reads ``GET /me/``). The caller is known to play in this game (the
    view checked).
    """
    errors = _take_choose(game, user_id, raw_picks, stage, answered)
    if errors or not answer:
        return errors, {}
    try:
        return [], answer_for(game.id, user_id)
    except Exception:
        logger.exception(
            "Could not build the answer to a choose of player %s in game %s",
            user_id,
            game.id,
        )
        return [], {}


def _take_choose(
    game: Game, user_id: int, raw_picks: object, stage: str, answered: int
) -> list[str]:
    """The locked, all-or-nothing part of a choose: check the stage, the count, the
    shape of the picks (against the table), read what the picks mean for the
    caller's acting role, store (with the early entry), count, and close the
    window if everyone it waits for has chosen. Returns the errors (empty = taken,
    or a resend of one already taken)."""
    with transaction.atomic():
        game = Game.objects.select_for_update().get(id=game.id)
        require_stage(game, stage, expected=NIGHT_CHOOSE_STAGES)
        window = game.current_wave  # 1 or 2: the stage check said so
        pr = PlayerRole.objects.select_for_update().get(game=game, user_id=user_id)

        chosen = turns.chose_count(pr, window)
        if answered < chosen:
            # Already taken: the same answer the original got, and nothing else
            # (no store, no reading, no close check), whoever sends it.
            return []
        if answered > chosen:
            return [CHOOSE_BAD_COUNT]
        if chosen >= max_chooses(window):
            raise basics.AlreadyActedError(CHOOSE_ALREADY)

        state = basics.build_game_state(game)  # for EVERY caller, not only Werewolves
        picks = parse_picks(
            raw_picks,
            own_id=user_id,
            player_ids=set(state.original_roles),
            center_count=len(game.center_cards),
        )
        if picks is None:
            return [CHOOSE_BAD_PICKS]

        reading = night_picks.read(state, pr, window, picks)
        acting, reads = reading.acting, reading.reads
        # A phone with nothing to choose that sends one anyway learns nothing early.
        has_turn = chooses_left(window, acting, chosen, lone_werewolf=reading.lone) > 0
        data = night_picks.stored(pr, window, reading)
        if reads and has_turn:
            # What the close will show the caller, when nothing else chosen in
            # the window can change it: shown from now on (``night_results``). A
            # phone with no turn keeps what its turn's opening told it.
            data.pop(turns.early_key(window), None)
            early = settled.entry(game, state, user_id, window, acting, reading.action)
            if early is not None:
                data[turns.early_key(window)] = early
        pr.night_action_data = data
        pr.has_acted = True
        # No sign of life (``readiness.note_life``) as Ready and a vote are: only some
        # cards have a choice to send, and the table is told who is gone.
        pr.save(update_fields=["night_action_data", "has_acted"])

        # The Doppelganger's look resolves here (her copy must be known to the
        # follow-up and to the close): the one role-dependent step of a request.
        # A look that holds no other player is the server's seeded look.
        if window == 1 and reads and acting == "Doppelganger":
            night_window._resolve_doppelganger_look(game)
            settled.tell_after_the_look(game)
        night_flow._advance_if_ready(game, changed=has_turn)
        return []


def submit_pick(
    game: Game,
    user_id: int,
    raw_picks: object,
    stage: str,
    answered: int,
    asked: int,
) -> list[str]:
    """A phone's ``pick``: the cards tapped so far, kept unread until the window
    closes (``night_picks``). Returns the list of errors (empty = stored), refused as
    a choose is: ``CHOOSE_ERROR_CODES``, ``WrongStageError``; a prompt that has had
    its choose raises ``basics.AlreadyActedError``; a tap older than the newest one
    judged for this prompt (``apps.core.asked``) raises ``StaleRequestError``, last,
    as the vote does. No cards take the tap back; the newest ``asked`` stays, so an
    older tap still on its way cannot put them back.

    Nobody is told and nothing is moved: no event, no count, no close check, no sign
    of life. The role is not even looked up.
    """
    with transaction.atomic():
        game = Game.objects.select_for_update().get(id=game.id)
        require_stage(game, stage, expected=NIGHT_CHOOSE_STAGES)
        window = game.current_wave
        # Read the seats with the caller's row, locking only the caller.
        ids = PlayerRole.objects.filter(game=game).order_by().values("user_id")
        pr = (
            PlayerRole.objects.select_for_update()
            .annotate(seat_ids=ArraySubquery(ids))
            .get(game=game, user_id=user_id)
        )

        chosen = turns.chose_count(pr, window)
        if answered > chosen:
            return [CHOOSE_BAD_COUNT]
        if answered < chosen or chosen >= max_chooses(window):
            raise basics.AlreadyActedError(CHOOSE_ALREADY)
        picks = parse_picks(
            raw_picks,
            own_id=user_id,
            player_ids=set(pr.seat_ids),  # ty: ignore[missing-attribute]
            center_count=len(game.center_cards),
        )
        if picks is None:
            return [CHOOSE_BAD_PICKS]
        scope = [stage, chosen]
        newest = ask.newer(pr.asked, "pick", scope, asked)
        if newest is not None:
            raise ask.StaleRequestError(newest)

        pr.asked = ask.noted(pr.asked, ["pick"], scope, asked)
        pr.night_action_data = {
            **pr.night_action_data,
            night_picks.key(window): {"chosen": chosen, "picks": raw_picks},
        }
        pr.save(update_fields=["asked", "night_action_data"])
        return []


def submit_asks(game: Game, user_id: int, is_open: bool) -> None:
    """A phone's question "Who's with you?" is open, or answered (``night_asks``).

    It names no stage: it is about the whole night, so a late or repeated one does no
    harm. Open is taken from the look at the card on, answered from the first window
    on (a Doppelganger who copied the Minion sees her team there); anything else
    raises ``WrongStageError``.

    The same reads and the same write for every card. Only the answer that ends the
    last wait does more: it closes the window if nothing else is waited for. No event,
    and no sign of life, as a choose is none.
    """
    stages = (LOOK, *NIGHT_CHOOSE_STAGES) if is_open else NIGHT_CHOOSE_STAGES
    with transaction.atomic():
        game = Game.objects.select_for_update().get(id=game.id)
        if stage_name(game) not in stages:
            raise WrongStageError
        pr = PlayerRole.objects.select_for_update().get(game=game, user_id=user_id)
        prs = readiness._player_roles(game)
        waited = night_asks.asking(game, prs)

        word = night_asks.noted(pr.asked, is_open)
        if word != pr.asked:
            pr.asked = word
            pr.save(update_fields=["asked"])
        for row in prs:
            if row.user_id == user_id:
                row.asked = word
        if waited and not night_asks.asking(game, prs):
            night_flow._advance_if_ready(game, prs)


def answer_for(game_id: Any, user_id: int) -> dict[str, Any]:
    """What a taken ``choose`` answers besides its status: the caller's own
    ``night_results`` as ``GET /me/`` lists them now, and the ``chooses_left`` of
    the caller's prompt (0 once the window is over). Read after the choose
    committed, in ONE query (every row of the game, with its user and its game): the
    names, the table and the caller's own row. The same keys, and the same read,
    for every caller; nothing about anyone else."""
    rows = list(
        PlayerRole.objects.filter(game_id=game_id).select_related("game", "user")
    )
    pr = next(row for row in rows if row.user_id == user_id)
    game = pr.game
    window = game.current_wave
    left = 0
    if game.phase == Phase.NIGHT and window in (1, 2):
        left = build_choose_prompt(
            basics.game_state_from(game, rows),
            user_id,
            window,
            turns.prompt_role(pr, window),
            turns.chose_count(pr, window),
        )["chooses_left"]
    names = {row.user_id: public_name(row.user) for row in rows}
    return {
        "night_results": night_results.night_results_for_player(
            game, user_id, names, pr.night_action_data
        ),
        "chooses_left": left,
    }


# ── what a phone reads ──────────────────────────────────────────────────────


def prompt_for(
    game: Game, pr: PlayerRole, state: GameState | None = None
) -> dict[str, Any] | None:
    """The prompt the caller reads from ``GET /me/`` in an open window: every player
    has one, shaped alike (``engine.choose.build_choose_prompt``), with the
    caller's own tapped, unconfirmed cards (``picks``). ``state``: the
    game's engine state when the caller built it already from every row it read
    (``basics.game_state_from``), else it is read here."""
    window = game.current_wave
    if game.phase != Phase.NIGHT or window not in (1, 2):
        return None
    prompt = build_choose_prompt(
        state if state is not None else basics.build_game_state(game),
        pr.user_id,
        window,
        turns.prompt_role(pr, window),
        turns.chose_count(pr, window),
    )
    return {**prompt, "picks": night_picks.tapped(pr, window)}


__all__ = [
    "CHOOSE_ERROR_CODES",
    "WrongStageError",
    "answer_for",
    "prompt_for",
    "submit_asks",
    "submit_choose",
    "submit_pick",
]
