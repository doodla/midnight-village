"""Async work asked for by a pool thread ends with the server's event loop, never after
it (``apps/core/loop_calls.py``): whatever the thread was doing, a tap or a socket's
tidying up. A whole server: ``tests/onuw/test_a_stopped_server_ends.py``.
"""

from __future__ import annotations

import ast
import asyncio
import threading
import time
from collections.abc import Callable
from concurrent.futures import Future
from pathlib import Path
from typing import Any
from unittest.mock import patch

import pytest
from asgiref.sync import sync_to_async

from apps.core import effects
from apps.core.loop_calls import LoopEndedError, async_to_sync

pytestmark = pytest.mark.unit

APPS = Path(__file__).resolve().parents[2] / "apps"


async def _never() -> None:
    await asyncio.Event().wait()


def _outlived(work: Callable[[], Any], *, stop_first: bool) -> tuple[Any, float]:
    """(what ``work`` did, how long after the loop's end) in a pool thread whose loop
    stops, as Daphne's does: not closed, so what is handed to it is never refused."""
    loop = asyncio.new_event_loop()
    started, ended = threading.Event(), threading.Event()
    done: Future[tuple[Any, float]] = Future()

    def in_the_pool() -> None:
        started.set()
        if stop_first:
            ended.wait(5)
        try:
            result: Any = work()
        except Exception as error:
            result = error
        done.set_result((result, time.monotonic()))

    async def serve() -> None:
        pool = sync_to_async(in_the_pool, thread_sensitive=False)
        working = asyncio.ensure_future(pool())
        while not started.is_set():
            await asyncio.sleep(0.01)
        await asyncio.sleep(0.05)
        assert not working.done()
        loop.stop()

    serving = loop.create_task(serve())
    loop.run_forever()
    stopped = time.monotonic()
    assert serving.done() and serving.exception() is None
    ended.set()
    try:
        result, at = done.result(timeout=5)
        return result, at - stopped
    finally:
        loop.run_until_complete(_all_cancelled())
        loop.close()


async def _all_cancelled() -> None:
    others = asyncio.all_tasks() - {asyncio.current_task()}
    for task in others:
        task.cancel()
    await asyncio.gather(*others, return_exceptions=True)


@pytest.mark.parametrize("stop_first", [False, True], ids=["while it waits", "before"])
def test_a_thread_stops_waiting_when_the_loop_ends(stop_first: bool) -> None:
    result, after = _outlived(async_to_sync(_never), stop_first=stop_first)

    assert isinstance(result, LoopEndedError)
    assert after < 1


def test_an_unsent_message_of_a_stopping_server_is_one_line_and_not_tried_again() -> (
    None
):
    tried = []

    class Layer:
        async def group_send_many(self, messages: Any) -> None:
            tried.append(messages)
            await _never()

    def commit() -> None:
        with (
            patch.object(effects, "get_channel_layer", Layer),
            patch.object(effects.transaction, "on_commit", lambda run, **_: run()),
        ):
            effects.send_built_after_commit(
                lambda messages: ([("game_1", {"type": "first"})], messages),
                [("game_1", {"type": "t"})],
            )

    with patch.object(effects, "logger") as logger:
        result, after = _outlived(commit, stop_first=False)

    assert result is None, "it came out of the commit, and a done tap became an error"
    assert after < 1
    assert len(tried) == 1
    assert logger.warning.call_count == 1
    assert logger.exception.call_count == 0


async def test_the_answer_or_the_failure_comes_back_as_it_was() -> None:
    async def late(text: str) -> str:
        await asyncio.sleep(0.25)  # longer than one look
        return text

    async def silent() -> None:
        raise TimeoutError("Redis did not answer")

    assert await sync_to_async(async_to_sync(late))("here") == "here"
    with pytest.raises(TimeoutError, match="Redis did not answer"):
        await sync_to_async(async_to_sync(silent))()


def test_a_thread_with_no_server_loop_does_the_work_itself() -> None:
    async def here() -> str:
        return "done"

    got = []
    thread = threading.Thread(target=lambda: got.append(async_to_sync(here)()))
    thread.start()
    thread.join(5)

    assert got == ["done"]


def test_no_code_of_ours_waits_with_asgirefs_own() -> None:
    using = {
        str(path.relative_to(APPS))
        for path in APPS.rglob("*.py")
        for node in ast.walk(ast.parse(path.read_text()))
        if isinstance(node, ast.ImportFrom)
        and (node.module or "").startswith("asgiref")
        and any(name.name in ("async_to_sync", "AsyncToSync") for name in node.names)
    }

    assert using == set(), "import async_to_sync from apps.core.loop_calls instead"
