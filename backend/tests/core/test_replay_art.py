"""A seeded map and its slowed replay need the same art at different tables."""

from itertools import islice
from uuid import UUID

import pytest

from apps.core import seed

pytestmark = pytest.mark.unit


def test_map_and_replay_show_the_same_art_across_rematches():
    # The map table is still in the database when the measured one opens.
    codes = seed.seeded_codes(246)
    left, right = next(codes), next(codes)
    first = list(islice(seed.seeded_ids(246, left), 12))
    second = list(islice(seed.seeded_ids(246, right), 12))
    assert len(set(first + second)) == 24
    assert all(value.version == 4 for value in first + second)
    assert first == list(islice(seed.seeded_ids(246, left), 12))
    assert seed.seeded_id(246, left, set(first[:3]).__contains__) == first[3]
    assert list(map(seed.game_art, first)) == list(map(seed.game_art, second))
    assert len(set(map(seed.game_art, first))) > 1


def test_same_choices_as_the_phones():
    # Fixed examples in werewolf_portrait_test.dart. Enums in display order.
    for game, expected in (
        ("309d6b79-965e-4a32-9ae4-45508201e2bd", (0, 1)),
        ("7d3f2c1a-5b8e-4c2d-9a6f-1e0b3c4d5e6f", (1, 0)),
        ("9a1e5c7b-3d2f-4b6a-8c0e-2f4a6b8c0d1e", (2, 2)),
        ("986e86cb-0ab8-4b67-a26b-7f62b1852f27", (3, 0)),
        ("73f778aa-f6fa-4db8-a56a-bd72fb710734", (4, 2)),
    ):
        assert seed.game_art(UUID(game)) == expected


def test_unreachable_art_is_bounded(monkeypatch):
    monkeypatch.setattr(seed, "game_art", lambda _: (-1, -1))
    with pytest.raises(ValueError, match="art"):
        next(seed.seeded_ids(246, "ABCDEF"))
