"""What a test's sockets leave behind on the way out, put right after every test.

asgiref runs thread-sensitive work (every ``database_sync_to_async``) on one thread that
outlives the test, and channels ends old database connections there before each message
a consumer handles. Its test client turns that off with a patch while it sends or waits.
So a test can leave the next one:

- a connection still open on that thread. A test with no database mark that drives a
  consumer then fails with "Database access not allowed", as Django asks the connection
  for its state; and the run's own database is still in use when it is dropped;
- the closing turned off for good, when two clients waited at once and the first to
  start was the first to end.
"""

from __future__ import annotations

from collections.abc import Generator

from django.db import close_old_connections, connections

import channels.db
import pytest
from asgiref.sync import SyncToAsync


def clean() -> None:
    channels.db.close_old_connections = close_old_connections
    SyncToAsync.single_thread_executor.submit(connections.close_all).result()


@pytest.fixture(autouse=True)
def shared_thread_left_clean() -> Generator[None]:
    yield
    clean()
