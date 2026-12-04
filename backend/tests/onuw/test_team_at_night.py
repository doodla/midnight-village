"""A role that wakes to see its team sees it when its turn opens, not at dawn (#341).

The owner: "In the night. Werewolf should see who the other one is as well." A
Werewolf in a pack, the Minion and a Mason are told their team the moment window 2
opens; a Doppelganger who copied one of them is told when that role wakes (window 2
for the Werewolf and the Mason, at once after her look for the Minion, whose turn is
hers alone in window 1). Who is on a team comes from the dealt cards and her copy,
which nothing in the window changes, so what the phone is told then is exactly what
"My night" shows at dawn. Every other phone's view is byte-for-byte what it was. The
Insomniac still waits for the close (that is her rule), a lone Werewolf still learns
at her choose.
"""

from __future__ import annotations

import json
import random
from typing import Any

from django.db import transaction

import pytest

from apps.core.wire import public_name
from apps.onuw import basics, own_view, turns
from apps.onuw.engine.choose import is_lone_werewolf, prompt_kind
from apps.onuw.models import Phase, PlayerRole
from tests.onuw.night_rules_reference import POOL
from tests.onuw.test_night_windows import Night

pytestmark = pytest.mark.integration

SEED = 20261204
GAMES = 40
OPEN = {"night_min_window_seconds": 30, "night_doppelganger_window_seconds": 30}
TABLE = {
    "wolf1": "Werewolf",
    "seer": "Seer",
    "wolf2": "Werewolf",
    "minion": "Minion",
    "mason1": "Mason",
    "insomniac": "Insomniac",
    "mason2": "Mason",
    "villager": "Villager",
}
CENTRE = ["Robber", "Troublemaker", "Drunk"]


def told(night: Night, name: str, window: int = 2) -> list[dict[str, Any]]:
    return [r for r in night.me(name)["night_results"] if r["wave"] == window]


def team(night: Night, *names: str) -> list[str]:
    return sorted(public_name(night.users[n]) for n in names)


def sees(night: Night, name: str, window: int = 2) -> list[str]:
    (entry,) = [r for r in told(night, name, window) if r["action_type"] == "see_team"]
    return sorted(entry["revealed_info"]["teammate_names"])


def test_every_team_is_told_the_moment_window_two_opens(make_night) -> None:
    night = make_night(TABLE, CENTRE, **OPEN)
    night.start()
    assert night.refresh().current_wave == 2

    assert sees(night, "wolf1") == team(night, "wolf2")
    assert sees(night, "wolf2") == team(night, "wolf1")
    assert sees(night, "minion") == team(night, "wolf1", "wolf2")
    assert sees(night, "mason1") == team(night, "mason2")
    assert sees(night, "mason2") == team(night, "mason1")
    for name in ("seer", "insomniac", "villager"):
        assert told(night, name) == [], name


def test_the_view_sent_when_the_window_opens_carries_it(make_night) -> None:
    night = make_night(TABLE, CENTRE, **OPEN)
    night.start()

    for name in TABLE:
        (view,) = night.events_to(name, "own.view")
        assert view["me"]["night_results"] == night.me(name)["night_results"], name
    for event in night.broadcasts():
        assert "Named" not in json.dumps(event)


def test_my_night_at_dawn_is_what_the_night_told(make_night) -> None:
    night = make_night(TABLE, CENTRE, **OPEN)
    night.start()
    at_night = {n: night.me(n)["night_results"] for n in TABLE}

    night.choose("seer", [{"center_index": 0}, {"center_index": 1}])
    night.host_close_window()

    assert night.refresh().phase == Phase.DISCUSSION
    for name in ("wolf1", "wolf2", "minion", "mason1", "mason2"):
        assert night.me(name)["night_results"] == at_night[name], name
    assert night.results("insomniac")[0]["revealed_info"] == {
        "current_role": "Insomniac"
    }


def test_the_team_is_listed_in_seat_order_at_night_and_at_dawn(make_night) -> None:
    night = make_night(TABLE, CENTRE, **OPEN)
    night.start()
    wolves = sorted(["wolf2", "wolf1"], key=lambda n: night.role_of(n).seat or 0)
    in_seats = [public_name(night.users[n]) for n in wolves]

    (at_night,) = told(night, "minion")
    night.host_close_window()
    (at_dawn,) = told(night, "minion")

    assert at_night["revealed_info"]["teammate_names"] == in_seats
    assert at_dawn["revealed_info"]["teammate_names"] == in_seats


def test_a_teammate_who_taps_anyway_keeps_what_it_was_told(make_night) -> None:
    night = make_night(TABLE, CENTRE, **OPEN)
    night.start()
    before = night.me("wolf1")["night_results"]

    reply = night.choose("wolf1", [{"center_index": 0}])
    night.choose("mason1", [{"player_id": night.users["seer"].id}])

    assert reply.status_code == 200
    assert reply.data["night_results"] == before
    assert night.me("wolf1")["night_results"] == before
    assert sees(night, "mason1") == team(night, "mason2")


def test_a_lone_mason_and_a_minion_without_werewolves_learn_it_at_once(
    make_night,
) -> None:
    night = make_night(
        {"mason": "Mason", "minion": "Minion", "seer": "Seer", "v": "Villager"},
        ["Mason", "Werewolf", "Werewolf"],
        **OPEN,
    )
    night.start()

    assert sees(night, "mason") == []
    assert sees(night, "minion") == []


def test_a_lone_werewolf_still_learns_at_her_choose(make_night) -> None:
    night = make_night(
        {"wolf": "Werewolf", "seer": "Seer", "v": "Villager"},
        ["Werewolf", "Robber", "Tanner"],
        **OPEN,
    )
    night.start()
    assert told(night, "wolf") == []

    reply = night.choose("wolf", [{"center_index": 1}])

    (entry,) = reply.data["night_results"]
    assert entry["revealed_info"]["center_card"] == {"index": 1, "role": "Robber"}


DOPPEL = {
    "dop": "Doppelganger",
    "wolf": "Werewolf",
    "minion": "Minion",
    "mason1": "Mason",
    "wolf2": "Werewolf",
    "mason2": "Mason",
    "seer": "Seer",
}


def test_nobody_is_told_a_team_in_window_one(make_night) -> None:
    night = make_night(DOPPEL, CENTRE, **OPEN)
    night.start()
    assert night.refresh().current_wave == 1

    for name in DOPPEL:
        assert told(night, name, 1) + told(night, name, 2) == [], name


def test_a_doppelganger_who_copies_a_werewolf_joins_the_pack_in_window_two(
    make_night,
) -> None:
    night = make_night(DOPPEL, CENTRE, **OPEN)
    night.start()
    night.choose("dop", [{"player_id": night.users["wolf"].id}])
    assert [r["action_type"] for r in night.me("dop")["night_results"]] == [
        "peek_player"
    ]
    assert told(night, "wolf") == []

    night.host_close_window()

    assert night.refresh().current_wave == 2
    assert sees(night, "dop") == team(night, "wolf", "wolf2")
    assert sees(night, "wolf") == team(night, "dop", "wolf2")
    assert sees(night, "minion") == team(night, "wolf", "dop", "wolf2")
    assert sees(night, "mason1") == team(night, "mason2")


def test_a_doppelganger_who_copies_the_minion_sees_the_werewolves_after_her_look(
    make_night,
) -> None:
    night = make_night(DOPPEL, CENTRE, **OPEN)
    night.start()

    reply = night.choose("dop", [{"player_id": night.users["minion"].id}])

    assert night.refresh().current_wave == 1
    look, minion = reply.data["night_results"]
    assert look["revealed_info"]["copied_role"] == "Minion"
    assert minion["action_type"] == "see_team"
    assert sorted(minion["revealed_info"]["teammate_names"]) == team(
        night, "wolf", "wolf2"
    )
    assert sees(night, "dop", 1) == team(night, "wolf", "wolf2")
    assert night.choose("dop", []).data["night_results"] == [look, minion]

    night.host_close_window()

    assert sees(night, "wolf") == team(night, "wolf2")
    assert sees(night, "minion") == team(night, "wolf", "wolf2")
    night.choose("seer", [])
    night.host_close_window()
    assert night.me("dop")["night_results"] == [look, minion]


def test_a_doppelganger_who_copies_a_mason_wakes_with_both_masons(make_night) -> None:
    night = make_night(DOPPEL, CENTRE, **OPEN)
    night.start()
    night.choose("dop", [{"player_id": night.users["mason1"].id}])
    night.host_close_window()

    assert sees(night, "dop") == team(night, "mason1", "mason2")
    assert sees(night, "mason1") == team(night, "dop", "mason2")
    assert sees(night, "mason2") == team(night, "dop", "mason1")
    assert sees(night, "wolf") == team(night, "wolf2")


def _has_no_choice(night: Night, pr: PlayerRole) -> bool:
    window = night.refresh().current_wave
    acting = turns.prompt_role(pr, window)
    lone = acting == "Werewolf" and is_lone_werewolf(
        basics.build_game_state(night.game), pr.user_id
    )
    return acting is not None and prompt_kind(acting, lone_werewolf=lone) == "none"


def _on_a_team(night: Night, pr: PlayerRole) -> bool:
    acting = turns.prompt_role(pr, night.refresh().current_wave)
    return acting in {"Werewolf", "Minion", "Mason"} and _has_no_choice(night, pr)


def _told_at_the_opening(night: Night, names: list[str]) -> None:
    key = turns.early_key(night.refresh().current_wave)
    holding = {m for m in names if key in night.role_of(m).night_action_data}
    assert holding == {m for m in names if _on_a_team(night, night.role_of(m))}


def _views(night: Night) -> dict[str, str]:
    game = night.refresh()
    rows = list(game.player_roles.select_related("user").order_by("seat"))
    return {
        name: json.dumps(
            own_view.me_body(game, next(r for r in rows if r.user == user), rows),
            sort_keys=True,
            default=str,
        )
        for name, user in night.users.items()
    }


def _views_before_341(night: Night) -> dict[str, str]:
    """Every view as the server gave it before #341: a phone with nothing to choose
    was told nothing in the open window."""
    key = turns.early_key(night.refresh().current_wave)
    with transaction.atomic():
        for pr in PlayerRole.objects.filter(game=night.game):
            if key in pr.night_action_data and _has_no_choice(night, pr):
                data = {k: v for k, v in pr.night_action_data.items() if k != key}
                PlayerRole.objects.filter(id=pr.id).update(night_action_data=data)
        views = _views(night)
        transaction.set_rollback(True)
    return views


def _random_picks(rng: random.Random, night: Night, name: str) -> list[dict]:
    others = [{"player_id": night.users[n].id} for n in night.users if n != name]
    board = [*others, *({"center_index": i} for i in range(3)), {"self": True}]
    return rng.sample(board, rng.randint(0, 2))


def _team_entries(night: Night, name: str, window: int) -> list[dict[str, Any]]:
    return [
        r
        for r in night.results(name)
        if r["wave"] == window and r["action_type"] == "see_team"
    ]


def _play(rng: random.Random, make_night: Any, game: int) -> set[str]:
    """One seeded game, every phone choosing at random. At each window's opening the
    rows told are exactly the team rows. At the opening and after each round of
    chooses: every phone told something without a choice to make
    was told its team, exactly what the close then writes, and every other phone's
    view is byte-for-byte the one the server gave before #341."""
    n = rng.randint(3, 8)
    deck = rng.sample(POOL, n + 3)
    names = [f"t{game}p{i}" for i in range(n)]
    night = make_night(dict(zip(names, deck[:n], strict=True)), deck[n:], **OPEN)
    night.start()
    seen: set[str] = set()
    while night.refresh().phase == Phase.NIGHT:
        window = night.game.current_wave
        _told_at_the_opening(night, names)
        early: dict[str, list[dict[str, Any]]] = {}
        for _ in range(3):
            if (
                night.refresh().phase != Phase.NIGHT
                or night.game.current_wave != window
            ):
                break
            now, before = _views(night), _views_before_341(night)
            for m in names:
                if now[m] == before[m]:
                    continue
                pr = night.role_of(m)
                assert _has_no_choice(night, pr), m
                early[m] = _team_entries(night, m, window)
                assert early[m], m
                seen.add(pr.original_role)
            for m in [m for m in names if night.turn_open(m)]:
                if night.refresh().current_wave == window:
                    night.choose(m, _random_picks(rng, night, m))
        if night.refresh().phase == Phase.NIGHT and night.game.current_wave == window:
            night.host_close_window()
        for m, entries in early.items():
            assert _team_entries(night, m, window) == entries, m
    return seen


def test_what_each_phone_is_told_at_the_opening_is_what_the_close_writes(
    make_night,
) -> None:
    rng = random.Random(SEED)  # noqa: S311 (seeded so a failure reproduces)
    seen: set[str] = set()
    for game in range(GAMES):
        seen |= _play(rng, make_night, game)
    assert {"Werewolf", "Minion", "Mason", "Doppelganger"} <= seen
