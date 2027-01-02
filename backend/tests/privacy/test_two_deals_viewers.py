# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""Two games that differ only in what one seat must not know tell that seat the same bytes.

Principle 2, tested as the property (non-interference), not as words to look for: the
same seeded game is played twice, seat for seat, and the second game changes hidden
things. What can be hidden from a seat is every other seat's card, every centre card and
every other seat's vote before the reveal. The viewers are the host and seat 1, each
holding every role in turn (and, in one case each, at the smallest table; in one more, a
seat past them at ten seats); for each,
the cases (cases.py) between them change every place it may not know, which cards lie
in the centre and each kind of werewolf-for-villager swap, and the first also moves
another seat's first vote onto the viewer in one game only; besides, cases move the
viewer's own card (``hit``) and the card its pick that reads nothing lands on
(``blind-pick``).

Everything the viewer is told until the vote's last lock must be byte-identical (what it
is told: two_deals_viewers.py; what it may rightly learn: plan.py); only that comparison failing says
"learns". Each case also checks, from the database, that its two games really differed in
exactly what it claims to change: a case whose games are the same proves nothing and fails
as a ``ScriptError``, as does a scripted move the server refuses. The cases come from the
engine's role table; the routes from the urlconf, the frames from the consumers, and a
route or frame no game reaches is named with its reason (``NO_CARD``, ``AFTER_THE_END``).
"""

from __future__ import annotations

import inspect
from collections.abc import Callable
from dataclasses import replace
from typing import Any

import pytest

from apps.core.consumers import LobbyConsumer, TolerantJsonWebsocketConsumer
from apps.onuw.consumers import GameConsumer
from apps.onuw.engine.roles import ROLE_REGISTRY
from apps.onuw.engine.validation import MAX_SEATS, MIN_SEATS
from tests.privacy.cases import (
    CROSSINGS,
    FAR,
    KINDS,
    MATTERS,
    PAIRED,
    VIEWERS,
    blind_roles,
    cases,
    changed_cards,
    covers,
    due,
    games,
    hidden_cards,
    met,
)
from tests.privacy.plan import Plan
from tests.privacy.sockets import SOCKETS
from tests.privacy.test_two_deals import CASES as MAIN_CASES
from tests.privacy.two_deals_viewers import (
    Seat,
    first_difference,
    methods_of,
    route_of,
    routes,
    script_check,
    told,
)

pytestmark = [pytest.mark.django_db, pytest.mark.uses_timers]

# Every case the cover asks for; one test_two_deals.py already plays is not played twice.
COVERED = cases()
PLAYED_THERE = {games(case.values[1]) for case in MAIN_CASES}
CASES = [c for c in COVERED if games(c.values[1]) not in PLAYED_THERE]


def _places(facts: dict[str, Any]) -> dict[Any, str]:
    return {
        **dict(enumerate(facts["dealt"])),
        **{f"c{i}": card for i, card in enumerate(facts["centre"])},
    }


def _landed(facts: dict[str, Any], viewer: int) -> set[Any]:
    """The places the viewer's own night actions named, from the game's log."""
    out: set[Any] = set()
    for entry in facts["log"]:
        if entry.get("player_id") == facts["ids"][viewer]:
            targets = entry.get("targets") or {}
            out |= {facts["ids"].index(i) for i in targets.get("player_ids", [])}
            if "center_index" in targets:
                out.add(f"c{targets['center_index']}")
    return out


def test_the_cases_change_every_place_each_viewer_may_not_know() -> None:
    """The host and a seat that is not look on holding every role, and one seat past
    them at the largest table, and both again at the smallest (what each viewer's cover
    changes: the next test); every
    role's card is changed somewhere, and each Doppelganger's blind pick is tried."""
    plans = [case.values[1] for case in COVERED]
    assert sorted(VIEWERS.values()) == [0, 1], (
        "the host (seat 0) and a seat that is not"
    )
    held = {(p.viewer, p.dealt[p.viewer]) for p in plans}
    for seat in VIEWERS.values():
        for role in ROLE_REGISTRY:
            assert (seat, role) in held, f"seat {seat} never looks on holding {role}"
    assert held - {(s, r) for s in VIEWERS.values() for r in ROLE_REGISTRY} == {FAR}
    changed_roles = {c for p in plans for c in changed_cards(p)}
    assert changed_roles == set(ROLE_REGISTRY), set(ROLE_REGISTRY) - changed_roles
    assert {case.values[0] for case in COVERED} == set(KINDS)
    assert {len(p.dealt) for p in plans} == {MIN_SEATS, 7, 9, MAX_SEATS}
    assert blind_roles(), "no role picks without reading: the rule reads every pick"
    for seat in VIEWERS.values():
        acting = {
            (p.dealt[seat], p.viewer_role())
            for kind, p in (c.values for c in COVERED)
            if kind == "blind-pick" and p.viewer == seat
        }
        for role in blind_roles():
            assert (role, role) in acting, f"seat {seat}: {role}'s blind pick, no case"
            assert ("Doppelganger", role) in acting, f"seat {seat}: a copied {role}"


def test_each_cover_crosses_a_werewolf_every_way_its_viewer_may_not_know() -> None:
    """Each viewer's cover (cases.covers), all played: whether a card lies in the
    centre changes for each card where the rule allows and for a card of each team that
    matters (``MATTERS``) the viewer may not know; a werewolf-team card swaps with a
    village card seat with seat, seat with centre and centre with centre; and a vote
    moves onto the viewer. Changing each place once is not enough: "a werewolf is in
    the centre" is a function of several places."""
    played = [c.values[1] for c in COVERED if c.values[0] == "cover"]
    plain = [replace(p, wavering=None) for p in played]
    for _, base, own in covers():
        viewer = f"seat {base.viewer} holding {base.dealt[base.viewer]}"
        assert all(p in plain for p in own), f"{viewer}: a case is not played"
        assert played[plain.index(own[0])].wavering is not None, (
            f"{viewer}: no case moves a vote onto it"
        )
        changed = set().union(*(met(p) for p in own))
        for team in (t for t in MATTERS if hidden_cards(base, t)):
            assert ("centre", team) in changed, (
                f"{viewer}: no case changes whether a {team} card is in the centre"
            )
        if all(hidden_cards(base, team) for team in MATTERS):
            for kind in CROSSINGS:
                assert (kind, *MATTERS) in changed, (
                    f"{viewer}: no {kind} swap of a {MATTERS[1]} and a {MATTERS[0]} card"
                )
        for goal in sorted(due(base) - changed, key=str):
            if isinstance(goal, tuple) and goal[0] == "centre":
                raise AssertionError(
                    f"{viewer}: no case changes whether {goal[1]} is in the centre"
                )
            raise AssertionError(f"{viewer}: no case changes {goal}")


def _vote_moved(plan: Plan, off: dict[str, Any], onto: dict[str, Any]) -> None:
    """The case's two games differ in the wavering seat's first vote as it says."""
    votes = list(zip(off["first_votes"], onto["first_votes"], strict=True))
    differ = [seat for seat, (a, b) in enumerate(votes) if a != b]
    script_check(
        differ == [plan.wavering],
        f"the votes did not differ as the case says: {differ}",
    )
    viewer = off["ids"][plan.viewer]
    script_check(
        onto["first_votes"][plan.wavering] == viewer,
        "the vote never landed on the viewer",
    )
    script_check(off["first_votes"][plan.wavering] != viewer, "it always did")


@pytest.mark.privacy_wide
@pytest.mark.parametrize(("kind", "plan"), CASES)
def test_a_hidden_card_never_changes_what_a_seat_is_told(
    kind: str, plan: Plan, seen_by: Callable[[int], Seat]
) -> None:
    viewer = plan.viewer
    seen = seen_by(viewer).games(
        plan.dealt, plan.centre, cycles=plan.cycles, wavering=plan.wavering
    )
    first, first_facts, second_facts = seen.first, seen.first_facts, seen.second_facts

    one, two = _places(first_facts), _places(second_facts)
    moved = {place for place in one if one[place] != two[place]}
    script_check(
        moved == plan.changed(), f"the games did not differ as the case says: {moved}"
    )
    if kind == "hit":
        script_check(
            first_facts["now"][viewer] != second_facts["now"][viewer],
            "the viewer's card was not moved in one game only: the case proves nothing",
        )
    if kind == "blind-pick":
        for facts in (first_facts, second_facts):
            script_check(
                _landed(facts, viewer) & plan.changed(),
                f"the viewer's pick {_landed(facts, viewer)} missed the changed card",
            )
    what = f"the {kind} of {plan.changed()}"
    if plan.wavering is not None:
        _vote_moved(plan, first_facts, second_facts)
        what += f" or seat {plan.wavering}'s vote"
    beats = {item[1] for item in first if item[0] == "ws" and item[2]["type"] == "beat"}
    script_check(beats == set(SOCKETS), f"only these sockets beat: {beats}")
    difference = seen.difference
    assert difference is None, f"seat {viewer} learns {what}: {difference}"


LEAVER = 5
LEFT_BEHIND = {"Seer": 2, "Troublemaker": 3, "Drunk": "c0"}


@pytest.mark.privacy_wide
@pytest.mark.parametrize("card", LEFT_BEHIND)
@pytest.mark.parametrize("seat", sorted(VIEWERS.values()))
def test_a_leave_that_ends_the_night_tells_nothing_of_the_card_left_behind(
    seat: int, card: str, seen_by: Callable[[int], Seat]
) -> None:
    """The others have chosen and the last with a choice leaves: a Robber in one game,
    ``card`` in the other, and a werewolf's seat moves too. That they still had a choice
    to make is what the night's end says, in both games alike."""
    dealt = ["Hunter", "Seer", "Troublemaker", "Werewolf", "Robber", "Tanner"]
    dealt.insert(seat, "Villager")
    cycles = ((LEAVER, LEFT_BEHIND[card]), (4, 6))

    seen = seen_by(seat).games(
        tuple(dealt), ("Drunk", "Werewolf", "Insomniac"), cycles=cycles, leaver=LEAVER
    )

    first, second = _places(seen.first_facts), _places(seen.second_facts)
    script_check(
        (first[LEAVER], second[LEAVER]) == ("Robber", card),
        f"the leaver held {first[LEAVER]}, then {second[LEAVER]}",
    )
    assert seen.difference is None, f"seat {seat} learns a card: {seen.difference}"
    assert seen.first_facts["closed_by_leaving"], "the night went on without them"


@pytest.mark.privacy_wide
@pytest.mark.parametrize("seat", sorted(VIEWERS.values()))
def test_the_comparison_sees_what_the_viewer_may_know(
    seat: int, seen_by: Callable[[int], Seat]
) -> None:
    """Not blind: the viewer's own card, which it may know, shows."""
    plan = next(
        c.values[1]
        for c in CASES
        if len(c.values[1].dealt) == 7 and c.values[1].viewer == seat
    )
    mine = list(plan.dealt)
    taken = mine + list(plan.centre) + list(PAIRED)
    mine[seat] = next(r for r in ROLE_REGISTRY if r not in taken)
    looking = seen_by(seat)
    assert first_difference(
        looking.told(plan.dealt, plan.centre), looking.told(tuple(mine), plan.centre)
    )


# The routes and writes no viewer is answered in a game before the last lock, and why
# none can carry a card: each is the one reason it is never compared.
NO_CARD = {
    "POST api/auth/guest/": "mints a new account: blind to any game",
    "POST api/auth/token/": "mints a token from a password: blind to any game",
    "POST api/auth/token/refresh/": "mints a token from a token: blind to any game",
    "POST api/auth/logout/": "ends the caller's own session: blind to any game",
    "GET api/onuw/internal/sweep-timers/": "the scheduler's call, behind a secret",
    "POST api/onuw/internal/sweep-timers/": "the scheduler's call, behind a secret",
    "GET api/observe/report/": "the owner's report, behind a key: counts, no ids",
    "GET api/observe/diary/": "the owner's, behind a key; tests/observe/test_diary.py",
    "POST api/observe/summary/": "takes the app's own field summary, answers nothing",
    "GET api/onuw/games/<str:game_id>/debug-state/": "DEBUG only: 403 on the live server",
    "POST api/onuw/games/<str:game_id>/debug-fire-timer/": "DEBUG only: 403 live",
    "POST api/lobbies/<code:code>/practice/": "refused once dealt; before, no card is",
    # no game here knocks: tests/onuw/test_knock.py asks it with every pair of cards
    "POST api/onuw/games/<str:game_id>/knock/": "whether it went out: from who is done",
    "game.knock": "who is knocked: an id, the one the count already names",
    "POST api/lobbies/<code:code>/use-offer/": "refused once dealt; before, no card is",
    # sent when the host's phone drops, which no game here plays (core/host._announce)
    "lobby.host_changed": "who hosts now: an id, a name, why, from the lobby's seats",
    "game.host_changed": "who hosts now: an id, a name, why, from the lobby's seats",
    # a seat changes hands only at a waiting table (apps.core.take_over)
    "lobby.seat_lost": "closes the old account's line, before any deal or after the end",
    "game.seat_lost": "closes the old account's line, before any deal or after the end",
}
# Answered or sent only at the reveal or after, when every card is public: the games
# stop before the vote's last lock.
AFTER_THE_END = {
    "POST api/onuw/games/<str:game_id>/reveal-votes/": "the host's reveal itself",
    "GET api/onuw/games/<str:game_id>/results/": "the results",
    "POST api/lobbies/<code:code>/play-again/": "the table's next game",
    "POST api/onuw/lobbies/<code:code>/play-again/": "the table's next game",
    "POST api/lobbies/<code:code>/again/": "a mark on the end board",
    "POST api/lobbies/<code:code>/take-off/": "the game is over: all is public",
    "game.vote_reveal": "the votes, at the reveal",
    "game.game_results": "the results",
    "game.play_again": "the table's next game",
    "game.again_mark": "a mark on the end board",
    "game.player_left": "a leave from the end board",
    "lobby.player_taken_off": "closes the line of one the host took off: never in a game",
    "game.player_taken_off": "closes the line of one the host took off: never in a game",
}
CONSUMERS = {"lobby": LobbyConsumer, "game": GameConsumer}
# receive and receive_json handle input from one phone. The private replies
# are compared with authenticated POSTs in test_contract_privacy and
# test_socket_actions. Only channel-layer messages belong in this inventory.
NOT_FRAMES = {
    "connect",
    "disconnect",
    "receive",
    "receive_json",
    "dispatch",
    "websocket_connect",
}


def _frames() -> set[str]:
    """Every channel message a viewer's consumer has a handler for (its public
    coroutines, its own and those both consumers share: the layer calls one by the
    message's type)."""
    return {
        f"{kind}.{name}"
        for kind, cls in CONSUMERS.items()
        for name, fn in {**vars(TolerantJsonWebsocketConsumer), **vars(cls)}.items()
        if inspect.iscoroutinefunction(fn)
        and not name.startswith("_")
        and name not in NOT_FRAMES
    }


def _routes() -> set[str]:
    """Every route of the urlconf with each method its view takes."""
    paths = routes("K7QX4M", "00000000-0000-0000-0000-000000000000", [1])
    return {f"{m} {route_of(path)}" for path in paths for m in methods_of(path)}


@pytest.mark.privacy_wide
def test_every_route_and_frame_reaches_a_viewer_or_says_why_it_carries_no_card(
    seen_by: Callable[[int], Seat],
) -> None:
    """Each route of the urlconf, with each method its view takes, answers a viewer
    with success in a game, and each message the consumers handle reaches one, or it is
    listed above with its reason. A new route or frame fails here until a game reaches
    it (two_deals_viewers.ViewerTable.sweep) or it is listed."""
    reached: set[str] = set()
    for seat in sorted(VIEWERS.values()):
        plan = next(c.values[1] for c in CASES if c.values[1].viewer == seat)
        items, facts = told(seen_by(seat).capture, plan)
        reached |= facts["heard"]
        reached |= {
            f"{item[1]} {route_of(item[2])}"
            for item in items
            if item[0] == "http" and item[3] < 300
        }
    listed = {**NO_CARD, **AFTER_THE_END}
    every = _routes() | _frames()
    missed = sorted(every - reached - set(listed))
    assert not missed, f"no viewer is answered these, and none is listed: {missed}"
    stale = sorted(set(listed) & reached)
    assert not stale, f"listed as never reaching a viewer, but they do: {stale}"
    gone = sorted(set(listed) - every)
    assert not gone, f"listed, but no such route or frame: {gone}"
