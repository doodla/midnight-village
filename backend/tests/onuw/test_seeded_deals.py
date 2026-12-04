"""A deal started with no seed is drawn from the run's seed (tests/seeded_deals.py).

pytest-randomly prints the seed and reseeds ``random`` from it before every test, so
``--randomly-seed=N`` plays every unseeded game of a failing run again.
"""

import random

from django.urls import reverse

import pytest
from rest_framework import status

from apps.onuw.models import Game
from tests.onuw.test_play_again import Table


def _unseeded_deal(table: Table) -> Game:
    response = table.host.post(
        reverse("onuw:game-start", kwargs={"code": table.code}), {}, format="json"
    )
    assert response.status_code == status.HTTP_201_CREATED, response.data
    return Game.objects.get(id=response.data["game_id"])


@pytest.mark.django_db
def test_a_deal_with_no_seed_comes_from_the_runs_seed():
    first, second = Table(), Table()

    random.seed(2026)
    one = _unseeded_deal(first)
    random.seed(2026)
    two = _unseeded_deal(second)

    assert one.random_seed == two.random_seed, (
        "an unseeded deal drew its seed outside the run's seed: a shuffled run that"
        " fails cannot be played again"
    )
    assert one.dealt_center_cards == two.dealt_center_cards
