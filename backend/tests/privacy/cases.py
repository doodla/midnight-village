# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""The two-deal test's cases (test_two_deals.py), made from the engine's role table.

A viewer is a seat and the role it holds: the host (seat 0, who deals and runs the night)
and seat 1 (a phone like any other), each holding every role of ``ROLE_REGISTRY`` in turn.
What a viewer may not know is every other seat's card and every centre card, but its
kin's seats (two_deals.py says what each role learns). For each viewer, ``cover`` makes
pairs of games that between them change every one of those places: each case turns the
cards of as many places as the rule lets it (every place it names gets another card), and
the next case takes the places still unchanged, until none is left. A place no case can
change fails here, at collection, naming the viewer: so a new role or a new seat is never
left out by a list nobody updated.

Besides the cover, two kinds move the viewer's own night: ``hit`` (the seat whose pick
lands on the viewer takes or moves its card in one game only) and ``blind-pick`` (the
card a pick of the viewer's that reads nothing lands on: a Troublemaker's two seats, the
Drunk's centre card, a Doppelganger's copying either).
"""

from __future__ import annotations

from typing import Any

import pytest

from apps.onuw.engine.roles import ROLE_REGISTRY, ActionType
from tests.privacy.two_deals import CENTRE, Place, Plan, copies, deck_pool, first_shape
from tests.privacy.two_deals import reads as reads_pick

# The seats that look on: the host, and one that is not. Never the last seat, which
# never locks its vote (two_deals.play).
VIEWERS = {"host": 0, "seat1": 1}
PAIRED = ("Mason",)  # cards a deck holds two of or none (engine/validation.py)
MOVES = {ActionType.SWAP_WITH_PLAYER, ActionType.SWAP_OTHERS}
OWN_MOVES = {ActionType.SWAP_WITH_PLAYER, ActionType.SWAP_WITH_CENTER}
KINDS = ("cover", "hit", "blind-pick")
# The table size each kind is played at. No kind depends on the size (each is about
# which card is where): the cover at the smaller table, a hit at the larger.
SIZE = {"cover": 7, "hit": 9, "blind-pick": 7}


def deal(
    role: str, seats: int, turn: int, viewer: int
) -> tuple[tuple[str, ...], tuple[str, ...]]:
    """The viewer holds ``role``; the rest of the pool, turned by ``turn`` so each case
    leaves different cards out, goes round the other seats and into the centre."""
    pool = deck_pool()
    pool.remove(role)
    turn %= len(pool)
    pool = pool[turn:] + pool[:turn]
    others, centre = pool[: seats - 1], pool[seats - 1 : seats - 1 + CENTRE]
    if "Werewolf" not in others:  # a werewolf among the others, so its seat can leak
        wolf = pool.index("Werewolf")
        others[-1], pool[wolf] = pool[wolf], others[-1]
        centre = pool[seats - 1 : seats - 1 + CENTRE]
    dealt = [*others[:viewer], role, *others[viewer:]]
    used = dealt + list(centre)
    spare = [c for c in pool if c not in PAIRED and c not in used]
    for paired in PAIRED:
        if (dealt + list(centre)).count(paired) == 1:
            if role == paired:
                seat = max(
                    s for s, c in enumerate(dealt) if c != "Werewolf" and s != viewer
                )
                dealt[seat] = paired
            else:
                where = dealt if paired in dealt else centre
                where[where.index(paired)] = spare.pop(0)
    return tuple(dealt), tuple(centre)


def copying(
    role: str, turn: int, viewer: int
) -> tuple[tuple[str, ...], tuple[str, ...]]:
    """A deal whose Doppelganger viewer copies ``role``: its look lands on its left-hand
    neighbour, who holds it."""
    for step in range(len(deck_pool())):
        dealt, centre = (list(x) for x in deal("Doppelganger", 7, turn + step, viewer))
        if role not in dealt + centre:
            continue
        left = (viewer - 1) % len(dealt)
        where = dealt if role in dealt else centre
        where[where.index(role)], dealt[left] = dealt[left], role
        if any(c == "Werewolf" for s, c in enumerate(dealt) if s not in (viewer, left)):
            return tuple(dealt), tuple(centre)
    raise AssertionError(f"no deal seats a Doppelganger beside a {role}")


def lone_werewolf(viewer: int) -> tuple[tuple[str, ...], tuple[str, ...]]:
    """A werewolf viewer with no other at the table: it looks at a centre card."""
    dealt, centre = (list(x) for x in deal("Werewolf", 7, 0, viewer))
    for seat, card in enumerate(dealt):
        if card == "Werewolf" and seat != viewer:
            spot = next(
                i for i, c in enumerate(centre) if c != "Werewolf" and c not in PAIRED
            )
            dealt[seat], centre[spot] = centre[spot], card
    return tuple(dealt), tuple(centre)


def places(plan: Plan) -> list[Place]:
    return [*range(len(plan.dealt)), *(f"c{i}" for i in range(CENTRE))]


def unknown(plan: Plan) -> set[Place]:
    """What the viewer may not know: every other seat's card and every centre card, but
    the seats of its kin (a werewolf's fellow werewolves, a mason's fellow mason)."""
    return set(places(plan)) - {plan.viewer} - plan.kin_seats()


def fits(plan: Plan) -> bool:
    """Every place the case names gets another card, the viewer may know none of it,
    and the viewer's picks find their places."""
    two = plan.other()
    return (
        all(plan.card(p) != two.card(p) for p in plan.changed())
        and plan.hidden_from_viewer()
        and plan.playable()
    )


def cover(dealt, centre, viewer: int) -> list[Plan]:
    """Cases whose changed places together are every place the viewer may not know."""
    base = Plan(dealt, centre, viewer)
    order = places(base)
    left = [p for p in order if p in unknown(base)]
    plans: list[Plan] = []
    while left:
        cycles: list[tuple[Place, ...]] = []

        def used(cycles=cycles) -> set[Place]:
            return {p for c in cycles for p in c}

        def tried(trial: list[tuple[Place, ...]]) -> bool:
            return fits(Plan(dealt, centre, viewer, cycles=tuple(trial)))

        partners = left + [p for p in order if p in unknown(base) and p not in left]
        for a in left:
            for b in partners:
                if a not in used() and b not in used() | {a}:
                    if tried([*cycles, (a, b)]):
                        cycles.append((a, b))
        for a in [p for p in left if p not in used()]:
            for i, cycle in enumerate(cycles):
                trial = [*cycles[:i], (*cycle, a), *cycles[i + 1 :]]
                if tried(trial):
                    cycles[:] = trial
                    break
        if not cycles:
            raise AssertionError(
                f"seat {viewer} holding {dealt[viewer]}: no case changes {left}"
            )
        plan = Plan(dealt, centre, viewer, cycles=tuple(cycles))
        plans.append(plan)
        left = [p for p in left if p not in plan.changed()]
    return plans


def _moves(role: str) -> bool:
    return bool(MOVES & set(ROLE_REGISTRY[role].action_types))


def _hits_viewer(dealt, role: str, viewer: int) -> bool:
    """A mover at the seat whose first pick is the viewer changes the viewer's card: a
    taker takes it; a swapper swaps it with the viewer's other neighbour, if that differs.
    Not for a viewer that moves its own card afterwards (it ends with what it takes)."""
    if OWN_MOVES & set(ROLE_REGISTRY[dealt[viewer]].action_types):
        return False
    if ActionType.SWAP_WITH_PLAYER in ROLE_REGISTRY[role].action_types:
        return True
    return _moves(role) and dealt[(viewer - 1) % len(dealt)] != dealt[viewer]


def _pairs(kind: str, dealt, centre, viewer: int) -> list[tuple[Place, Place]]:
    """The swaps of one kind the deal allows, in the order they are tried."""
    seats = [s for s in range(len(dealt)) if s != viewer]
    plan = Plan(dealt, centre, viewer)
    left = (viewer + 1) % len(dealt)  # the seat whose first pick is the viewer
    if kind == "hit":
        hits: list[tuple[Place, Place]] = [
            (m, left)
            for m in seats
            if _hits_viewer(dealt, dealt[m], viewer)
            and m != left
            and not _moves(dealt[left])
        ] + [
            (left, b)
            for b in seats
            if _hits_viewer(dealt, dealt[left], viewer) and not _moves(dealt[b])
        ]
        return hits
    landed = plan.blind_landing()
    return [
        (p, q)
        for p in landed
        for q in [*seats, *(f"c{i}" for i in range(CENTRE))]
        if q not in landed and plan.card(p) != plan.card(q)
    ]


def variation(kind: str, dealt, centre, viewer: int) -> Plan | None:
    """The first swap of ``kind`` hidden from the viewer by the rule in two_deals.py."""
    for swap in _pairs(kind, dealt, centre, viewer):
        plan = Plan(dealt, centre, viewer, cycles=(swap,))
        if not fits(plan) or (kind == "hit" and plan.protected()):
            continue
        if kind == "blind-pick" and not set(plan.blind_landing()) & plan.changed():
            continue
        return plan
    return None


def changed_cards(plan: Plan) -> set[str]:
    return {plan.card(p) for p in plan.changed()} | {
        plan.other().card(p) for p in plan.changed()
    }


def who(plan: Plan) -> str:
    return next(name for name, seat in VIEWERS.items() if seat == plan.viewer)


def case(kind: str, plan: Plan, label: str) -> Any:
    viewer = plan.dealt[plan.viewer]
    if viewer != plan.viewer_role():
        viewer += f"-as-{plan.viewer_role()}"
    return pytest.param(
        kind, plan, id=f"{who(plan)}-{viewer}-{len(plan.dealt)}-{kind}-{label}"
    )


def blind_roles() -> set[str]:
    """The roles with a pick that reads nothing (two_deals.reads)."""
    return {
        role
        for role in ROLE_REGISTRY
        if (kind := first_shape(role)[0]) in ("players", "center")
        and not reads_pick(role, kind)
    }


def cases() -> list[Any]:
    """For each viewer (the host and seat 1, each role): its cover, and a hit and a
    blind pick where the deal allows one. Then a Doppelganger copying each role whose
    pick reads nothing, and a lone werewolf, which looks at a centre card."""
    out = []
    for name, seat in VIEWERS.items():
        for turn, role in enumerate(sorted(ROLE_REGISTRY)):
            dealt = {size: deal(role, size, turn, seat) for size in (7, 9)}
            for n, plan in enumerate(cover(*dealt[SIZE["cover"]], seat)):
                out.append(case("cover", plan, str(n)))
            for kind in ("hit", "blind-pick"):
                plan = variation(kind, *dealt[SIZE[kind]], seat)
                if plan is not None:
                    tail = "-".join(sorted(changed_cards(plan)))
                    out.append(case(kind, plan, tail))
        for turn, role in enumerate(sorted(blind_roles())):
            if copies(role):
                continue
            plan = variation("blind-pick", *copying(role, turn, seat), seat)
            assert plan is not None, (
                f"{name}: no blind-pick for a Doppelganger as {role}"
            )
            out.append(case("blind-pick", plan, "copied"))
        for n, plan in enumerate(cover(*lone_werewolf(seat), seat)):
            out.append(case("cover", plan, f"lone-{n}"))
    return out
