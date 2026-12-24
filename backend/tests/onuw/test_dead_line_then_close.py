"""A line dies unheard, the phone opens a new one and soon closes it: the table waits from
the dead line's last beat, not from the closed one's (``presence.look_again``).

Real timer rows on the queue backend with a fake queue. ``later`` lets time pass by moving
every stamp back, so what is counted is the seconds a table would sit there."""

from __future__ import annotations

import threading
from collections.abc import Callable
from datetime import timedelta
from typing import Any

from django.db import connection, connections
from django.db.models import F
from django.db.models.functions import Now
from django.urls import reverse

import pytest
from rest_framework.test import APIClient

from apps.core import host, presence, queue_worker, timers
from apps.core.models import LobbyMember, LobbySocket, ScheduledTimer
from apps.onuw import game_presence
from apps.onuw.models import Phase, PlayerRole, SocketPresence
from tests.onuw.seating import Seated, seat_game
from tests.onuw.stages import staged
from tests.onuw.test_leave_at_once import around
from tests.onuw.test_queue_backend import Queue

pytestmark = [
    pytest.mark.integration,
    pytest.mark.uses_timers,
    pytest.mark.django_db(transaction=True),
]

ROLES = {"wolf": "Werewolf", "seer": "Seer", "robber": "Robber", "villager": "Villager"}
OTHERS = [name for name in ROLES if name != "seer"]
GRACE = 10
PATIENCE = 20
THE_CHECK = ("FOR UPDATE", 'FROM "core_scheduledtimer"')
THE_LINES = ("SELECT MIN(", "last_seen")
STAMPS = (
    (SocketPresence, ("last_seen",)),
    (LobbySocket, ("last_seen",)),
    (ScheduledTimer, ("due_at", "scheduled_at", "published_at")),
    (PlayerRole, ("disconnected_at",)),
    (LobbyMember, ("disconnected_at",)),
)


class Line:
    """One player's lines at one table, on the game or on its lobby."""

    rows: Any
    place: Any
    opens_: Callable[..., bool]
    closes_: Callable[..., bool]

    def __init__(self, table: Seated, scope: str = "game", who: str = "seer") -> None:
        self.user_id = table.users[who].id
        lobby = table.game.lobby
        if scope == "game":
            self.rows, self.place = SocketPresence.objects, table.game.id
            self.opens_, scope_id = game_presence.register_connection, table.game.id
            self.closes_ = game_presence.unregister_connection
        else:
            self.rows, self.place = LobbySocket.objects, lobby.code
            self.opens_, scope_id = host.register_lobby_connection, lobby.pk
            self.closes_ = host.unregister_lobby_connection
        self.key = presence.check_key(scope, scope_id, self.user_id)

    def opens(self, channel: str) -> bool:
        return self.opens_(self.place, self.user_id, channel)

    def closes(self, channel: str) -> bool:
        return self.closes_(self.place, self.user_id, channel)

    def heard(self, channel: str, seconds_ago: float = 0) -> None:
        self.rows.filter(channel_name=channel).update(
            last_seen=Now() - timedelta(seconds=seconds_ago)
        )

    def check(self) -> ScheduledTimer:
        return ScheduledTimer.objects.get(key=self.key)

    def check_is_due_in(self, seconds: float) -> None:
        ScheduledTimer.objects.filter(key=self.key).update(
            due_at=Now() + timedelta(seconds=seconds)
        )

    def looks_in(self) -> float:
        rows = ScheduledTimer.objects.filter(key=self.key)
        left = rows.annotate(left=F("due_at") - Now()).values_list("left", flat=True)
        return left.get().total_seconds()

    def dead_beside_new(self) -> None:
        """Heard 22 s ago and 5 s ago, the check set by the new one's beat."""
        self.opens("dead")
        self.opens("new")
        self.heard("dead", 22)
        self.heard("new", 5)
        self.check_is_due_in(35)


def later(seconds: float) -> None:
    for model, fields in STAMPS:
        model.objects.update(**{f: F(f) - timedelta(seconds=seconds) for f in fields})


def fire_what_is_due() -> None:
    due = ScheduledTimer.objects.filter(due_at__lte=Now())
    for key, token in list(due.values_list("key", "token")):
        assert queue_worker.handle_message({"key": key, "token": token}) == "ran"


@pytest.fixture
def queue(settings):
    settings.ONUW_TIMER_BACKEND = "vercel_queue"
    fake = Queue()
    previous = timers.set_queue_sender(fake)
    yield fake
    timers.set_queue_sender(previous)


@pytest.fixture
def table(queue) -> Seated:
    """Four seats in a talk with no clock."""
    lengths = {"discussion_seconds": 0, "disconnect_grace_seconds": GRACE}
    return seat_game(ROLES, phase=Phase.DISCUSSION, settings={"roles": {}, **lengths})


@pytest.fixture(params=["game", "lobby"])
def line(table, request) -> Line:
    return Line(table, request.param)


def play_until_the_new_line_closes(table: Seated) -> Line:
    """Second 42 of the talk: three are ready; the seer's first line was last heard at
    20, the new one opened at 37 and has just closed."""
    line = Line(table)
    for name in OTHERS:
        game_presence.register_connection(table.game.id, table.users[name].id, name)
        phone = APIClient()
        phone.force_authenticate(user=table.users[name])
        url = reverse("onuw:ready", kwargs={"game_id": str(table.game.id)})
        assert phone.post(url, staged(table, {"ready": True}), format="json").data
    line.opens("first")
    for second in range(1, 43):
        a_second_passes(table)
        if second == 20:
            line.heard("first")
        if second == 37:
            line.opens("new")
    assert line.closes("new") is False
    return line


def a_second_passes(table: Seated, *alive: str) -> None:
    later(1)
    SocketPresence.objects.filter(channel_name__in=[*OTHERS, *alive]).update(
        last_seen=Now()
    )
    fire_what_is_due()
    table.game.refresh_from_db()


def test_the_vote_opens_a_grace_period_after_the_dead_line_goes_stale(table):
    play_until_the_new_line_closes(table)
    waited = 0
    while table.game.phase == Phase.DISCUSSION and waited < 120:
        a_second_passes(table)
        waited += 1
    assert table.game.phase == Phase.VOTING
    stale_in = presence.stale_seconds() - 22
    assert waited == pytest.approx(stale_in + GRACE, abs=1), f"waited {waited} s"


def test_a_phone_whose_first_line_lives_is_never_called_gone(table):
    play_until_the_new_line_closes(table)
    for _ in range(120):
        a_second_passes(table, "first")
        assert not table.game.player_roles.exclude(disconnected_at=None).exists()
    assert table.game.phase == Phase.DISCUSSION


def test_the_host_role_passes_on_a_period_after_the_dead_line_goes_stale(table):
    lobby = table.game.lobby
    hosts, friend = Line(table, "lobby", "wolf"), Line(table, "lobby")
    friend.opens("friend")
    hosts.dead_beside_new()
    assert hosts.closes("new") is False
    waited = 0
    while lobby.acting_host_id is None and waited < 200:
        later(1)
        friend.heard("friend")
        fire_what_is_due()
        lobby.refresh_from_db()
        waited += 1
    assert lobby.acting_host_id == friend.user_id
    due = presence.stale_seconds() - 22 + host.handover_seconds(lobby)
    assert waited == pytest.approx(due, abs=1), f"waited {waited} s"


def test_a_close_brings_the_check_forward_to_the_line_that_is_left(line):
    line.dead_beside_new()
    assert line.closes("new") is False
    assert line.looks_in() == pytest.approx(18, abs=1)


def test_a_check_due_sooner_stands_and_nothing_is_sent(line, queue):
    line.dead_beside_new()
    line.check_is_due_in(12)
    before, sent = line.check().token, len(queue.sent)
    assert line.closes("new") is False
    assert line.looks_in() == pytest.approx(12, abs=1)
    assert (line.check().token, len(queue.sent)) == (before, sent)


def test_a_queue_that_refuses_the_sooner_check_leaves_it_to_the_sweep(line, queue):
    line.dead_beside_new()

    def down(*_: Any) -> None:
        raise RuntimeError("the queue is down")

    timers.set_queue_sender(down)
    line.closes("new")
    timers.set_queue_sender(queue)
    later(timers.PUBLISH_GRACE_SECONDS + 1)
    assert timers.sweep((line.key,)) == 1
    assert queue.for_key(line.key)[-1][0]["token"] == line.check().token


class Beside(threading.Thread):
    """``work`` on its own thread and connection, stopped at the first query saying
    ``step``."""

    def __init__(self, work: Callable[[], Any], step, before=None, after=None) -> None:
        super().__init__(daemon=True)
        idle: Callable[[], None] = lambda: None  # noqa: E731
        self.work, self.failed = work, None
        self.args = (step, before or idle, after or idle)
        self.start()

    def run(self) -> None:
        try:
            with around(*self.args):
                self.work()
        except BaseException as error:
            self.failed = error
        finally:
            connections.close_all()

    def ends(self) -> None:
        self.join(PATIENCE)
        assert not self.is_alive() and self.failed is None, self.failed


@pytest.mark.parametrize("last", ["check", "close"])
def test_a_close_while_the_check_fires_leaves_the_sooner_look(line, last):
    """The check has read both lines, and would look again for the new one, when that one
    closes. Whichever of the two sets the timer last, the sooner look stands."""
    line.dead_beside_new()
    line.check_is_due_in(0)
    token = line.check().token
    read, asking = threading.Event(), threading.Event()
    closed, fired = threading.Event(), threading.Event()

    def hold_the_claim() -> None:
        read.set()
        assert asking.wait(PATIENCE)
        threading.Event().wait(0.3)  # a look that did not wait for the claim ends here

    looks = 0

    def second_look(execute, sql, params, many, context):
        nonlocal looks
        if all(words in sql for words in THE_CHECK):
            looks += 1
            if looks == 2 and last == "check":  # the first is the claim itself
                assert closed.wait(PATIENCE)
        return execute(sql, params, many, context)

    def fire() -> None:
        with connection.execute_wrapper(second_look):
            queue_worker.handle_message({"key": line.key, "token": token})
        fired.set()

    def close() -> None:
        assert line.closes("new") is False
        closed.set()

    def ask() -> None:
        asking.set()
        if last == "close":
            assert fired.wait(PATIENCE)

    check = Beside(fire, THE_LINES, after=hold_the_claim)
    assert read.wait(PATIENCE)
    closing = Beside(close, THE_CHECK, before=ask)
    check.ends()
    closing.ends()
    assert line.looks_in() == pytest.approx(18, abs=2)


def test_both_lines_closing_at_once_start_one_grace_period(table):
    line = Line(table)
    line.dead_beside_new()
    asking, gone = threading.Event(), threading.Event()

    def wait_for_the_other() -> None:
        asking.set()
        assert gone.wait(PATIENCE)

    first = Beside(lambda: line.closes("new"), THE_CHECK, before=wait_for_the_other)
    assert asking.wait(PATIENCE)
    assert line.closes("dead") is True
    gone.set()
    first.ends()

    seat = PlayerRole.objects.filter(game=table.game, user_id=line.user_id)
    grace = ScheduledTimer.objects.filter(key=f"{table.game.id}:grace:{line.user_id}")
    before = (seat.get().disconnected_at, grace.get().due_at)
    late = {"key": line.key, "token": line.check().token}  # it finds no line
    line.check_is_due_in(0)
    assert queue_worker.handle_message(late) == "ran"
    assert (seat.get().disconnected_at, grace.get().due_at) == before
    assert not ScheduledTimer.objects.filter(key=line.key).exists()


def test_a_line_that_opens_beside_the_close_is_found_by_the_check(table):
    line = Line(table)
    line.dead_beside_new()
    asking, opened = threading.Event(), threading.Event()

    def wait_for_the_new_line() -> None:
        asking.set()
        assert opened.wait(PATIENCE)

    closing = Beside(
        lambda: line.closes("new"), THE_CHECK, before=wait_for_the_new_line
    )
    assert asking.wait(PATIENCE)
    line.opens("newer")
    opened.set()
    closing.ends()

    later(18)
    line.heard("newer", 3)
    fire_what_is_due()
    assert not table.game.player_roles.exclude(disconnected_at=None).exists()
    assert line.looks_in() == pytest.approx(37, abs=1)
