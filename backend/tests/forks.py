"""A process forked by a test (the socket leg's Daphne server) gets its own asgiref executor.

asgiref runs thread-sensitive sync code (every ``database_sync_to_async``) on one
class-wide executor whose worker thread starts on first use and never ends. A fork
copies the executor but not its thread, so in the child that work waits forever and
the server resets every socket. Whether an earlier test started the thread depends on
the order the tests run in; after any fork the child gets a fresh executor.
"""

from __future__ import annotations

import os
from concurrent.futures import ThreadPoolExecutor

from asgiref.sync import SyncToAsync


def fresh_executor() -> None:
    SyncToAsync.single_thread_executor = ThreadPoolExecutor(max_workers=1)


os.register_at_fork(after_in_child=fresh_executor)
