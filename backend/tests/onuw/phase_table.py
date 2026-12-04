# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""One table played move by move through the real API, the phase machine's rules held
after every move (``tests/onuw/phase_machine.py`` chooses the moves).

Every move is a real request (``tests/contract/recorder.Table``: the real views, services
and consumer handlers, timers as rows that ``fire`` runs). After every move ``Run.check``
holds, for every game of the table:

- the phase is one the game has, and it only ever moved along the engine's
  ``VALID_TRANSITIONS``; the night's window never goes back, and is 0 outside the night;
- the results are there exactly when the phase is ``results``, with no deadline and no
  timer of the game left;
- no card is made or lost (what is held now is what was dealt), the dealt cards and the
  seats never change, and only the newest game is unfinished;
- the lobby's status says the same as its newest game;
- once the last person leaves, the table is gone with its games and every timer (after
  that only time passes);
- no request is answered 5xx and no timer's job raises.

``Run`` also keeps what the viewer was told up to the first results: every answer to its
requests and every message to its socket groups, for the twin table to compare.
"""

from __future__ import annotations

import re
from collections import Counter
from contextlib import ExitStack
from typing import Any

from django.db import transaction

from apps.core import timers
from apps.core.models import Lobby, LobbyMember, ScheduledTimer
from apps.onuw.engine.phases import VALID_TRANSITIONS
from apps.onuw.groups import game_group, player_group
from apps.onuw.models import Game, Phase, PlayerRole
from apps.onuw.protocol import stage_token
from tests.contract.recorder import recording

SEATS = tuple(f"P{n}" for n in range(6))
HOST, VIEWER = SEATS[0], SEATS[1]
START = "/onuw/lobbies/{code}/start/"
ORDER = (Phase.NIGHT, Phase.DISCUSSION, Phase.VOTING, Phase.RESULTS)
LOBBY_KEY = re.compile(r"^(presence:lobby:|lobby:)(\d+):")


def reachable(before: str, after: str) -> bool:
    """``after`` is ``before`` or follows it along the engine's transitions."""
    seen, todo = set(), [before]
    while todo:
        phase = todo.pop()
        if phase == after:
            return True
        if phase not in seen:
            seen.add(phase)
            todo.extend(VALID_TRANSITIONS.get(phase, []))
    return False


class Run:
    """One table, played move by move; ``twin`` deals each game's quiet pair swapped."""

    def __init__(self, capture: Any, *, twin: bool) -> None:
        self.stack = ExitStack()
        self.stack.enter_context(transaction.atomic())
        self.t = self.stack.enter_context(recording(capture)).table()
        self.twin = twin
        self.told: list[Any] = []
        self.step: list[Any] = []
        self.open = True  # the viewer's bytes are compared until a game ends
        self.games: list[str] = []
        self.tokens: list[str | None] = []
        self.phases: dict[str, str] = {}
        self.waves: dict[str, int] = {}
        self.dealt: dict[str, tuple[Any, ...]] = {}
        self.heard = 0
        try:
            for name in SEATS:
                self.t.guest(name)
            self.request(
                "POST", HOST, "/lobbies/", {"game_type": "onuw", "defaults": "v2"}
            )
            self.lobby_id = self.lobby().pk
        except BaseException:
            self.close()
            raise

    def request(
        self,
        method: str,
        who: str,
        path: str,
        body: Any = None,
        *,
        debug: bool = False,
        stale: int | None = None,
    ) -> tuple[int, Any]:
        if stale is not None:
            body = {**(body or {}), "stage": self.tokens[stale] or "night.x"}
        status, payload = self.t.request(method, who, path, body, debug=debug)
        assert status < 500, f"{method} {path} as {who}: {status} {payload}"
        if who == VIEWER:
            self.step.append(["http", method, path, status, payload])
        return status, payload

    def do(self, op: tuple[Any, ...]) -> Any:
        """One recorded move (its answer, for a request); the viewer's share of it is
        kept unless it ended a game."""
        kind, *args = op
        answer = None
        if kind == "request":
            method, who, path, body, stale = args
            answer = self.request(method, who, path, body, stale=stale)[1]
        elif kind == "deal":
            self.deal(*args)
        elif kind == "fire":
            key = args[0].replace("{lobby}", str(self.lobby_id))
            with self.t._capture_on_commit(execute=True):
                timers.fire(key, None, force=True)
        elif kind == "clock":
            self.t.clock.advance(args[0])
        elif kind == "socket":
            socket, who, up = args
            self.socket(socket, who, up=up)
        self.hear()
        ended = self.check()
        if self.open and not ended:
            self.told.extend(self.step)
        self.open = self.open and not ended
        self.step = []
        game = self.newest()
        self.tokens.append(stage_token(game) if game else None)
        return answer

    def deal(
        self,
        who: str,
        seed: int,
        cards: dict[str, str],
        centre: list[str],
        quiet: tuple[str, str] | None,
    ) -> None:
        if self.twin and quiet:
            one, two = quiet
            cards = {**cards, one: cards[two], two: cards[one]}
        body = {
            "debug": {
                "seed": seed,
                "forced_assignment": {
                    "player_roles": {str(self.t.pid(n)): r for n, r in cards.items()},
                    "center": centre,
                },
            }
        }
        status, payload = self.request("POST", who, START, body, debug=True)
        if status == 201:
            self.t.game_id = payload["game_id"]
            self.games.append(payload["game_id"])

    def socket(self, socket: str, who: str, *, up: bool) -> None:
        if socket == "lobby":
            (self.t.connect_lobby if up else self.t.disconnect_lobby)(who)
        elif self.t.game_id:
            (self.t.connect if up else self.t.disconnect)(who)

    def hear(self) -> None:
        """The messages the layer carried to the viewer's groups since the last move."""
        viewer = self.t.pid(VIEWER)
        groups = {f"lobby_{self.t.code}"}
        for game in self.games:
            groups |= {game_group(game), player_group(game, viewer)}
        sent = self.t.layer.sent
        self.step.extend(["ws", g, m] for g, m in sent[self.heard :] if g in groups)
        self.heard = len(sent)

    def lobby(self) -> Lobby:
        return Lobby.objects.get(code=self.t.code)

    def gone(self) -> bool:
        """The last person left: the table is deleted, its games with it."""
        return not Lobby.objects.filter(code=self.t.code).exists()

    def newest(self) -> Game | None:
        return Game.objects.filter(id=self.games[-1]).first() if self.games else None

    def stage(self) -> str:
        """``gone`` once the table is; ``lobby`` with no game in play, else the newest
        game's phase, its night's ``look`` (window 0) or ``window``."""
        if self.gone():
            return "gone"
        game = self.newest()
        if game is None or game.phase == Phase.RESULTS:
            return "lobby"
        if game.phase == Phase.NIGHT:
            return "window" if game.current_wave else "look"
        return game.phase

    def name_of(self, user_id: int) -> str:
        return next(n for n in SEATS if self.t.pid(n) == user_id)

    def members(self) -> list[str]:
        ids = LobbyMember.objects.filter(lobby=self.lobby()).order_by("joined_at", "id")
        return [self.name_of(i) for i in ids.values_list("user_id", flat=True)]

    def host(self) -> str:
        return self.name_of(self.lobby().host_id)

    def seated(self) -> list[str]:
        game = self.newest()
        if game is None:
            return []
        rows = PlayerRole.objects.filter(game=game).order_by("seat")
        return [self.name_of(i) for i in rows.values_list("user_id", flat=True)]

    def timer_keys(self) -> list[str]:
        """Every pending timer, its lobby's id written ``{lobby}`` (ids differ by run)."""
        keys = ScheduledTimer.objects.order_by("key").values_list("key", flat=True)
        return [LOBBY_KEY.sub(r"\1{lobby}:", key) for key in keys]

    def check(self) -> bool:
        """The phase machine's rules (the module's docstring); whether a game has ended."""
        if self.gone():
            assert not Game.objects.filter(id__in=self.games).exists(), (
                "the table is gone but its games are not"
            )
            left = self.timer_keys()
            assert not left, f"the table is gone but its timers are not: {left}"
            return True
        lobby = self.lobby()
        games = [Game.objects.get(id=g) for g in self.games]
        ended = False
        for game in games:
            gid = str(game.id)
            phase, wave = game.phase, game.current_wave
            before = self.phases.get(gid, Phase.NIGHT)
            assert phase in ORDER, f"game {gid}: phase {phase!r} is none of {ORDER}"
            assert reachable(before, phase), (
                f"game {gid} went from {before} to {phase}: no such transition"
            )
            if phase == Phase.NIGHT:
                assert wave in (0, 1, 2), f"night window {wave}"
                assert wave >= self.waves.get(gid, 0), (
                    f"the night went back from window {self.waves[gid]} to {wave}"
                )
            else:
                assert wave == 0, f"{phase} with night window {wave}"
            finished = phase == Phase.RESULTS
            assert finished == bool(game.results), (
                f"game {gid} in {phase} with results {game.results!r}"
            )
            if finished:
                ended = True
                assert game.phase_deadline is None, "the results have a deadline"
                left = ScheduledTimer.objects.filter(key__startswith=f"{gid}:")
                assert not left.exists(), (
                    f"timers left after the results: {list(left.values_list('key'))}"
                )
            rows = list(PlayerRole.objects.filter(game=game).order_by("seat"))
            dealt = (
                tuple((r.user_id, r.seat, r.original_role) for r in rows),
                tuple(game.dealt_center_cards),
            )
            assert self.dealt.setdefault(gid, dealt) == dealt, (
                f"game {gid}: the deal changed from {self.dealt[gid]} to {dealt}"
            )
            held = Counter([r.current_role for r in rows] + list(game.center_cards))
            given = Counter([r.original_role for r in rows] + list(dealt[1]))
            assert held == given, f"game {gid}: cards {held} held, {given} dealt"
            self.phases[gid], self.waves[gid] = phase, wave
        unfinished = [g for g in games if g.phase != Phase.RESULTS]
        assert unfinished in ([], games[-1:]), "a game other than the newest is open"
        if unfinished:
            want: tuple[str, ...] = (Lobby.Status.IN_GAME,)
        elif games:
            want = (Lobby.Status.FINISHED, Lobby.Status.WAITING)
        else:
            want = (Lobby.Status.WAITING,)
        assert lobby.status in want, f"the lobby is {lobby.status}, its game {want}"
        return ended

    def close(self) -> list[Any]:
        """Undo the table; what the viewer was told, its random names stood in for."""
        told = self.t.recorder._apply(self.told)
        transaction.set_rollback(True)
        self.stack.close()
        return told
