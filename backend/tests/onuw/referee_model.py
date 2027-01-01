"""A second reading of the rules, to judge the engine by. Follows docs/specs/onuw/index.md, the pages it names and
first-time-play.md, "How the server reads a choose": a rule changed on purpose changes its page and this file.
It imports nothing of the server's.

Seats are 0..n-1. A spot is ("p", seat) or ("c", center slot). The Doppelganger acts as the role she
copied; whoever holds her card at the end wins and loses as that role.
"""

W, MI, V, S = "werewolf", "minion", "villager", "seer"
R, T, D, INS = "robber", "troublemaker", "drunk", "insomniac"
MA, H, TA, DO = "mason", "hunter", "tanner", "doppelganger"
NO_ONE = "no_one"


def team(role):
    return {W: "werewolf", MI: "werewolf", TA: "tanner"}.get(role, "village")


class Night:
    def __init__(self, dealt, center):
        self.cards, self.center, self.copied = list(dealt), list(center), None
        self.learned = {seat: [] for seat in range(len(dealt))}  # facts, in order
        self.moves = []  # (who, spot, spot)
        self.asked = []  # {seat: role}, each time somebody is asked to choose

    def at(self, spot):
        return (self.cards if spot[0] == "p" else self.center)[spot[1]]

    def swap(self, who, a, b):
        x, y = self.at(a), self.at(b)
        for (where, i), card in ((a, y), (b, x)):
            (self.cards if where == "p" else self.center)[i] = card
        self.moves.append((who, a, b))


def read_pick(role, me, picks):
    """The spots a choose means; () is nothing."""
    others = [p for p in picks if p[0] == "p" and p[1] != me]
    centers = [p for p in picks if p[0] == "c"]
    two = tuple(picks[:2])
    pair = len(two) == 2 and two[0] != two[1]
    if role == S and pair and all(p[0] == "c" for p in two):
        return two
    if role in (S, R, DO):
        return tuple(others[:1])
    if role == T:
        return two if pair and all(p in others for p in two) else ()
    return tuple(centers[:1]) if role in (D, W) else ()


def act(night, me, role, picks, server):
    """Seat ``me`` acts as ``role``. ``server(kind, me)`` is the choice the server made for a player who made none."""
    spots, learned = read_pick(role, me, picks), night.learned[me]
    if role == D:  # must move a card; hears the slot, never the card
        spot = spots[0] if spots else ("c", server("drunk", me))
        night.swap(me, ("p", me), spot)
        learned.append(("drank", spot[1]))
    elif not spots:
        learned.append(("nothing",))
    elif role == S and spots[0][0] == "c":
        learned.append(("saw_center", tuple((p[1], night.at(p)) for p in spots)))
    elif role == S:
        learned.append(("saw_player", spots[0][1], night.at(spots[0])))
    elif role == R:
        night.swap(me, ("p", me), spots[0])
        learned.append(("robbed", spots[0][1], night.at(("p", me))))
    else:
        night.swap(me, *spots)
        learned.append(("swapped", frozenset(p[1] for p in spots)))


def play_night(dealt, center, picks1, picks2, server, *, look_confirmed):
    """``picks1``: the Doppelganger's look, then her follow-up. ``picks2``: seat -> picks, everyone else's.
    Cards tapped and not confirmed as a window ends count like confirmed ones, so they stand in both alike."""
    night, seats = Night(dealt, center), range(len(dealt))
    awake = list(dealt)  # who wakes goes by the card dealt
    if DO in dealt:
        dop = dealt.index(DO)
        night.asked.append({dop: DO})
        look = read_pick(DO, dop, picks1[0] if picks1 else [])
        target = look[0][1] if look else server("look", dop)
        night.copied = dealt[target]
        night.learned[dop].append(("copied", target, night.copied))
        if night.copied in (S, R, T, D):
            follow_up = picks1[1] if len(picks1) > 1 else []
            if look_confirmed:  # a look made as her window ends leaves no time for it
                night.asked.append({dop: night.copied})
            act(night, dop, night.copied, follow_up, server)
        elif night.copied == MI:
            wolves = frozenset(i for i in seats if dealt[i] == W)
            night.learned[dop].append(("team", W, wolves))
        elif night.copied in (W, MA, INS):
            awake[dop] = night.copied  # wakes with them
    wolves = frozenset(i for i in seats if awake[i] == W)
    masons = frozenset(i for i in seats if awake[i] == MA)
    for i in seats:
        if awake[i] in (W, MI):
            night.learned[i].append(("team", W, wolves - {i}))
        if awake[i] == MA:
            night.learned[i].append(("team", MA, masons - {i}))
    if len(wolves) == 1:
        (alone,) = wolves
        for spot in read_pick(W, alone, picks2.get(alone, [])):
            night.learned[alone].append(("saw_center", ((spot[1], night.at(spot)),)))
    movers = {i: role for i, role in enumerate(dealt) if role in (S, R, T, D)}
    if len(wolves) == 1:
        movers |= dict.fromkeys(wolves, W)
    if movers:
        night.asked.append(movers)
    for role in (S, R, T, D):
        if role in dealt:
            seat = dealt.index(role)
            act(night, seat, role, picks2.get(seat, []), server)
    for i in seats:
        if awake[i] == INS:
            night.learned[i].append(("own_card", night.cards[i]))
    return night


def resolve(cards, copied, votes):
    """Deaths and winners. ``votes``: seat -> seat or NO_ONE; a seat that never voted is absent."""
    role = [(copied or V) if card == DO else card for card in cards]
    against = [sum(v == seat for v in votes.values()) for seat in range(len(cards))]
    no_one = sum(v == NO_ONE for v in votes.values())
    most = max(against)
    hanged = {
        i for i, n in enumerate(against) if n == most and most >= 2 and most >= no_one
    }
    shot = {votes.get(i, NO_ONE) for i in hanged if role[i] == H} - {NO_ONE}
    dead = hanged | shot  # a Hunter who is shot shoots nobody
    fallen = {role[i] for i in dead}
    teams = {"tanner"} if TA in fallen else set()
    if W in role:
        if W in fallen:
            teams.add("village")
        elif TA not in fallen:
            teams.add("werewolf")
    elif not dead:
        teams.add("village")
    elif MI in role and fallen - {MI, TA}:
        teams.add("werewolf")
    winners = {
        i for i, r in enumerate(role) if team(r) in teams and (r != TA or i in dead)
    }
    return {
        "role": role,
        "hanged": hanged,
        "dead": dead,
        "teams": teams,
        "winners": winners,
    }
