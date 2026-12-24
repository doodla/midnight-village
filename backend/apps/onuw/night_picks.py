"""
A night card that is tapped and not confirmed: kept unread, read at the close.

``night_action_data["pick_<window>"]`` holds ``{"chosen", "picks"}``: the cards a
phone has tapped, for the prompt that showed ``chosen`` (``choose_night.submit_pick``
stores it, a taken choose drops it). It means nothing until the window closes: then
``count_at_close``, the one place that reads it, turns it into what a confirm of the
same cards would have stored, so everything after it cannot tell the two apart. A pick
that holds no action for its role is dropped: the role's timeout default applies.

``read`` and ``stored`` are how the picks of a choose are read and kept, shared with
``choose_night``.

Nobody but the player learns of a pick: it says "tapped", which no rule of the table
shows. So it is no choose (no ``has_acted``, no count), and the close does the same
work whether or not anybody has one.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any

from . import basics, turns
from .engine.choose import (
    Interpretation,
    Pick,
    interpret_choice,
    is_lone_werewolf,
    parse_picks,
)
from .engine.state import GameState
from .models import Game, PlayerRole


@dataclass(frozen=True)
class Reading:
    """What picks mean for the player who made them. ``reads`` is False when their
    role does nothing in the window; ``action`` None when the picks hold no action."""

    acting: str | None
    reads: bool
    lone: bool
    action: Interpretation | None


def read(state: GameState, pr: PlayerRole, window: int, picks: list[Pick]) -> Reading:
    """Read ``picks`` for the role ``pr`` acts as in the window."""
    acting = turns.get_player_acting_role_for_wave(pr, window)
    # One look: a Doppelganger who has not copied has had her look (her first
    # choose, whatever it held), so a later choose of hers reads as nothing.
    looked = acting == "Doppelganger" and turns.chose_count(pr, window) >= 1
    reads = acting is not None and not looked
    lone = acting == "Werewolf" and is_lone_werewolf(state, pr.user_id)
    action = None
    if reads and acting is not None:
        action = interpret_choice(acting, picks, lone_werewolf=lone)
    return Reading(acting, reads, lone, action)


def stored(pr: PlayerRole, window: int, reading: Reading) -> dict[str, Any]:
    """The player's ``night_action_data`` once their choose is taken: one more
    choose counted, the action it means, and no pick."""
    data: dict[str, Any] = dict(pr.night_action_data)
    data.pop(key(window), None)
    data[f"chose_{window}"] = turns.chose_count(pr, window) + 1
    if reading.reads:
        # A role with something to do this window: the latest choose replaces
        # what an earlier one stored (a Doppelganger's follow-up replaces her
        # look's record; the look itself is already resolved and logged).
        data.pop("action_type", None)
        data.pop("targets", None)
        data["wave"] = window
        data["role_acting_as"] = reading.acting
        if reading.action is not None:
            data["action_type"] = reading.action.action_type
            data["targets"] = reading.action.targets
    return data


def key(window: int) -> str:
    """Where a player's tapped cards of an open window wait for its close."""
    return f"pick_{window}"


def tapped(pr: PlayerRole, window: int) -> list[Any]:
    """The cards the player has tapped for the prompt they have now, as sent. One
    tapped for an earlier prompt is never read: a build without picks takes a choose
    and leaves the pick in the row (during a deploy both run)."""
    pick = pr.night_action_data.get(key(window))
    if not isinstance(pick, dict) or pick.get("chosen") != turns.chose_count(
        pr, window
    ):
        return []
    picks = pick.get("picks")
    return picks if isinstance(picks, list) else []


def count_at_close(game: Game, window: int) -> list[PlayerRole]:
    """Take every pick left in the closing window as the choose it would have been
    (the Game row is locked). Every row is read once and written once whoever
    tapped. Returns the rows as they now are."""
    rows = list(game.player_roles.all())
    state = basics.game_state_from(game, rows)
    for pr in rows:
        picks = parse_picks(
            tapped(pr, window),
            own_id=pr.user_id,
            player_ids=state.original_roles,
            center_count=len(game.center_cards),
        )
        reading = read(state, pr, window, picks or [])
        if reading.action is not None:
            pr.night_action_data = stored(pr, window, reading)
            pr.has_acted = True
        else:
            pr.night_action_data = {
                k: v for k, v in pr.night_action_data.items() if k != key(window)
            }
    PlayerRole.objects.bulk_update(rows, ["has_acted", "night_action_data"])
    return rows
