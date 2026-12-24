"""The server gives up on a database connection before the phone gives up on the
server (``apps/core/connect_limit.py``)."""

import contextlib
import re
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

from django.contrib.auth import get_user_model
from django.db import OperationalError, connections
from django.db.backends.postgresql.base import DatabaseWrapper

import pytest

from apps.core import connect_limit

BACKEND = Path(__file__).resolve().parents[2]
API_CLIENT = BACKEND.parent / "frontend" / "lib" / "core" / "api" / "api_client.dart"


class Door:
    """A port in front of the test database: ``holds`` seconds before a connection is let
    through, or None: it is taken and never answered."""

    def __init__(self, holds: float | None, address: str = "127.0.0.1", port: int = 0):
        self.holds = holds
        real = connections["default"].settings_dict
        self.database = (real["HOST"] or "localhost", int(real["PORT"] or 5432))
        self.listener = socket.create_server((address, port))
        self.port = self.listener.getsockname()[1]
        self.sockets = [self.listener]
        self.closed = threading.Event()
        self.came = 0
        threading.Thread(target=self._serve, daemon=True).start()

    def _serve(self):
        while True:
            try:
                phone, _ = self.listener.accept()
            except OSError:
                return
            self.came += 1
            self.sockets.append(phone)
            if self.holds is not None:
                threading.Thread(
                    target=self._let_in, args=(phone,), daemon=True
                ).start()

    def _let_in(self, phone):
        if self.closed.wait(self.holds):
            return
        database = socket.create_connection(self.database)
        self.sockets.append(database)
        for source, to in ((phone, database), (database, phone)):
            threading.Thread(target=self._copy, args=(source, to), daemon=True).start()

    @staticmethod
    def _copy(source, to):
        try:
            while data := source.recv(65536):
                to.sendall(data)
            to.shutdown(socket.SHUT_WR)
        except OSError:
            pass

    def close(self):
        self.closed.set()
        for each in self.sockets:
            # A close alone leaves a thread reading it, and the database's session open.
            with contextlib.suppress(OSError):
                each.shutdown(socket.SHUT_RDWR)
            each.close()


@pytest.fixture
def door():
    made = []

    def make(holds, **where):
        made.append(Door(holds, **where))
        return made[-1]

    yield make
    for each in made:
        each.close()


@pytest.fixture
def limited(monkeypatch):
    """The limit as the live server has it, two seconds long."""
    monkeypatch.setattr(connect_limit, "LIMIT", 2.0)
    monkeypatch.setattr(
        DatabaseWrapper, "get_new_connection", DatabaseWrapper.get_new_connection
    )
    connect_limit.install()


def through(port, host="127.0.0.1"):
    wrapper = connections.create_connection("default")
    wrapper.settings_dict = {**wrapper.settings_dict, "HOST": host, "PORT": str(port)}
    return wrapper


def connect(wrapper):
    """(seconds, what was raised or None)"""
    began = time.monotonic()
    try:
        wrapper.ensure_connection()
    except OperationalError as error:
        return time.monotonic() - began, error
    finally:
        wrapper.close()
    return time.monotonic() - began, None


def names(monkeypatch, *addresses):
    """A database whose name has these addresses."""
    real = socket.getaddrinfo

    def lookup(host, port, *args, **kwargs):
        if host != "database.test":
            return real(host, port, *args, **kwargs)
        return [
            (socket.AF_INET, socket.SOCK_STREAM, 6, "", (each, int(port)))
            for each in addresses
        ]

    monkeypatch.setattr(socket, "getaddrinfo", lookup)


@pytest.mark.integration
@pytest.mark.django_db
class TestTheLimit:
    def test_a_database_that_never_answers_is_given_up_on(self, limited, door):
        waited, error = connect(through(door(None).port))
        assert error is not None
        assert 1.5 < waited < 3

    def test_a_database_that_answers_within_the_limit_is_waited_for(
        self, limited, door
    ):
        waited, error = connect(through(door(1).port))
        assert error is None
        assert waited >= 1

    def test_a_name_with_several_addresses_gets_one_limit_not_one_each(
        self, limited, door, monkeypatch
    ):
        first = door(None)
        second = door(None, address="127.0.0.2", port=first.port)
        names(monkeypatch, "127.0.0.1", "127.0.0.2")
        waited, error = connect(through(first.port, "database.test"))
        assert error is not None
        assert waited < 3
        assert (first.came, second.came) == (1, 0)

    def test_an_address_that_refuses_hands_on_to_the_next(
        self, limited, door, monkeypatch
    ):
        good = door(0, address="127.0.0.2")
        names(monkeypatch, "127.0.0.1", "127.0.0.2")
        waited, error = connect(through(good.port, "database.test"))
        assert error is None
        assert waited < 1

    def test_a_name_nobody_knows_is_the_same_error_as_before(
        self, limited, monkeypatch
    ):
        def unknown(*_args, **_kwargs):
            raise socket.gaierror("no such name")

        monkeypatch.setattr(socket, "getaddrinfo", unknown)
        _, error = connect(through(5432, "database.test"))
        assert "failed to resolve" in str(error)

    def test_installed_twice_it_wraps_once(self, limited):
        once = DatabaseWrapper.get_new_connection
        connect_limit.install()
        assert DatabaseWrapper.get_new_connection is once


@pytest.mark.integration
@pytest.mark.django_db(transaction=True)
def test_a_guest_the_phone_gave_up_on_is_not_made(limited, door, api_client):
    """The app gives up, shows "Try again" and asks again: had the first ask gone
    through late, one person would have two accounts (and, the same way, two tables)."""
    slow = door(3)
    default = connections["default"]
    real = dict(default.settings_dict)
    default.close()
    default.settings_dict.update(HOST="127.0.0.1", PORT=str(slow.port))
    api_client.raise_request_exception = False
    try:
        answer = api_client.post("/api/auth/guest/", {"display_name": "Ann"})
        time.sleep(1.5)  # past the moment the database would have let it in
    finally:
        default.close()
        default.settings_dict.update(real)
    assert answer.status_code == 500
    assert not get_user_model().objects.filter(display_name="Ann").exists()


@pytest.mark.unit
def test_the_limit_leaves_the_phone_time_to_hear_the_answer():
    timeouts = re.findall(
        r"(?:connect|receive)Timeout: const Duration\(seconds: (\d+)\)",
        API_CLIENT.read_text(),
    )
    assert timeouts, "api_client.dart no longer writes its timeouts this way"
    assert connect_limit.LIMIT <= min(map(int, timeouts)) - 3


@pytest.mark.unit
@pytest.mark.parametrize(
    ("loads", "limited"), [("config.asgi", True), ("django.core.management", False)]
)
def test_the_server_has_the_limit_and_a_command_does_not(loads, limited):
    """A build's ``migrate`` waits for a slow database as it always did."""
    code = (
        "import django, importlib; django.setup();"
        f"importlib.import_module({loads!r});"
        "from django.db.backends.postgresql.base import DatabaseWrapper as W;"
        "print(hasattr(W.get_new_connection, 'has_connect_limit'))"
    )
    done = subprocess.run(  # noqa: S603  (this interpreter, a fixed probe)
        [sys.executable, "-c", code], cwd=BACKEND, capture_output=True, text=True
    )
    assert done.stdout.strip() == str(limited), done.stderr[-500:]
