"""What went wrong on the server, told to whoever keeps count (``apps.observe``).

Core imports no app that watches it, so it sends a signal: a word, and the error only
for the receiver to judge by, never to keep. A receiver that fails changes nothing.
"""

from __future__ import annotations

import asyncio

from django.dispatch import Signal

from channels.db import database_sync_to_async

failed = Signal()  # word: str, error: BaseException

_telling: set[asyncio.Future[None]] = set()  # held, or a task may be dropped


def tell(word: str, error: BaseException) -> None:
    failed.send_robust(sender=None, word=word, error=error)


def tell_beside(word: str, error: BaseException) -> None:
    """``tell`` from the event loop, on a pool thread: nobody waits for it."""
    task = asyncio.ensure_future(
        database_sync_to_async(tell, thread_sensitive=False)(word, error)
    )
    _telling.add(task)
    task.add_done_callback(_telling.discard)
