"""Two taps of Ready at once: are their counts sent to the table in the order they were made?

One tap's delivery (after its commit) is held up on purpose, as a busy worker would, until the other's is out.
"""

import threading
from typing import Any

from django.db import connections
from django.urls import reverse

import pytest
from rest_framework.test import APIClient

from apps.core import effects
from tests.onuw.stages import current_stage
from tests.onuw.test_ready_to_vote import talk_night  # noqa: F401

pytestmark = pytest.mark.integration


@pytest.mark.django_db(transaction=True)
def test_the_newest_count_is_heard_last(talk_night: Any, monkeypatch: Any) -> None:  # noqa: F811
    night = talk_night
    url = reverse("onuw:ready", kwargs={"game_id": str(night.game.id)})
    token = current_stage(night.game.id)
    order: list[int] = []
    first_made, second_out = threading.Event(), threading.Event()

    def deliver(_layer: Any, messages: list[tuple[str, dict[str, Any]]]) -> None:
        for _, event in messages:
            if event["type"] != "progress":
                continue
            if event["done"] == 1:
                first_made.set()
                second_out.wait(timeout=10)
            order.append(event["done"])
            if event["done"] == 2:
                second_out.set()

    monkeypatch.setattr(effects, "_deliver", deliver)

    def tap(who: str) -> None:
        try:
            client = APIClient()
            client.force_authenticate(user=night.users[who])
            if who == "seer":
                first_made.wait(timeout=10)
            assert (
                client.post(
                    url, {"ready": True, "stage": token}, format="json"
                ).status_code
                == 200
            )
        finally:
            connections.close_all()

    threads = [threading.Thread(target=tap, args=(w,)) for w in ("wolf", "seer")]
    for t in threads:
        t.start()
    for t in threads:
        t.join(timeout=30)
    assert order == [1, 2]
