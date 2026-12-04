# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""The two-deal test's cases (test_two_deals_viewers.py), made from the engine's role table.

A viewer is a seat and the role it holds: the host (seat 0, who deals and runs the night)
and seat 1 (a phone like any other), each holding every role of ``ROLE_REGISTRY`` in turn.
What a viewer may not know is every other seat's card and every centre card, but its kin's
seats (plan.py says what each role learns). For each viewer, ``cover`` makes pairs of games that between them change, as far
as the rule lets (``due``): every one of those places; whether each card that wakes or is
on the werewolf team lies in the centre, and whether some werewolf-team card and some
village card does; and each kind of swap of a werewolf-team card with a village card
(seat with seat, seat with centre, centre with centre). Each case changes as much as it
can, and the next takes what is still unchanged, from a deal one step from the viewer's
when its own deal cannot. Anything left fails here, at collection, naming the viewer and
what no case changes: so a new role or a new seat is never left out by a list nobody
updated. One more case, the first of its cover, has a seat past them look on at the
largest table (``FAR``); and one each has the viewers look on at the smallest (``SMALL``).

Besides the cover, two kinds move the viewer's own night: ``hit`` (the seat whose pick
lands on the viewer takes or moves its card in one game only) and ``blind-pick`` (the
card a pick of the viewer's that reads nothing lands on: a Troublemaker's two seats, the
Drunk's centre card, a Doppelganger's copying either).
"""

from __future__ import annotations

from collections.abc import Iterator
from dataclasses import replace
from functools import cache
from typing import Any

import pytest

from apps.onuw.engine.roles import ROLE_REGISTRY, ActionType, Team
from apps.onuw.engine.validation import MAX_SEATS, MIN_SEATS
from tests.privacy.plan import (
    CENTRE,
    Place,
    Plan,
    copies,
    deck_pool,
    first_shape,
    kin_of,
)
from tests.privacy.plan import reads as reads_pick

# The seats that look on: the host, and one that is not. Never the last seat, which
# never locks its vote (two_deals_viewers.play).
VIEWERS = {"host": 0, "seat1": 1}
PAIRED = ("Mason",)  # cards a deck holds two of or none (engine/validation.py)
MOVES = {ActionType.SWAP_WITH_PLAYER, ActionType.SWAP_OTHERS}
OWN_MOVES = {ActionType.SWAP_WITH_PLAYER, ActionType.SWAP_WITH_CENTER}
KINDS = ("cover", "hit", "blind-pick")
# The kinds of swap a cover makes of two cards of different teams, by how many of the
# two places are centre cards; and the two teams each kind must swap for every viewer.
CROSSINGS = ("seat-seat", "seat-centre", "centre-centre")
MATTERS = tuple(sorted((Team.WEREWOLF, Team.VILLAGE)))
# A seat past the two viewers, at the largest table, holding the role the deleted
# ten-seat check watched: one case, so a leak tied to a seat's number or the table's
# size shows there too.
FAR = (MAX_SEATS // 2, "Insomniac")
# What each viewer holds at the smallest table: a card with no night, so its one case
# changes every place there (the other seats and the centre), whoever deals.
SMALL = "Villager"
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


def crossing(plan: Plan, cycle: tuple[Place, ...]) -> tuple[str, ...] | None:
    """A swap of two cards of different teams: its kind and the two teams."""
    teams = sorted({ROLE_REGISTRY[plan.card(p)].team for p in cycle})
    if len(cycle) != 2 or len(teams) != 2:
        return None
    return (CROSSINGS[sum(isinstance(p, str) for p in cycle)], *teams)


def met(plan: Plan) -> set[Any]:
    """What a case changes: each place whose card differs, whether each card lies in
    the centre (``("centre", card)``, and ``("centre", team)`` for its team), and the
    kind of each swap of two cards of different teams (``crossing``)."""
    two = plan.other()
    out: set[Any] = set(plan.changed())
    for card in set(plan.dealt + plan.centre):
        if (card in plan.centre) != (card in two.centre):
            out |= {("centre", card), ("centre", ROLE_REGISTRY[card].team)}
    return out | {c for cycle in plan.cycles if (c := crossing(plan, cycle))}


def hidden_cards(plan: Plan, team: Team) -> list[str]:
    """The cards of ``team`` whose place the viewer may not know, by the rule: the
    pool's, but its own, its kin's and the one a Doppelganger copies."""
    pool = deck_pool()
    pool.remove(plan.dealt[plan.viewer])
    acting = plan.viewer_role()
    if acting != plan.dealt[plan.viewer]:
        pool.remove(acting)
    kin = kin_of(acting)
    return [c for c in pool if c not in kin and ROLE_REGISTRY[c].team == team]


def _tells(card: str) -> bool:
    role = ROLE_REGISTRY[card]
    return role.wave is not None or role.team == Team.WEREWOLF


def due(base: Plan) -> set[Any]:
    """What the cover of a deal must change (``met``): every place the viewer may not
    know; whether each card that wakes or is on the werewolf team lies in the centre,
    where one swap the rule allows moves it in or out (a sleeper's card in the centre
    changes no night), and for each team that matters (``MATTERS``) one of its cards
    the viewer may not know; and, while the viewer may not know where some
    werewolf-team card is, each kind of swap of one with a village card."""
    out: set[Any] = set(unknown(base))
    hidden = [p for p in places(base) if p in unknown(base)]
    for seat in (p for p in hidden if isinstance(p, int)):
        for slot in (p for p in hidden if isinstance(p, str)):
            plan = replace(base, cycles=((seat, slot),))
            if fits(plan):
                out |= {
                    ("centre", card)
                    for card in (plan.card(seat), plan.card(slot))
                    if ("centre", card) in met(plan) and _tells(card)
                }
    out |= {("centre", team) for team in MATTERS if hidden_cards(base, team)}
    if all(hidden_cards(base, team) for team in MATTERS):
        out |= {(kind, *MATTERS) for kind in CROSSINGS}
    return out


def _case(base: Plan, wanted: set[Any], first: set[Any]) -> Plan:
    """One case of this deal: swaps, those that meet any of ``first`` first, then the
    likeliest to meet what is wanted, each kept if the case then meets something more
    and nothing less; then each place still wanted joins a swap, if the case still
    meets all it did."""
    hidden = [p for p in places(base) if p in unknown(base)]
    alone = {}
    for i, a in enumerate(hidden):
        for b in hidden[i + 1 :]:
            plan = replace(base, cycles=((a, b),))
            if fits(plan):
                got = met(plan) & wanted
                alone[(a, b)] = (not got & first, -len(got))
    cycles: list[tuple[Place, ...]] = []
    have: set[Any] = set()
    for pair in sorted(alone, key=alone.__getitem__):
        trial = replace(base, cycles=(*cycles, pair))
        if set(pair) & {p for c in cycles for p in c} or not fits(trial):
            continue
        if have <= (got := met(trial)) and (got - have) & wanted:
            cycles.append(pair)
            have = got
    for place in [p for p in hidden if p in wanted and p not in have]:
        for i, cycle in enumerate(cycles):
            trial = replace(
                base, cycles=(*cycles[:i], (*cycle, place), *cycles[i + 1 :])
            )
            if fits(trial) and have <= (got := met(trial)):
                cycles[i], have = (*cycle, place), got
                break
    return replace(base, cycles=tuple(cycles))


def _near(base: Plan) -> Iterator[Plan]:
    """Deals one step from the base, the viewer's night and kin as there: two places'
    cards swapped, or one place given a card the deal left out (never a paired one)."""
    order = [p for p in places(base) if p != base.viewer]
    out = [
        replace(replace(base, cycles=((a, b),)).other(), cycles=(), second=False)
        for i, a in enumerate(order)
        for b in order[i + 1 :]
        if base.card(a) != base.card(b)
    ]
    left = deck_pool()
    for card in (*base.dealt, *base.centre):
        left.remove(card)
    for place in (p for p in order if base.card(p) not in PAIRED):
        for card in dict.fromkeys(c for c in left if c not in PAIRED):
            dealt, centre = list(base.dealt), list(base.centre)
            if isinstance(place, str):
                centre[int(place[1])] = card
            else:
                dealt[place] = card
            out.append(Plan(tuple(dealt), tuple(centre), base.viewer))
    for near in out:
        if (near.viewer_role(), near.kin_seats()) == (
            base.viewer_role(),
            base.kin_seats(),
        ):
            yield near


def _cover(base: Plan, first: set[Any]) -> list[Plan]:
    wanted = due(base)
    plans: list[Plan] = []
    while wanted:
        plan = _case(base, wanted, first)
        if not met(plan) & wanted:
            plan = next(
                (
                    p
                    for near in _near(base)
                    if met(p := _case(near, wanted, first)) & wanted
                ),
                plan,
            )
        if not met(plan) & wanted:
            raise AssertionError(
                f"seat {base.viewer} holding {base.dealt[base.viewer]}:"
                f" no case changes {wanted}"
            )
        plans.append(plan)
        wanted -= met(plan)
    return plans


def cover(dealt, centre, viewer: int) -> list[Plan]:
    """Cases that between them change all a deal's cover must (``due``): from the deal
    itself while they can, then from a deal one step from it (a centre-centre swap of a
    werewolf-team card needs one in the centre). The fewer of two orders: the swaps
    that meet the most first, or each kind of crossing first."""
    base = Plan(dealt, centre, viewer)
    kinds = {(kind, *MATTERS) for kind in CROSSINGS}
    return min((_cover(base, first) for first in (set(), kinds)), key=len)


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
    """The first swap of ``kind`` hidden from the viewer by the rule in plan.py."""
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


def games(plan: Any) -> tuple[Any, ...]:
    """A case's two games: the viewer, the vote it moves and both deals. Two cases with
    the same games are one case, whichever file plays it (test_two_deals.py's too)."""
    one, two = plan.first(), plan.other()
    return (
        plan.viewer,
        plan.wavering,
        frozenset({(one.dealt, one.centre), (two.dealt, two.centre)}),
    )


def who(plan: Plan) -> str:
    names = {seat: name for name, seat in VIEWERS.items()}
    return names.get(plan.viewer, f"seat{plan.viewer}")


def case(kind: str, plan: Plan, label: str) -> Any:
    viewer = plan.dealt[plan.viewer]
    if viewer != plan.viewer_role():
        viewer += f"-as-{plan.viewer_role()}"
    return pytest.param(
        kind, plan, id=f"{who(plan)}-{viewer}-{len(plan.dealt)}-{kind}-{label}"
    )


def blind_roles() -> set[str]:
    """The roles with a pick that reads nothing (plan.reads)."""
    return {
        role
        for role in ROLE_REGISTRY
        if (kind := first_shape(role)[0]) in ("players", "center")
        and not reads_pick(role, kind)
    }


@cache
def covers() -> tuple[tuple[str, Plan, tuple[Plan, ...]], ...]:
    """Each viewer's deal and its cover: the host and seat 1 holding each role and as a
    lone werewolf."""
    out = []
    for seat in VIEWERS.values():
        for turn, role in enumerate(sorted(ROLE_REGISTRY)):
            out.append(("", deal(role, SIZE["cover"], turn, seat), seat))
        out.append(("lone-", lone_werewolf(seat), seat))
    return tuple(
        (label, Plan(*table, seat), tuple(cover(*table, seat)))
        for label, table, seat in out
    )


def far() -> Plan:
    """The first case of the cover of a seat past the viewers at the largest table."""
    seat, role = FAR
    return cover(*deal(role, MAX_SEATS, 0, seat), seat)[0]


def small(seat: int) -> Plan:
    """The first case of the cover of a viewer at the smallest table (``SMALL``)."""
    return cover(*deal(SMALL, MIN_SEATS, 0, seat), seat)[0]


def wavering(plan: Plan) -> Plan:
    """The case also moves a seat's first vote onto the viewer in one game only."""
    return replace(plan, wavering=(plan.viewer + 3) % len(plan.dealt))


def cases() -> list[Any]:
    """For each viewer: its cover (``covers``; the first case also moves a vote onto
    the viewer), its one case at the smallest table (``small``: no vote moves, as the
    third seat on is the viewer itself), the far seat's one case (``far``), and for the host and seat 1
    holding each role a hit and a blind pick where the deal allows one, a
    Doppelganger copying each role whose pick reads nothing, and a case of the cover
    of a Doppelganger copying each role that sees its team (#341)."""
    out = []
    for label, _, plans in covers():
        for n, plan in enumerate(plans):
            plan = wavering(plan) if n == 0 else plan
            out.append(case("cover", plan, f"{label}{n}"))
    out.append(case("cover", wavering(far()), "far"))
    out += [case("cover", small(seat), "small") for seat in VIEWERS.values()]
    for name, seat in VIEWERS.items():
        for turn, role in enumerate(sorted(ROLE_REGISTRY)):
            for kind in ("hit", "blind-pick"):
                plan = variation(kind, *deal(role, SIZE[kind], turn, seat), seat)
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
        for turn, role in enumerate(sorted(r for r in ROLE_REGISTRY if kin_of(r))):
            plans = cover(*copying(role, turn, seat), seat)
            plan = next((p for p in plans if p.viewer_role() == role), None)
            assert plan is not None, f"{name}: no cover case copies a {role}"
            out.append(case("cover", plan, "copied-team"))
    return out
