"""
No two things at one table lock its rows in opposite order (``tests/lock_order.py``
records the order each really takes them in).

Games are played through the real API, sockets, presence checks and timers, and a
table's whole life round them; every function of ``apps/`` that locks a row must have
been part of it. The two mistakes the recorder is for are written out here in their
old order, so it is seen to find them.
"""

from __future__ import annotations

import ast
import threading
from collections.abc import Callable
from datetime import timedelta
from pathlib import Path
from typing import Any
from unittest.mock import patch

from django.db import connection, connections, transaction
from django.db.models.functions import Now
from django.test.utils import CaptureQueriesContext
from django.urls import reverse

import pytest
from rest_framework.test import APIClient

from apps.core import host, presence
from apps.core import practice as core_practice
from apps.core.consumers import LobbyConsumer
from apps.core.models import Lobby, LobbyMember, LobbySocket, User
from apps.onuw import game_presence
from apps.onuw.models import Game, Phase, PlayerRole, SocketPresence
from repo_files import checkout_files
from tests.contract.recorder import Recording, Table, recording
from tests.lock_order import BACKEND, Circle, circles, recorded
from tests.onuw.seating import Seated, seat_game
from tests.perf.tap_costs import ADVANCE, END_TALK, ME, READY, REVEAL, metered, play
from tests.perf.tap_costs import LOBBY as TABLE

pytestmark = [
    pytest.mark.integration,
    pytest.mark.django_db(transaction=True),
    pytest.mark.uses_timers,
]

APPS = Path(__file__).resolve().parents[2] / "apps"
LEAVE = "/lobbies/{code}/leave/"
RENAME = "/lobbies/{code}/rename/"
PATIENCE = 20


def _goes_silent(t: Table, name: str) -> None:
    """The phone's game socket dies without a word, and the presence check runs."""
    SocketPresence.objects.filter(user_id=t.pid(name)).update(
        last_seen=Now() - timedelta(hours=1)
    )
    t.fire(presence.check_key("game", t.game_id, t.pid(name)))


def _a_second_line_comes_and_goes(t: Table, name: str) -> None:
    """On the lobby and on the game, beside the phone's open line."""
    lines = (
        (t.code, host.register_lobby_connection, host.unregister_lobby_connection),
        (
            t.game_id,
            game_presence.register_connection,
            game_presence.unregister_connection,
        ),
    )
    for place, opens, closes in lines:
        with t._capture_on_commit(execute=True):
            opens(place, t.pid(name), "second")
        with t._capture_on_commit(execute=True):
            assert closes(place, t.pid(name), "second") is False


def _in_the_lobby(t: Table, names: list[str]) -> None:
    """Practice players come and go, the host changes and comes back, a phone at the
    table goes silent and beats again."""
    t.call("POST", names[0], "/lobbies/", {"game_type": "onuw", "defaults": "v2"})
    t.call("POST", names[0], "/lobbies/{code}/practice/", {"count": 2})
    t.call("PATCH", names[0], TABLE, {"settings": {"seats": 4}})
    for name in names[1:]:
        t.call("POST", name, "/lobbies/{code}/join/")  # the last takes a practice seat
    own_set = {"deck": "custom", "roles": {"Werewolf": 2, "Seer": 1, "Villager": 3}}
    t.call("PATCH", names[0], TABLE, {"settings": own_set})
    one_more = {"seats": None, "out": {}, "in": {"Insomniac": 1}}
    t.call("POST", names[0], "/lobbies/{code}/use-offer/", {"offer": one_more})
    t.call("PATCH", names[0], TABLE, {"settings": {"deck": "auto"}})
    for name in names:
        t.connect_lobby(name)
    t.disconnect_lobby(names[0])
    t.clock.advance(600)
    t.fire(host.timer_key(Lobby.objects.get(code=t.code)))
    t.connect_lobby(names[0])
    last = names[-1]
    LobbySocket.objects.filter(user_id=t.pid(last)).update(
        last_seen=Now() - timedelta(hours=1)
    )
    t.fire(t.lobby_presence_key(last))  # finds it gone
    t.clock.advance(600)
    t.fire(t.lobby_presence_key(last))  # tells the table
    for _ in range(2):  # the first beat sits the phone down again, the next is a beat
        with t._capture_on_commit(execute=True):
            beats: Any = LobbyConsumer()
            beats.lobby_code = t.code
            beats.scope = {"user": User.objects.get(id=t.pid(last))}
            beats.channel_name = f"lobby-socket.{t.pid(last)}"
            beats._beat_work()


def _a_friend_past_the_number(t: Table, names: list[str]) -> None:
    """Sits down at a table full of people, whose number rises, and leaves again."""
    practice = "/lobbies/{code}/practice/"
    t.call("POST", names[0], practice, {"count": 0})
    t.call("PATCH", names[0], TABLE, {"settings": {"seats": len(names)}})
    t.guest("Eve")
    body = t.call("POST", "Eve", "/lobbies/{code}/join/")
    assert body["settings"]["seats"] == len(names) + 1
    t.call("POST", "Eve", LEAVE)
    t.call("POST", names[0], practice, {"count": 1})


def _a_hand(t: Table, names: list[str], seed: int) -> None:
    """A game to its end board. Every phone drops at the talk, one of them ready; one
    leaves the table there and joins again."""
    t.start_random(seed)
    for name in names:
        t.connect(name)
    _a_second_line_comes_and_goes(t, names[-1])
    _goes_silent(t, names[-1])
    t.connect(names[-1])
    for name in names:
        t.call("POST", name, READY, {"ready": True})
    while Game.objects.get(id=t.game_id).phase == Phase.NIGHT:
        t.call("POST", names[0], ADVANCE)
    t.call("POST", names[0], READY, {"ready": True})
    for name in names:
        t.disconnect(name)
    t.clock.advance(600)
    for name in names:
        t.connect(name)
    t.call("POST", names[1], LEAVE)
    t.call("POST", names[1], "/lobbies/{code}/join/")
    t.connect(names[1])
    t.call("POST", names[0], END_TALK)
    t.call("POST", names[0], REVEAL)


def _to_the_last_person(t: Table, names: list[str]) -> None:
    """The end board: sockets close, open and go silent, and one by one all leave."""
    t.call("POST", names[1], "/lobbies/{code}/again/", {"again": True})
    t.disconnect(names[1])
    t.connect(names[1])
    t.disconnect(names[1])
    _goes_silent(t, names[-1])
    t.call("POST", names[1], LEAVE)
    t.call("POST", names[0], LEAVE)
    t.call("POST", names[-1], LEAVE)
    assert not Lobby.objects.filter(code=t.code).exists()


def _on_to_a_new_table(run: Recording, seed: int) -> None:
    """A host plays a hand with practice players and opens another table, which takes
    them off the finished one. Then the host closes both."""
    with metered(run) as old:
        old.guest("Dev")
        old.call("POST", "Dev", "/lobbies/", {"game_type": "onuw", "defaults": "v2"})
        old.call("POST", "Dev", "/lobbies/{code}/practice/", {"count": 3})
        old.start_random(seed)
        old.clock.advance(100)
        old.call("GET", "Dev", ME)  # gone since the deal, back without a socket
        old.connect("Dev")
        old.call("POST", "Dev", READY, {"ready": True})
        while Game.objects.get(id=old.game_id).phase == Phase.NIGHT:
            old.call("POST", "Dev", ADVANCE)
        old.call("POST", "Dev", END_TALK)
        old.call("POST", "Dev", REVEAL)
        assert Game.objects.get(id=old.game_id).phase == Phase.RESULTS
        assert len(old.seat_practice()) == 3
        with metered(run) as new:
            new.players = old.players
            new.call("POST", "Dev", "/lobbies/", {"game_type": "onuw"})
            assert old.seat_practice() == []
            new.call("POST", "Dev", RENAME, {"display_name": "Devi"})  # at two tables
            new.call("POST", "Dev", LEAVE)
        old.call("POST", "Dev", LEAVE)
    assert not User.objects.filter(
        username__startswith=core_practice.USERNAME_PREFIX
    ).exists()


def _a_tables_life(run: Recording, seed: int) -> None:
    names = ["Ana", "Ben", "Cleo"]
    with metered(run) as t:
        for name in names:
            t.guest(name)
        _in_the_lobby(t, names)
        _a_hand(t, names, seed)
        t.call("POST", names[0], "/lobbies/{code}/play-again/")
        _a_friend_past_the_number(t, names)
        _a_hand(t, names, seed + 1)
        _to_the_last_person(t, names)
    _on_to_a_new_table(run, seed)


def _functions_that_lock() -> dict[str, str]:
    """Every function of ``apps/`` that says ``select_for_update``, and where."""
    found = {}

    def walk(node: ast.AST, path: Path, inside: tuple[str, ...]) -> None:
        if isinstance(node, ast.ClassDef | ast.FunctionDef | ast.AsyncFunctionDef):
            inside = (*inside, node.name)
        if isinstance(node, ast.Attribute) and node.attr == "select_for_update":
            place = f"apps/{path.relative_to(APPS)}:{node.lineno}"
            found[".".join(inside)] = place
        for child in ast.iter_child_nodes(node):
            walk(child, path, inside)

    for path in checkout_files(APPS, suffixes=(".py",)):
        walk(ast.parse(path.read_text()), path, ())
    return found


# Joins what never changes: a seat's game and its person (``hooks.lock_games``).
MAY_JOIN = 'FOR UPDATE OF "onuw_game"'


def _joined_locks(found: set[str]) -> Any:
    def look(execute: Any, sql: str, params: Any, many: bool, context: Any) -> Any:
        locks = "FOR UPDATE" in sql or "FOR NO KEY UPDATE" in sql
        if locks and " JOIN " in sql and MAY_JOIN not in sql:
            found.add(sql)
        return execute(sql, params, many, context)

    return connection.execute_wrapper(look)


def test_no_two_things_at_a_table_lock_in_opposite_order(
    django_capture_on_commit_callbacks: Any,
) -> None:
    joined: set[str] = set()
    with (
        _joined_locks(joined),
        recorded() as seen,
        recording(django_capture_on_commit_callbacks) as run,
    ):
        play(run, 3)
        _a_tables_life(run, seed=5)

    found = circles(seen.transactions)
    assert not found, "\n\n".join(map(str, found))

    # Such a read finds NO row when the joined column changed while it waited.
    assert not joined, (
        "Lock the row by itself, then read the other table: " + "\n".join(joined)
    )

    played = {name.replace(".<locals>", "") for name in seen.functions}
    unplayed = [
        f"{place}: the lock of {name} never held a row here. Fix: play it in "
        "_a_tables_life, on a table where it finds one."
        for name, place in _functions_that_lock().items()
        if name not in played
    ]
    assert not unplayed, "\n".join(unplayed)


def _over(*names: str) -> Seated:
    """A finished game whose table only the host is still at."""
    roles = dict.fromkeys(names, "Villager")
    seated = seat_game(roles, phase=Phase.RESULTS, results={})
    Lobby.objects.update(status=Lobby.Status.FINISHED)
    LobbyMember.objects.exclude(user=seated.host).delete()
    game_presence.register_connection(seated.game.id, seated.host.pk, "phone")
    return seated


def _tables(found: list[Circle]) -> set[frozenset[str]]:
    return {frozenset((c.one.first.table, c.one.then.table)) for c in found}


def test_it_finds_a_table_deleted_before_its_game_is_locked() -> None:
    seated = _over("ana", "ben")
    with recorded(BACKEND) as seen:
        game_presence.unregister_connection(seated.game.id, seated.host.pk, "phone")
        with transaction.atomic():
            lobby = host._lock(seated.game.lobby_id)
            assert lobby is not None
            core_practice.lobbies.touch(lobby.pk)
            lobby.delete()
    assert frozenset(("onuw_game (over)", "onuw_playerrole")) in _tables(
        circles(seen.transactions)
    )


@pytest.mark.parametrize("no_key", [False, True])
def test_it_finds_a_person_locked_before_the_table(no_key: bool) -> None:
    """The join of before #526, against the table handed to that person."""
    seated = _over("ana", "ben")
    ben = seated.users["ben"]
    with recorded(BACKEND) as seen:
        with transaction.atomic():
            User.objects.select_for_update(no_key=no_key).get(pk=ben.pk)
            host._lock(seated.game.lobby_id)
        with transaction.atomic():
            host._lock(seated.game.lobby_id)
            Lobby.objects.filter(pk=seated.game.lobby_id).update(host=ben)
    found = _tables(circles(seen.transactions))
    assert found == (set() if no_key else {frozenset(("core_user", "core_lobby"))})


@pytest.mark.parametrize("goes", ["a practice player", "a person"])
def test_a_practice_account_is_never_the_one_who_joins(goes: str) -> None:
    """A join holds the joiner's User row, and nobody signs in as a practice player."""
    seated = _over("ana", "ben")
    prefix = core_practice.USERNAME_PREFIX if goes == "a practice player" else ""
    gone = User.objects.create_user(username=f"{prefix}gone")
    with recorded(BACKEND) as seen:
        with transaction.atomic():
            User.objects.select_for_update(no_key=True).get(pk=seated.users["ben"].pk)
            host._lock(seated.game.lobby_id)
        with transaction.atomic():
            host._lock(seated.game.lobby_id)
            gone.delete()
    found = _tables(circles(seen.transactions))
    assert found == ({frozenset(("core_user", "core_lobby"))} if not prefix else set())


class _Sent(threading.Thread):
    """``does`` on its own thread and connection. Right after its first statement that
    says ``step`` it lets the other one start, and goes on once that one waits for a
    row it holds."""

    def __init__(self, does: Callable[[], Any], step: str = "") -> None:
        super().__init__(daemon=True)
        self.does, self.step = does, step
        self.at_step = threading.Event()
        self.other: _Sent | None = None
        self.other_is_set = threading.Event()
        self.pid = 0
        self.answer: Any = None

    def _hold(self, execute: Any, sql: str, params: Any, many: bool, ctx: Any) -> Any:
        result = execute(sql, params, many, ctx)
        if self.step and self.step in sql and not self.at_step.is_set():
            self.at_step.set()
            assert self.other_is_set.wait(PATIENCE) and self.other is not None
            with connection.connection.cursor() as cursor:
                for _ in range(PATIENCE * 100):
                    cursor.execute(
                        "SELECT pg_backend_pid() = ANY(pg_blocking_pids(%s))",
                        [self.other.pid],
                    )
                    if cursor.fetchone()[0] or not self.other.is_alive():
                        break
                    cursor.execute("SELECT pg_sleep(0.01)")
        return result

    def run(self) -> None:
        try:
            connection.ensure_connection()
            self.pid = connection.connection.info.backend_pid
            with connection.execute_wrapper(self._hold):
                self.answer = self.does()
        except Exception as error:
            self.answer = error
        finally:
            connections.close_all()


def _against(first: _Sent, second: _Sent) -> None:
    first.start()
    assert first.at_step.wait(PATIENCE), f"never said {first.step}: {first.answer}"
    second.start()
    while not second.pid and second.is_alive():
        second.join(0.01)
    first.other = second
    first.other_is_set.set()
    for sent in (first, second):
        sent.join(PATIENCE)
        assert not sent.is_alive()


@pytest.mark.parametrize("first", ["the socket", "the leave"])
def test_the_last_leave_and_the_closing_socket_both_get_through(first: str) -> None:
    seated = _over("ana", "ben")
    client = APIClient(raise_request_exception=False)
    client.force_authenticate(seated.host)
    url = reverse("core:lobby-leave", kwargs={"code": seated.game.lobby.code})

    def leave() -> int:
        status: int = client.post(url).status_code
        return status

    def close() -> bool:
        return game_presence.unregister_connection(
            seated.game.id, seated.host.pk, "phone"
        )

    if first == "the socket":
        socket, left = _Sent(close, 'FROM "onuw_game"'), _Sent(leave)
        _against(socket, left)
    else:
        socket, left = _Sent(close), _Sent(leave, 'DELETE FROM "onuw_playerrole"')
        _against(left, socket)

    assert left.answer == 200
    assert socket.answer is (first == "the socket")  # else there was nothing to close
    assert not Lobby.objects.exists() and not PlayerRole.objects.exists()


@pytest.mark.parametrize("games", [1, 3])
def test_closing_a_table_asks_no_more_for_locking_its_games(games: int) -> None:
    ana = User.objects.create_user(username="ana", password="pass")
    lobby = Lobby.objects.create(host=ana, game_type="onuw")
    for _ in range(games):
        game = Game.objects.create(
            lobby=lobby, phase=Phase.RESULTS, random_seed=1, center_cards=[]
        )
        PlayerRole.objects.create(
            game=game, user=ana, original_role="Seer", current_role="Seer", seat=0
        )
    with transaction.atomic(), CaptureQueriesContext(connection) as asked:
        core_practice.close_table(lobby)
    assert len(asked) == 9, [query["sql"] for query in asked]


def test_without_the_extension_it_says_what_to_install() -> None:
    with (
        patch("tests.lock_order.EXTENSION", "no_such_extension"),
        pytest.raises(RuntimeError, match="Fix: install the contrib package"),
        recorded(),
    ):
        pass
