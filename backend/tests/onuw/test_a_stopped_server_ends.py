"""A server told to stop ends, with a table's sockets open: a real one (Daphne, in its
own process, on this run's database), stopped as an operating system stops it.

What could keep it for ever: a socket's tidying up sends from a pool thread, that thread
waits for the event loop, and the loop has already ended (``apps/core/loop_calls.py``).
"""

from __future__ import annotations

import os
import re
import signal
import subprocess
import sys
import time
from collections.abc import Iterator
from pathlib import Path
from typing import NamedTuple

from django.conf import settings
from django.db import connection, transaction

import pytest
from rest_framework_simplejwt.tokens import AccessToken

from apps.core import presence
from apps.core.models import LobbySocket, ScheduledTimer
from apps.onuw.models import Phase, SocketPresence
from deployed_sockets import Listener, SocketFailed, socket_url
from tests.onuw.seating import seat_game

pytestmark = [pytest.mark.integration, pytest.mark.django_db(transaction=True)]

BACKEND = Path(__file__).resolve().parents[2]
LISTENING = re.compile(r"Listening on TCP address (127\.0\.0\.1:\d+)\n")
# It takes under a second; the room is for a busy machine. One that hangs never ends.
ENDS_WITHIN = 10.0
# Daphne clears its list of connections once a second. Stopped before it has cleared a
# new socket's request, it cancels nothing, and there is no tidying up to wait for.
LISTED_WITHIN = 2.0
# After it has cut its sockets off, which is the last thing the loop does.
LOOP_ENDS_WITHIN = 0.5
SEATS = {"ana": "Villager", "ben": "Villager", "cleo": "Villager", "dev": "Villager"}


class Server(NamedTuple):
    process: subprocess.Popen[bytes]
    url: str
    log: Path


@pytest.fixture
def server(tmp_path: Path) -> Iterator[Server]:
    log = tmp_path / "server.log"
    command = [sys.executable, "-m", "daphne", "-b", "127.0.0.1", "-p", "0"]
    with log.open("wb") as output:
        process = subprocess.Popen(  # noqa: S603  (this checkout's own server)
            [*command, "config.asgi:application"],
            cwd=BACKEND,
            env={
                **os.environ,
                "DJANGO_SETTINGS_MODULE": "config.settings.development",
                "DB_NAME": connection.settings_dict["NAME"],
                "SECRET_KEY": settings.SECRET_KEY,  # so it takes this run's tokens
            },
            stdout=output,
            stderr=subprocess.STDOUT,
        )
    try:
        deadline = time.monotonic() + 60
        while not (at := LISTENING.search(log.read_text())):
            assert process.poll() is None, log.read_text()
            assert time.monotonic() < deadline, "not listening after a minute"
            time.sleep(0.05)
        yield Server(process, f"http://{at[1]}", log)
    finally:
        process.kill()
        process.wait(timeout=10)


@pytest.fixture
def phones(server: Server) -> Iterator[list[Listener]]:
    """Every seat's game socket and lobby socket, open and counted."""
    game, users, _host = seat_game(SEATS, phase=Phase.DISCUSSION)
    opened: list[Listener] = []
    try:
        for user in users.values():
            token = str(AccessToken.for_user(user))
            for path in (f"/ws/game/{game.id}/", f"/ws/lobby/{game.lobby.code}/"):
                url = socket_url(server.url, path, token)
                opened.append(Listener(url, server.url))
        for phone in opened:  # the first beat follows the row
            phone.hear(lambda event: event["type"] == "beat", within=10)
        time.sleep(LISTED_WITHIN)
        yield opened
    finally:
        for phone in opened:
            phone.close()


def _unnoticed() -> list[str]:
    """Rows the stopped server left that no stored check will ever look at."""
    games = SocketPresence.objects.values_list("game_id", "user_id")
    lobbies = LobbySocket.objects.values_list("lobby_id", "user_id")
    keys = {presence.check_key("game", *row) for row in games}
    keys |= {presence.check_key("lobby", *row) for row in lobbies}
    return sorted(keys - set(ScheduledTimer.objects.values_list("key", flat=True)))


def test_a_server_told_to_stop_ends_with_a_tables_sockets_open(
    server: Server, phones: list[Listener]
) -> None:
    assert SocketPresence.objects.count() == LobbySocket.objects.count() == len(SEATS)

    # The last player's row is held until the server's loop has ended, so the pool
    # thread that takes it out has its message to send only then: every time, not by luck.
    with transaction.atomic():
        SocketPresence.objects.select_for_update().latest("connected_at")
        server.process.send_signal(signal.SIGTERM)
        for phone in phones:  # told at once, so it opens another connection
            with pytest.raises((SocketFailed, ConnectionError)):
                phone.hear(lambda _event: False, within=5)
        time.sleep(LOOP_ENDS_WITHIN)

    try:
        server.process.wait(timeout=ENDS_WITHIN)
    except subprocess.TimeoutExpired:
        pytest.fail(f"still running {ENDS_WITHIN:.0f} s after it was told to stop")
    assert _unnoticed() == []
    said = server.log.read_text()
    assert "Traceback" not in said, said
    assert "Left undone after a commit" in said, "no thread outlived the loop here"
