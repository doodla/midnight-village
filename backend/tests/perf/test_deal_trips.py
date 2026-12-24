"""The deal makes the same trips to the database whatever cards it deals.

``tap_budget.json`` holds what one forced deal costs. Here Start is tapped over many
seeds, so a deal that asked the database one thing more for some card would show as
a second number: how long Start takes would then tell the table something of a hand.
"""

from __future__ import annotations

from typing import Any

from django.db import connection
from django.test.utils import CaptureQueriesContext
from django.urls import reverse

import pytest

from apps.core import host, timers
from apps.core.models import Lobby
from apps.onuw.models import Game, PlayerRole
from tests.onuw.test_play_again import Table

from .tap_costs import Cost

pytestmark = [pytest.mark.django_db, pytest.mark.uses_timers]

SEEDS = range(40)
# Every kind of card that does something of its own at night, at each table size.
DECKS = {
    3: ("Doppelganger", "Werewolf", "Seer", "Robber", "Drunk", "Insomniac"),
    5: (
        "Doppelganger",
        "Werewolf",
        "Minion",
        "Seer",
        "Robber",
        "Troublemaker",
        "Drunk",
        "Insomniac",
    ),
}


@pytest.fixture
def tap_start(settings: Any, django_capture_on_commit_callbacks: Any) -> Any:
    """``tap_start(table, seed)``: tap Start as the live server sees it (queue
    timers) and return what it cost and the game it dealt."""
    settings.DEBUG = True
    settings.ONUW_TIMER_BACKEND = timers.BACKEND_QUEUE
    published: list[str] = []
    previous = timers.set_queue_sender(
        lambda topic, payload, delay: published.append(payload["key"])
    )

    def tap(table: Table, seed: int) -> tuple[Cost, Game]:
        Lobby.objects.filter(code=table.code).update(status=Lobby.Status.WAITING)
        published.clear()
        with (
            CaptureQueriesContext(connection) as asked,
            django_capture_on_commit_callbacks(execute=True),
        ):
            reply = table.host.post(
                reverse("onuw:game-start", kwargs={"code": table.code}),
                {"debug": {"seed": seed}},
                format="json",
            )
        assert reply.status_code == 201, reply.data
        cost = Cost(
            label="start",
            players=len(table.ids),
            status=reply.status_code,
            sql=[query["sql"] for query in asked.captured_queries],
            sql_ms=0.0,
            ms=0.0,
            sends=0,
            publishes=len(published),
        )
        return cost, Game.objects.get(id=reply.data["game_id"])

    yield tap
    timers.set_queue_sender(previous)


def _table(players: int) -> Table:
    table = Table(players, {"Werewolf": 1})
    Lobby.objects.filter(code=table.code).update(
        settings={
            "deck": "custom",
            "roles": dict.fromkeys(DECKS[players], 1),
            "card_look_seconds": 30,
        }
    )
    return table


@pytest.mark.parametrize("players", sorted(DECKS))
def test_the_deal_makes_the_same_trips_whatever_the_cards(
    tap_start: Any, players: int
) -> None:
    table = _table(players)
    held: set[str] = set()
    seen: dict[tuple[int, int, int], int] = {}
    for seed in SEEDS:
        cost, game = tap_start(table, seed)
        seen.setdefault((cost.queries, cost.lock_span, cost.publishes), seed)
        held |= set(
            PlayerRole.objects.filter(game=game).values_list("original_role", flat=True)
        )
    assert held == set(DECKS[players]), "the seeds deal every card to somebody"
    assert len(seen) == 1, f"(trips, under the lock, timers) -> first seed: {seen}"


def test_who_is_at_the_table_is_read_with_its_members(tap_start: Any) -> None:
    """One phone here and the others away gives the deal a second grace timer, and
    still no more trips: both timers are stored together."""
    table = _table(5)
    everyone_away, _ = tap_start(table, 1)
    host.register_lobby_connection(table.code, table.ids[0], "lobby.host")
    one_here, _ = tap_start(table, 2)
    assert (everyone_away.publishes, one_here.publishes) == (2, 3)
    assert one_here.queries == everyone_away.queries
