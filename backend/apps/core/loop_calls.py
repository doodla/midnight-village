"""``async_to_sync`` for a thread that must not outwait its server.

Sync code in a pool thread (a tap, a socket's presence) hands async work to the
server's event loop and waits for the answer. asgiref's own ``async_to_sync`` waits
without a limit: when the server stops, its loop ends with that work still in line,
the thread waits for ever, and the process, which waits for its threads, never ends.

This one waits as long as the loop runs, however long that is, and no longer: then it
raises ``LoopEndedError``. A thread with no server loop behind it (a timer, a command, a
test) has nothing to outlive, and gets asgiref's.

What is handed over is finished even if the request that asked is cancelled: the message
goes out, and the rest of its after-commit work runs. So at a stop with Redis silent, a
tap in flight can hold the server for as long as its own waits last, 8 s at most.

``func`` must be async all through: a ``sync_to_async`` inside it may need the very
thread that waits here, and is refused at once.
"""

from __future__ import annotations

import asyncio
import os
from collections.abc import Callable, Coroutine
from concurrent.futures import wait
from typing import Any

from asgiref import sync

# How often a waiting thread looks whether the loop still runs. An answer is taken the
# moment it comes: this delays only the end of a server.
LOOK_SECONDS = 0.1


class LoopEndedError(RuntimeError):
    """The server is stopping: its event loop ended before the work was done."""

    def __init__(self) -> None:
        super().__init__("the server is stopping")


def async_to_sync[**P, T](
    func: Callable[P, Coroutine[Any, Any, T]],
) -> Callable[P, T]:
    def call(*args: P.args, **kwargs: P.kwargs) -> T:
        loop = _server_loop()
        if loop is None:
            return sync.async_to_sync(func)(*args, **kwargs)
        if not loop.is_running():
            raise LoopEndedError

        async def work() -> T:
            _refuse_the_waiting_thread()
            return await func(*args, **kwargs)

        answer = asyncio.run_coroutine_threadsafe(work(), loop)
        while not wait([answer], timeout=LOOK_SECONDS).done:
            if not loop.is_running():
                answer.cancel()
                raise LoopEndedError
        return answer.result()

    return call


def _refuse_the_waiting_thread() -> None:
    """asgiref refuses thread-sensitive work that "would deadlock", but looks first for
    the thread Django gives each request, which here is the one that waits."""
    sync.SyncToAsync.thread_sensitive_context.set(None)  # ty: ignore[invalid-argument-type]
    sync.SyncToAsync.deadlock_context.set(True)


def _server_loop() -> asyncio.AbstractEventLoop | None:
    """The loop this thread works for, where asgiref keeps it (``SyncToAsync``): none
    in a thread of its own, in a forked copy, or once that loop is closed."""
    here = sync.SyncToAsync.threadlocal
    loop = getattr(here, "main_event_loop", None)
    if loop is None or loop.is_closed():
        return None
    return loop if here.main_event_loop_pid == os.getpid() else None
