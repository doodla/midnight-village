"""
The early end of window 2 waits for whoever is still at "Who's with you?".

A phone says its question is open (``"asks": true`` with its look, or ``{"open": true}``
to the asks address) and then answered (``{"open": false}``). Every phone says so
whatever its card; the server waits only for a werewolf of a pack, a Mason, the Minion
and a Doppelganger who became one of them, and only before the clock's visible zero.
Nobody can tell: the same answer and the same work for every card, no event.

All through the real API, seat order unlike user-id order (``Night``), seeded.
"""

from __future__ import annotations

import json
from datetime import timedelta
from typing import Any

from django.db import connection
from django.test.utils import CaptureQueriesContext
from django.urls import reverse
from django.utils import timezone

import pytest
from rest_framework.test import APIClient

from apps.onuw.models import Game, Phase, PlayerRole
from tests.onuw.picking import close, code, with_doppelganger
from tests.onuw.stages import outside, staged
from tests.onuw.test_night_extra_time import clock_ran_out, window_timers
from tests.onuw.test_night_windows import Night
from tests.onuw.test_pick_counts import steps_of, undone, view
from tests.onuw.test_pick_races import phone, together
from tests.onuw.test_practice_players import LENGTHS, PracticeTable, _deck
from tests.onuw.test_presence import connect, drop, fire_grace
from tests.onuw.test_resend import choose_body, player, send, to_talk

pytestmark = pytest.mark.integration

ASKS = "onuw:asks"
READY = "onuw:ready"
WAVE, EXTRA = 30, 10
PACK = {"wolf": "Werewolf", "mate": "Werewolf", "seer": "Seer", "sleeper": "Villager"}
# Who is asked, at a table where only the Seer has a choice.
HOLDERS = {
    "a werewolf of a pack": ("wolf", PACK),
    "a Mason": ("a", {"a": "Mason", "b": "Mason", "seer": "Seer", "v": "Villager"}),
    "a Mason alone": ("a", {"a": "Mason", "seer": "Seer", "v": "Villager"}),
    "the Minion": ("m", {"m": "Minion", "seer": "Seer", "v": "Villager"}),
}
OTHERS = {
    "a Villager": ("v", {"v": "Villager", "seer": "Seer", "w": "Tanner"}),
    "an Insomniac": ("i", {"i": "Insomniac", "seer": "Seer", "v": "Villager"}),
    "a Seer": ("s", {"s": "Seer", "seer": "Robber", "v": "Villager"}),
}


def says(night: Night, who: str, is_open: Any) -> Any:
    return send(night, who, ASKS, {"open": is_open})


def looks(night: Night, who: str, **more: Any) -> Any:
    return send(night, who, READY, staged(night, {"ready": True, **more}))


def asked_night(
    make_night: Any, roles: dict[str, str], *, old: tuple[str, ...] = (), **settings
) -> Night:
    """Everyone looks at their card; every phone but the ``old`` ones says it asks."""
    merged = {
        "card_look_seconds": 20,
        "night_wave_seconds": WAVE,
        "night_extra_seconds": EXTRA,
        "night_doppelganger_window_seconds": 15,
        **settings,
    }
    night = make_night(roles, **merged)
    night.begin()
    for name in roles:
        more = {} if name in old else {"asks": True}
        assert looks(night, name, **more).status_code == 200
    assert night.refresh().current_wave in (1, 2)
    return night


def answered_but(night: Night, who: str) -> None:
    for name in night.users:
        if name != who:
            assert says(night, name, False).status_code == 200


def copied_night(make_night: Any, copied: str, **settings: Any) -> Night:
    """The Doppelganger copies ``copied``; window 2 is open, nobody has answered."""
    night = asked_night(make_night, with_doppelganger(copied), **settings)
    night.choose("dop", [player(night, "card")])
    if night.turn_open("dop"):
        night.choose("dop")
    close(night, "timer")
    assert night.refresh().current_wave == 2
    return night


def is_open(night: Night) -> bool:
    game = night.refresh()
    return (game.phase, game.current_wave) == (Phase.NIGHT, 2)


class TestWhoIsWaitedFor:
    @pytest.mark.parametrize("holder", HOLDERS)
    def test_a_holder_holds_the_early_end_until_the_answer(
        self, make_night, holder
    ) -> None:
        who, roles = HOLDERS[holder]
        night = asked_night(make_night, roles)
        answered_but(night, who)

        night.choose("seer")
        assert is_open(night)

        assert says(night, who, False).status_code == 200
        assert night.refresh().phase == Phase.DISCUSSION

    @pytest.mark.parametrize("copied", ["Werewolf", "Mason", "Minion"])
    def test_a_doppelganger_who_became_one_holds_it(self, make_night, copied) -> None:
        night = copied_night(make_night, copied)
        answered_but(night, "dop")
        night.rest_choose()
        assert is_open(night)

        says(night, "dop", False)

        assert night.refresh().phase == Phase.DISCUSSION

    def test_the_wolf_a_doppelganger_joined_is_of_a_pack(self, make_night) -> None:
        roles = {"dop": "Doppelganger", "card": "Werewolf", "seer": "Seer"}
        night = asked_night(make_night, roles)
        night.choose("dop", [player(night, "card")])
        close(night, "timer")
        answered_but(night, "card")
        night.choose("seer")
        assert is_open(night)
        says(night, "card", False)
        assert night.refresh().phase == Phase.DISCUSSION

    @pytest.mark.parametrize("copied", ["Robber", "Insomniac", "Villager"])
    def test_a_doppelganger_who_became_another_holds_nothing(
        self, make_night, copied
    ) -> None:
        night = copied_night(make_night, copied)
        night.rest_choose()
        assert night.refresh().phase == Phase.DISCUSSION

    @pytest.mark.parametrize("other", OTHERS)
    def test_everyone_else_says_open_and_holds_nothing(self, make_night, other) -> None:
        who, roles = OTHERS[other]
        night = asked_night(make_night, roles)
        assert says(night, who, True).status_code == 200

        night.rest_choose()

        assert night.refresh().phase == Phase.DISCUSSION

    def test_a_lone_werewolf_is_waited_for_by_the_choice_alone(
        self, make_night
    ) -> None:
        night = asked_night(make_night, {"wolf": "Werewolf", "v": "Villager"})
        says(night, "wolf", False)
        assert is_open(night)
        says(night, "wolf", True)
        night.choose("wolf")
        assert night.refresh().phase == Phase.DISCUSSION

    def test_a_phone_that_said_nothing_is_not_waited_for(self, make_night) -> None:
        night = asked_night(make_night, PACK, old=("wolf", "mate"))
        night.choose("seer")
        assert night.refresh().phase == Phase.DISCUSSION

    def test_every_open_question_is_waited_for(self, make_night) -> None:
        night = asked_night(make_night, PACK)
        night.choose("seer")
        says(night, "wolf", False)
        assert is_open(night)
        says(night, "mate", False)
        assert night.refresh().phase == Phase.DISCUSSION

    def test_an_answer_ends_nothing_while_somebody_still_chooses(
        self, make_night
    ) -> None:
        night = asked_night(make_night, PACK)
        for name in PACK:
            says(night, name, False)
        assert is_open(night)
        night.choose("seer")
        assert night.refresh().phase == Phase.DISCUSSION

    def test_with_nobody_to_choose_the_window_waits_for_the_answers(
        self, make_night
    ) -> None:
        night = asked_night(make_night, {"a": "Mason", "b": "Mason", "v": "Villager"})
        assert is_open(night)
        says(night, "a", False)
        says(night, "b", False)
        assert night.refresh().phase == Phase.DISCUSSION


class TestWhatAPhoneSays:
    def test_a_look_that_ended_by_its_timer_is_said_as_the_window_opens(
        self, make_night
    ) -> None:
        night = make_night(PACK, card_look_seconds=20, night_wave_seconds=WAVE)
        night.begin()
        night.start()
        assert says(night, "wolf", True).status_code == 200
        night.choose("seer")
        assert is_open(night)
        says(night, "wolf", False)
        assert night.refresh().phase == Phase.DISCUSSION

    def test_an_open_after_the_answer_stays_answered(self, make_night) -> None:
        night = asked_night(make_night, PACK, old=("mate",))
        for word in (False, False, True, True):
            assert says(night, "wolf", word).status_code == 200
        night.choose("seer")
        assert night.refresh().phase == Phase.DISCUSSION

    def test_it_is_taken_in_the_look_too(self, make_night) -> None:
        night = make_night(PACK, card_look_seconds=20, night_wave_seconds=WAVE)
        night.begin()
        assert code(says(night, "wolf", False)) == (409, "wrong_stage")
        assert says(night, "wolf", True).status_code == 200
        for name in PACK:
            looks(night, name)
        night.choose("seer")
        assert is_open(night)

    def test_a_ready_taken_back_does_not_unsay_the_word(self, make_night) -> None:
        night = make_night(PACK, card_look_seconds=20, night_wave_seconds=WAVE)
        night.begin()
        looks(night, "wolf", asks=True)

        back = send(night, "wolf", READY, staged(night, {"ready": False}))

        assert back.status_code == 200
        assert night.role_of("wolf").asked["asks"] == "open"
        for name in PACK:
            looks(night, name)
        night.choose("seer")
        assert is_open(night)

    def test_a_doppelganger_may_answer_in_her_own_window(self, make_night) -> None:
        night = asked_night(make_night, with_doppelganger("Minion"))
        night.choose("dop", [player(night, "card")])
        assert says(night, "dop", False).status_code == 200
        assert night.refresh().current_wave == 1
        close(night, "timer")
        answered_but(night, "dop")
        night.rest_choose()
        assert night.refresh().phase == Phase.DISCUSSION

    def test_the_doppelgangers_window_keeps_its_length(self, make_night) -> None:
        night = asked_night(make_night, with_doppelganger("Mason"))
        for name in night.users:
            says(night, name, False)
        assert night.refresh().current_wave == 1
        assert night.timer_delays(1) == [15]

    @pytest.mark.parametrize("word", [True, False])
    def test_after_the_night_it_is_the_wrong_stage(self, make_night, word) -> None:
        night = asked_night(make_night, PACK)
        to_talk(night)
        before = night.role_of("wolf").asked
        for name in PACK:
            assert code(says(night, name, word)) == (409, "wrong_stage")
        assert night.role_of("wolf").asked == before

    def test_ready_in_the_talk_takes_the_word_and_keeps_nothing(
        self, make_night
    ) -> None:
        night = asked_night(make_night, PACK, old=tuple(PACK))
        to_talk(night)
        assert looks(night, "wolf", asks=True).status_code == 200
        assert night.role_of("wolf").asked == {}

    @pytest.mark.parametrize("bad", ["x", 1, 0, None, [], {}])
    def test_a_word_that_is_no_bool_is_refused(self, make_night, bad) -> None:
        night = make_night(PACK, card_look_seconds=20)
        night.begin()
        for name in ("wolf", "sleeper"):
            assert code(looks(night, name, asks=bad)) == (400, "bad_request")
            assert night.role_of(name).phase_ready is False
            assert code(says(night, name, bad)) == (400, "bad_request")
            assert code(send(night, name, ASKS, {})) == (400, "bad_request")

    def test_a_stranger_and_an_unknown_game_are_refused(
        self, make_night, django_user_model
    ) -> None:
        night = asked_night(make_night, PACK)
        night.users["stranger"] = django_user_model.objects.create(username="stranger")
        assert says(night, "stranger", True).status_code == 403
        url = reverse(ASKS, kwargs={"game_id": "nothing"})
        assert night.client.post(url, {"open": True}, format="json").status_code == 404


def about(delay: float, seconds: float) -> bool:
    """``seconds`` less what the requests took on a busy machine."""
    return seconds - 5 < delay <= seconds


class TestTheClock:
    def test_an_open_question_holds_nothing_at_the_visible_zero(
        self, make_night
    ) -> None:
        night = asked_night(make_night, PACK)
        night.choose("seer")
        delay, fires = window_timers(night)[-1]
        assert about(delay, WAVE)

        clock_ran_out(night, 0)
        with night.committed():
            fires()

        assert night.refresh().phase == Phase.DISCUSSION

    def test_a_question_does_not_lengthen_the_extra_time_of_a_chooser(
        self, make_night
    ) -> None:
        night = asked_night(make_night, PACK)
        assert about(window_timers(night)[-1][0], WAVE + EXTRA)
        clock_ran_out(night, 4)
        assert is_open(night)
        night.choose("seer")
        assert night.refresh().phase == Phase.DISCUSSION

    def test_a_chooser_who_is_back_at_zero_still_has_the_extra_time(
        self, make_night
    ) -> None:
        night = asked_night(make_night, {**PACK, "robber": "Robber"})
        drop(night, "robber", seconds_ago=60)
        night.choose("seer")
        delay, fires = window_timers(night)[-1]
        assert about(delay, WAVE)
        connect(night, "robber")
        clock_ran_out(night, 0)

        with night.committed():
            fires()

        assert is_open(night)
        assert about(window_timers(night)[-1][0], EXTRA)

    def test_the_minimum_length_stays(self, make_night) -> None:
        night = asked_night(make_night, PACK, night_min_window_seconds=8)
        night.choose("seer")
        says(night, "wolf", False)
        says(night, "mate", False)
        assert is_open(night)
        delay, fires = window_timers(night)[-1]
        assert about(delay, 8)

        with night.committed():
            fires()

        assert night.refresh().phase == Phase.DISCUSSION

    def test_a_question_said_while_the_minimum_runs_is_waited_for(
        self, make_night
    ) -> None:
        night = asked_night(
            make_night, PACK, old=tuple(PACK), night_min_window_seconds=8
        )
        night.choose("seer")
        says(night, "wolf", True)
        fires = window_timers(night)[-1][1]
        night.pretend_window_opened(9)
        with night.committed():
            fires()
        assert is_open(night)
        assert WAVE - 2 < window_timers(night)[-1][0] <= WAVE
        says(night, "wolf", False)
        assert night.refresh().phase == Phase.DISCUSSION

    def test_a_lost_timer_is_mended_for_the_visible_zero(self, make_night) -> None:
        night = asked_night(make_night, PACK)
        night.choose("seer")
        night.scheduled.clear()
        night.me("sleeper")
        (delay,) = night.timer_delays(2)
        assert about(delay, WAVE)

    def test_a_table_without_a_clock_waits_for_the_answer(self, make_night) -> None:
        night = asked_night(make_night, PACK, night_wave_seconds=0)
        night.choose("seer")
        says(night, "wolf", False)
        assert is_open(night)
        assert window_timers(night) == []
        says(night, "mate", False)
        assert night.refresh().phase == Phase.DISCUSSION

    def test_the_host_closes_it_whoever_is_asked(self, make_night) -> None:
        night = asked_night(make_night, PACK)
        close(night, "host")
        assert night.refresh().phase == Phase.DISCUSSION


class TestAHolderWhoIsAway:
    def test_the_end_of_the_grace_period_closes_the_window(self, make_night) -> None:
        night = asked_night(make_night, PACK, old=("mate",))
        drop(night, "wolf", seconds_ago=2)
        night.choose("seer")
        assert is_open(night)
        PlayerRole.objects.filter(game=night.game, user=night.users["wolf"]).update(
            disconnected_at=timezone.now() - timedelta(seconds=60)
        )

        fire_grace(night, "wolf")

        assert night.refresh().phase == Phase.DISCUSSION

    def test_one_gone_already_is_not_waited_for(self, make_night) -> None:
        night = asked_night(make_night, PACK, old=("mate",))
        drop(night, "wolf", seconds_ago=60)
        night.choose("seer")
        assert night.refresh().phase == Phase.DISCUSSION


class TestAPracticeTable:
    """The computer-filled players say nothing: only the person is waited for."""

    def table(self, capture: Any, own: str, others: tuple[str, str]) -> PracticeTable:
        deck = {"Mason": 2, "Seer": 1, "Werewolf": 2, "Villager": 1}
        t = PracticeTable(
            capture, ["Ana"], {**LENGTHS, "night_wave_seconds": WAVE, **_deck(**deck)}
        )
        t.practice(count=2)
        hand = [own, *others]
        rest = [card for card, n in deck.items() for _ in range(n)]
        for card in hand:
            rest.remove(card)
        t.deal(dict(zip([t.host.pk, *t.practice_ids()], hand, strict=True)), rest)
        stage = t.me("Ana")["stage"]
        body = {"ready": True, "asks": True, "stage": stage}
        assert t.post("Ana", t.url("ready"), body).status_code == 200
        return t

    def test_a_practice_pack_holds_nothing(
        self, db, django_capture_on_commit_callbacks
    ) -> None:
        t = self.table(
            django_capture_on_commit_callbacks, "Seer", ("Werewolf", "Werewolf")
        )
        t.choose("Ana")
        assert t.refresh().phase == Phase.DISCUSSION

    def test_the_person_is_waited_for(
        self, db, django_capture_on_commit_callbacks
    ) -> None:
        t = self.table(django_capture_on_commit_callbacks, "Mason", ("Mason", "Seer"))
        assert t.refresh().phase == Phase.NIGHT
        assert t.post("Ana", t.url("asks"), {"open": False}).status_code == 200
        assert t.refresh().phase == Phase.DISCUSSION


EVERY_CARD = {
    "wolf": "Werewolf",
    "mate": "Werewolf",
    "a": "Mason",
    "m": "Minion",
    "seer": "Seer",
    "drunk": "Drunk",
    "i": "Insomniac",
    "v": "Villager",
}


class TestNobodyCanTell:
    def test_every_card_gets_the_same_answer_for_the_same_work(
        self, make_night
    ) -> None:
        night = asked_night(make_night, EVERY_CARD, old=tuple(EVERY_CARD))
        said = len(night.recorder.events)
        timers = len(night.scheduled)

        for word in (True, True, False, False, True):
            seen = set()
            for name in EVERY_CARD:
                with CaptureQueriesContext(connection) as captured:
                    answer = says(night, name, word)
                seen.add((answer.status_code, answer.content, steps_of(captured)))
            assert len(seen) == 1, seen
            assert {(s, c) for s, c, _ in seen} == {(200, b'{"status":"ok"}')}

        assert len(night.recorder.events) == said
        assert len(night.scheduled) == timers

    def test_the_look_with_the_word_is_the_same_for_every_card(
        self, make_night
    ) -> None:
        night = make_night(EVERY_CARD, card_look_seconds=20)
        night.begin()

        def tap(name: str) -> Any:
            body = staged(night, {"ready": True, "asks": True})
            with CaptureQueriesContext(connection) as captured:
                answer = send(night, name, READY, body)
            return answer.status_code, set(answer.data), steps_of(captured)

        seen = [undone(night, lambda name=name: tap(name)) for name in EVERY_CARD]
        assert all(one == seen[0] for one in seen)

    def test_a_table_held_by_a_question_looks_like_one_held_by_a_choice(
        self, make_night
    ) -> None:
        """Two tables that differ only in the cards of ``wolf`` and ``mate``: a pack
        still at its question, or a Robber who has not chosen beside a Villager.
        Everything the sleeper's phone can do costs and answers the same."""
        night = asked_night(make_night, PACK)

        def deals(wolf: str, mate: str) -> None:
            for name, card in (("wolf", wolf), ("mate", mate)):
                PlayerRole.objects.filter(
                    game=night.game, user=night.users[name]
                ).update(original_role=card, current_role=card)

        def sleeper() -> Any:
            assert is_open(night)
            events = len(night.recorder.events)
            timers = len(night.scheduled)
            players = reverse("onuw:player-list", args=[str(night.game.id)])
            told: list[Any] = []
            with CaptureQueriesContext(connection) as captured:
                told.append(view(night, "sleeper"))
                told.append(night.client.get(players).json())
                body = choose_body(night, "sleeper", [])
                for url, sent in (
                    (ASKS, {"open": True}),
                    (ASKS, {"open": False}),
                    ("onuw:night-action", body),
                    (ASKS, {"open": False}),
                ):
                    answer = send(night, "sleeper", url, sent)
                    told.append((answer.status_code, outside(answer.content)))
                told.append(view(night, "sleeper"))
            assert is_open(night)
            told.append(night.recorder.events[events:])
            told.append(len(night.scheduled) - timers)
            return told, steps_of(captured)

        def played(wolf: str, mate: str) -> Any:
            return undone(
                night,
                lambda: deals(wolf, mate),
                lambda: night.choose("seer"),
                sleeper,
            )

        assert played("Werewolf", "Werewolf") == played("Robber", "Villager")

    def test_no_phone_is_told_of_a_question_before_or_after(self, make_night) -> None:
        night = asked_night(make_night, PACK)
        night.choose("seer")
        bodies = [json.dumps(night.me(name), default=str) for name in PACK]
        says(night, "wolf", False)
        says(night, "mate", False)
        bodies += [json.dumps(night.me(name), default=str) for name in PACK]
        bodies.append(json.dumps(night.recorder.events, default=str))
        assert [b for b in bodies if '"asks' in b or "answered" in b] == []


@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize("_round", range(6))
def test_the_last_choice_beside_the_answer_ends_the_night_once(
    make_night, _round
) -> None:
    night = asked_night(make_night, PACK, old=("mate",))
    said = len(night.broadcasts("phase.change"))
    last = phone(night, "seer", choose_body(night, "seer", []))

    def answers() -> tuple[int, str | None]:
        client = APIClient()
        client.force_authenticate(user=night.users["wolf"])
        url = reverse(ASKS, kwargs={"game_id": str(night.game.id)})
        return code(client.post(url, {"open": False}, format="json"))

    assert together(last, answers) == [(200, None), (200, None)]
    assert Game.objects.get(id=night.game.id).phase == Phase.DISCUSSION
    assert len(night.broadcasts("phase.change")) == said + 1
