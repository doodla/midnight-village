"""What went wrong on the server, told to whoever keeps count (``apps.observe``).

Core imports no app that watches it, so it sends a signal: a word, and the error only
for the receiver to judge by, never to keep. A receiver that fails changes nothing.
"""

from __future__ import annotations

import asyncio
import contextvars

from django.dispatch import Signal

from channels.db import database_sync_to_async

from .middleware import socket_pool

AT_ONCE = 4  # under way together; with a database that hangs, the rest are lost

failed = Signal()  # word: str, error: BaseException

_telling: set[asyncio.Task[None]] = set()  # held, or a task may be dropped


def tell(word: str, error: BaseException) -> None:
    failed.send_robust(sender=None, word=word, error=error)


def tell_beside(word: str, error: BaseException) -> None:
    """``tell`` from the event loop, on threads of its own: nobody waits for it. In an
    empty context: a count is the server's own write, not the phone's whose frame
    failed (``frames.received`` would refuse it)."""
    if len(_telling) >= AT_ONCE:
        return
    telling = database_sync_to_async(
        tell, thread_sensitive=False, executor=socket_pool("failures", AT_ONCE)
    )
    task = asyncio.create_task(telling(word, error), context=contextvars.Context())
    _telling.add(task)
    task.add_done_callback(_telling.discard)
