"""
The cards the game offers to take out of a set, or to put in, when it no longer
fits the players: ``{"seats": 4 | None, "out": {role: count}, "in": {role: count}}``.

NO Django imports allowed in this module. This is pure game logic.
"""

from __future__ import annotations

from collections import Counter
from typing import Any

from .decks import auto_deck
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
# The cards no game should lose while another can go; and those a host puts in because
# they like them (a Villager only fills the set).
CORE = frozenset({"Troublemaker", "Robber", "Seer"})
CHOSEN = frozenset(OUT_ORDER) - CORE - {"Villager"}
# Beside the table's settings: ``{role: count}``, the CHOSEN the host put in one by one.
BY_HAND = "by_hand"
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


def with_by_hand(settings: dict[str, Any], before: dict[str, int]) -> dict[str, Any]:
    """``settings`` as the host just changed them, with the cards put in by hand: those
    noted and still in, and each one more than ``before``, the cards that stood."""
    noted = {key: value for key, value in settings.items() if key != BY_HAND}
    if settings.get("deck") == "auto":
        return noted
    old = settings.get(BY_HAND) or {}
    by_hand = {
        role: count
        for role, now in cards_in(settings.get("roles")).items()
        if role in CHOSEN
        and (count := min(now, old.get(role, 0) + max(0, now - before.get(role, 0))))
    }
    return {**noted, BY_HAND: by_hand} if by_hand else noted


def taken_out(
    count: int, cards: dict[str, int], by_hand: dict[str, int]
) -> dict[str, int] | None:
    """``count`` cards to take out of ``cards``, or None: the game's core last, and
    before it as few as possible of those ``by_hand``."""
    own = {r: min(by_hand.get(r, 0), n) for r, n in cards.items() if r in CHOSEN}
    for role, step in TOGETHER.items():
        if own.get(role, 0) % step:
            own[role] = cards[role]
    core = {r: n for r, n in cards.items() if r in CORE}
    rest = {r: n - own.get(r, 0) for r, n in cards.items() if r not in CORE}
    for last in range(count + 1):
        for chosen in range(count - last + 1):
            split = zip(
                (count - last - chosen, chosen, last), (rest, own, core), strict=True
            )
            parts = [exactly(n, OUT_ORDER, pool) for n, pool in split]
            if None not in parts:
                return dict(sum(map(Counter, filter(None, parts)), Counter()))
    return None


def offer_for(
    settings: dict[str, Any], here: int, *, allow_untimed: bool = True
) -> dict[str, Any] | None:
    """The offer for a table with ``settings`` (as the deal reads them) and ``here``
    players, or None: a set that fits, no exact choice, or a result the deal would
    refuse. The automatic deck follows by itself, but fewer here than its number are
    shown what goes and comes first.

    With fewer here than the table is set for, but enough to play, it is for who is here
    and ``seats`` says so. Else it is for the table's number, or who is at an open one."""
    if settings.get("deck") == "auto":
        return _automatic(settings, here, allow_untimed)
    if not isinstance(settings.get("roles"), dict):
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
        moved = taken_out(surplus, cards, settings.get(BY_HAND) or {})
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


def _automatic(
    settings: dict[str, Any], here: int, allow_untimed: bool
) -> dict[str, Any] | None:
    set_for = seats_of(settings)
    if set_for is None or not MIN_SEATS <= here < set_for:
        return None
    chip = settings.get("deck_chip")
    now, then = (Counter(auto_deck(size, chip)) for size in (set_for, here))
    after = {**settings, "seats": here}
    if now == then or validate_onuw_settings(after, here, allow_untimed=allow_untimed):
        return None
    return {"seats": here, "out": dict(now - then), "in": dict(then - now)}


def with_offer(settings: dict[str, Any], offer: dict[str, Any]) -> dict[str, Any]:
    """The settings keys ``offer`` changes, with their new values: ``roles`` of an own
    set, and ``seats`` when it names a number."""
    if settings.get("deck") == "auto":
        return {"seats": offer["seats"]}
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
