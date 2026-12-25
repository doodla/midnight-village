"""No test hands the next one the shared thread as it used it (``tests/shared_thread.py``)."""

from __future__ import annotations

import asyncio

from django.contrib.auth import get_user_model

import channels.db
import pytest
from channels.db import aclose_old_connections, database_sync_to_async
from channels.testing import ApplicationCommunicator

from tests import shared_thread


async def _reads_as_channels_client_waits() -> None:
    """Leaves the connection open: the client has turned the closing off by then."""

    async def app(scope, receive, send) -> None:
        await database_sync_to_async(get_user_model().objects.count)()
        await send({"type": "read"})

    await ApplicationCommunicator(app, {"type": "test"}).receive_output(timeout=10)


@pytest.mark.django_db(transaction=True)
def test_a_test_without_a_database_may_drive_a_socket_after_one_with(
    django_db_blocker,
) -> None:
    asyncio.run(_reads_as_channels_client_waits())
    with django_db_blocker.block():
        with pytest.raises(RuntimeError, match="Database access not allowed"):
            asyncio.run(aclose_old_connections())

        shared_thread.clean()

        asyncio.run(aclose_old_connections())


def test_channels_closes_again_after_two_clients_waited_at_once() -> None:
    real = channels.db.close_old_connections

    async def silent(scope, receive, send) -> None:
        await asyncio.sleep(60)

    async def waits(seconds: float) -> None:
        with pytest.raises(asyncio.TimeoutError):
            await ApplicationCommunicator(silent, {"type": "test"}).receive_output(
                timeout=seconds
            )

    async def at_once() -> None:
        await asyncio.gather(waits(0.05), waits(0.2))

    asyncio.run(at_once())
    assert channels.db.close_old_connections is not real, "channels mended it"

    shared_thread.clean()

    assert channels.db.close_old_connections is real


def test_it_is_done_after_every_test(request: pytest.FixtureRequest) -> None:
    assert "shared_thread_left_clean" in request.fixturenames
