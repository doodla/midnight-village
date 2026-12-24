# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""One scripted game through the real API, and everything one seat (the viewer) is told.

The script is written by seat, never by role: every seat does what its own ``/me/`` prompt
asks, picking by one rule (``Plan.seat_picks``), and every scripted move must succeed. So
two games dealt differently play the same moves seat for seat, and anything the viewer is
told that differs between them can only come from what the viewer must not know. A move
the server refuses, or a case whose two games do not differ as it says, is a
``ScriptError``: the script could not play, which is not the comparison failing (a break
that only does that proves nothing, tool/breaks_verdict.py).

What a seat may rightly learn, and the pair of games of one table: plan.py.

What the viewer is told: every answer to a request it makes (status, headers, body), and
every frame its lobby and game sockets send. Those are the viewer's REAL consumers
(``LobbyConsumer``, ``GameConsumer``): their own ``connect`` (the groups it joins, what it
sends at once, the first beat), every group message the layer carries to a group they
joined, through their own handlers, one heartbeat at each stage, and there the view a
phone coming back is sent (``sockets.come_back``). They run in the
test's own thread and database connection (``ViewerSocket``), so they see the test's
transaction. At each stage, an answer from every route of the urlconf: GET, and each write
its view takes (while voting, every write), each in a savepoint undone after; so the
host's own routes (advance the wave) answer the host where they work. And each request
``POST /repeat/`` takes, in its envelope.
"""

from __future__ import annotations

import ast
import re
from collections.abc import Callable, Iterator
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from django.db import transaction
from django.test import override_settings
from django.urls import URLPattern, URLResolver, get_resolver, resolve

import pytest
from rest_framework_simplejwt.tokens import AccessToken

from apps.core.consumers import LobbyConsumer
from apps.onuw.consumers import GameConsumer
from apps.onuw.models import Game, PlayerRole
from apps.onuw.protocol import stage_token
from tests.contract.recorder import REPEAT, Recording, Table, recording
from tests.privacy.plan import Place, Plan, reads
from tests.privacy.sockets import ViewerSocket, come_back

ME = "/onuw/games/{game_id}/me/"
ACTION = "/onuw/games/{game_id}/action/"
ADVANCE = "/onuw/games/{game_id}/advance-wave/"
READY = "/onuw/games/{game_id}/ready/"
VOTE = "/onuw/games/{game_id}/vote/"
RESULTS = "/onuw/games/{game_id}/results/"
SEEN = "/onuw/games/{game_id}/night-results/seen/"
# Server-Timing's only noise: the measured times of the connection and of the whole answer
TIMING_NOISE = re.compile(r"\b(connect|total);dur=[0-9.]+")
# Requests a game refuses whoever sends them, at any stage: bodies of the wrong type,
# refused by the views' own checks. The game's own refusals: ``ViewerTable.refusals``.
REFUSED = (
    (ACTION, {"action_type": "choose", "picks": "x"}),
    (ACTION, {"action_type": "choose", "picks": [{"player_id": "x"}]}),
    (VOTE, {"target_player_id": "x", "lock": False}),
    (READY, {"ready": "x"}),
)
# Picks the server refuses as malformed whoever sends them, sent at night where a choose
# reaches the reading of its picks: centre picks off the board or of the wrong type, more
# picks than any role makes, a "self" that is not true.
MALFORMED_PICKS = (
    [{"center_index": "x"}],
    [{"center_index": 9}],
    [{"center_index": 0}, {"center_index": 1}, {"center_index": 2}],
    [{"self": 1}],
)
NOBODY = 0  # a player id no account has
# Routes that mint accounts and tokens, random by design and blind to any game: asked
# with GET only.
MINTS = ("/auth/",)
WRITES = ("POST", "PATCH", "DELETE")
# The host's one write whose answer is the end: from the reveal every card is public,
# so the comparison stops before it (the vote's last lock, likewise).
ENDS = "/reveal-votes/"
SETTINGS = Path(__file__).resolve().parents[2] / "config" / "settings"


def live_setting(name: str) -> Any:
    """A setting as the live server has it: read from settings/vercel.py, else base.py."""
    for module in ("vercel.py", "base.py"):
        for node in ast.parse((SETTINGS / module).read_text()).body:
            if isinstance(node, ast.Assign) and any(
                isinstance(t, ast.Name) and t.id == name for t in node.targets
            ):
                return ast.literal_eval(node.value)
    raise LookupError(name)


class ScriptError(Exception):
    """The script could not play as written: a move refused, a pick off the prompt, a
    case whose two games do not differ as it says. Not an AssertionError on purpose:
    it is not the comparison, so a break that only causes it kills nothing."""


def script_check(ok: object, why: str) -> None:
    if not ok:
        raise ScriptError(f"the script could not play: {why}")


def route_of(path: str) -> str:
    """The urlconf's pattern that answers an app path (``api/lobbies/<str:code>/``)."""
    return resolve("/api" + path).route


def methods_of(path: str) -> list[str]:
    """The methods a route's view has a handler for (any other is a bare 405)."""
    view = resolve("/api" + path).func
    cls = getattr(view, "view_class", None) or getattr(view, "cls", None)
    return [m for m in ("GET", *WRITES) if hasattr(cls, m.lower())]


def routes(code: str, game_id: str, player_ids: list[int]) -> list[str]:
    """Every route of the urlconf, its parameters filled for this table (a player id with
    every seat's in turn)."""

    def fills(route: str) -> Iterator[str]:
        ids = player_ids if re.search(r"<int:", route) else [player_ids[0]]
        for pid in ids:

            def fill(match: re.Match, pid: int = pid) -> str:
                kind, name = match[1] or "str", match[2]
                if "code" in name:
                    return code
                if "game" in name or kind == "uuid":
                    return game_id
                return str(pid) if kind == "int" else "x"

            yield "/" + re.sub(r"<(?:(\w+):)?(\w+)>", fill, route)

    def walk(patterns, prefix: str) -> Iterator[str]:
        for entry in patterns:
            route = prefix + str(entry.pattern)
            if isinstance(entry, URLResolver):
                yield from walk(entry.url_patterns, route)
            elif isinstance(entry, URLPattern) and not route.startswith("admin/"):
                yield from fills(route)

    return sorted(
        {r.removeprefix("/api") for r in walk(get_resolver().url_patterns, "")}
    )


class _UndoError(Exception):
    pass


class ViewerTable(Table):
    """A table that keeps everything one seat is told."""

    viewer: str
    told: list[Any]
    seen_messages: int
    sockets: list[ViewerSocket]
    heard: set[str]  # the channel messages the viewer's consumers handled
    chose: dict[str, Any] | None  # the viewer's last choose, sent again as a refusal

    def request(self, method: str, who: str, path: str, *args: Any, **kw: Any):
        status, body = super().request(method, who, path, *args, **kw)
        if who == self.viewer:
            headers = {
                k: TIMING_NOISE.sub(r"\1;dur=?", v)
                for k, v in sorted(self.last_response.items())
            }
            self.told.append(["http", method, path, status, headers, body])
        self.drain()
        return status, body

    def call(self, method: str, who: str, path: str, body: Any = None) -> Any:
        """A scripted move: refused, it is the script that cannot play."""
        got, payload = self.request(method, who, path, body)
        script_check(got < 300, f"{method} {path} as {who}: {got} {payload}")
        return payload

    def connect(self, name: str) -> None:
        """A game socket opens: the viewer's is its real consumer."""
        if name != self.viewer:
            super().connect(name)
            return
        self.sockets.append(
            ViewerSocket(self, "game", GameConsumer, game_id=str(self.game_id))
        )
        self.drain()

    def connect_lobby(self, name: str) -> None:
        if name != self.viewer:
            super().connect_lobby(name)
            return
        self.sockets.append(ViewerSocket(self, "lobby", LobbyConsumer, code=self.code))
        self.drain()

    def drain(self) -> None:
        """Every message the layer carried since, to the viewer's sockets that joined
        its group (each socket's own handler says what its phone is sent)."""
        while self.seen_messages < len(self.layer.sent):
            index = self.seen_messages
            group, message = self.layer.sent[index]
            self.seen_messages += 1
            for socket in self.sockets:
                if socket.deliver(index, group, message):
                    handler = message["type"].replace(".", "_")
                    self.heard.add(f"{socket.kind}.{handler}")

    def beat(self) -> None:
        for socket in self.sockets:
            socket.beat()
        self.drain()

    def undone(self, method: str, path: str, body: Any) -> None:
        """The viewer's write, answered, then undone."""
        try:
            with transaction.atomic():
                self.request(method, self.viewer, path, body)
                raise _UndoError
        except _UndoError:
            pass

    def sweep(self, *, every_method: bool = False) -> None:
        """A beat of each of the viewer's sockets, each opened again as after a dead line
        (``come_back``), then the viewer asks every route, and sends it each write its
        view takes (``every_method``: every write); a write is undone after it is
        answered. So the host's own routes (advance the wave, end
        the talk) answer the host at the stage they work in. At every stage the viewer
        also marks its night results seen, the one write a phone sends at any stage."""
        self.beat()
        come_back(self)
        ids = [self.pid(n) for n in self.players]
        host = self.viewer == next(iter(self.players))
        for path in routes(self.code, self.game_id, [self.pid(self.viewer), *ids]):
            self.request("GET", self.viewer, path)
            if path.startswith(MINTS) or (host and path.endswith(ENDS)):
                continue
            takes = [m for m in methods_of(path) if m != "GET"]
            for method in WRITES if every_method else takes:
                self.undone(method, path, {})
        if self.game_id:
            self.undone("POST", SEEN, {"seen": 1})
            self.refused()
            self.repeated()

    def repeated(self) -> None:
        """The viewer sends every request ``POST /repeat/`` takes, in its envelope
        (``apps/core/repeat.py``); each is undone after it is answered."""
        names = list(self.players)
        to = self.pid(names[(names.index(self.viewer) + 1) % len(names)])
        tap = {"stage": stage_token(Game.objects.get(id=self.game_id)), "asked": 1}
        token = str(AccessToken.for_user(self.players[self.viewer].user))
        for method, path, body in (
            ("GET", "/lobbies/{code}/", None),
            ("GET", ME, None),
            ("GET", RESULTS, None),
            ("POST", READY, {"ready": True, **tap}),
            ("POST", VOTE, {"target_player_id": to, "lock": False, **tap}),
        ):
            url = "/api" + path.format(code=self.code, game_id=self.game_id)
            envelope = {"token": token, "method": method, "path": url, "body": body}
            self.undone("POST", REPEAT, envelope)

    def refusals(self, *, night: bool) -> list[tuple[str, dict[str, Any]]]:
        """What the viewer may send that a game refuses: ``REFUSED``, and what the
        game's own rules refuse: a vote for itself or for nobody at the table, its lock
        once locked, ready false at the look, a choose naming nobody; at ``night`` the
        ``MALFORMED_PICKS``, and else its last choose once more after it was taken."""
        names = list(self.players)
        own = self.pid(self.viewer)
        to = self.pid(names[(names.index(self.viewer) + 1) % len(names)])
        out = [
            *REFUSED,
            (VOTE, {"target_player_id": own, "lock": False}),
            (VOTE, {"target_player_id": NOBODY, "lock": False}),
            (VOTE, {"target_player_id": to, "lock": True}),
            (READY, {"ready": False}),
            (ACTION, {"action_type": "choose", "picks": [{"player_id": NOBODY}]}),
        ]
        if night:
            out += [
                (ACTION, {"action_type": "choose", "picks": p}) for p in MALFORMED_PICKS
            ]
        elif self.chose is not None:
            out.append((ACTION, self.chose))
        return out

    def refused(self, *, night: bool = False) -> None:
        """Each of ``refusals``, answered and undone: what a refusal says must not
        depend on anyone's card. Where the game takes one (a lock before the viewer's
        own, ready false in the talk) its answer is compared all the same. Also sent at
        night while the viewer's own choice is still open, so a choose is refused by
        its own checks, not the stage's."""
        for path, body in self.refusals(night=night):
            self.undone("POST", path, body)


def _picks(t: ViewerTable, plan: Plan, seat: int, prompt: dict[str, Any]) -> list[dict]:
    """The seat's picks for its prompt's first shape; whether they read is the action
    type of the role the prompt says the seat acts as (``reads``)."""
    shape = prompt["shapes"][0]
    valid = prompt.get("valid_targets") or {}
    acting = prompt.get("role_acting_as") or plan.effective(seat)
    if "players" in shape:
        reading = reads(acting, "players")
        seats = plan.seat_picks(seat, shape["players"], reading=reading)
        ids = [t.pid(plan.names[s]) for s in seats]
        script_check(
            all(i in valid.get("player_ids", []) for i in ids),
            f"seat {seat} picks {seats}, off its prompt {prompt}",
        )
        return [{"player_id": i} for i in ids]
    if "center" in shape:
        reading = reads(acting, "center")
        indices = plan.centre_picks(seat, shape["center"], reading=reading)
        return [{"center_index": i} for i in indices]
    return []


def _act(t: ViewerTable, plan: Plan, seat: int) -> None:
    """The seat answers each choice its prompt offers; a sleeper sends nothing."""
    who = plan.names[seat]
    for _ in range(4):
        prompt = (t.call("GET", who, ME) or {}).get("action_prompt")
        if not prompt or prompt.get("chooses_left", 0) <= 0:
            return
        body = {"action_type": "choose", "picks": _picks(t, plan, seat, prompt)}
        t.call("POST", who, ACTION, body)
        if seat == plan.viewer:
            t.chose = body


def _facts(game_id: str) -> dict[str, Any]:
    game = Game.objects.get(id=game_id)
    roles = PlayerRole.objects.filter(game=game).order_by("user_id")
    return {
        "dealt": [pr.original_role for pr in roles],
        "centre": list(game.dealt_center_cards or []),
        "now": [pr.current_role for pr in roles],
        "votes": [pr.vote_target_id for pr in roles],
        "ids": [pr.user_id for pr in roles],
        "log": list(game.night_actions_log or []),
    }


def play(run: Recording, plan: Plan) -> tuple[list[Any], dict[str, Any]]:
    """The game of ``plan``, to just before the vote's last lock: what the viewer was
    told, and what the database held (the night's end, and the votes before any lock)."""
    t = ViewerTable(
        run.recorder,
        run.clock,
        run.layer,
        run.capture_on_commit,
        run.game_ids,
        next(run.codes),
    )
    t.viewer, t.told, t.seen_messages = plan.names[plan.viewer], [], 0
    t.sockets, t.heard, t.chose = [], set(), None
    names, count = plan.names, len(plan.dealt)
    for name in names:
        t.guest(name)
    t.call("POST", names[0], "/lobbies/", {"game_type": "onuw", "defaults": "v2"})
    for name in names:
        if name != names[0]:
            t.clock.advance(30)
            t.call("POST", name, "/lobbies/{code}/join/")
        if name == t.viewer:
            t.connect_lobby(name)
    deck: dict[str, int] = {}
    for role in (*plan.dealt, *plan.centre):
        deck[role] = deck.get(role, 0) + 1
    t.call(
        "PATCH",
        names[0],
        "/lobbies/{code}/",
        {"settings": {"deck": "custom", "roles": deck}},
    )
    t.start(dict(zip(names, plan.dealt, strict=True)), list(plan.centre))
    for name in names:
        t.connect(name)
    t.sweep()
    for name in names:
        t.call("POST", name, READY, {"ready": True})
    for _ in range(8):
        game = Game.objects.get(id=t.game_id)
        if game.phase != "night":
            break
        wave = game.current_wave
        for seat in range(count):
            if seat == plan.viewer:
                t.refused(night=True)
            _act(t, plan, seat)
        t.sweep()
        game.refresh_from_db()
        if game.phase == "night" and game.current_wave == wave:
            t.call("POST", names[0], ADVANCE)
    facts = _facts(t.game_id)
    for name in names:
        t.call("POST", name, SEEN, {"seen": 10})
    t.sweep()
    for name in names:
        t.call("POST", name, READY, {"ready": True})
    t.sweep()
    for seat, name in enumerate(names):
        first = (seat + 1) % count
        if seat == plan.wavering:
            first = plan.viewer if plan.second else (seat + 2) % count
            if first == plan.viewer and not plan.second:
                first = (seat + 3) % count
        t.call(
            "POST", name, VOTE, {"target_player_id": t.pid(names[first]), "lock": False}
        )
    facts["first_votes"] = _facts(t.game_id)["votes"]
    t.sweep(every_method=True)
    for seat, name in enumerate(names[:-1]):
        target = t.pid(names[(seat + 1) % count])
        t.call("POST", name, VOTE, {"target_player_id": target, "lock": True})
    t.sweep()
    facts["heard"] = t.heard
    return t.recorder._apply(t.told), facts


def told(capture: Callable[..., Any], plan: Plan) -> tuple[list[Any], dict[str, Any]]:
    """Play ``plan`` in a savepoint that is then undone, so the next game starts from the
    same database (the same ids, codes and clock), with the live server's settings."""
    try:
        with (
            transaction.atomic(),
            override_settings(
                SERVER_TIMING_DETAIL=live_setting("SERVER_TIMING_DETAIL")
            ),
            recording(capture) as run,
        ):
            seen = play(run, plan)
            raise _UndoError(seen)
    except _UndoError as undone:
        return undone.args[0]


def first_difference(a: list[Any], b: list[Any]) -> str | None:
    for index, (one, two) in enumerate(zip(a, b, strict=False)):
        if one != two:
            return f"item {index}:\n  first game:  {one}\n  second game: {two}"
    if len(a) != len(b):
        return f"one game told {len(a)} things, the other {len(b)}"
    return None


@dataclass(frozen=True)
class Seen:
    """The two games of a pair as one seat was told them, and what the database held."""

    first: list[Any]
    second: list[Any]
    first_facts: dict[str, Any]
    second_facts: dict[str, Any]

    @property
    def difference(self) -> str | None:
        """None when the seat was told the same bytes in both games."""
        return first_difference(self.first, self.second)


@dataclass(frozen=True)
class Seat:
    """One seat at a scripted table (``seen_by``)."""

    seat: int
    capture: Callable[..., Any]

    def plan(
        self,
        dealt: tuple[str, ...],
        centre: tuple[str, ...],
        *,
        cycles: tuple[tuple[Place, ...], ...] = (),
        wavering: int | None = None,
    ) -> Plan:
        return Plan(
            tuple(dealt), tuple(centre), self.seat, cycles=cycles, wavering=wavering
        )

    def told(self, dealt: tuple[str, ...], centre: tuple[str, ...]) -> list[Any]:
        """Everything the seat is told over one game of this deal."""
        return told(self.capture, self.plan(dealt, centre))[0]

    def games(
        self,
        dealt: tuple[str, ...],
        centre: tuple[str, ...],
        *,
        cycles: tuple[tuple[Place, ...], ...] = (),
        wavering: int | None = None,
    ) -> Seen:
        """The deal played twice, the second game with each of ``cycles``' cards moved
        on by one place, or ``wavering``'s first vote moved onto the seat."""
        plan = self.plan(dealt, centre, cycles=cycles, wavering=wavering)
        first, first_facts = told(self.capture, plan.first())
        second, second_facts = told(self.capture, plan.other())
        return Seen(first, second, first_facts, second_facts)


@pytest.fixture
def seen_by(django_capture_on_commit_callbacks: Any) -> Callable[[int], Seat]:
    """``seen_by(seat).games(dealt, centre, cycles=...)``: what one seat is told in two
    games that differ only in what it must not know (``.difference`` is None when the
    bytes match). Every route of the urlconf at every stage, and every frame of its
    real sockets (the module's docstring)."""
    return lambda seat: Seat(seat, django_capture_on_commit_callbacks)
