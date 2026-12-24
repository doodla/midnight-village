"""The night, the hanging and the winners by docs/specs/onuw/, worked out apart from the
server's engine, so the bench can say whether a played game ended as the rules say.

A night is (dealt, centre, acts): `dealt` {player: role}, `centre` [3 roles], `acts` {player:
act} where an act is what the player picked: a player's name, a pair of names, a centre
index, a pair of indices, or None. A Doppelganger's act is {"copy": name, "then": act}.
"""

VILLAGE, WEREWOLF, ALONE = "village", "werewolf", "neutral"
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
