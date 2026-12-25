"""
A tapped night card beside something else at the same moment, with real threads and
real commits: beside its own confirm, beside the close, and beside another tap of the
same player (two taps that crossed, or two phones). The Game row lock orders them, so
each pair has two outcomes and no third.
"""

from __future__ import annotations

import threading
from collections.abc import Callable
from typing import Any

from django.db import connections
from django.urls import reverse

import pytest
from rest_framework.test import APIClient

from apps.onuw.models import Phase
from tests.onuw.picking import close, code, pick, pick_body
from tests.onuw.test_night_windows import Night
from tests.onuw.test_resend import player

pytestmark = [pytest.mark.integration, pytest.mark.django_db(transaction=True)]

ROUNDS = range(6)


def together(*calls: Callable[[], Any]) -> list[Any]:
    """Every call from its own thread and database connection, let go at once."""
    barrier = threading.Barrier(len(calls))
    out: list[Any] = [None] * len(calls)

    def run(i: int) -> None:
        try:
            barrier.wait(timeout=10)
            out[i] = calls[i]()
        finally:
            connections.close_all()

    threads = [threading.Thread(target=run, args=(i,)) for i in range(len(calls))]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(timeout=30)
        assert not thread.is_alive()
    return out


def phone(night: Night, who: str, body: dict[str, Any]) -> Callable[[], Any]:
    url = reverse("onuw:night-action", kwargs={"game_id": str(night.game.id)})

    def tap() -> tuple[int, str | None]:
        client = APIClient()
        client.force_authenticate(user=night.users[who])
        return code(client.post(url, body, format="json"))

    return tap


def confirm_body(night: Night, who: str, picks: list) -> dict[str, Any]:
    """As the app sends it: with no ``asked``."""
    body = {**pick_body(night, who, picks), "action_type": "choose"}
    del body["asked"]
    return body


@pytest.mark.parametrize("_round", ROUNDS)
def test_a_confirm_stands_beside_a_pick(open_night, _round) -> None:
    night = open_night()
    tapped = pick_body(night, "robber", [player(night, "wolf")], 9000)
    confirm = confirm_body(night, "robber", [player(night, "seer")])

    picked, confirmed = together(
        phone(night, "robber", tapped), phone(night, "robber", confirm)
    )

    assert confirmed == (200, None)
    assert picked in ((200, None), (409, "already_chosen"))
    assert "pick_2" not in night.role_of("robber").night_action_data
    close(night, "host")
    assert night.role_of("robber").current_role == "Seer"


@pytest.mark.parametrize("_round", ROUNDS)
def test_an_older_confirm_that_says_when_it_was_tapped_beside_a_pick(
    open_night, _round
) -> None:
    """The first to arrive decides: the confirm is final, or the newer card stands."""
    night = open_night()
    tapped = pick_body(night, "robber", [player(night, "wolf")], 9000)
    confirm = confirm_body(night, "robber", [player(night, "seer")])

    picked, confirmed = together(
        phone(night, "robber", tapped),
        phone(night, "robber", {**confirm, "asked": 1000}),
    )

    close(night, "host")
    assert (picked, confirmed, night.role_of("robber").current_role) in (
        ((409, "already_chosen"), (200, None), "Seer"),
        ((200, None), (409, "stale_request"), "Werewolf"),
    )


@pytest.mark.parametrize("_round", ROUNDS)
def test_beside_the_close_it_counts_or_is_refused(open_night, _round) -> None:
    night = open_night()
    tapped = pick_body(night, "robber", [player(night, "wolf")])
    timer = [cb for key, _, cb in night.scheduled if key.endswith(":wave:2")][-1]

    picked, _ = together(phone(night, "robber", tapped), timer)

    assert night.refresh().phase == Phase.DISCUSSION
    held = night.role_of("robber").current_role
    assert (picked, held) in (
        ((200, None), "Werewolf"),
        ((409, "wrong_stage"), "Robber"),
    )


@pytest.mark.parametrize("_round", ROUNDS)
def test_of_two_picks_at_once_the_newer_stays(open_night, _round) -> None:
    night = open_night()
    older = pick_body(night, "robber", [player(night, "wolf")], 1000)
    newer = pick_body(night, "robber", [player(night, "seer")], 2000)

    first, second = together(
        phone(night, "robber", older), phone(night, "robber", newer)
    )

    assert first in ((200, None), (409, "stale_request"))
    assert second == (200, None)
    prompt = night.me("robber")["action_prompt"]
    assert prompt["picks"] == [player(night, "seer")]
    close(night, "host")
    assert night.role_of("robber").current_role == "Seer"


@pytest.mark.parametrize("_round", ROUNDS)
def test_one_phone_confirms_while_the_players_other_phone_taps(
    open_night, _round
) -> None:
    night = open_night()
    pick(night, "robber", [player(night, "wolf")], 9000)
    confirm = confirm_body(night, "robber", [player(night, "seer")])
    again = pick_body(night, "robber", [player(night, "wolf")], 9001)

    confirmed, tapped = together(
        phone(night, "robber", confirm), phone(night, "robber", again)
    )

    assert confirmed == (200, None)
    assert tapped in ((200, None), (409, "already_chosen"))
    close(night, "host")
    assert night.role_of("robber").current_role == "Seer"
