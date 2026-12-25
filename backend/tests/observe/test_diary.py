"""The evening's diary (``apps/observe/diary.py``) keeps what it may and nothing else,
costs a move no trip and never breaks one, and is gone after 30 days.

Games are played through the real API by the contract recorder; what it would send goes
through the live layer into a real Redis (``tests/a_redis.py``), with nobody listening:
the diary may not depend on who does."""

from __future__ import annotations

import asyncio
import importlib.util
import io
import json
import re
import uuid
from collections import Counter
from collections.abc import Iterator
from datetime import timedelta
from pathlib import Path
from string import ascii_uppercase
from typing import Any
from unittest.mock import patch

from django.apps import apps as django_apps
from django.db import transaction
from django.test import override_settings

import pytest
import redis
from redis.asyncio.client import Pipeline, Redis
from rest_framework.test import APIClient

from apps.core import timers as core_timers
from apps.core.channel_layer import BatchingRedisChannelLayer
from apps.core.models import ScheduledTimer
from apps.observe import diary, vocabulary
from apps.onuw.engine.decks import DECK_CHIPS
from apps.onuw.engine.roles import ROLE_REGISTRY
from apps.onuw.engine.validation import TIMER_SETTING_KEYS
from tests.contract import scenarios as s
from tests.contract.recorder import RecordingLayer, recording

pytestmark = [pytest.mark.django_db, pytest.mark.uses_timers]

ROOT = Path(__file__).resolve().parents[3]
NAMES = ["Ana", "Ben", "Cleo", "Dev", "Esme"]
DEAL = dict(
    zip(NAMES, ["Seer", "Robber", "Werewolf", "Troublemaker", "Villager"], strict=True)
)
CENTER = ["Villager", "Werewolf", "Insomniac"]
WHO = r"(?:[A-Z]\d*|nobody)(?: [A-Z]\d*)*"
TIME = r"(?:-?\d+ s to go|no time limit)"
ROLE = "|".join(sorted(vocabulary.ROLES))
LENGTH = "|".join(sorted(vocabulary.LENGTHS))
CHOICE = (
    rf"(?:(?:seated|phones here|host|practice players) {WHO}|deck (?:auto|custom)"
    rf"|kind (?:{'|'.join(DECK_CHIPS)})|cards (?:{ROLE})\*\d+(?: (?:{ROLE})\*\d+)*"
    rf"|(?:{LENGTH}) \d+)"
)
# Every line the diary can hold, spelled out a second time.
ALLOWED = re.compile(
    r"\d+ (?:"
    rf"table: {CHOICE}(?:, {CHOICE})*"
    rf"|(?:look|talk): \d+ done, still out {WHO}"
    rf"|phone [A-Z]\d* (?:here|gone)|night part [12], {TIME}"
    rf"|(?:discussion|voting), {TIME}"
    r"|cards dealt|votes shown|game over|play again"
    r"|[A-Z]\d* (?:wants|no longer wants) another game"
    r"|host now [A-Z]\d*, (?:transferred|left))"
)


class Book:
    """The diary's Redis under a prefix of its own."""

    def __init__(self, url: str) -> None:
        self.redis: Any = redis.Redis.from_url(url, decode_responses=True)
        self.url = url
        self.prefix = f"test{uuid.uuid4().hex[:8]}"

    def write(self, messages: list[tuple[str, dict[str, Any]]], at: float) -> None:
        async def send() -> None:
            layer = BatchingRedisChannelLayer(hosts=[self.url], prefix=self.prefix)
            try:
                await layer.group_send_many(messages)
            finally:
                await layer.close_pools()

        with patch.object(diary.time, "time", return_value=at):
            asyncio.run(send())

    def keys(self) -> list[str]:
        return sorted(self.redis.scan_iter(f"{self.prefix}:{{diary}}:*"))

    def evenings(self) -> list[list[str]]:
        base = f"{self.prefix}:{{diary}}:"
        ids = self.redis.zrange(base + "evenings", 0, -1)
        return [self.redis.lrange(base + evening, 0, -1) for evening in ids]


@pytest.fixture(autouse=True)
def switched_on() -> Iterator[None]:
    rider = staticmethod(diary.ride)
    with patch.object(BatchingRedisChannelLayer, "rider", rider):
        yield


@pytest.fixture
def book(redis_url: str) -> Iterator[Book]:
    kept = Book(redis_url)
    # Letters in the order people come, so that a test can name them.
    with patch.object(diary, "_shuffled", return_value=ascii_uppercase):
        yield kept
    for key in kept.keys():
        kept.redis.delete(key)


def update(*seated: int, **more: Any) -> tuple[str, dict[str, Any]]:
    players = [{"user": {"id": n}, "connected": True} for n in seated]
    data = {"players": players, "host": {"id": seated[0]}, "settings": {}, **more}
    return ("lobby_ABCDEF", {"type": "lobby.update", "data": data})


def play(
    capture: Any, book: Book, deal: dict[str, str], votes: dict[str, str]
) -> tuple[list[str], Any]:
    """One evening: gather, one game with everybody's night left to its clock, votes."""
    before = len(book.evenings())
    send = RecordingLayer.group_send_many
    with recording(capture) as run:

        async def also_written(self: Any, messages: Any) -> None:
            await asyncio.to_thread(book.write, messages, run.clock.now.timestamp())
            await send(self, messages)

        with patch.object(RecordingLayer, "group_send_many", also_written):
            t = run.table()
            s._sign_in(t, NAMES)
            made = t.call(
                "POST", "Ana", s.CREATE, {"game_type": "onuw", "defaults": "v2"}
            )
            t.code = made["code"]
            s._join(t, NAMES[1:])
            s._deal_table(t, deal, CENTER, again=False)
            t.clock.advance(30)
            if t.request("GET", "Ana", s.ME)[1]["phase"] == "night":
                t.fire("{game_id}:wave:2")
            t.disconnect("Dev")
            t.connect("Dev")
            s._to_vote(t, NAMES)
            s._lock_votes(t, votes)
            t.call("POST", "Ben", s.AGAIN, {"again": True})
            t.call("POST", "Ana", s.PLAY_AGAIN)
    (lines,) = book.evenings()[before:]
    return lines, t


VOTES = {"Ana": "Cleo", "Ben": "Cleo", "Cleo": "Ana", "Dev": "Cleo", "Esme": "Cleo"}


def test_a_whole_evening_is_told_in_the_allowed_words_only(
    django_capture_on_commit_callbacks, book
):
    lines, table = play(django_capture_on_commit_callbacks, book, DEAL, VOTES)

    assert [line for line in lines if not ALLOWED.fullmatch(line)] == []
    told = "\n".join(line.split(" ", 1)[1] for line in lines)
    for moment in (
        "seated A B C D E",
        "cards dealt",
        "look: 4 done, still out E",
        "night part 2, ",
        "discussion, ",
        "phone D gone",
        "voting, ",
        "votes shown\ngame over",
        "B wants another game",
        "play again",
    ):
        assert moment in told, told
    voting = told[told.index("voting, ") : told.index("votes shown")]
    assert "still out" not in voting, "who did not vote is nobody's to read"
    everything = "\n".join([*lines, *book.keys()])
    for secret in (*NAMES, table.code, table.game_id):
        assert secret not in everything


def test_other_cards_and_other_votes_leave_the_same_diary(
    django_capture_on_commit_callbacks, book
):
    """Who had which card and who voted for whom cannot be worked out: they change
    nothing in it, though another team wins."""
    with transaction.atomic():
        first, _ = play(django_capture_on_commit_callbacks, book, DEAL, VOTES)
        transaction.set_rollback(True)  # the same table again, from nothing
    turned = dict(zip(NAMES, [*list(DEAL.values())[1:], "Seer"], strict=True))
    others = {name: "Esme" if name != "Esme" else "Ben" for name in NAMES}
    book.redis.delete(*book.keys())
    second, _ = play(django_capture_on_commit_callbacks, book, turned, others)

    assert first == second


def night(
    capture: Any,
    book: Book,
    deal: dict[str, str],
    act: Any,
    practice: int = 0,
    unopened: tuple[str, ...] = (),
) -> list[str]:
    """One game whose night runs by its own clock: ``act`` is all the people do."""
    names = [name for name in NAMES if name in deal]
    send = RecordingLayer.group_send_many
    due: dict[str, Any] = {}
    with transaction.atomic(), recording(capture) as run:

        async def also_written(self: Any, messages: Any) -> None:
            await asyncio.to_thread(book.write, messages, run.clock.now.timestamp())
            await send(self, messages)

        def timers() -> list[tuple[Any, str]]:
            """What is due when, by the test's clock."""
            rows = [
                row
                for row in ScheduledTimer.objects.all()
                if "presence" not in row.key  # sockets that die in silence
            ]
            for row in rows:
                due.setdefault(row.token, t.clock.now + (row.due_at - row.scheduled_at))
            return sorted((due[row.token], row.key) for row in rows)

        def wait(seconds: float) -> None:
            end = t.clock.now + timedelta(seconds=seconds)
            while (waiting := timers()) and waiting[0][0] <= end:
                t.clock.now = max(t.clock.now, waiting[0][0])
                with capture(execute=True):
                    fired = core_timers.fire(waiting[0][1], None, force=True)
                assert fired.status == "ran", waiting[0][1]
            t.clock.now = end

        with patch.object(RecordingLayer, "group_send_many", also_written):
            t = run.table()
            s._sign_in(t, names)
            made = t.call(
                "POST", names[0], s.CREATE, {"game_type": "onuw", "defaults": "v2"}
            )
            t.code = made["code"]
            s._join(t, names[1:])
            if practice:
                t.call("POST", names[0], s.PRACTICE, {"on": True})
                t.call("POST", names[0], s.PRACTICE, {"count": practice})
                seats = t.seat_practice()
                deal = {
                    **{n: deal[n] for n in names},
                    **dict(
                        zip(
                            seats,
                            [deal[n] for n in deal if n not in names],
                            strict=True,
                        )
                    ),
                }
            cards = Counter([*deal.values(), *CENTER])
            chosen = {"deck": "custom", "roles": dict(cards)}
            t.call("PATCH", names[0], s.LOBBY, {"settings": chosen})
            t.start(deal, CENTER)
            for name in names:
                if name not in unopened:
                    t.connect(name)
            timers()
            act(t, wait)
            wait(90)
            assert "discussion" in "".join(book.evenings()[0])
        transaction.set_rollback(True)
    (lines,) = book.evenings()
    book.redis.delete(*book.keys())
    return lines


FOUR = ["Ana", "Ben", "Cleo", "Dev"]


def ready(t: Any, *names: str) -> None:
    for name in names:
        t.call("POST", name, s.GAME_READY, {"ready": True})


def alone_and_idle(t: Any, wait: Any) -> None:
    ready(t, "Ana")


def drops_at_night(who: str) -> Any:
    def act(t: Any, wait: Any) -> None:
        ready(t, *FOUR)
        wait(2)
        t.disconnect(who)
        s._rest_choose(t, [name for name in FOUR if name != who])

    return act


def host_drops_while_all_look(t: Any, wait: Any) -> None:
    ready(t, "Ana", "Ben", "Cleo")
    t.disconnect("Ana")
    wait(2)
    ready(t, "Dev")
    s._rest_choose(t, FOUR[1:])


def quick_talk_without(who: str, opened: bool = True) -> Any:
    others = [name for name in FOUR if name != who]

    def act(t: Any, wait: Any) -> None:
        if opened:
            ready(t, who)
            t.disconnect(who)
            wait(2)
        ready(t, *others)
        for _ in range(90):
            if t.request("GET", others[0], s.ME)[1]["phase"] == "night":
                break
            wait(1)
        s._rest_choose(t, others)
        to_the_talk(t, wait)
        wait(3)
        ready(t, *others)

    return act


def to_the_talk(t: Any, wait: Any) -> None:
    for _ in range(200):  # the night's clock and the table's extra time after it
        if t.request("GET", "Ana", s.ME)[1]["phase"] == "discussion":
            return
        wait(1)
    raise AssertionError("the night did not end")


def alone_and_away_at_nightfall(t: Any, wait: Any) -> None:
    wait(10)
    t.disconnect("Ana")
    wait(23)  # the look ends by its clock
    t.connect("Ana")


def all_away_at_nightfall(t: Any, wait: Any) -> None:
    ready(t, "Ana", "Ben", "Cleo")
    wait(5)
    for name in FOUR:
        t.disconnect(name)
    wait(28)
    for name in FOUR:
        t.connect(name)
    s._rest_choose(t, ["Ana", "Ben", "Cleo"])


def last_one_out_stays_away(t: Any, wait: Any) -> None:
    ready(t, *FOUR)
    wait(2)
    for name in FOUR:
        t.disconnect(name)
    wait(3)
    for name in FOUR[:3]:
        t.connect(name)
    s._rest_choose(t, FOUR[:3])
    to_the_talk(t, wait)
    wait(3)
    ready(t, *FOUR[:3])


def host_gone_and_dev_slow(t: Any, wait: Any) -> None:
    """The host's handover comes 60 s after 1 s: by night, or in the talk."""
    ready(t, "Ana")
    wait(1)
    t.disconnect("Ana")
    wait(24)
    ready(t, "Ben", "Cleo", "Dev")
    s._rest_choose(t, ["Ben", "Cleo"])


@pytest.mark.parametrize(
    ("who", "act", "more"),
    [
        pytest.param("Ana", alone_and_idle, {"practice": 3}, id="alone and idle"),
        pytest.param("Dev", drops_at_night("Dev"), {}, id="drops at night"),
        pytest.param("Ana", drops_at_night("Ana"), {}, id="host drops at night"),
        pytest.param("Ana", host_drops_while_all_look, {}, id="host drops before"),
        pytest.param("Dev", quick_talk_without("Dev"), {}, id="quick talk"),
        pytest.param(
            "Dev",
            quick_talk_without("Dev", opened=False),
            {"unopened": ("Dev",)},
            id="never opened the game",
        ),
        pytest.param(
            "Ana",
            alone_and_away_at_nightfall,
            {"practice": 3},
            id="alone, away at nightfall",
        ),
        pytest.param("Dev", all_away_at_nightfall, {}, id="all away at nightfall"),
        pytest.param("Dev", last_one_out_stays_away, {}, id="last one out"),
        pytest.param(
            "Dev", host_gone_and_dev_slow, {"swap": "Ben"}, id="the host is handed over"
        ),
    ],
)
def test_the_diary_does_not_change_with_the_cards(
    django_capture_on_commit_callbacks, book, who, act, more
):
    """Only a card with a choice is waited for at night, so everything that follows
    comes sooner or later with ``who``'s card: the diary may not show it."""
    others = (
        ["p1", "p2", "p3"] if more.get("practice") else [n for n in FOUR if n != who]
    )
    swap = more.get("swap", others[0])
    more = {name: value for name, value in more.items() if name != "swap"}
    others.sort(key=lambda name: name != swap)
    told = []
    for mine, theirs in (("Seer", "Villager"), ("Villager", "Seer")):
        rest = dict(zip(others, [theirs, "Werewolf", "Robber"], strict=True))
        cards = {who: mine, **rest}
        deal = {name: cards[name] for name in sorted(cards)}
        told.append(night(django_capture_on_commit_callbacks, book, deal, act, **more))

    assert told[0] == told[1]


def in_the_vote(voted: bool, alone: bool) -> Any:
    def act(t: Any, wait: Any) -> None:
        people = ["Ana"] if alone else FOUR
        ready(t, *people)
        wait(1)
        s._rest_choose(t, people)
        to_the_talk(t, wait)
        ready(t, *people)
        wait(5)
        slow = people[-1]
        others = list(t.practice.values())
        whom = others[0].id if alone else t.pid("Ana")
        if voted:
            t.call("POST", slow, s.VOTE, {"target_player_id": whom, "lock": True})
        wait(5)
        if not alone:
            t.disconnect(slow)
            wait(5)
            for name, other in (("Ana", "Ben"), ("Ben", "Ana"), ("Cleo", "Ana")):
                vote = {"target_player_id": t.pid(other), "lock": True}
                t.call("POST", name, s.VOTE, vote)
        wait(60)

    return act


@pytest.mark.parametrize("alone", [True, False])
def test_the_diary_does_not_show_that_somebody_did_not_vote(
    django_capture_on_commit_callbacks, book, alone
):
    """Then the vote lasts exactly its clock, or exactly the wait for a phone."""
    seats = ["Ana", "p1", "p2", "p3"] if alone else FOUR
    cards = ["Seer", "Villager", "Werewolf", "Robber"]
    told = [
        night(
            django_capture_on_commit_callbacks,
            book,
            dict(zip(seats, cards, strict=True)),
            in_the_vote(voted, alone),
            practice=3 if alone else 0,
        )
        for voted in (True, False)
    ]

    assert "votes shown" in "".join(told[0])
    assert told[0] == told[1]


def test_a_nightfall_that_never_arrived_does_not_show_the_nights_length(book):
    game = "game_7d3f2c1a-5b8e-4c2d-9a6f-1e0b3c4d5e6f"
    dealt = {"type": "game.started", "game_id": game[5:]}
    here = {"type": "player.presence", "player_id": 7, "connected": True}
    talk = {"type": "phase.change", "phase": "discussion"}
    book.write([update(7), ("lobby_ABCDEF", dealt)], 7_200)
    book.write([(game, here)], 7_205)
    book.write([(game, talk)], 7_290)
    book.write([(game, {"type": "phase.change", "phase": "voting"})], 7_300)

    assert book.evenings()[0][2:] == [
        "5 phone A here",
        "5 discussion, no time limit",
        "15 voting, no time limit",
    ]


@pytest.mark.parametrize("back", [True, False])
def test_the_clock_stands_still_from_nightfall_to_the_talk(book, back):
    game = "game_7d3f2c1a-5b8e-4c2d-9a6f-1e0b3c4d5e6f"
    dealt = {"type": "game.started", "game_id": game[5:]}

    def phone(player: int, here: bool) -> dict[str, Any]:
        return {"type": "player.presence", "player_id": player, "connected": here}

    def still(**who: list[int]) -> dict[str, Any]:
        return {"type": "progress", "stage": "talk", "done": 0, **who}

    book.write([update(7, 8), ("lobby_ABCDEF", dealt)], 7_200)
    for at, event in (
        (7_201, phone(7, True)),
        (7_202, phone(8, True)),
        (7_210, {"type": "night.window", "window": 1}),
        (7_214, phone(8, False)),
        (7_220, {"type": "night.window", "window": 2}),
        (7_231, {"type": "night.window", "window": 2, "deadline": "2026-01-02"}),
        *([(7_240, phone(8, True))] if back else []),
        (7_257, {"type": "phase.change", "phase": "discussion"}),
        (7_257, still(pending=[7, 8])),
        (7_260, phone(7, False)),
        (7_282, still(pending=[8], gone=[7])),
    ):
        book.write([(game, event)], at)
    book.write([("lobby_ABCDEF", dealt)], 7_290)
    for at, event in (  # the next game, which 8's phone never opens
        (7_295, phone(7, True)),
        (7_300, {"type": "night.window", "window": 2}),
        (7_330, {"type": "phase.change", "phase": "discussion"}),
        (7_340, phone(7, False)),
    ):
        book.write([(game, event)], at)

    assert book.evenings()[0][1:] == [
        "0 cards dealt",
        "1 phone A here",
        "2 phone B here",
        "10 night part 1, no time limit",
        "10 night part 2, no time limit",
        "10 discussion, no time limit",
        "10 talk: 0 done, still out A B",
        f"{13 if back else 10} phone A gone",
        f"{43 if back else 10} cards dealt",
        f"{48 if back else 15} phone A here",
        f"{53 if back else 20} night part 2, no time limit",
        f"{53 if back else 20} discussion, no time limit",
        f"{53 if back else 20} phone A gone",
    ]


def test_a_phone_that_goes_back_to_the_table_is_not_told_as_gone(book):
    """It lets the finished game's line go, now or when the next is dealt already."""
    old, new = (f"game_{n * 8}-5b8e-4c2d-9a6f-1e0b3c4d5e6f" for n in "12")

    def dealt(game: str) -> tuple[str, dict[str, Any]]:
        return ("lobby_ABCDEF", {"type": "game.started", "game_id": game[5:]})

    def phone(game: str, player: int, here: bool) -> tuple[str, dict[str, Any]]:
        said = {"type": "player.presence", "player_id": player, "connected": here}
        return (game, said)

    book.write([update(7, 8), dealt(old), phone(old, 7, True)], 7_200)
    book.write([phone(old, 8, True), phone(old, 8, False)], 7_210)
    book.write([(old, {"type": "game.results"}), phone(old, 7, False)], 7_220)
    book.write([("lobby_ABCDEF", {"type": "play.again"}), dealt(new)], 7_230)
    book.write([phone(new, 7, True), phone(old, 7, False)], 7_240)
    book.write([phone(new, 7, False)], 7_250)

    assert [line for line in book.evenings()[0] if "phone " in line] == [
        "0 phone A here",
        "10 phone B here",
        "10 phone B gone",
        "40 phone A here",
        "50 phone A gone",
    ]


def test_the_same_friends_have_other_letters_another_evening(redis_url):
    book, seen = Book(redis_url), set()
    try:
        for evening in range(6):
            book.write([(f"lobby_{evening}", update(7, 8, 9)[1])], 7_200)
            (seated, _, host, _) = book.evenings()[-1][0].split(", ")
            letters = seated.split("seated ")[1].split()
            assert letters == sorted(letters), "not in the order of their seats"
            assert host.split()[1] in letters
        seen = {lines[0] for lines in book.evenings()}
    finally:
        book.redis.delete(*book.keys())

    assert len(seen) > 1


@pytest.mark.parametrize(
    "message",
    [
        ("game_1_player_7", {"type": "own.view", "me": {"your_role": "Seer"}}),
        ("lobby_ABCDEF_player_7", {"type": "play.again"}),
        ("lobby_ABCDEF", {"type": "a.new.event", "player_id": 7}),
        ("lobby_ABCDEF", {"type": "progress", "stage": "Seer", "done": 1, "needed": 2}),
        ("lobby_ABCDEF", {"type": "again.mark", "player_id": "Ana", "again": True}),
        ("lobby_ABCDEF", {"type": "host.changed", "host_id": 7, "reason": "Ana left"}),
    ],
)
def test_what_is_not_allowed_by_name_stays_out(book, message):
    book.write([message], 1_000_000)

    assert book.keys() == []


@pytest.mark.parametrize(
    "more",
    [
        {"settings": {"deck_chip": "Ana's"}},
        {"settings": {"roles": {"Ana": 1}}},
        {"lengths": {"Ana": 1}},
        {"lengths": {"voting_seconds": "Ana"}},
    ],
)
def test_a_choice_that_is_not_allowed_stays_out_alone(book, more):
    book.write([update(7, **more)], 1_000_000)

    assert book.evenings() == [
        ["0 table: seated A, phones here A, host A, practice players nobody"]
    ]


def test_a_field_nobody_allowed_stays_out(book):
    event = {
        "type": "game.results",
        "winning_teams": ["village"],
        "data": {"name": "Ana"},
    }
    book.write([update(7, code="ABCDEF", note="Ana"), ("lobby_ABCDEF", event)], 7_200)

    assert book.evenings() == [
        [
            "0 table: seated A, phones here A, host A, practice players nobody",
            "0 game over",
        ]
    ]


def test_the_next_evening_has_new_letters_and_the_old_list_of_them_is_gone(book):
    book.write([update(7, 8)], 7_200)
    held = [key for key in book.keys() if ":now:" in key]
    assert held and all(
        0 < book.redis.ttl(key) <= diary.PAUSE_SECONDS for key in held
    ), "whose the letters are goes by itself"
    assert diary.PAUSE_SECONDS == 2 * 3600
    book.redis.delete(*held)  # the pause has passed
    book.write([update(8, 7)], 7_200 + diary.PAUSE_SECONDS + 1)

    assert len(book.evenings()) == 2


def test_an_evening_is_gone_after_thirty_days_however_it_was_added_to(book):
    with patch.object(diary, "KEEP_SECONDS", 2):
        book.write([update(7)], 7_200)
    (line_key,) = [k for k in book.keys() if ":now:" not in k and "evenings" not in k]
    book.redis.pexpire(line_key, 1_500)
    with patch.object(diary, "KEEP_SECONDS", 2):
        book.write([("lobby_ABCDEF", {"type": "play.again"})], 7_201)
    left = book.redis.ttl(f"{book.prefix}:{{diary}}:evenings")
    assert 0 < left <= 2, "the list of evenings goes too"
    assert len(book.evenings()[0]) == 2
    assert 0 < book.redis.pttl(line_key) <= 1_500, "counted from its first line"

    # Redis's own clock, moved on.
    for key in book.keys():
        if ":now:" not in key:
            book.redis.pexpire(key, 1)
    for _ in range(100):
        if not [k for k in book.keys() if ":now:" not in k]:
            break
    assert not book.redis.exists(line_key)
    assert diary.KEEP_SECONDS == 30 * 24 * 3600


def test_a_new_evening_clears_the_mark_of_one_past_its_days_and_the_oldest_too_many(
    book,
):
    def begin(code: str, at: float) -> None:
        book.write([(f"lobby_{code}", update(7)[1])], at)

    begin("A", 3_600)
    begin("B", 3_600 + diary.KEEP_SECONDS + 7_200)
    evenings = f"{book.prefix}:{{diary}}:evenings"
    assert book.redis.zcard(evenings) == 1
    with patch.object(diary, "MOST_EVENINGS", 2):
        for n, code in enumerate("CDE"):
            begin(code, 3_600 * (n + 5) + diary.KEEP_SECONDS)
    assert book.redis.zcard(evenings) == 2
    with patch.object(diary, "MOST_BYTES", 100):
        for _ in range(9):
            book.write([("lobby_E", {"type": "play.again"})], 9e6)
            book.write([("lobby_E", {"type": "game.results"})], 9e6)
    assert all(sum(map(len, lines)) <= 100 for lines in book.evenings())
    assert diary.MOST_BYTES * diary.MOST_EVENINGS < 20_000_000, "of 256 MB"


def test_an_evening_too_many_ends_though_its_table_plays_on(book):
    def kept_lists() -> int:
        return len([k for k in book.keys() if ":now:" not in k]) - 1

    with patch.object(diary, "MOST_EVENINGS", 3):
        for code in range(9):  # all in the same hour
            book.write([(f"lobby_{code}", update(7)[1])], 7_200 + code)
            assert len(book.evenings()[-1]) >= 1, "never the one that begins"
        assert kept_lists() == 3, "the lines of the others are gone too"
        for code in range(9):
            book.write([(f"lobby_{code}", {"type": "play.again"})], 7_300)
        assert kept_lists() == 3, "and nothing is written outside the list"


def test_a_redis_that_lost_everything_mid_evening_only_loses_the_diary(book, redis_url):
    game = "game_7d3f2c1a-5b8e-4c2d-9a6f-1e0b3c4d5e6f"
    dealt = ("lobby_ABCDEF", {"type": "game.started", "game_id": game[5:]})
    shown = (game, {"type": "vote.reveal", "votes": {"7": 8}})
    book.write([update(7), dealt, shown], 7_200)
    assert len(book.evenings()[0]) == 3
    held = [key for key in book.keys() if ":now:" in key]
    assert len(held) == 2, "the table's and the game's"
    assert all(0 < book.redis.ttl(key) <= diary.PAUSE_SECONDS for key in held)
    book.redis.delete(*book.keys())

    book.write([shown], 7_201)
    assert book.keys() == [], "a game whose evening is lost begins none"
    assert asyncio.run(_heard(redis_url, book.prefix)) == "lobby.update"
    assert len(book.evenings()) == 1, "the table's next event begins one"


def test_its_words_are_the_games_own():
    assert vocabulary.ROLES == set(ROLE_REGISTRY)
    assert vocabulary.LENGTHS >= set(TIMER_SETTING_KEYS)
    assert vocabulary.DECK_WORDS == {"auto", "custom", *DECK_CHIPS}


# -- going along with the messages ------------------------------------------


async def _heard(url: str, prefix: str, trips: list[str] | None = None) -> str:
    """One phone at a table hears one message sent by the live layer."""
    layer = BatchingRedisChannelLayer(hosts=[url], prefix=prefix)
    counted: list[str] = [] if trips is None else trips
    pipeline, command = Pipeline.execute, Redis.execute_command

    async def execute(self: Any, *args: Any, **kwargs: Any) -> Any:
        counted.append("pipeline")
        return await pipeline(self, *args, **kwargs)

    async def execute_command(self: Any, *args: Any, **kwargs: Any) -> Any:
        counted.append(str(args[0]))
        return await command(self, *args, **kwargs)

    try:
        await layer.group_add("lobby_ABCDEF", "phone")
        with (
            patch.object(Pipeline, "execute", execute),
            patch.object(Redis, "execute_command", execute_command),
        ):
            await layer.group_send_many([update(7)])
        return (await asyncio.wait_for(layer.receive("phone"), 5))["type"]
    finally:
        await layer.close_pools()


def test_it_goes_with_the_message_and_costs_no_trip(book, redis_url):
    with_it: list[str] = []
    without: list[str] = []

    assert asyncio.run(_heard(redis_url, book.prefix, with_it)) == "lobby.update"
    assert len(book.evenings()) == 1
    with patch.object(BatchingRedisChannelLayer, "rider", None):
        asyncio.run(_heard(redis_url, book.prefix, without))

    assert len(with_it) == len(without) == 2


@pytest.mark.parametrize("on", [True, False])
def test_it_is_written_only_when_it_is_switched_on(on):
    with (
        patch.object(BatchingRedisChannelLayer, "rider", None),
        patch.object(diary, "ON", on),
    ):
        django_apps.get_app_config("observe").ready()
        rider = BatchingRedisChannelLayer.rider

    assert rider is (diary.ride if on else None)


def test_every_key_it_touches_has_the_one_tag(book):
    game = "game_7d3f2c1a-5b8e-4c2d-9a6f-1e0b3c4d5e6f"
    dealt = {"type": "game.started", "game_id": game[5:]}
    before = set(book.redis.keys())
    book.write([update(7), ("lobby_ABCDEF", dealt)], 7_200)
    book.write([(game, {"type": "game.results"})], 7_201)

    made = {key for key in set(book.redis.keys()) - before if book.prefix in key}
    assert len(made) == 4, "the list, the evening, the table's and the game's"
    assert all(key.startswith(f"{book.prefix}:{{diary}}:") for key in made)


@pytest.mark.parametrize("how", ["cannot be made", "fails in Redis"])
def test_a_diary_that_fails_takes_no_message_with_it(
    book,
    redis_url,
    how,
):
    def rider(messages: Any, prefix: str) -> Any:
        if how == "cannot be made":
            raise RuntimeError("the diary is broken")
        return "return redis.call('NO SUCH COMMAND')", [], []

    with patch.object(BatchingRedisChannelLayer, "rider", staticmethod(rider)):
        assert asyncio.run(_heard(redis_url, book.prefix)) == "lobby.update"
    assert book.evenings() == []


def test_only_the_owner_reads_it(book, redis_url):
    asyncio.run(_heard(redis_url, book.prefix))
    layers = {
        "default": {
            "BACKEND": "apps.core.channel_layer.BatchingRedisChannelLayer",
            "CONFIG": {"hosts": [redis_url], "prefix": book.prefix},
        }
    }
    path = "/api/observe/diary/"
    key = {"HTTP_X_FIELD_REPORT_KEY": "the-owner"}
    with override_settings(CHANNEL_LAYERS=layers, FIELD_REPORT_KEY=""):
        assert APIClient().get(path, **key).status_code == 404
    with override_settings(CHANNEL_LAYERS=layers, FIELD_REPORT_KEY="the-owner"):
        assert APIClient().get(path).status_code == 404
        assert APIClient().get(path + "?last=x", **key).status_code == 400
        answer = APIClient().get(path, **key)
    ((evening),) = answer.json()["evenings"]
    assert re.fullmatch(r"\d{4}-\d\d-\d\dT\d\d:00Z", evening["began"]), "the hour only"
    assert evening["lines"] == [
        "0 table: seated A, phones here A, host A, practice players nobody"
    ]


def test_the_owners_tool_prints_evenings_a_reader_can_follow(monkeypatch, capsys):
    spec = importlib.util.spec_from_file_location(
        "field_report", ROOT / "tool" / "field_report.py"
    )
    assert spec and spec.loader
    tool = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(tool)
    monkeypatch.setenv("FIELD_REPORT_KEY", "the-owner")
    asked = []

    def prints(*lines: str) -> str:
        kept = [{"began": "2026-01-02T19:00Z", "lines": lines}] if lines else []

        def answer(request, timeout):
            asked.append((request.full_url, request.get_header("X-field-report-key")))
            return io.BytesIO(json.dumps({"evenings": kept}).encode())

        monkeypatch.setattr(tool.urllib.request, "urlopen", answer)
        assert tool.main(["--evenings", "2", "--api", "http://here"]) == 0
        return capsys.readouterr().out

    said = prints("0 play again", "3725 votes shown")
    assert said.startswith("Do not guess why.")
    assert said.endswith(
        "Evening of 2026-01-02 19h UTC\n0:00:00 play again\n1:02:05 votes shown\n"
    )
    assert prints() == "No evening is kept.\n"
    assert asked == [("http://here/api/observe/diary/?last=2", "the-owner")] * 2
