"""What one request costs the server: a whole game played through the real views.

``play(run, players)`` plays one game the way the app plays it (a ``defaults: "v2"``
table, every phone signing its requests with its access token and reading ``/me/``
and ``/me/table/`` as it does, the live server's queue timer backend) at a table of
``players`` seats, and returns a ``Cost`` for every request, timer firing and game
socket opening: the database round trips it made (``queries``, with the SQL; each
atomic block's SAVEPOINT / RELEASE stand for the BEGIN / COMMIT the live server
sends), the rows it locked (``SELECT ... FOR UPDATE``, ``NO KEY`` or not) and how
many round trips the lock was then held for (``lock_span``), the socket messages it handed to the channel layer (``sends``) and
the Redis round trips they cost on the live server before the answer leaves
(``redis_trips``: two per batch of messages sent together,
``apps/core/channel_layer.py``), the timer
messages it published (``publishes``: a Vercel Queue send each there, also before the
answer), and how long it took here. The deal is forced (``DEALT``) so that every seat
holds a card that wakes and is told something: work done once per actor grows with the
table and is seen.

Each request is labelled by what the phone did (``Cost.label``): the method, the
app's path and the stage the game was in, with ``closes`` when that tap ended the
stage (the last ready, the last lock). So the same tap at three, six and ten seats
has the same label, which is what ``test_tap_query_budget.py`` compares.

Built on the contract recorder (``tests/contract/recorder.py``): the same pinned
clock, ids and channel layer, real timer rows with no thread.
"""

from __future__ import annotations

import re
import time
from collections.abc import Generator
from contextlib import contextmanager
from dataclasses import dataclass
from typing import Any
from unittest.mock import patch

from django.db import connection, reset_queries
from django.test import override_settings
from django.test.utils import CaptureQueriesContext

from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import AccessToken

from apps.core import timers
from apps.core.models import Lobby, ScheduledTimer
from apps.onuw.basics import DEFAULT_DISCONNECT_GRACE_SECONDS
from apps.onuw.consumers import GameConsumer
from apps.onuw.models import Game
from apps.onuw.protocol import stage_name
from tests.contract.recorder import Player, Recording, Table

NAMES = ("Ana", "Ben", "Cleo", "Dev", "Esme", "Fin", "Gus", "Hana", "Ida", "Jon")
SIZES = (3, 6, 10)
# What the kinds of request of the hand with a player gone end with (``Cost.label``).
ONE_GONE = " (one gone)"
# Kept before the recorder puts its own in its place: how the live server sends.
_real_arm = timers._arm

LOBBY = "/lobbies/{code}/"
ME = "/onuw/games/{game_id}/me/"
LEAVE = "/lobbies/{code}/leave/"
TAKE_OFF = "/lobbies/{code}/take-off/"
MY_TABLE = "/me/table/"
USE_OFFER = "/lobbies/{code}/use-offer/"
ACTION = "/onuw/games/{game_id}/action/"
READY = "/onuw/games/{game_id}/ready/"
ASKS = "/onuw/games/{game_id}/asks/"
VOTE = "/onuw/games/{game_id}/vote/"
KNOCK = "/onuw/games/{game_id}/knock/"
ADVANCE = "/onuw/games/{game_id}/advance-wave/"
END_TALK = "/onuw/games/{game_id}/end-discussion/"
REVEAL = "/onuw/games/{game_id}/reveal-votes/"


@dataclass
class Cost:
    """One request and what it cost the server."""

    label: str
    players: int
    status: int
    sql: list[str]
    sql_ms: float
    ms: float
    sends: int
    publishes: int
    batches: int = 0
    # Messages to one player's own group (their own view as a stage opens,
    # ``apps/onuw/own_view.py``): one per person by design, so counted apart from
    # ``sends`` (the table's messages, which must not grow with the table). They
    # go out in the same batch: they cost no Redis round trip of their own.
    own_views: int = 0

    @property
    def queries(self) -> int:
        return len(self.sql)

    @property
    def redis_trips(self) -> int:
        return 2 * self.batches

    @property
    def locks(self) -> int:
        return sum(1 for q in self.sql if ROW_LOCK.search(q))

    @property
    def writes(self) -> int:
        return sum(1 for q in self.sql if q.lstrip().startswith(WRITES))

    @property
    def lock_span(self) -> int:
        """Round trips from a transaction's first row lock to its end (the commit
        releases it), in the transaction that holds one longest: how long another tap
        on the same row waits."""
        depth = longest = 0
        start = None
        for index, query in enumerate(self.sql):
            if query.startswith("SAVEPOINT"):
                depth += 1
            # A transaction rolled back is released after it, too.
            elif query.startswith("RELEASE SAVEPOINT"):
                depth -= 1
                if depth == 0 and start is not None:
                    longest = max(longest, index - start + 1)
                    start = None
            elif start is None and ROW_LOCK.search(query):
                start = index
        return longest if start is None else max(longest, len(self.sql) - start)


WRITES = ("INSERT", "UPDATE", "DELETE")
ROW_LOCK = re.compile(r"\bFOR (?:NO KEY )?UPDATE\b")


def _stage(table: Table) -> str:
    """Where the table is now: the game's stage, else the lobby's status."""
    if table.game_id:
        game = Game.objects.filter(id=table.game_id).first()
        if game is not None:
            return stage_name(game) or game.phase
    lobby = Lobby.objects.filter(code=table.code).first()
    return "none" if lobby is None else lobby.status


class MeteredTable(Table):
    """A ``Table`` that measures every request it makes (``costs``)."""

    players_at_table = 0
    costs: list[Cost]
    _published: int
    _staging = True
    # Added to every label: the second hand's requests are their own kinds.
    tag = ""

    def _staged(
        self, path: str, body: dict[str, Any] | None, game_id: str, who: str
    ) -> dict[str, Any] | None:
        return super()._staged(path, body, game_id, who) if self._staging else body

    def guest(self, name: str, *, sample: str | None = None) -> Player:
        """A guest whose phone signs every request with its access token, as the
        app does (the live server looks the account up on each one)."""
        player = super().guest(name, sample=sample)
        player.client = APIClient()
        token = AccessToken.for_user(player.user)
        player.client.credentials(HTTP_AUTHORIZATION=f"Bearer {token}")
        return player

    def request(
        self,
        method: str,
        who: str,
        path: str,
        body: dict[str, Any] | None = None,
        **kwargs: Any,
    ) -> tuple[int, Any]:
        # The recorder reads the game to fill in the stage the app sends: done
        # here, before the count, so only the server's own queries are counted.
        game_id = kwargs.get("game_id", self.game_id)
        body = super()._staged(path, body, game_id, who)
        self._staging = False
        outcome: dict[str, int] = {}
        try:
            named = " naming its game" if "after_game" in (body or {}) else ""
            with self._measured(f"{method} {path}{named}", outcome):
                status, payload = super().request(method, who, path, body, **kwargs)
                outcome["status"] = status
        finally:
            self._staging = True
        return status, payload

    def fire(self, key: str) -> None:
        """A timer firing (a queue message on the live server): it takes the same
        row locks as a tap, so a tap that comes meanwhile waits for it."""
        row = ScheduledTimer.objects.get(key=key.format(game_id=self.game_id))
        with self._measured(f"timer {row.job}", {}):
            super().fire(key)

    def connect(self, name: str) -> None:
        """A game socket opens (its own function on the live server)."""
        with self._measured("socket opens (game)", {}):
            super().connect(name)

    def beat(self, name: str) -> None:
        """One heartbeat of ``name``'s game socket: that of the game's oldest
        socket also runs the lazy repair (``apps/onuw/repair.py``)."""
        consumer = GameConsumer()
        consumer.game_id = self.game_id
        consumer.user_id = self.pid(name)
        consumer.channel_name = f"socket.{self.pid(name)}"
        with (
            self._measured("socket beats (game)", {}),
            self._capture_on_commit(execute=True),
        ):
            consumer._beat_work()

    @contextmanager
    def _measured(self, what: str, outcome: dict[str, int]) -> Generator[None]:
        before = _stage(self)
        sent = len(self.layer.sent)
        batches = self.layer.batches
        published = self._published
        # Django keeps the newest 9000 queries: a capture that starts near a full
        # log would lose its own.
        reset_queries()
        with CaptureQueriesContext(connection) as captured:
            started = time.perf_counter()
            yield
            elapsed = time.perf_counter() - started
        status = outcome.get("status", 200)
        label = f"{what} [{before}]{self.tag}"
        if _stage(self) != before and status < 300:
            label += " closes"
        queries = captured.captured_queries
        self.costs.append(
            Cost(
                label=label,
                players=self.players_at_table,
                status=status,
                sql=[q["sql"] for q in queries],
                sql_ms=sum(float(q["time"]) for q in queries) * 1000,
                ms=elapsed * 1000,
                sends=sum(1 for g, _ in self.layer.sent[sent:] if "_player_" not in g),
                own_views=sum(1 for g, _ in self.layer.sent[sent:] if "_player_" in g),
                batches=self.layer.batches - batches,
                publishes=self._published - published,
            )
        )


@contextmanager
def metered(run: Recording) -> Generator[MeteredTable]:
    """A new metered table in ``run``; timer publishes are counted."""
    table = MeteredTable(
        run.recorder,
        run.clock,
        run.layer,
        run.capture_on_commit,
        run.game_ids,
        next(run.codes),
    )
    table.costs = []
    table._published = 0

    def count_publish(topic: str, payload: dict[str, Any], delay: float) -> None:
        table._published += 1

    # The live server's timer backend (a queue message per timer, ``_arm``) with a
    # sender that only counts: the memory backend's re-arming in ``sweep`` is not
    # what the live server does.
    previous = timers.set_queue_sender(count_publish)
    try:
        with (
            override_settings(ONUW_TIMER_BACKEND=timers.BACKEND_QUEUE),
            patch.object(timers, "_arm", _real_arm),
        ):
            yield table
    finally:
        timers.set_queue_sender(previous)


def _everyone(t: Table, names: list[str], path: str, body: dict[str, Any]) -> None:
    for name in names:
        t.call("POST", name, path, body)


def _reads(t: MeteredTable, names: list[str]) -> None:
    """What a phone does when the stage moves and it holds no view of it (an older
    app, a lost message: the app of today is told its view): read its ``/me/`` (and one
    reads ``/me/table/``, as the 15 s table poll and a stage change do). Then the
    oldest socket's beat, which repairs what such a read repairs."""
    for name in names:
        t.call("GET", name, ME)
    t.call("GET", names[-1], MY_TABLE)
    t.beat(names[0])


def _choose_left(t: Table, who: str) -> bool:
    prompt = t.request("GET", who, ME)[1].get("action_prompt")
    return bool(prompt) and prompt["chooses_left"] > 0


# What is dealt at each size: every seat holds a card that wakes and is told
# something, so work done once per actor at night grows with the table here (and
# a test sees it). The rest of the deck is in the centre.
DEALT = {
    3: ["Seer", "Robber", "Troublemaker"],
    6: ["Seer", "Robber", "Troublemaker", "Werewolf", "Werewolf", "Insomniac"],
    10: [
        "Seer",
        "Robber",
        "Troublemaker",
        "Werewolf",
        "Werewolf",
        "Insomniac",
        "Minion",
        "Mason",
        "Mason",
        "Drunk",
    ],
}
CENTRE = {
    3: ["Werewolf", "Villager", "Drunk"],
    6: ["Villager", "Drunk", "Minion"],
    10: ["Villager", "Villager", "Hunter"],
}


def _picks(t: Table, names: list[str], seat: int, role: str) -> list[dict[str, Any]]:
    """What the card at ``seat`` chooses: the next seats, or a centre card."""

    def player(step: int) -> dict[str, Any]:
        return {"player_id": t.pid(names[(seat + step) % len(names)])}

    if role in ("Seer", "Robber"):
        return [player(1)]
    if role == "Troublemaker":
        return [player(1), player(2)]
    if role == "Drunk":
        return [{"center_index": 0}]
    return []


def _tap(t: MeteredTable, name: str, picks: list[dict[str, Any]]) -> None:
    """The cards tapped, not confirmed: a line of its own in the ledger."""
    tag, t.tag = t.tag, " (pick)"
    t.call("POST", name, ACTION, {"action_type": "pick", "picks": picks, "asked": 1})
    t.tag = tag


def _deck(players: int) -> dict[str, int]:
    counts: dict[str, int] = {}
    for role in [*DEALT[players], *CENTRE[players]]:
        counts[role] = counts.get(role, 0) + 1
    return counts


def play(run: Recording, players: int) -> list[Cost]:
    """One game at ``players`` seats, from the guests' sign-in to play again,
    two more on it, two who leave, one the host takes off, and a last game in which
    one leaves every stage as the only one it waits for."""
    names = list(NAMES[:players])
    with metered(run) as t:
        for name in names:
            t.guest(name)
        t.players_at_table = 1
        t.call("POST", names[0], "/lobbies/", {"game_type": "onuw", "defaults": "v2"})
        for count, name in enumerate(names[1:], start=2):
            t.clock.advance(30)
            t.players_at_table = count
            t.call("POST", name, "/lobbies/{code}/join/")
        t.players_at_table = players
        for name in names:
            t.connect_lobby(name)
        t.call("GET", names[-1], LOBBY)
        t.call("GET", names[-1], MY_TABLE)
        too_few = {"deck": "custom", "roles": {"Werewolf": 2, "Villager": 1}}
        table = t.call("PATCH", names[0], LOBBY, {"settings": too_few})
        t.call("POST", names[0], USE_OFFER, {"offer": table["deal"]["offer"]})
        deck = {"deck": "custom", "roles": _deck(players), "discussion_seconds": 240}
        t.call("PATCH", names[0], LOBBY, {"settings": deck})
        t.call("GET", names[-1], LOBBY)

        # The deal (the harness's forced deal: the same writes as a random one).
        t.clock.advance(30)
        dealt = dict(zip(names, DEALT[players], strict=True))
        t.start(dealt, CENTRE[players])
        for name in names:
            t.connect(name)
        _reads(t, names)

        # The look stage, then window 2: every phone says its "Who's with you?" is
        # answered, and every phone with a choice taps, then chooses.
        _everyone(t, names, READY, {"ready": True, "asks": True})
        _reads(t, names)
        t.clock.advance(5)
        _everyone(t, names, ASKS, {"open": False})
        for seat, name in enumerate(names):
            if _choose_left(t, name):
                picks = _picks(t, names, seat, dealt[name])
                _tap(t, name, picks)
                t.call("POST", name, ACTION, {"action_type": "choose", "picks": picks})
        t.clock.advance(10)
        key = f"{t.game_id}:wave:2"
        if ScheduledTimer.objects.filter(key=key).exists():
            t.fire(key)
        _reads(t, names)

        # The talk, then the vote; everyone points at the next seat and locks.
        # Before the last ready and the last lock, a knock on the one still missing.
        last = {"player_id": t.pid(names[-1])}
        t.clock.advance(60)
        _everyone(t, names[:-1], READY, {"ready": True})
        t.call("POST", names[0], KNOCK, last)
        _everyone(t, names[-1:], READY, {"ready": True})
        _reads(t, names)
        t.clock.advance(20)
        for index, name in enumerate(names):
            target = t.pid(names[(index + 1) % players])
            t.call("POST", name, VOTE, {"target_player_id": target, "lock": False})
        for index, name in enumerate(names):
            target = t.pid(names[(index + 1) % players])
            if name == names[-1]:
                t.call("POST", names[0], KNOCK, last)
            t.call("POST", name, VOTE, {"target_player_id": target, "lock": True})
        _reads(t, names)
        for name in names:
            t.call("GET", name, "/onuw/games/{game_id}/results/")
        t.call("POST", names[0], "/lobbies/{code}/play-again/")
        t.call("GET", names[-1], MY_TABLE)
        t.call("GET", names[-1], LOBBY)
        t.tag = " (Doppelganger hand)"
        _doppelganger_hand(t, names)
        t.tag = ONE_GONE
        _hand_with_one_gone(t, names)
        t.tag = ""
        t.call("POST", names[-1], LEAVE)
        t.call("POST", names[-2], LEAVE, {"after_game": t.game_id})
        t.call("POST", names[-1], "/lobbies/{code}/join/")
        t.call("POST", names[-1], LEAVE)
        _one_taken_off(t, names[0], names[-1])
        _hand_with_goodbyes(t, names)
        return t.costs


def _one_taken_off(t: MeteredTable, host: str, friend: str) -> None:
    """The game ends, the friend who left sits down again and the host takes them off.
    Only that last tap is counted: the others were."""
    counted = list(t.costs)
    t.call("POST", host, REVEAL)
    t.call("POST", host, "/lobbies/{code}/play-again/")
    table = t.call("POST", friend, "/lobbies/{code}/join/")
    t.connect_lobby(friend)
    joined = {p["user"]["id"]: p["joined_at"] for p in table["players"]}
    seat = {"user_id": t.pid(friend), "joined_at": joined[t.pid(friend)]}
    t.costs[:] = counted
    t.call("POST", host, TAKE_OFF, seat)


def _doppelganger_hand(t: MeteredTable, names: list[str]) -> None:
    """The second game: the Doppelganger at seat 1 copies the host's Seer and looks
    at a card in window 1, and the host moves on every stage itself (move on in
    both windows, end the talk, reveal the votes)."""
    players = len(names)
    roles = [DEALT[players][0], "Doppelganger", *DEALT[players][1:-1]]
    centre = [*CENTRE[players][:2], DEALT[players][-1]]
    counts: dict[str, int] = {}
    for role in [*roles, *centre]:
        counts[role] = counts.get(role, 0) + 1
    t.call("PATCH", names[0], LOBBY, {"settings": {"deck": "custom", "roles": counts}})
    t.clock.advance(30)
    dealt = dict(zip(names, roles, strict=True))
    t.start(dealt, centre)
    # Each phone's first read comes before anyone's socket is open.
    hand, t.tag = t.tag, " (before the sockets open)"
    for name in names:
        t.call("GET", name, ME)
    t.tag = hand
    for name in names:
        t.connect(name)
    _everyone(t, names, READY, {"ready": True})
    _reads(t, names)

    # Window 1: her look (the host's Seer), then her follow-up as the Seer.
    look = [{"player_id": t.pid(names[0])}]
    t.call("POST", names[1], ACTION, {"action_type": "choose", "picks": look})
    follow = [{"player_id": t.pid(names[2 % players])}]
    t.call("POST", names[1], ACTION, {"action_type": "choose", "picks": follow})
    t.call("POST", names[0], ADVANCE)
    _reads(t, names)

    # Window 2: every phone with a choice chooses; the host moves it on.
    for seat, name in enumerate(names):
        if _choose_left(t, name):
            picks = _picks(t, names, seat, dealt[name])
            t.call("POST", name, ACTION, {"action_type": "choose", "picks": picks})
    if Game.objects.get(id=t.game_id).current_wave == 2:
        t.call("POST", names[0], ADVANCE)
    _reads(t, names)

    # The host ends the talk and reveals the votes before the last lock.
    t.call("POST", names[0], END_TALK)
    _reads(t, names)
    for index, name in enumerate(names[:-1]):
        target = t.pid(names[(index + 1) % players])
        t.call("POST", name, VOTE, {"target_player_id": target, "lock": True})
    t.call("POST", names[0], REVEAL)
    _reads(t, names)


def _hand_with_one_gone(t: MeteredTable, names: list[str]) -> None:
    """The third game: in every stage the last seat's phone drops, its grace period
    runs out and its timer fires; then the others read and beat as ever."""
    players = len(names)
    here, gone = names[:-1], names[-1]

    def leaves() -> None:
        t.disconnect(gone)
        t.clock.advance(DEFAULT_DISCONNECT_GRACE_SECONDS)
        t.fire(f"{t.game_id}:grace:{t.pid(gone)}")
        _reads(t, here)

    over = {"after_game": t.game_id}
    t.call("POST", names[0], "/lobbies/{code}/play-again/", over)
    deck = {"deck": "custom", "roles": _deck(players), "discussion_seconds": 240}
    t.call("PATCH", names[0], LOBBY, {"settings": deck})
    t.clock.advance(30)
    dealt = dict(zip(names, DEALT[players], strict=True))
    t.start(dealt, CENTRE[players])
    for name in names:
        t.connect(name)
    leaves()
    _everyone(t, here, READY, {"ready": True})
    t.connect(gone)
    leaves()
    for seat, name in enumerate(here):
        if _choose_left(t, name):
            picks = _picks(t, names, seat, dealt[name])
            t.call("POST", name, ACTION, {"action_type": "choose", "picks": picks})
    t.connect(gone)
    leaves()
    _everyone(t, here, READY, {"ready": True})
    t.connect(gone)
    leaves()


def _hand_with_goodbyes(t: MeteredTable, names: list[str]) -> None:
    """The last game: in every stage the others are done and the Robber, whom it waits
    for, leaves the table, which ends it; then they are back in the next. Only those
    taps are counted: the others were."""
    players, goes = len(names), names[1]
    stay = [name for name in names if name != goes]
    counted = list(t.costs)

    def goodbye(last: bool = False) -> None:
        t.costs[:] = counted
        t.call("POST", goes, LEAVE)
        if not last:
            t.call("POST", goes, "/lobbies/{code}/join/")
        counted[:] = t.costs
        if not last:
            t.connect(goes)

    for name in names[-2:]:
        t.call("POST", name, "/lobbies/{code}/join/")
    deck = {"deck": "custom", "roles": _deck(players), "discussion_seconds": 240}
    t.call("PATCH", names[0], LOBBY, {"settings": deck})
    t.clock.advance(30)
    dealt = dict(zip(names, DEALT[players], strict=True))
    t.start(dealt, CENTRE[players])
    for name in names:
        t.connect(name)
    _everyone(t, stay, READY, {"ready": True})
    goodbye()
    for seat, name in enumerate(names):
        if name != goes and _choose_left(t, name):
            picks = _picks(t, names, seat, dealt[name])
            t.call("POST", name, ACTION, {"action_type": "choose", "picks": picks})
    t.clock.advance(15)  # past the window's shortest length
    goodbye()
    _everyone(t, stay, READY, {"ready": True})
    goodbye()
    for index, name in enumerate(stay):
        target = t.pid(stay[(index + 1) % len(stay)])
        t.call("POST", name, VOTE, {"target_player_id": target, "lock": True})
    goodbye(last=True)


def worst(costs: list[Cost]) -> dict[str, Cost]:
    """The most queries each kind of request made in one game."""
    out: dict[str, Cost] = {}
    for cost in costs:
        if cost.status >= 300:
            continue
        held = out.get(cost.label)
        if held is None or cost.queries > held.queries:
            out[cost.label] = cost
    return out
