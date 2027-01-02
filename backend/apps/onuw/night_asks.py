"""
Who is still at "Who's with you?" when everyone who chooses has chosen.

A phone tells the server that its question is open and, later, answered
(``choose_night.submit_asks``, or with the look at the card, ``voting.set_ready``).
Every phone says so whatever its card, and every word is kept alike, in
``PlayerRole.asked["asks"]``. ``asking`` is the one reader: it waits only for a player
who has a team to look at, only in window 2, and only until the clock phones show
reaches zero (``basics.clock_zero``: without one, until the answer), so a question never
opens or lengthens the extra night time.

Kept in ``asked`` and not in ``night_action_data``, which its player is shown at the
results. A build that does not know the entry carries it along unread and closes the
window without waiting (during a deploy both run).
"""

from __future__ import annotations

from typing import Any

from django.utils import timezone

from . import basics, night_window, readiness
from .engine.choose import is_lone_werewolf
from .engine.state import GameState
from .models import Game, PlayerRole

ASKS = "asks"
OPEN, ANSWERED = "open", "answered"


def noted(asked: dict[str, Any], is_open: bool) -> dict[str, Any]:
    """``asked`` with the phone's word in it (a copy). An answer is final: an open
    that comes after it, late or sent again, leaves it answered."""
    if is_open and asked.get(ASKS) == ANSWERED:
        return asked
    return {**asked, ASKS: OPEN if is_open else ANSWERED}


def has_team(state: GameState, user_id: int) -> bool:
    """The player is asked who is with them: a Mason, the Minion, a werewolf who is
    not alone, and a Doppelganger who became one of them."""
    role = state.doppelganger_copied_role.get(user_id, state.original_roles[user_id])
    if role == "Werewolf":
        return not is_lone_werewolf(state, user_id)
    return role in ("Mason", "Minion")


def asking(game: Game, prs: list[PlayerRole]) -> bool:
    """Somebody the early end of window 2 waits for has an open question. ``prs``: the
    game's rows as ``readiness._player_roles`` reads them."""
    now = timezone.now()
    zero = basics.clock_zero(game)
    if game.current_wave != 2 or (zero is not None and now >= zero):
        return False
    asked = [pr for pr in prs if pr.asked.get(ASKS) == OPEN]
    if not asked:
        return False
    state = basics.game_state_from(game, prs)
    grace = readiness._grace_seconds(game)
    return any(
        has_team(state, pr.user_id) and not readiness._is_gone(game, pr, grace, now)
        for pr in asked
    )


def early_close_delay(game: Game, prs: list[PlayerRole]) -> float | None:
    """Seconds until a window whose choices are all made may close: its minimum
    length, or the clock's visible zero while somebody is ``asking``. None: no clock
    ends it, so only the answer closes it."""
    if not asking(game, prs):
        return night_window._min_close_delay(game)
    zero = basics.clock_zero(game)
    if zero is None:
        return None
    return max(0.0, (zero - timezone.now()).total_seconds())
