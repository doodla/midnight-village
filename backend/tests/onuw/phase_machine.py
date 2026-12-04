# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""Random long games through the real API, the phase machine's rules held after every move.

``PhaseMachine`` (a Hypothesis rule-based state machine) plays one table
(``tests/onuw/phase_table.Run``, which holds the rules after every move): players join
and leave, the host sets the table and deals, phones look, choose, mark the night seen,
get ready, vote and lock, the host advances and reveals, sockets open and drop, timers
fire and the clock moves.

The first move seats two to five guests beside the host and deals; a deal is the host
setting a deck that fits who is there, then someone dealing it.

Then the same moves are played again on a twin table (``teardown``): the same seed, the
same deal but for two seats holding quiet cards (no night, nothing to choose: Villager,
Tanner, Hunter, from the role table) swapped, where the viewer's own night reads no
seat. Up to the first results, the viewer must be told the same bytes: every answer to
its requests and every message to its socket groups. A difference is a secret reaching
the viewer, or the same moves and seed playing differently (an unseeded draw). With no
quiet pair in the deal the twin is the same game: then it holds determinism alone.
"""

from __future__ import annotations

from collections import Counter
from typing import Any

from hypothesis import strategies as st
from hypothesis.stateful import (
    RuleBasedStateMachine,
    initialize,
    invariant,
    precondition,
    rule,
)

from apps.core.models import ScheduledTimer
from apps.onuw.engine.roles import ROLE_REGISTRY, ActionType
from tests.onuw.phase_table import SEATS, VIEWER, Run
from tests.privacy.plan import reads, reads_own_card
from tests.privacy.two_deals_viewers import first_difference

ME = "/onuw/games/{game_id}/me/"
ACTION = "/onuw/games/{game_id}/action/"
LOOK_OR_READY = "/onuw/games/{game_id}/ready/"
SEEN = "/onuw/games/{game_id}/night-results/seen/"
ADVANCE = "/onuw/games/{game_id}/advance-wave/"
END_TALK = "/onuw/games/{game_id}/end-discussion/"
VOTE = "/onuw/games/{game_id}/vote/"
REVEAL = "/onuw/games/{game_id}/reveal-votes/"
STAGE_WRITES = (ACTION, LOOK_OR_READY, SEEN, ADVANCE, END_TALK, VOTE, REVEAL)
# Every card of the role table as often as a deck may hold it, the Masons as one pair.
UNITS = tuple(
    (name,) * role.max_count if name == "Mason" else (name,)
    for name, role in ROLE_REGISTRY.items()
    for _ in range(1 if name == "Mason" else role.max_count)
)
# Cards with no night and nothing to choose: two of them swapped change nothing anyone
# does, so nothing a seat that never reads them is told.
QUIET = tuple(
    name
    for name, role in ROLE_REGISTRY.items()
    if role.wave is None and role.action_types == (ActionType.NONE,)
)
QUIET_PAIRS = tuple((a, b) for a in QUIET for b in QUIET if a < b)
# Cards whose night reads no seat's card (plan.py's rule): a viewer holding one may not
# learn where the quiet cards lie.
BLIND = tuple(
    name
    for name in ROLE_REGISTRY
    if not reads(name, "players") and not reads_own_card(name)
)
# A few of each length a table may set: off, and the game's own default.
LENGTHS = {
    "card_look_seconds": (0, 30),
    "night_wave_seconds": (0, 30),
    "night_min_window_seconds": (0, 8),
    "night_doppelganger_window_seconds": (0, 10),
    "discussion_seconds": (0, 300),
    "voting_seconds": (0, 120),
    "disconnect_grace_seconds": (0, 25),
    "host_handover_seconds": (0, 600),
}


def seat(run: Run) -> st.SearchStrategy[str]:
    """Any seat, or (as often) whoever hosts now."""
    return st.sampled_from((run.host(),) * len(SEATS) + SEATS)


def a_deck(data: st.DataObject, size: int, first: tuple[str, ...] = ()) -> list[str]:
    """A deck of ``size`` cards (fewer if the pair does not fit) the server accepts,
    ``first`` in it."""
    deck = list(first)
    rest = list(UNITS)
    for name in first:
        rest.remove((name,))
    for unit in data.draw(st.permutations(rest)):
        if len(deck) + len(unit) <= size:
            deck.extend(unit)
    return deck


def stage_is(*stages: str) -> Any:
    return precondition(lambda self: self.run.stage() in stages)


# A move that needs the table there (after the last person left only time passes).
standing = precondition(lambda self: not self.run.gone())
playing = precondition(lambda self: self.run.games and not self.run.gone())


class PhaseMachine(RuleBasedStateMachine):
    """One table played at random (the module's docstring). ``capture`` is pytest-django's
    ``django_capture_on_commit_callbacks``, set by the test."""

    capture: Any = None

    def __init__(self) -> None:
        super().__init__()
        self.run = Run(type(self).capture, twin=False)
        self.ops: list[tuple[Any, ...]] = []
        self.mid_move = False
        self.quiet: list[tuple[str, str] | None] = []

    def do(self, *op: Any) -> Any:
        self.mid_move = True
        self.ops.append(op)
        return self.run.do(op)

    def send(self, method: str, who: str, path: str, body: Any = None) -> Any:
        return self.do("request", method, who, path, body, None)

    @initialize(
        joined=st.integers(2, len(SEATS) - 1),
        data=st.data(),
        seed=st.integers(1, 2**31),
    )
    def seat_the_table_and_deal(
        self, joined: int, data: st.DataObject, seed: int
    ) -> None:
        for name in SEATS[1 : joined + 1]:
            self.send("POST", name, "/lobbies/{code}/join/")
        self.start(data, seed, by_host=True)

    @standing
    @rule(who=st.sampled_from(SEATS))
    def join(self, who: str) -> None:
        self.send("POST", who, "/lobbies/{code}/join/")

    @standing
    @rule(who=st.sampled_from(SEATS))
    def leave(self, who: str) -> None:
        self.send("POST", who, "/lobbies/{code}/leave/")

    @stage_is("lobby")
    @rule(data=st.data(), extra=st.sampled_from((3, 3, 3, 2, 4)))
    def set_the_table(self, data: st.DataObject, extra: int) -> None:
        """Someone sets a deck that may not fit who is there by the deal."""
        size = len(self.run.members()) + extra
        self.set_deck(data.draw(seat(self.run)), data, size)

    def set_deck(
        self, who: str, data: st.DataObject, size: int, first: tuple[str, ...] = ()
    ) -> None:
        lengths = data.draw(
            st.fixed_dictionaries(
                {}, optional={k: st.sampled_from(v) for k, v in LENGTHS.items()}
            )
        )
        roles = dict(Counter(a_deck(data, size, first)))
        body = {"settings": {"deck": "custom", "roles": roles, **lengths}}
        self.send("PATCH", who, "/lobbies/{code}/", body)

    @stage_is("lobby")
    @rule(data=st.data(), seed=st.integers(1, 2**31))
    def deal(self, data: st.DataObject, seed: int) -> None:
        self.start(data, seed, by_host=False)

    def start(self, data: st.DataObject, seed: int, *, by_host: bool) -> None:
        """The host sets a deck for who is there (two quiet cards in it, mostly, for the
        twin to swap), then the host or (``by_host`` False) someone deals."""
        two = data.draw(st.sampled_from((*QUIET_PAIRS, ())))
        self.set_deck(self.run.host(), data, len(self.run.members()) + 3, two)
        roles = self.run.lobby().settings.get("roles") or {}
        deck = sorted(r for r, n in roles.items() for _ in range(n))
        members = self.run.members()
        cards = list(data.draw(st.permutations(deck)))
        dealt = dict(zip(members, cards, strict=False))
        centre = cards[len(members) :]
        if VIEWER in dealt and dealt[VIEWER] not in BLIND:
            places = [n for n in dealt if dealt[n] in BLIND]
            if places:
                other = places[0]
                dealt[VIEWER], dealt[other] = dealt[other], dealt[VIEWER]
        quiet = [n for n in dealt if n != VIEWER and dealt[n] in QUIET]
        pair = next(((a, b) for a in quiet for b in quiet if dealt[a] < dealt[b]), None)
        if VIEWER in dealt and dealt[VIEWER] not in BLIND:
            pair = None
        self.quiet.append(pair)
        who = self.run.host() if by_host else data.draw(seat(self.run))
        self.do("deal", who, seed, dealt, centre, pair)

    @stage_is("lobby")
    @rule(data=st.data())
    def play_again(self, data: st.DataObject) -> None:
        self.send("POST", data.draw(seat(self.run)), "/lobbies/{code}/play-again/")

    @stage_is("look")
    @rule(who=st.sampled_from(SEATS), ready=st.booleans())
    def look(self, who: str, ready: bool) -> None:
        self.send("POST", who, LOOK_OR_READY, {"ready": ready})

    @stage_is("window")
    @rule(who=st.sampled_from(SEATS), data=st.data())
    def answer_the_prompt(self, who: str, data: st.DataObject) -> None:
        self.choose(who, data)

    @stage_is("window", "look")
    @rule(
        who=st.sampled_from(SEATS),
        picks=st.lists(
            st.one_of(
                st.fixed_dictionaries({"player_id": st.integers(0, 8)}),
                st.fixed_dictionaries({"center_index": st.integers(-1, 3)}),
                st.just({"self": True}),
            ),
            max_size=3,
        ),
    )
    def choose_anything(self, who: str, picks: list[dict[str, Any]]) -> None:
        self.send("POST", who, ACTION, {"action_type": "choose", "picks": picks})

    @stage_is("window")
    @rule(data=st.data())
    def advance(self, data: st.DataObject) -> None:
        self.send("POST", data.draw(seat(self.run)), ADVANCE)

    @stage_is("discussion", "voting")
    @rule(who=st.sampled_from(SEATS), seen=st.integers(0, 12))
    def night_seen(self, who: str, seen: int) -> None:
        self.send("POST", who, SEEN, {"seen": seen})

    @stage_is("discussion")
    @rule(who=st.sampled_from(SEATS), ready=st.booleans())
    def ready(self, who: str, ready: bool) -> None:
        self.send("POST", who, LOOK_OR_READY, {"ready": ready})

    @stage_is("discussion")
    @rule(data=st.data())
    def end_talk(self, data: st.DataObject) -> None:
        self.send("POST", data.draw(seat(self.run)), END_TALK)

    @stage_is("voting")
    @rule(who=st.sampled_from(SEATS), to=st.sampled_from(SEATS), lock=st.booleans())
    def vote(self, who: str, to: str, lock: bool) -> None:
        body = {"target_player_id": self.run.t.pid(to), "lock": lock}
        self.send("POST", who, VOTE, body)

    @stage_is("voting")
    @rule(data=st.data())
    def reveal(self, data: st.DataObject) -> None:
        self.send("POST", data.draw(seat(self.run)), REVEAL)

    @stage_is("look", "window", "discussion", "voting")
    @rule(data=st.data())
    def everyone_does_their_part(self, data: st.DataObject) -> None:
        """Each seat in turn does what its stage asks: the progress a table makes."""
        stage = self.run.stage()
        seated = self.run.seated()
        for who in seated:
            if stage == "look":
                self.send("POST", who, LOOK_OR_READY, {"ready": True})
            elif stage == "window":
                self.choose(who, data)
            elif stage == "discussion":
                self.send("POST", who, SEEN, {"seen": 12})
                self.send("POST", who, LOOK_OR_READY, {"ready": True})
            elif stage == "voting":
                to = data.draw(st.sampled_from([n for n in seated if n != who]))
                self.send(
                    "POST",
                    who,
                    VOTE,
                    {"target_player_id": self.run.t.pid(to), "lock": True},
                )
            if self.run.stage() != stage:
                return

    def choose(self, who: str, data: st.DataObject) -> None:
        """``who`` reads its prompt and answers it with picks it offers."""
        page = self.send("GET", who, ME)
        prompt = page.get("action_prompt") if isinstance(page, dict) else None
        if not prompt or prompt.get("chooses_left", 0) <= 0:
            return
        shape = data.draw(st.sampled_from(prompt["shapes"]))
        valid = prompt.get("valid_targets") or {}
        if "players" in shape:
            ids = data.draw(
                st.lists(
                    st.sampled_from(valid.get("player_ids") or [0]),
                    min_size=shape["players"],
                    max_size=shape["players"],
                    unique=True,
                )
            )
            picks = [{"player_id": i} for i in ids]
        elif "center" in shape:
            got = data.draw(
                st.lists(
                    st.integers(0, 2),
                    min_size=shape["center"],
                    max_size=shape["center"],
                    unique=True,
                )
            )
            picks = [{"center_index": i} for i in got]
        else:
            picks = []
        self.send("POST", who, ACTION, {"action_type": "choose", "picks": picks})

    @playing
    @rule(who=st.sampled_from(SEATS))
    def read_own_page(self, who: str) -> None:
        self.send("GET", who, ME)

    @playing
    @rule(
        who=st.sampled_from(SEATS),
        path=st.sampled_from(STAGE_WRITES),
        back=st.integers(1, 30),
        body=st.sampled_from(({}, {"ready": True}, {"seen": 3})),
    )
    def a_late_tap(self, who: str, path: str, back: int, body: dict[str, Any]) -> None:
        """A write naming a stage some moves ago (a phone that was slow to hear)."""
        stale = max(len(self.run.tokens) - back, 0)
        self.do("request", "POST", who, path, body, stale)

    @standing
    @rule(
        socket=st.sampled_from(("game", "lobby")),
        who=st.sampled_from(SEATS),
        up=st.booleans(),
    )
    def a_socket(self, socket: str, who: str, up: bool) -> None:
        self.do("socket", socket, who, up)

    @precondition(lambda self: ScheduledTimer.objects.exists())
    @rule(data=st.data())
    def a_timer_fires(self, data: st.DataObject) -> None:
        self.do("fire", data.draw(st.sampled_from(self.run.timer_keys())))

    @rule(seconds=st.sampled_from((1, 9, 31, 121, 301, 601)))
    def time_passes(self, seconds: int) -> None:
        self.do("clock", seconds)

    @invariant()
    def the_rules_held(self) -> None:
        """``Run.check`` ran in the move itself; reaching here, the move is over."""
        self.mid_move = False

    def teardown(self) -> None:
        first = self.run.close()
        if self.mid_move:
            return
        twin = Run(type(self).capture, twin=True)
        try:
            for op in self.ops:
                twin.do(op)
        finally:
            second = twin.close()
        difference = first_difference(first, second)
        swapped = [p for p in self.quiet if p]
        assert difference is None, (
            f"seat {VIEWER} was told something different when the only change was"
            f" quiet cards it cannot see swapped ({swapped or 'none: the same deal'}):"
            f" a secret reached it, or the same moves and seed played differently."
            f"\n{difference}"
        )
