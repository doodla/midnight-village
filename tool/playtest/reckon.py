"""The night, the hanging and the winners by docs/specs/onuw/, worked out apart from the
server's engine, so the bench can say whether a played game ended as the rules say.

A night is (dealt, centre, acts): `dealt` {player: role}, `centre` [3 roles], `acts` {player:
act} where an act is what the player picked: a player's name, a pair of names, a centre
index, a pair of indices, or None. A Doppelganger's act is {"copy": name, "then": act}.
"""

VILLAGE, WEREWOLF, ALONE = "village", "werewolf", "tanner"
ORDER = ["Robber", "Troublemaker", "Drunk"]


def move(role, me, act, cards, centre):
    """One role's move of cards, in place."""
    if act is None:
        return
    if role == "Robber":
        cards[me], cards[act] = cards[act], cards[me]
    elif role == "Troublemaker":
        a, b = act
        cards[a], cards[b] = cards[b], cards[a]
    elif role == "Drunk":
        cards[me], centre[act] = centre[act], cards[me]


def night(dealt, centre, acts):
    """(final cards {player: printed role}, final centre, the role the Doppelganger copied)."""
    cards, centre, copied = dict(dealt), list(centre), None
    for me in [p for p, r in dealt.items() if r == "Doppelganger"]:
        act = acts[me]
        copied = dealt[act["copy"]]
        move(copied, me, act.get("then"), cards, centre)
    for role in ORDER:
        for me in [p for p, r in dealt.items() if r == role]:
            move(role, me, acts.get(me), cards, centre)
    return cards, centre, copied


def swaps(dealt, acts):
    """Every swap of the night in order: (who did it, one place, the other); a place is a
    player's name or a centre index."""
    order = [
        (dealt[acts[p]["copy"]], p, acts[p].get("then"))
        for p, r in dealt.items()
        if r == "Doppelganger"
    ]
    order += [(r, p, acts.get(p)) for r in ORDER for p in dealt if dealt[p] == r]
    return [
        (me, *act) if role == "Troublemaker" else (me, me, act)
        for role, me, act in order
        if role in ORDER and act is not None
    ]


def own_line(name, dealt, cards, copied, acts):
    """What the end board says of `name`'s own card (end-board.md, 3a), as a pattern: a
    Doppelganger card may be named by her own role or by the one she copied."""

    def called(role):
        return f"(?:Doppelganger|{copied})" if role == "Doppelganger" else role

    held, was = called(cards[name]), called(dealt[name])
    mine = [s for s in swaps(dealt, acts) if name in s[1:]]
    if not mine:
        return rf"^Your card stayed: you are still the {held}\.$"
    if len(mine) > 1:
        return rf"^You were {was}, now {held}: {len(mine)} swaps\.$"
    doer, a, b = mine[0]
    other = b if a == name else a
    if doer == name:
        how = f"You swapped with {'a middle card' if isinstance(other, int) else other}"
    else:
        by = f"{called(dealt[doer])} {doer}"  # who, by the role they were dealt
        how = f"{by} swapped " + ("with you" if doer == other else f"you and {other}")
    folded = f"You were {was}, now {held}: 1 swap"  # where no line takes the names
    return rf"^(?:{how}: you are now the {held}|{folded})\.$"


def deaths(votes, cards, copied):
    """Who dies: `votes` {player: a player, or None for no one}; absent is no vote."""
    tally = {}
    for target in votes.values():
        tally[target] = tally.get(target, 0) + 1
    most = max((n for p, n in tally.items() if p is not None), default=0)
    if most < 2 or tally.get(None, 0) > most:
        return set()
    dead = {p for p, n in tally.items() if p is not None and n == most}
    shot = {votes.get(p) for p in dead if real(cards[p], copied) == "Hunter"}
    return dead | (shot - {None})


def real(role, copied):
    """The role a card counts as: a Doppelganger card is what she copied."""
    return (copied or "Villager") if role == "Doppelganger" else role


def winners(cards, copied, dead):
    """The winning teams, and the players who win."""
    now = {p: real(r, copied) for p, r in cards.items()}
    wolves = {p for p, r in now.items() if r == "Werewolf"}
    minions = {p for p, r in now.items() if r == "Minion"}
    tanners = {p for p, r in now.items() if r == "Tanner"}
    teams = set()
    if dead & tanners:
        teams.add(ALONE)
    if wolves:
        if dead & wolves:
            teams.add(VILLAGE)
        elif not dead & tanners:
            teams.add(WEREWOLF)
    elif not dead:
        teams.add(VILLAGE)
    elif minions and not dead & tanners and dead - minions:
        teams.add(WEREWOLF)
    won = set()
    for p in now:
        if p in tanners:
            if p in dead:
                won.add(p)
        elif p in wolves | minions:
            if WEREWOLF in teams:
                won.add(p)
        elif VILLAGE in teams:
            won.add(p)
    return teams, won
