# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""Two games that differ only in what one seat must not know tell that seat the same bytes.

Principle 2, tested as the property (non-interference), not as words to look for: the
same seeded game is played twice, seat for seat, and the second game changes hidden
things. What can be hidden from a seat is every other seat's card, every centre card and
every other seat's vote before the reveal. The viewers are the host and seat 1, each
holding every role in turn; for each, the cases (cases.py) between them change every
place it may not know, and besides move its own card (``hit``) and the card its pick
that reads nothing lands on (``blind-pick``); two more move another seat's first vote
onto the viewer, or off it.

Everything the viewer is told until the vote's last lock must be byte-identical (what it
is told, and what it may rightly learn: two_deals.py); only that comparison failing says
"learns". Each case also checks, from the database, that its two games really differed in
exactly what it claims to change: a case whose games are the same proves nothing and fails
as a ``ScriptError``, as does a scripted move the server refuses. The cases come from the
engine's role table; the routes from the urlconf, the frames from the consumers, and a
route or frame no game reaches is named with its reason (``NO_CARD``, ``AFTER_THE_END``).
"""

from __future__ import annotations

import inspect
from collections.abc import Callable
from typing import Any

import pytest

from apps.core.consumers import LobbyConsumer
from apps.onuw.consumers import GameConsumer
from apps.onuw.engine.roles import ROLE_REGISTRY
from tests.privacy.cases import (
    KINDS,
    PAIRED,
    VIEWERS,
    blind_roles,
    cases,
    changed_cards,
    deal,
    unknown,
)
from tests.privacy.sockets import SOCKETS
from tests.privacy.two_deals import (
    Plan,
    Seat,
    first_difference,
    methods_of,
    route_of,
    routes,
    script_check,
    told,
)

pytestmark = [pytest.mark.django_db, pytest.mark.uses_timers]

CASES = cases()
VOTE_CASES = [
    pytest.param(Plan(*deal("Villager", 7, 0, 1), 1, wavering=4), id="villager-at-7"),
    pytest.param(Plan(*deal("Werewolf", 9, 5, 1), 1, wavering=5), id="werewolf-at-9"),
    pytest.param(Plan(*deal("Seer", 7, 2, 0), 0, wavering=4), id="host-seer-at-7"),
]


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
    """The host and a seat that is not, each holding every role: between its cases,
    every other seat and every centre card it may not know gets another card."""
    plans = [case.values[1] for case in CASES]
    assert sorted(VIEWERS.values()) == [0, 1], (
        "the host (seat 0) and a seat that is not"
    )
    held = {(p.viewer, p.dealt[p.viewer]) for p in plans}
    for seat in VIEWERS.values():
        for role in ROLE_REGISTRY:
            assert (seat, role) in held, f"seat {seat} never looks on holding {role}"
    tables: dict[Any, set[Any]] = {}
    for kind, plan in (case.values for case in CASES):
        if kind == "cover":
            key = (plan.viewer, plan.dealt, plan.centre)
            tables.setdefault(key, set()).update(plan.changed())
    assert {(seat, dealt[seat]) for seat, dealt, _ in tables} == held
    for (seat, dealt, centre), changed in tables.items():
        missed = unknown(Plan(dealt, centre, seat)) - changed
        assert not missed, f"seat {seat} holding {dealt[seat]}: {missed} never changes"
    changed_roles = {c for p in plans for c in changed_cards(p)}
    assert changed_roles == set(ROLE_REGISTRY), set(ROLE_REGISTRY) - changed_roles
    assert {case.values[0] for case in CASES} == set(KINDS)
    assert {len(p.dealt) for p in plans} == {7, 9}
    assert blind_roles(), "no role picks without reading: the rule reads every pick"
    for seat in VIEWERS.values():
        acting = {
            (p.dealt[seat], p.viewer_role())
            for kind, p in (c.values for c in CASES)
            if kind == "blind-pick" and p.viewer == seat
        }
        for role in blind_roles():
            assert (role, role) in acting, f"seat {seat}: {role}'s blind pick, no case"
            assert ("Doppelganger", role) in acting, f"seat {seat}: a copied {role}"


@pytest.mark.parametrize("plan", VOTE_CASES)
def test_another_seats_vote_before_the_reveal_never_changes_what_a_seat_is_told(
    plan: Plan, seen_by: Callable[[int], Seat]
) -> None:
    seen = seen_by(plan.viewer).games(plan.dealt, plan.centre, wavering=plan.wavering)
    off_facts, onto_facts = seen.first_facts, seen.second_facts

    votes = list(zip(off_facts["first_votes"], onto_facts["first_votes"], strict=True))
    differ = [seat for seat, (a, b) in enumerate(votes) if a != b]
    script_check(
        differ == [plan.wavering],
        f"the votes did not differ as the case says: {differ}",
    )
    viewer = off_facts["ids"][plan.viewer]
    script_check(
        onto_facts["first_votes"][plan.wavering] == viewer,
        "the vote never landed on the viewer",
    )
    script_check(off_facts["first_votes"][plan.wavering] != viewer, "it always did")
    difference = seen.difference
    assert difference is None, (
        f"seat {plan.viewer} learns seat {plan.wavering}'s vote: {difference}"
    )


@pytest.mark.parametrize(("kind", "plan"), CASES)
def test_a_hidden_card_never_changes_what_a_seat_is_told(
    kind: str, plan: Plan, seen_by: Callable[[int], Seat]
) -> None:
    viewer = plan.viewer
    seen = seen_by(viewer).games(plan.dealt, plan.centre, cycles=plan.cycles)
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
    beats = {item[1] for item in first if item[0] == "ws" and item[2]["type"] == "beat"}
    script_check(beats == set(SOCKETS), f"only these sockets beat: {beats}")
    difference = seen.difference
    assert difference is None, (
        f"seat {viewer} learns the {kind} of {plan.changed()}: {difference}"
    )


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
    "POST api/observe/summary/": "takes the app's own field summary, answers nothing",
    "GET api/onuw/games/<str:game_id>/debug-state/": "DEBUG only: 403 on the live server",
    "POST api/onuw/games/<str:game_id>/debug-fire-timer/": "DEBUG only: 403 live",
    "POST api/lobbies/<str:code>/practice/": "refused once dealt; before, no card is",
    # sent when the host's phone drops, which no game here plays (core/host._announce)
    "lobby.host_changed": "who hosts now: an id, a name, why, from the lobby's seats",
    "game.host_changed": "who hosts now: an id, a name, why, from the lobby's seats",
}
# Answered or sent only at the reveal or after, when every card is public: the games
# stop before the vote's last lock.
AFTER_THE_END = {
    "POST api/onuw/games/<str:game_id>/reveal-votes/": "the host's reveal itself",
    "GET api/onuw/games/<str:game_id>/results/": "the results",
    "POST api/lobbies/<str:code>/play-again/": "the table's next game",
    "POST api/onuw/lobbies/<str:code>/play-again/": "the table's next game",
    "game.vote_reveal": "the votes, at the reveal",
    "game.game_results": "the results",
    "game.play_again": "the table's next game",
}
CONSUMERS = {"lobby": LobbyConsumer, "game": GameConsumer}
NOT_FRAMES = {"connect", "disconnect", "receive_json", "dispatch", "websocket_connect"}


def _frames() -> set[str]:
    """Every channel message a viewer's consumer has a handler for (its public
    coroutines: the layer calls one by the message's type)."""
    return {
        f"{kind}.{name}"
        for kind, cls in CONSUMERS.items()
        for name, fn in vars(cls).items()
        if inspect.iscoroutinefunction(fn)
        and not name.startswith("_")
        and name not in NOT_FRAMES
    }


def _routes() -> set[str]:
    """Every route of the urlconf with each method its view takes."""
    paths = routes("K7QX4M", "00000000-0000-0000-0000-000000000000", [1])
    return {f"{m} {route_of(path)}" for path in paths for m in methods_of(path)}


def test_every_route_and_frame_reaches_a_viewer_or_says_why_it_carries_no_card(
    seen_by: Callable[[int], Seat],
) -> None:
    """Each route of the urlconf, with each method its view takes, answers a viewer
    with success in a game, and each message the consumers handle reaches one, or it is
    listed above with its reason. A new route or frame fails here until a game reaches
    it (two_deals.ViewerTable.sweep) or it is listed."""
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
