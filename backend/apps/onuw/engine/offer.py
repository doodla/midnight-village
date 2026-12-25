"""
The cards the game offers to take out of an own set, or to put in, when it no longer
fits the players: ``{"seats": 4 | None, "out": {role: count}, "in": {role: count}}``.

NO Django imports allowed in this module. This is pure game logic.
"""

from __future__ import annotations

from typing import Any

from .roles import ROLE_REGISTRY
from .validation import (
    MIN_SEATS,
    cards_in,
    is_card_count,
    seats_of,
    stored_counts,
    validate_onuw_settings,
)

# A Werewolf is in neither order: the host alone decides on those.
OUT_ORDER: tuple[str, ...] = (
    "Villager",
    "Hunter",
    "Drunk",
    "Insomniac",
    "Tanner",
    "Minion",
    "Doppelganger",
    "Mason",
    "Troublemaker",
    "Robber",
    "Seer",
)
IN_ORDER: tuple[str, ...] = (
    "Villager",
    "Insomniac",
    "Drunk",
    "Hunter",
    "Minion",
    "Tanner",
    "Robber",
    "Seer",
    "Troublemaker",
    "Mason",
)
# Roles that only move this many cards at a time.
TOGETHER = {"Mason": 2}


def exactly(
    count: int, order: tuple[str, ...], available: dict[str, int]
) -> dict[str, int] | None:
    """``count`` cards out of ``available``, as many as possible of each role in turn, or
    None when no choice makes exactly that many."""
    if count == 0:
        return {}
    if count > sum(available.get(role, 0) for role in order):
        return None
    role, *rest = order
    step = TOGETHER.get(role, 1)
    most = min(count, available.get(role, 0)) // step * step
    for taken in range(most, -1, -step):
        others = exactly(count - taken, tuple(rest), available)
        if others is not None:
            return {role: taken, **others} if taken else others
    return None


def offer_for(
    settings: dict[str, Any], here: int, *, allow_untimed: bool = True
) -> dict[str, Any] | None:
    """The offer for a table with ``settings`` (as the deal reads them) and ``here``
    players, or None: the automatic deck, a set that fits, no exact choice, or a result
    the deal would refuse.

    With fewer here than the table is set for, but enough to play, it is for who is here
    and ``seats`` says so. Else it is for the table's number, or who is at an open one."""
    if settings.get("deck") == "auto" or not isinstance(settings.get("roles"), dict):
        return None
    if not all(map(is_card_count, stored_counts(settings["roles"]).values())):
        return None
    cards = cards_in(settings["roles"])
    set_for = seats_of(settings)
    seats = here if set_for is not None and MIN_SEATS <= here < set_for else None
    size = seats or set_for or here
    surplus = sum(cards.values()) - (size + 3)
    if surplus == 0:
        return None
    if surplus > 0:
        moved = exactly(surplus, OUT_ORDER, cards)
    else:
        room = {r: ROLE_REGISTRY[r].max_count - cards.get(r, 0) for r in IN_ORDER}
        moved = exactly(-surplus, IN_ORDER, room)
    if moved is None:
        return None
    offer = {
        "seats": seats,
        "out": moved if surplus > 0 else {},
        "in": moved if surplus < 0 else {},
    }
    after = {**settings, **with_offer(settings, offer)}
    if validate_onuw_settings(after, size, allow_untimed=allow_untimed):
        return None
    return offer


def with_offer(settings: dict[str, Any], offer: dict[str, Any]) -> dict[str, Any]:
    """The settings keys ``offer`` changes, with their new values: ``roles``, and
    ``seats`` when it names a number."""
    roles = stored_counts(settings["roles"])
    for role, count in offer["out"].items():
        roles[role] -= count
        if not roles[role]:
            del roles[role]
    for role, count in offer["in"].items():
        roles[role] = roles.get(role, 0) + count
    changed: dict[str, Any] = {"roles": roles}
    if offer["seats"] is not None:
        changed["seats"] = offer["seats"]
    return changed
