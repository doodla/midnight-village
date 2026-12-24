"""A stand-in for a database that is slow to answer, for the tests that need a real one."""

import contextlib
import socket
import threading

from django.db import connections


class Door:
    """A port in front of the test database that holds one thing up for ``seconds``: the
    connection, the first query, or the first query with ``at`` in it."""

    CONNECTION = "the connection"
    FIRST_QUERY = "the first query"

    def __init__(self, at: str, seconds: float):
        self.at, self.seconds = at, seconds
        real = connections["default"].settings_dict
        self.database = (real["HOST"] or "localhost", int(real["PORT"] or 5432))
        self.listener = socket.create_server(("127.0.0.1", 0))
        self.port = self.listener.getsockname()[1]
        self.sockets = [self.listener]
        self.closed = threading.Event()
        self.held = False
        threading.Thread(target=self._serve, daemon=True).start()

    def _serve(self):
        while True:
            try:
                server, _ = self.listener.accept()
            except OSError:
                return
            self.sockets.append(server)
            threading.Thread(target=self._let_in, args=(server,), daemon=True).start()

    def _let_in(self, server):
        self._hold(self.at == self.CONNECTION)
        database = socket.create_connection(self.database)
        self.sockets.append(database)
        threading.Thread(
            target=self._copy, args=(database, server, False), daemon=True
        ).start()
        self._copy(server, database, True)

    def _hold(self, now):
        if now and not self.held:
            self.held = True
            self.closed.wait(self.seconds)

    def _copy(self, source, to, asks):
        try:
            while data := source.recv(65536):
                if asks and data[:1] in (b"Q", b"P"):
                    self._hold(self.at == self.FIRST_QUERY or self.at.encode() in data)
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

    def settings(self):
        """The database settings that lead through this door, in the clear so that it can
        read which query is asked."""
        real = connections["default"].settings_dict
        options = {**real.get("OPTIONS", {}), "sslmode": "disable"}
        return {"HOST": "127.0.0.1", "PORT": str(self.port), "OPTIONS": options}
