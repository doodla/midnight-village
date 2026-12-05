"""
A Doppelganger always copies.

The card game's Doppelganger MUST look at another player's card and become it
(``docs/specs/onuw/roles.md``, the Doppelganger). So whenever window 1 closes and
she has not looked (her time ran out, the host closed it, her phone was gone past
the grace period), and whenever her look's choose holds no other player (the app's
"Skip", her own card, a centre card, nothing), the server looks for her at another
player picked from the game seed, logged ``made_by_server``, exactly as it swaps
for a Drunk. She is shown whom she copied (with ``nothing_chosen``); any follow-up
she then owes follows that role's own out-of-time rule. Nobody else learns anything.
"""

import json
import logging
import re
from typing import Any

from django.db import connection
from django.urls import reverse

import pytest
from rest_framework import status

from apps.core.models import User
from apps.onuw import night_results, night_window
from apps.onuw.models import Phase, PlayerRole
from tests.onuw.stages import staged
from tests.onuw.test_night_windows import Night
from tests.onuw.test_presence import drop

pytestmark = pytest.mark.integration

SEED = 42  # what Night gives every game
CENTER = ["Villager", "Tanner", "Hunter"]
TABLE = {
    "d": "Doppelganger",
    "seer": "Seer",
    "wolf": "Werewolf",
    "minion": "Minion",
    "drunk": "Drunk",
    "villager": "Villager",
}


def uid(night: Night, name: str) -> int:
    return night.users[name].id


def seeded_target(night: Night, seed: int = SEED, her: str = "d") -> int:
    """The player the server looks at for her: a seat drawn from the seed and her
    seat (``night.users`` is in seat order)."""
    seated = list(night.users)
    seat = night_window.doppelganger_timeout_seat(seed, seated.index(her), len(seated))
    return uid(night, seated[seat])


def ids_from(first: int) -> None:
    """The next players made get ids from ``first`` on."""
    with connection.cursor() as cursor:
        cursor.execute(
            "SELECT setval(pg_get_serial_sequence(%s, 'id'), %s, false)",
            [User._meta.db_table, first],
        )


def name_of(night: Night, user_id: int) -> str:
    return next(n for n, u in night.users.items() if u.id == user_id)


def deal_target(night: Night, role: str, her: str = "d") -> str:
    """Swap dealt cards so the player the server would pick for her holds ``role``;
    returns that player's name."""
    target = name_of(night, seeded_target(night, her=her))
    holder = next(n for n in night.users if night.role_of(n).original_role == role)
    if holder != target:
        old = night.role_of(target).original_role
        for name, card in ((target, role), (holder, old)):
            PlayerRole.objects.filter(game=night.game, user=night.users[name]).update(
                original_role=card, current_role=card
            )
    return target


def holder(night: Night, role: str) -> str:
    """Who was dealt ``role`` (after ``deal_target``), other than her."""
    return next(
        n for n in night.users if n != "d" and night.role_of(n).original_role == role
    )


def her_log(night: Night, her: str = "d") -> list[dict[str, Any]]:
    night.refresh()
    return [
        e for e in night.game.night_actions_log if e["player_id"] == uid(night, her)
    ]


@pytest.fixture
def table(make_night):
    def factory(**settings: Any) -> Night:
        merged = {
            "night_wave_seconds": 60,
            "night_doppelganger_window_seconds": 15,
            **settings,
        }
        return make_night(TABLE, CENTER, **merged)

    return factory


class TestTheSeededPick:
    def test_the_same_seed_and_seat_always_give_the_same_seat(self) -> None:
        picks = {night_window.doppelganger_timeout_seat(7, 3, 6) for _ in range(20)}
        assert len(picks) == 1

    def test_it_is_always_another_seat_and_reaches_every_one(self) -> None:
        picks = {
            night_window.doppelganger_timeout_seat(seed, 2, 6) for seed in range(80)
        }
        assert picks == {0, 1, 3, 4, 5}

    def test_the_same_seats_copy_the_same_seat_whatever_the_player_ids(
        self, make_night
    ) -> None:
        def copied_seat(first: int, tag: str) -> int:
            ids_from(first)
            night = make_night(
                {f"{n}{tag}": role for n, role in TABLE.items()},
                CENTER,
                night_wave_seconds=60,
            )
            night.start()
            night.host_close_window()
            target = her_log(night, her=f"d{tag}")[0]["targets"]["player_id"]
            seat = night.role_of(name_of(night, target)).seat
            assert seat is not None
            return seat

        seats = [
            copied_seat(first, tag)
            for first, tag in ((1000, "A"), (2097, "B"), (5201, "C"), (7003, "D"))
        ]
        assert seats == [seats[0]] * 4


class TestHerTimeRunsOut:
    def test_window_one_ending_gives_her_a_look_at_the_seeded_player(
        self, table
    ) -> None:
        night = table()
        night.start()
        target = seeded_target(night)

        night.fire_timer(1)

        assert night.refresh().current_wave == 2
        look = her_log(night)[0]
        assert look["role_acting_as"] == "Doppelganger"
        assert look["action_type"] == "peek_player"
        assert look["targets"] == {"player_id": target}
        assert look["made_by_server"] is True
        copied = night.role_of(name_of(night, target)).original_role
        assert night.role_of("d").night_action_data["copied_role"] == copied

    def test_the_pick_is_written_to_the_server_log_too(self, table, caplog) -> None:
        night = table()
        night.start()
        target = seeded_target(night)

        with caplog.at_level(logging.INFO, logger="apps.onuw.night_window"):
            night.fire_timer(1)

        said = f"the Doppelganger {uid(night, 'd')} at player {target} "
        assert [r for r in caplog.records if said in r.getMessage()]

    def test_she_is_shown_whom_she_copied_and_that_the_server_chose(
        self, table
    ) -> None:
        night = table()
        night.start()
        target = name_of(night, seeded_target(night))

        night.host_close_window()

        role = night.role_of(target).original_role
        assert night.results("d")[0] == {
            "wave": 1,
            "action_type": "peek_player",
            "revealed_info": {
                "target_name": night.display_name(target),
                "role": role,
                "copied_role": role,
                "nothing_chosen": True,
            },
        }

    def test_a_phone_gone_past_the_grace_period_is_given_the_same_look(
        self, make_night
    ) -> None:
        night = make_night(TABLE, CENTER, night_wave_seconds=60)
        drop(night, "d", seconds_ago=600)
        target = seeded_target(night)

        night.start()  # window 1 has nobody left to wait for

        assert night.refresh().current_wave == 2
        assert her_log(night)[0]["targets"] == {"player_id": target}
        assert her_log(night)[0]["made_by_server"] is True

    @pytest.mark.parametrize("seed", [3, 8, 21])
    def test_the_pick_comes_from_the_games_own_seed(self, make_night, seed) -> None:
        night = make_night(TABLE, CENTER, seed=seed, night_wave_seconds=60)
        night.start()

        night.host_close_window()

        target = her_log(night)[0]["targets"]["player_id"]
        assert target == seeded_target(night, seed)

    def test_the_end_board_shows_whom_she_copied(self, table) -> None:
        night = table()
        night.start()
        target = seeded_target(night)
        night.fire_timer(1)
        night.fire_timer(2)
        assert night.refresh().phase == Phase.DISCUSSION

        rows = list(night.game.player_roles.order_by("seat"))
        timeline = night_results.night_timeline_for(night.game, rows)
        assert timeline is not None
        copy = next(s for s in timeline["steps"] if s["action"] == "copy")
        assert copy["actors"] == [uid(night, "d")]
        assert copy["made_by_server"] is True
        assert copy["looked_at"][0]["player_id"] == target
        assert (
            copy["copied_role"] == night.role_of(name_of(night, target)).original_role
        )


class TestTheFollowUpSheThenOwes:
    def test_a_copied_drunk_is_swapped_by_the_server_too(self, table) -> None:
        night = table()
        deal_target(night, "Drunk")
        night.start()
        index = night_window.drunk_timeout_center_index(SEED, uid(night, "d"), 3)

        night.fire_timer(1)

        look, swap = her_log(night)
        assert look["made_by_server"] is True
        assert swap["role_acting_as"] == "Drunk"
        assert swap["targets"] == {"center_index": index}
        assert swap["made_by_server"] is True
        assert night.role_of("d").current_role == CENTER[index]

    def test_a_copied_minion_still_sees_the_werewolves(self, table) -> None:
        night = table()
        deal_target(night, "Minion")
        night.start()

        night.fire_timer(1)

        look, team = her_log(night)
        assert look["made_by_server"] is True
        assert team["role_acting_as"] == "Minion"
        assert team["action_type"] == "see_team"
        assert team["result"]["werewolves"] == [uid(night, holder(night, "Werewolf"))]

    def test_a_copied_seer_who_never_chose_looks_at_nothing(self, table) -> None:
        night = table()
        deal_target(night, "Seer")
        night.start()

        night.fire_timer(1)

        assert [e["action_type"] for e in her_log(night)] == ["peek_player", "skip"]

    def test_a_copied_werewolf_wakes_with_the_werewolves(self, table) -> None:
        night = table()
        deal_target(night, "Werewolf")
        night.start()
        night.fire_timer(1)

        assert night.prompt("d")["role_acting_as"] == "Werewolf"
        night.fire_timer(2)

        team = night.results("d")[-1]
        assert team["wave"] == 2
        wolf = night.display_name(holder(night, "Werewolf"))
        assert team["revealed_info"]["teammate_names"] == [wolf]


class TestALookThatHoldsNoOtherPlayer:
    @pytest.mark.parametrize(
        "picks",
        [[], [{"self": True}], [{"center_index": 1}]],
        ids=["nothing", "her-own-card", "a-centre-card"],
    )
    def test_the_server_looks_for_her_at_once(self, table, picks) -> None:
        night = table()
        night.start()
        target = seeded_target(night)

        response = night.choose("d", picks)

        assert response.status_code == status.HTTP_200_OK
        assert night.refresh().current_wave == 1
        (look,) = response.data["night_results"]
        assert look["revealed_info"]["nothing_chosen"] is True
        assert look["revealed_info"]["target_name"] == night.display_name(
            name_of(night, target)
        )
        assert her_log(night)[0]["made_by_server"] is True

    def test_she_then_chooses_her_follow_up_herself(self, table) -> None:
        night = table()
        deal_target(night, "Seer")
        night.start()

        night.choose("d", [{"self": True}])
        prompt = night.prompt("d")
        assert prompt["role_acting_as"] == "Seer"
        assert prompt["chooses_left"] == 1

        night.choose("d", [{"player_id": uid(night, holder(night, "Werewolf"))}])
        night.fire_timer(1)

        assert night.results("d")[1]["revealed_info"]["role"] == "Werewolf"

    def test_with_window_one_not_fixed_a_copied_seer_holds_it_for_her_follow_up(
        self, make_night
    ) -> None:
        # Window 1 closes when she is done (no fixed length): as after a chosen
        # look at a Seer, she now owes the Seer's look, and the window waits for it.
        night = make_night(TABLE, CENTER, night_wave_seconds=60)
        deal_target(night, "Seer")
        night.start()

        night.choose("d", [])

        assert night.refresh().current_wave == 1
        assert night.prompt("d")["role_acting_as"] == "Seer"
        night.choose("d", [{"player_id": uid(night, holder(night, "Werewolf"))}])
        assert night.refresh().current_wave == 2


class TestNoCopyIsLost:
    def test_a_look_sent_after_window_one_closed_is_refused_and_she_has_copied(
        self, table
    ) -> None:
        night = table()
        night.start()
        stale = staged(
            night,
            {"action_type": "choose", "picks": [{"player_id": uid(night, "wolf")}]},
        )
        night.fire_timer(1)

        night.client.force_authenticate(user=night.users["d"])
        with night.committed():
            response = night.client.post(
                reverse("onuw:night-action", kwargs={"game_id": str(night.game.id)}),
                {**stale, "chosen": 0},
                format="json",
            )

        assert response.status_code == status.HTTP_409_CONFLICT
        assert "copied_role" in night.role_of("d").night_action_data


TIME = re.compile(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?(Z|[+-]\d\d:\d\d)?")


def as_seats(night: Night, said: Any) -> str:
    """``said`` as JSON with everything that names this run in place of the seats:
    player ids, names, tokens, socket groups, the game and the lobby (a run is made
    with its own accounts), and every time (the runs are not made at the same
    moment)."""
    text = TIME.sub("<time>", json.dumps(said, sort_keys=True, default=str))
    game_id = str(night.game.id)
    marks = {game_id: "<game>", night.game.id.hex[:12]: "<game>"}
    marks[night.game.lobby.code] = "<lobby>"
    marks[f"game_{game_id}"] = "<the table's group>"
    for seat, name in enumerate(night.users):
        user, row = night.users[name], night.role_of(name)
        marks[f"game_{game_id}_player_{user.id}"] = f"<the group of seat {seat}>"
        for mark in (user.display_name, user.username, row.token, str(user.id)):
            if mark:
                marks[mark] = f"<seat {seat}>"
    for mark in sorted(marks, key=len, reverse=True):
        text = re.sub(rf"(?<![\w-]){re.escape(mark)}(?![\w-])", marks[mark], text)
    return text


class TestNobodyElseLearnsIt:
    """Her copy reaches another phone only as the card game says it does (a
    Werewolf, Minion or Mason sees her as a teammate). Whether she chose it, sent a
    look that held nobody, or ran out of time, every other phone reads and hears
    the same, to the last byte, through the whole night and into the talk."""

    def play(self, make_night: Any, path: str, tag: str, first: int) -> str:
        ids_from(first)
        # No Drunk: the server's swap for a Drunk is seeded by player id.
        table = {
            f"{name}{tag}": "Robber" if role == "Drunk" else role
            for name, role in TABLE.items()
        }
        night = make_night(
            table,
            CENTER,
            night_wave_seconds=60,
            night_doppelganger_window_seconds=15,
        )
        her = f"d{tag}"
        others = [n for n in night.users if n != her]
        group = f"game_{night.game.id}_player_{uid(night, her)}"
        target = deal_target(night, "Werewolf", her=her)
        said: list[Any] = []
        heard = len(night.recorder.events)  # one recorder for every run

        def look() -> None:
            said.append([night.me(n) for n in others])

        night.start()
        if path == "she chose":
            night.choose(her, [{"player_id": uid(night, target)}])
        elif path == "her look held nobody":
            night.choose(her, [])
        look()
        night.fire_timer(1)
        assert night.refresh().current_wave == 2
        look()
        night.choose(f"seer{tag}", [{"player_id": uid(night, her)}])
        night.choose(f"drunk{tag}", [{"player_id": uid(night, her)}])
        if night.refresh().phase == Phase.NIGHT:
            night.fire_timer(2)
        assert night.refresh().phase == Phase.DISCUSSION
        look()
        said.append([(g, e) for g, e in night.recorder.events[heard:] if g != group])
        return as_seats(night, said)

    def test_the_others_read_and_hear_the_same_whoever_made_her_look(
        self, make_night
    ) -> None:
        chose = self.play(make_night, "she chose", "Q", 1000)
        nobody = self.play(make_night, "her look held nobody", "Z", 3000)
        ran_out = self.play(make_night, "her time ran out", "X", 6000)

        assert '"teammate_names": ["<seat 0>"]' in chose  # a teammate sees her
        assert nobody == chose
        assert ran_out == chose
