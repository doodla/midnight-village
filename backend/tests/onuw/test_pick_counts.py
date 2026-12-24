"""
A card tapped but not confirmed counts when the stage ends.

``{"action_type": "pick", "picks", "chosen", "stage", "asked"}`` on the night action
address stores what the phone has tapped, unread. The close reads it as the choose it
would have been (``night_picks.count_at_close``). Until then nobody can tell: no event,
no count, no earlier close, no word of it in another phone's answers or in the logs.

All through the real API, seat order unlike user-id order (``Night``), seeded.
"""

from __future__ import annotations

import logging
import re
from collections.abc import Callable
from datetime import timedelta
from typing import Any

from django.db import connection, transaction
from django.test.utils import CaptureQueriesContext
from django.urls import reverse
from django.utils import timezone

import pytest

from apps.onuw import beat
from apps.onuw.models import Phase, PlayerRole
from tests.onuw.picking import (
    CENTER,
    TABLE,
    center,
    close,
    code,
    pick,
    pick_body,
    with_doppelganger,
)
from tests.onuw.stages import staged
from tests.onuw.test_asked import stale
from tests.onuw.test_night_windows import Night
from tests.onuw.test_resend import pid, player, send, to_vote

pytestmark = pytest.mark.integration

ACTION = "onuw:night-action"
TIMES = ("deadline", "stage_started_at", "server_time", "server_now")


def shown(night: Night, who: str) -> Any:
    return night.me(who)["action_prompt"]["picks"]


def view(night: Night, who: str) -> dict[str, Any]:
    """``who``'s own ``/me/`` without the times."""
    return {k: v for k, v in night.me(who).items() if k not in TIMES}


def everything(night: Night) -> dict[str, Any]:
    """The whole table after a close: the cards, the log, the stored nights and every
    phone's own view."""
    game = night.refresh()
    return {
        "stage": (game.phase, game.current_wave),
        "center": game.center_cards,
        "log": game.night_actions_log,
        "rows": {n: night.role_of(n).night_action_data for n in night.users},
        "cards": {n: night.role_of(n).current_role for n in night.users},
        "me": {n: view(night, n) for n in night.users},
    }


def undone(night: Night, *steps: Callable[[], Any]) -> Any:
    """What the last step returns, with everything they did to the database taken
    back."""
    with transaction.atomic():
        told = [step() for step in steps][-1]
        transaction.set_rollback(True)
    night.refresh()
    return told


def beside_an_older_server(night: Night, who: str, window: int, cards: list) -> None:
    """``who`` picks, then confirms ``cards`` at the build before this one, which
    leaves the pick in the row."""
    left = night.role_of(who).night_action_data[f"pick_{window}"]
    night.choose(who, cards)
    pr = night.role_of(who)
    pr.night_action_data = {**pr.night_action_data, f"pick_{window}": left}
    pr.save(update_fields=["night_action_data"])


def steps_of(captured: CaptureQueriesContext) -> tuple[str, ...]:
    """The database steps in order, without a savepoint's name (new each time) and
    without the values written (the player's own row)."""
    return tuple(re.split(r'"s\d| SET ', q["sql"])[0][:60] for q in captured)


class TestTheAnswer:
    def test_a_pick_is_stored_and_echoed(self, open_night) -> None:
        night = open_night()
        picks = [player(night, "robber")]

        answer = pick(night, "seer", picks)

        assert answer.status_code == 200
        assert answer.data == {"status": "picked", "picks": picks}
        assert shown(night, "seer") == picks

    def test_a_newer_pick_replaces_it_and_an_older_one_is_stale(
        self, open_night
    ) -> None:
        night = open_night()
        pick(night, "seer", [player(night, "robber")], 2000)
        assert pick(night, "seer", [center(0), center(1)], 3000).status_code == 200

        late = pick(night, "seer", [player(night, "wolf")], 1000)

        assert (late.status_code, late.data) == (409, stale(3000))
        assert shown(night, "seer") == [center(0), center(1)]

    def test_the_same_tap_sent_again_is_answered_alike(self, open_night) -> None:
        night = open_night()
        body = pick_body(night, "robber", [player(night, "wolf")])
        first = send(night, "robber", ACTION, body)
        stored = night.role_of("robber").night_action_data

        again = send(night, "robber", ACTION, body)

        assert (again.status_code, again.data) == (first.status_code, first.data)
        assert night.role_of("robber").night_action_data == stored

    def test_no_cards_take_the_tap_back_and_an_older_tap_stays_stale(
        self, open_night
    ) -> None:
        night = open_night()
        pick(night, "robber", [player(night, "wolf")], 2000)

        back = pick(night, "robber", [], 3000)

        assert back.data == {"status": "picked", "picks": []}
        assert shown(night, "robber") == []
        assert pick(night, "robber", [player(night, "wolf")], 2500).data == stale(3000)
        close(night, "host")
        assert night.role_of("robber").current_role == "Robber"

    def test_a_phone_whose_clock_jumped_back_goes_on_from_newest(
        self, open_night
    ) -> None:
        night = open_night()
        pick(night, "robber", [player(night, "wolf")], 9_000_000)

        refused = pick(night, "robber", [player(night, "seer")], 5)
        assert code(refused) == (409, "stale_request")
        again = refused.data["newest"] + 1

        assert pick(night, "robber", [player(night, "seer")], again).status_code == 200
        close(night, "host")
        assert night.role_of("robber").current_role == "Seer"

    def test_after_the_confirm_a_pick_is_already_chosen(self, open_night) -> None:
        night = open_night()
        late = pick_body(night, "seer", [player(night, "wolf")], 9000)
        night.choose("seer", [player(night, "robber")])

        for body in (late, pick_body(night, "seer", [player(night, "wolf")], 9001)):
            assert code(send(night, "seer", ACTION, body)) == (409, "already_chosen")
        assert shown(night, "seer") == []

    def test_a_pick_for_a_stage_that_is_over_is_refused(self, open_night) -> None:
        night = open_night()
        late = pick_body(night, "seer", [player(night, "robber")])
        close(night, "host")

        assert code(send(night, "seer", ACTION, late)) == (409, "wrong_stage")
        assert night.role_of("seer").asked == {}

    @pytest.mark.parametrize("who", ["seer", "sleeper"])
    def test_a_malformed_pick_is_refused_as_a_choose_is(self, open_night, who) -> None:
        night = open_night()
        bad: list[Any] = [
            "x",
            None,
            [{"player_id": "x"}],
            [{"player_id": 0}],
            [center(3)],
            [center(0), center(0)],
            [center(0), center(1), {"self": True}],
            [{"self": 1}],
        ]
        for picks in bad:
            body = pick_body(night, who, picks)
            answer = send(night, who, ACTION, body)
            as_choose = send(night, who, ACTION, {**body, "action_type": "choose"})
            assert code(answer) == (400, "bad_request")
            assert answer.content == as_choose.content
        for chosen in (-1, True, "0", None, 1):
            assert code(pick(night, who, [], chosen=chosen)) == (400, "bad_request")
        for asked in (-1, True, "5", None, 2**53):
            assert code(pick(night, who, [], asked)) == (400, "bad_request")
        url = reverse(ACTION, kwargs={"game_id": str(night.game.id)})
        night.client.force_authenticate(user=night.users[who])
        for missing in ("picks", "chosen", "asked", "stage"):
            body = pick_body(night, who, [])
            del body[missing]
            assert night.client.post(url, body, format="json").status_code == 400
        assert night.role_of(who).asked == {}

    def test_a_stranger_is_refused(self, open_night, django_user_model) -> None:
        night = open_night()
        body = pick_body(night, "seer", [])
        night.users["stranger"] = django_user_model.objects.create(username="stranger")
        assert send(night, "stranger", ACTION, body).status_code == 403


COUNTED = {
    "a Seer's player": ("seer", lambda n: [player(n, "robber")]),
    "a Seer's two centre cards": ("seer", lambda _: [center(2), center(0)]),
    "a Robber's swap": ("robber", lambda n: [player(n, "wolf")]),
    "a Troublemaker's swap": (
        "trouble",
        lambda n: [player(n, "wolf"), player(n, "seer")],
    ),
    # 42's own draw for an idle Drunk may be any card: every card is tapped below.
    "a Drunk's first card": ("drunk", lambda _: [center(0)]),
    "a Drunk's second card": ("drunk", lambda _: [center(1)]),
    "a lone Werewolf's look": ("wolf", lambda _: [center(2)]),
}
INCOMPLETE = {
    "one centre card for a Seer": ("seer", lambda _: [center(0)]),
    "one player for a Troublemaker": ("trouble", lambda n: [player(n, "wolf")]),
    "a centre card for a Robber": ("robber", lambda _: [center(0)]),
    "a player for a Drunk": ("drunk", lambda n: [player(n, "wolf")]),
    "the own card for a Drunk": ("drunk", lambda _: [{"self": True}]),
    "a card for a sleeper": ("sleeper", lambda n: [player(n, "wolf")]),
}


@pytest.mark.parametrize("how", ["host", "timer"])
class TestItCountsAtTheClose:
    @pytest.mark.parametrize("move", COUNTED)
    def test_the_table_is_as_if_the_player_had_confirmed(
        self, open_night, how, move
    ) -> None:
        who, picks = COUNTED[move]
        night = open_night()
        cards = picks(night)
        as_confirmed = undone(
            night,
            lambda: night.choose(who, cards),
            lambda: close(night, how),
            lambda: everything(night),
        )
        timed_out = undone(night, lambda: close(night, how), lambda: everything(night))

        assert pick(night, who, cards).status_code == 200
        close(night, how)

        assert everything(night) == as_confirmed
        assert as_confirmed["log"] != timed_out["log"]

    def test_a_robber_who_only_tapped_is_told_at_the_close_and_not_before(
        self, open_night, how
    ) -> None:
        night = open_night()
        pick(night, "robber", [player(night, "wolf")])
        assert night.me("robber")["night_results"] == []

        close(night, how)

        (told,) = night.me("robber")["night_results"]
        assert told["action_type"] == "swap_with_player"
        assert told["revealed_info"]["new_role"] == "Werewolf"
        assert "nothing_chosen" not in told["revealed_info"]

    @pytest.mark.parametrize("kind", INCOMPLETE)
    def test_an_incomplete_pick_is_todays_timeout(self, open_night, how, kind) -> None:
        who, picks = INCOMPLETE[kind]
        night = open_night()
        timed_out = undone(night, lambda: close(night, how), lambda: everything(night))

        assert pick(night, who, picks(night)).status_code == 200
        close(night, how)

        assert everything(night) == timed_out

    @pytest.mark.parametrize(
        "stored",
        [
            "x",
            {"chosen": 0},
            {"chosen": 0, "picks": "x"},
            {"chosen": 0, "picks": [{"player_id": 0}]},
            {"chosen": 0, "picks": [{"center_index": 9}]},
        ],
    )
    def test_a_pick_that_makes_no_sense_any_more_is_todays_timeout(
        self, open_night, how, stored
    ) -> None:
        night = open_night()
        timed_out = undone(night, lambda: close(night, how), lambda: everything(night))
        PlayerRole.objects.filter(game=night.game, user=night.users["drunk"]).update(
            night_action_data={"pick_2": stored}
        )

        close(night, how)

        assert everything(night) == timed_out

    def test_a_pick_of_somebody_who_went_away_counts(self, open_night, how) -> None:
        night = open_night()
        pick(night, "robber", [player(night, "wolf")])
        PlayerRole.objects.filter(game=night.game, user=night.users["robber"]).update(
            disconnected_at=timezone.now() - timedelta(hours=1)
        )

        close(night, how)

        assert night.role_of("robber").current_role == "Werewolf"


def test_the_last_confirm_closes_over_the_pick_of_somebody_who_went_away(
    open_night,
) -> None:
    night = open_night()
    pick(night, "robber", [player(night, "wolf")])
    PlayerRole.objects.filter(game=night.game, user=night.users["robber"]).update(
        disconnected_at=timezone.now() - timedelta(hours=1)
    )

    for name in ("wolf", "seer", "trouble", "drunk"):
        assert night.refresh().phase == Phase.NIGHT
        night.choose(name, [])

    assert night.refresh().phase == Phase.DISCUSSION
    swaps = [e for e in night.game.night_actions_log if e["role_acting_as"] == "Robber"]
    assert [e["action_type"] for e in swaps] == ["swap_with_player"]


class TestAConfirm:
    def test_it_replaces_the_pick_whatever_the_picks_asked(self, open_night) -> None:
        night = open_night()
        pick(night, "robber", [player(night, "wolf")], 2**53 - 1)

        assert night.choose("robber", [player(night, "seer")]).status_code == 200

        assert "pick_2" not in night.role_of("robber").night_action_data
        close(night, "host")
        assert night.role_of("robber").current_role == "Seer"

    def test_a_confirm_of_nothing_stands_over_a_pick(self, open_night) -> None:
        night = open_night()
        pick(night, "robber", [player(night, "wolf")])
        night.choose("robber", [])
        close(night, "host")
        assert night.role_of("robber").current_role == "Robber"

    def test_a_pick_left_beside_a_confirm_by_the_older_server_is_not_read(
        self, open_night
    ) -> None:
        night = open_night()
        pick(night, "robber", [player(night, "wolf")])
        beside_an_older_server(night, "robber", 2, [player(night, "seer")])

        assert shown(night, "robber") == []
        close(night, "host")

        assert night.role_of("robber").current_role == "Seer"
        assert "pick_2" not in night.role_of("robber").night_action_data


class TestTheDoppelgangersWindow:
    @pytest.mark.parametrize("copied", ["Drunk", "Robber", "Minion", "Villager"])
    def test_a_tapped_look_is_copied_and_her_follow_up_is_the_default(
        self, open_night, copied
    ) -> None:
        night = open_night(with_doppelganger(copied))
        look = [player(night, "card")]
        as_confirmed = undone(
            night,
            lambda: night.choose("dop", look),
            lambda: close(night, "timer"),
            lambda: everything(night),
        )

        assert pick(night, "dop", look).status_code == 200
        close(night, "timer")

        assert everything(night) == as_confirmed
        assert night.role_of("dop").night_action_data["copied_role"] == copied
        assert "made_by_server" not in night.game.night_actions_log[0]

    def test_a_tapped_follow_up_counts(self, open_night) -> None:
        night = open_night(with_doppelganger("Robber"))
        night.choose("dop", [player(night, "card")])
        as_confirmed = undone(
            night,
            lambda: night.choose("dop", [player(night, "wolf")]),
            lambda: close(night, "timer"),
            lambda: everything(night),
        )

        assert pick(night, "dop", [player(night, "wolf")]).status_code == 200
        close(night, "timer")

        assert everything(night) == as_confirmed
        assert night.role_of("dop").current_role == "Werewolf"

    def test_the_look_and_the_follow_up_are_lanes_of_their_own(
        self, open_night
    ) -> None:
        night = open_night(with_doppelganger("Robber"))
        late = pick_body(night, "dop", [player(night, "sleeper")], 9001)
        pick(night, "dop", [player(night, "other")], 9000)
        night.choose("dop", [player(night, "card")])

        assert shown(night, "dop") == []
        assert pick(night, "dop", [player(night, "wolf")], 10).status_code == 200
        assert code(send(night, "dop", ACTION, late)) == (409, "already_chosen")
        assert shown(night, "dop") == [player(night, "wolf")]

    def test_a_look_left_by_the_older_server_is_never_her_follow_up(
        self, open_night
    ) -> None:
        night = open_night(with_doppelganger("Robber"))
        pick(night, "dop", [player(night, "wolf")])
        beside_an_older_server(night, "dop", 1, [player(night, "card")])

        close(night, "timer")

        assert night.role_of("dop").current_role == "Doppelganger"

    def test_a_pick_of_window_one_is_not_read_in_window_two(self, open_night) -> None:
        night = open_night({**with_doppelganger("Villager"), "robber": "Robber"})
        assert pick(night, "robber", [player(night, "wolf")]).status_code == 200

        close(night, "timer")
        assert shown(night, "robber") == []
        close(night, "timer")

        assert night.role_of("robber").current_role == "Robber"

    def test_the_window_keeps_its_length(self, open_night) -> None:
        night = open_night(with_doppelganger("Robber"))
        deadline, timers = night.refresh().phase_deadline, len(night.scheduled)

        pick(night, "dop", [player(night, "card")])
        night.choose("dop", [player(night, "card")])
        pick(night, "dop", [player(night, "wolf")])

        assert night.refresh().phase_deadline == deadline
        assert (night.game.current_wave, len(night.scheduled)) == (1, timers)


class TestNobodyCanTell:
    def test_everyone_but_the_tapper_is_told_the_same(self, open_night) -> None:
        night = open_night()

        def told() -> dict[str, Any]:
            game = night.refresh()
            return {
                "views": {n: view(night, n) for n in TABLE if n != "seer"},
                "game": {k: v for k, v in vars(game).items() if k[0] != "_"},
                "beat": beat.token(game.id),
            }

        before = told()
        body = pick_body(night, "seer", [player(night, "wolf")])
        # Counted across the request alone: a read of /me/ arms timers of its own.
        sent = (len(night.recorder.events), len(night.scheduled))

        assert send(night, "seer", ACTION, body).status_code == 200

        assert (len(night.recorder.events), len(night.scheduled)) == sent
        assert told() == before

    def test_the_prompt_has_the_key_on_every_phone(self, open_night) -> None:
        night = open_night()
        pick(night, "seer", [player(night, "wolf")])
        for name in TABLE:
            expected = [player(night, "wolf")] if name == "seer" else []
            assert shown(night, name) == expected

    def test_the_tapper_is_not_done_and_not_alive_by_it(self, open_night) -> None:
        night = open_night()
        away = timezone.now() - timedelta(seconds=1)
        PlayerRole.objects.filter(game=night.game, user=night.users["seer"]).update(
            disconnected_at=away
        )

        pick(night, "seer", [player(night, "wolf")])

        pr = night.role_of("seer")
        assert (pr.has_acted, pr.disconnected_at) == (False, away)
        assert night.turn_open("seer")
        assert night.chosen("seer") == 0

    def test_the_window_waits_for_somebody_who_has_only_tapped(
        self, open_night
    ) -> None:
        night = open_night()
        pick(night, "robber", [player(night, "wolf")])
        for name in ("wolf", "seer", "trouble", "drunk"):
            night.choose(name, [])
        assert night.refresh().phase == Phase.NIGHT

        pick(night, "robber", [player(night, "seer")], 2000)
        assert night.refresh().phase == Phase.NIGHT

        night.choose("robber", [])
        assert night.refresh().phase == Phase.DISCUSSION

    def test_no_log_line_tells_of_it(self, open_night, caplog) -> None:
        night = open_night()
        body = pick_body(night, "seer", [player(night, "wolf")])
        with caplog.at_level(logging.DEBUG, logger="apps"):
            send(night, "seer", ACTION, body)
            send(night, "seer", ACTION, {**body, "asked": 5})
            ours = [r for r in caplog.records if r.name.startswith("apps")]
            assert [r.getMessage() for r in ours] == []
            close(night, "host")
        assert not [r for r in caplog.records if "pick" in r.getMessage().lower()]

    def test_the_request_is_the_same_work_for_every_card(self, open_night) -> None:
        night = open_night()
        seen = set()
        for name in TABLE:
            target = "wolf" if name != "wolf" else "seer"
            body = pick_body(night, name, [player(night, target)])
            with CaptureQueriesContext(connection) as captured:
                assert send(night, name, ACTION, body).status_code == 200
            seen.add(steps_of(captured))
        assert len(seen) == 1

    @pytest.mark.parametrize("window", [1, 2])
    def test_the_close_is_the_same_work_whether_or_not_anybody_tapped(
        self, open_night, window
    ) -> None:
        night = open_night(with_doppelganger("Robber") if window == 1 else TABLE)

        def steps() -> tuple[str, ...]:
            with CaptureQueriesContext(connection) as captured:
                close(night, "host")
            return steps_of(captured)

        untouched = undone(night, steps)
        for name in night.users:
            pick(night, name, [{"self": True}])

        assert steps() == untouched

    def test_a_pick_costs_no_more_than_a_votes_pick(self, open_night) -> None:
        night = open_night()
        body = pick_body(night, "seer", [player(night, "wolf")])
        with CaptureQueriesContext(connection) as at_night:
            assert send(night, "seer", ACTION, body).status_code == 200
        to_vote(night)
        target = {"target_player_id": pid(night, "wolf"), "lock": False, "asked": 9000}
        vote = staged(night, target)
        with CaptureQueriesContext(connection) as at_the_vote:
            assert send(night, "seer", "onuw:vote", vote).status_code == 200
        assert len(at_night) <= len(at_the_vote)


def test_a_drunk_can_be_given_every_card_he_taps(open_night) -> None:
    """Not the server's draw by luck: each centre card in turn."""
    night = open_night()
    for index, card in enumerate(CENTER):
        held = undone(
            night,
            lambda index=index: pick(night, "drunk", [center(index)]),
            lambda: close(night, "host"),
            lambda: night.role_of("drunk").current_role,
        )
        assert held == card
