# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""What a seat may rightly learn, and one table's pair of games (``Plan``).

What a seat may rightly learn is what its own night reads, and nothing else, decided by
the ACTION TYPE of each pick (``reads``): a look (``PEEK_PLAYER``, ``PEEK_CENTER``, the
lone werewolf's look at the centre) reads the card it looks at, a robbery
(``SWAP_WITH_PLAYER``) the card it takes; a swap of two others (``SWAP_OTHERS``) and a
blind take from the centre (``SWAP_WITH_CENTER``) read nothing. Besides: the seats holding
its kin when its role wakes to see its team (werewolves for a werewolf-team role, its own
role otherwise), and its own card at the end when its role wakes and picks nothing (the
Insomniac). A Doppelganger reads the card it copies, then acts as it. ``Plan`` keeps every
variation outside that: a pick that reads avoids the changed places (and what the changed
seats' own picks touch); a pick that reads nothing goes where it would anyway, so a case
can change exactly the card it lands on; a variation that moves the viewer's kin is not
made, and nobody picks a viewer who reads its own card.
"""

from __future__ import annotations

from dataclasses import dataclass, replace

from apps.onuw.engine.choose import pick_shapes
from apps.onuw.engine.roles import ROLE_REGISTRY, ActionType, Team

CENTRE = 3


def deck_pool() -> list[str]:
    """Every role of the engine's table once, and a second of each role that wakes to see
    its own kind (a pack of werewolves, two masons): a new role is dealt by existing."""
    pool = []
    for role in ROLE_REGISTRY.values():
        pool.append(role.name)
        if ActionType.SEE_TEAM in role.action_types and role.max_count >= 2:
            pool.append(role.name)
    return pool


def kin_of(role: str) -> set[str]:
    """Who a role that wakes to see its team sees (nobody, for any other role)."""
    found = ROLE_REGISTRY[role]
    if ActionType.SEE_TEAM not in found.action_types:
        return set()
    if found.team == Team.WEREWOLF:
        return {
            r.name
            for r in ROLE_REGISTRY.values()
            if r.team == Team.WEREWOLF
            and ActionType.SEE_TEAM in r.action_types
            and r.max_count >= 2
        }
    return {role}


def reads_own_card(role: str) -> bool:
    found = ROLE_REGISTRY[role]
    return found.wave is not None and found.action_types == (ActionType.NONE,)


def copies(role: str) -> bool:
    return ROLE_REGISTRY[role].wave == 1


# The action types whose pick of a seat reads the card picked: a look, a robbery.
SEAT_READS = {ActionType.PEEK_PLAYER, ActionType.SWAP_WITH_PLAYER}


def reads(role: str, kind: str) -> bool:
    """Whether a pick by ``role`` of a seat (``kind`` "players") or of a centre card
    ("center") reads the card picked, from the role's action types. A swap of two others
    and a blind take from the centre read nothing. The one centre pick a team-seeing role
    makes is the lone werewolf's look (engine/choose.pick_shapes), which reads."""
    found = ROLE_REGISTRY[role]
    types = set(found.action_types)
    if kind == "players":
        return bool(types & SEAT_READS)
    return ActionType.PEEK_CENTER in types or (
        ActionType.SEE_TEAM in types and found.team == Team.WEREWOLF
    )


def first_shape(role: str, *, lone: bool = False) -> tuple[str, int]:
    """The pick a phone acting as ``role`` makes: its prompt's first shape (``_picks``)."""
    ((kind, want),) = pick_shapes(role, lone_werewolf=lone)[0].items()
    return kind, want


Place = int | str  # a seat, or "c0".."c2" for a centre card


@dataclass(frozen=True)
class Plan:
    """One table: the cards by seat, the centre, the viewer's seat, and what the second
    game changes: the cards of places, each cycle turned by one (``cycles``; a cycle of
    two is a swap), or one seat's first vote (``wavering``, onto the viewer in one game
    and elsewhere in the other). In both games ``leaver`` leaves the table as the last
    the night waits for: a seat with a choice in both (that it had one still to make may
    be learnt), neither the host nor the viewer."""

    dealt: tuple[str, ...]
    centre: tuple[str, ...]
    viewer: int
    cycles: tuple[tuple[Place, ...], ...] = ()
    wavering: int | None = None
    leaver: int | None = None
    second: bool = False

    @property
    def names(self) -> list[str]:
        return [f"Seat{n}" for n in range(len(self.dealt))]

    def card(self, place: Place) -> str:
        return (
            self.centre[int(place[1])] if isinstance(place, str) else self.dealt[place]
        )

    def other(self) -> Plan:
        """The second game."""
        dealt, centre = list(self.dealt), list(self.centre)
        for cycle in self.cycles:
            cards = [self.card(p) for p in cycle]
            for place, card in zip(cycle, cards[1:] + cards[:1], strict=True):
                if isinstance(place, str):
                    centre[int(place[1])] = card
                else:
                    dealt[place] = card
        return replace(self, dealt=tuple(dealt), centre=tuple(centre), second=True)

    def first(self) -> Plan:
        return replace(self, second=False)

    def changed(self) -> set[Place]:
        return {place for cycle in self.cycles for place in cycle}

    def viewer_role(self) -> str:
        """The role the viewer acts as: a Doppelganger is the card its own pick copies."""
        role = self.dealt[self.viewer]
        picks = self.seat_picks(self.viewer, 1, protect=False)
        return self.dealt[picks[0]] if copies(role) and picks else role

    def protected(self) -> set[int]:
        """Seats nobody else picks: a viewer that reads its own card at the end."""
        return {self.viewer} if reads_own_card(self.viewer_role()) else set()

    def order(self, seat: int) -> list[int]:
        count = len(self.dealt)
        return [(seat - step) % count for step in range(1, count)]

    def seat_picks(
        self, seat: int, want: int, *, protect: bool = True, reading: bool = True
    ) -> list[int]:
        """The seats a seat's picks name: its neighbours to the left, in order. A
        viewer's pick that reads skips the changed places and what the changed seats'
        own picks name; one that reads nothing skips nothing."""
        skip = (self.protected() if protect and seat != self.viewer else set()) | {seat}
        if seat == self.viewer and reading:
            changed = {p for p in self.changed() if isinstance(p, int)}
            skip |= changed | {s for c in changed for s in self.order(c)[:2]}
        return [s for s in self.order(seat) if s not in skip][:want]

    def centre_picks(self, seat: int, want: int, *, reading: bool = True) -> list[int]:
        """The viewer picks from the centre's far end, a look past the changed cards;
        the others from its near end."""
        if seat != self.viewer:
            return list(range(CENTRE))[:want]
        changed = {int(p[1]) for p in self.changed() if isinstance(p, str)}
        skip = changed if reading else set()
        return [i for i in reversed(range(CENTRE)) if i not in skip][:want]

    def blind_landing(self) -> list[Place]:
        """Where the viewer's pick that reads nothing lands (a Troublemaker's two seats,
        the Drunk's centre card, a Doppelganger's once it acts as either): [] for a
        viewer whose picks all read."""
        acting = self.viewer_role()
        kind, want = first_shape(acting)
        if kind not in ("players", "center") or reads(acting, kind):
            return []
        if kind == "players":
            return list(self.seat_picks(self.viewer, want, reading=False))
        return [f"c{i}" for i in self.centre_picks(self.viewer, want, reading=False)]

    def looks_at_centre(self) -> bool:
        acting = self.viewer_role()
        return first_shape(acting, lone=not self.kin_seats())[0] == "center"

    def effective(self, seat: int) -> str:
        """The role a seat acts as: a Doppelganger is the card its first pick copies."""
        if seat == self.viewer:
            return self.viewer_role()
        role = self.dealt[seat]
        return self.dealt[self.seat_picks(seat, 1)[0]] if copies(role) else role

    def kin_seats(self) -> set[int]:
        kin = kin_of(self.effective(self.viewer))
        return {
            s
            for s in range(len(self.dealt))
            if s != self.viewer and self.effective(s) in kin
        }

    def hidden_from_viewer(self) -> bool:
        """The rule above, checked on both games of the pair."""
        two = self.other()
        if self.viewer in self.changed():
            return False
        if self.kin_seats() != two.kin_seats():
            return False
        return self.effective(self.viewer) == two.effective(self.viewer)

    def playable(self) -> bool:
        """Every pick the viewer's prompts ask for finds its places: one that reads,
        past the changed places (``seat_picks``, ``centre_picks``)."""
        lone = not self.kin_seats()
        for role in dict.fromkeys((self.dealt[self.viewer], self.viewer_role())):
            kind, want = first_shape(role, lone=lone)
            reading = reads(role, kind)
            if kind == "players":
                got = self.seat_picks(self.viewer, want, reading=reading)
            elif kind == "center":
                got = self.centre_picks(self.viewer, want, reading=reading)
            else:
                continue
            if len(got) < want:
                return False
        return True
