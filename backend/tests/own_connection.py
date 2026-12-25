"""
A piece of a test on its own thread and database connection, which always ends.

A thread that hangs while it holds a row would hang the tests after it too: emptying the
tables waits for that row, with no limit. ``end`` has Postgres close its connection.
"""

from __future__ import annotations

import threading
from typing import Any

from django.db import connection, connections

# Only a thread that hangs gets near this.
PATIENCE = 20


def postgres(question: str, *about: int | None) -> Any:
    """Postgres's one answer to ``question``."""
    with connection.cursor() as cursor:
        cursor.execute(question, about)
        [[answer]] = cursor.fetchall()
    return answer


class OwnConnection(threading.Thread):
    """Give it its work in ``act``."""

    def __init__(self) -> None:
        super().__init__(daemon=True)
        self.backend: int | None = None
        self.hung = False

    def act(self) -> None:
        raise NotImplementedError

    def run(self) -> None:
        try:
            self.backend = postgres("SELECT pg_backend_pid()")
            self.act()
        finally:
            connections.close_all()

    def end(self) -> bool:
        """Wait for it. False if it hung and its connection had to be closed for it."""
        self.join(PATIENCE)
        if self.is_alive() and not self.hung:
            self.hung = True
            postgres("SELECT pg_terminate_backend(%s)", self.backend)
            self.join(PATIENCE)
        return not self.hung
