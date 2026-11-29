"""A DEBUG server makes the same table from the same seed (`debug.seed` on create).

The play-through films two games and lays one beside the other: each table's code is
its QR and its players' badges, so a table made by chance differs on every screen.
A seed the tool passes gives the same code, so the same badges, on every run. A real
table (DEBUG off) never reads it.
"""

from unittest.mock import patch

from django.test import override_settings
from django.urls import reverse

import pytest
from rest_framework import status
from rest_framework.test import APIClient

from apps.core.models import Lobby, LobbyMember, User
from apps.core.seed import seeded_codes

pytestmark = pytest.mark.integration

SEED = 246
GUESTS = ("Bea", "Cal", "Dan")


def _client(name):
    user = User.objects.create_user(username=name.lower(), display_name=name)
    client = APIClient()
    client.force_authenticate(user=user)
    return client


def _table(seed, tag=""):
    """A table made by Ada with `seed`, Bea, Cal and Dan joining: (code, badges)."""
    with patch("apps.core.effects.get_channel_layer", return_value=None):
        host = _client(f"Ada{tag}")
        body: dict[str, object] = {"game_type": "onuw"}
        if seed is not None:
            body["debug"] = {"seed": seed}
        r = host.post(reverse("core:lobby-list"), body, format="json")
        assert r.status_code == status.HTTP_201_CREATED, r.data
        code = r.data["code"]
        for name in GUESTS:
            joined = _client(name + tag).post(
                reverse("core:lobby-join", kwargs={"code": code})
            )
            assert joined.status_code == status.HTTP_200_OK, joined.data
    members = LobbyMember.objects.filter(lobby__code=code).order_by("id")
    return code, [m.token for m in members]


def _fresh_database():
    LobbyMember.objects.all().delete()
    Lobby.objects.all().delete()
    User.objects.all().delete()


@override_settings(DEBUG=True)
def test_two_tables_made_from_one_seed_in_fresh_databases_are_identical(db):
    first = _table(SEED)
    _fresh_database()
    second = _table(SEED)
    assert first == second
    assert first[0] == next(seeded_codes(SEED))
    assert len(set(first[1])) == 4


@override_settings(DEBUG=True)
def test_a_second_table_from_the_same_seed_takes_the_next_code_of_its_sequence(db):
    codes = seeded_codes(SEED)
    expected = [next(codes), next(codes)]
    assert [_table(SEED)[0], _table(SEED, "2")[0]] == expected


@override_settings(DEBUG=True)
def test_two_seeds_make_two_tables(db):
    assert _table(SEED)[0] != _table(SEED + 1, "2")[0]


@override_settings(DEBUG=True)
def test_a_table_made_without_a_seed_is_made_by_chance(db):
    assert _table(None)[0] != next(seeded_codes(SEED))


def test_a_real_server_never_reads_the_seed(db):
    """DEBUG off (production): `debug` is ignored and the code is drawn by chance."""
    codes = {_table(SEED)[0], _table(SEED, "2")[0]}
    assert next(seeded_codes(SEED)) not in codes
    assert len(codes) == 2


@override_settings(DEBUG=True)
@pytest.mark.parametrize("seed", ["not-a-number", None, [1], True])
def test_a_malformed_seed_is_refused_and_makes_nothing(db, seed):
    client = _client("Ada")
    r = client.post(
        reverse("core:lobby-list"),
        {"game_type": "onuw", "debug": {"seed": seed}},
        format="json",
    )
    assert r.status_code == status.HTTP_400_BAD_REQUEST
    assert not Lobby.objects.exists()
