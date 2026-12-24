"""The evening's diary (``apps/observe/diary.py``) keeps what it may and nothing else,
costs a move no trip and never breaks one, and is gone after 30 days.

Games are played through the real API by the contract recorder; what it would send goes
through the diary's own script into a real Redis (``tests/a_redis.py``)."""

from __future__ import annotations

import asyncio
import importlib.util
import io
import json
import re
import uuid
from collections.abc import Iterator
from pathlib import Path
from typing import Any
from unittest.mock import patch

from django.db import transaction
from django.test import override_settings

import pytest
import redis
from redis.asyncio.client import Pipeline, Redis
from rest_framework.test import APIClient

from apps.core.channel_layer import BatchingRedisChannelLayer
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
    rf"|(?:look|talk|vote): \d+ of \d+ done, still out {WHO}, gone {WHO}"
    rf"|phone [A-Z]\d* (?:here|gone)|night part [12], {TIME}"
    rf"|(?:discussion|voting), {TIME}"
    r"|cards dealt|votes shown|game over|play again"
    r"|[A-Z]\d* (?:wants|no longer wants) another game"
    r"|host now [A-Z]\d*, (?:handover|returned|transferred|left))"
)


class Book:
    """The diary's Redis under a prefix of its own."""

    def __init__(self, url: str) -> None:
        self.redis: Any = redis.Redis.from_url(url, decode_responses=True)
        self.prefix = f"test{uuid.uuid4().hex[:8]}"

    def write(self, messages: list[tuple[str, dict[str, Any]]], at: float) -> None:
        with patch.object(diary.time, "time", return_value=at):
            rides = diary.ride(messages, self.prefix)
        if rides:
            script, keys, args = rides
            self.redis.eval(script, len(keys), *keys, *args)

    def keys(self) -> list[str]:
        return sorted(self.redis.scan_iter(f"{self.prefix}:diary:*"))

    def evenings(self) -> list[list[str]]:
        base = f"{self.prefix}:diary:"
        ids = self.redis.zrange(base + "evenings", 0, -1)
        return [self.redis.lrange(base + evening, 0, -1) for evening in ids]


@pytest.fixture
def book(redis_url: str) -> Iterator[Book]:
    kept = Book(redis_url)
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
        "look: 4 of 5 done, still out E",
        "night part 2, ",
        "discussion, ",
        "phone D gone",
        "vote: 4 of 5 done, still out E",
        "votes shown\ngame over",
        "B wants another game",
        "play again",
    ):
        assert moment in told, told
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


@pytest.mark.parametrize(
    "message",
    [
        ("game_1_player_7", {"type": "own.view", "me": {"your_role": "Seer"}}),
        ("lobby_ABCDEF_player_7", {"type": "play.again"}),
        ("lobby_ABCDEF", {"type": "a.new.event", "player_id": 7}),
        ("lobby_ABCDEF", {"type": "progress", "stage": "Seer", "done": 1, "needed": 2}),
        ("lobby_ABCDEF", {"type": "again.mark", "player_id": "Ana", "again": True}),
        ("lobby_ABCDEF", {"type": "host.changed", "host_id": 7, "reason": "Ana left"}),
        update(7, settings={"deck_chip": "Ana's"}),
        update(7, settings={"roles": {"Ana": 1}}),
        update(7, lengths={"Ana": 1}),
        update(7, lengths={"voting_seconds": "Ana"}),
    ],
)
def test_what_is_not_allowed_by_name_stays_out(book, message):
    book.write([message], 1_000_000)

    assert book.keys() == []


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
    book.redis.delete(*held)  # the pause has passed
    book.write([update(8, 7)], 7_200 + diary.PAUSE_SECONDS + 1)

    first, second = book.evenings()
    assert first == second, "the same person is another letter"


def test_an_evening_is_gone_after_thirty_days_however_it_was_added_to(book):
    with patch.object(diary, "KEEP_SECONDS", 2):
        book.write([update(7)], 7_200)
        book.write([("lobby_ABCDEF", {"type": "play.again"})], 7_201)
    left = book.redis.ttl(f"{book.prefix}:diary:evenings")
    assert 0 < left <= 2, "the list of evenings goes too"
    (line_key,) = [k for k in book.keys() if ":now:" not in k and "evenings" not in k]
    assert 0 < book.redis.pttl(line_key) <= 2_000, "counted from its first line"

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
    evenings = f"{book.prefix}:diary:evenings"
    assert book.redis.zcard(evenings) == 1
    with patch.object(diary, "MOST_EVENINGS", 2):
        for n, code in enumerate("CDE"):
            begin(code, 3_600 * (n + 5) + diary.KEEP_SECONDS)
    assert book.redis.zcard(evenings) == 2
    with patch.object(diary, "MOST_BYTES", 100):
        for _ in range(9):
            book.write([("lobby_E", {"type": "play.again"})], 9e6)
    assert all(sum(map(len, lines)) <= 100 for lines in book.evenings())
    assert diary.MOST_BYTES * diary.MOST_EVENINGS < 20_000_000, "of 256 MB"


def test_a_redis_that_lost_everything_mid_evening_only_loses_the_diary(book, redis_url):
    game = "game_7d3f2c1a-5b8e-4c2d-9a6f-1e0b3c4d5e6f"
    dealt = ("lobby_ABCDEF", {"type": "game.started", "game_id": game[5:]})
    shown = (game, {"type": "vote.reveal", "votes": {"7": 8}})
    book.write([update(7), dealt, shown], 7_200)
    assert len(book.evenings()[0]) == 3
    book.redis.delete(*book.keys())

    book.write([shown], 7_201)
    assert book.keys() == [], "a game whose evening is lost begins none"
    assert asyncio.run(_heard(redis_url, book.prefix)) == "lobby.update"
    assert len(book.evenings()) == 1, "the table's next event begins one"


def test_its_words_are_the_games_own():
    assert vocabulary.ROLES == set(ROLE_REGISTRY)
    assert vocabulary.LENGTHS == set(TIMER_SETTING_KEYS)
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
    assert BatchingRedisChannelLayer.rider is diary.ride, "set as the server starts"
    with_it: list[str] = []
    without: list[str] = []

    assert asyncio.run(_heard(redis_url, book.prefix, with_it)) == "lobby.update"
    assert len(book.evenings()) == 1
    with patch.object(BatchingRedisChannelLayer, "rider", None):
        asyncio.run(_heard(redis_url, book.prefix, without))

    assert len(with_it) == len(without) == 2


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
    assert said.startswith("Friends at one table")
    assert said.endswith(
        "Evening of 2026-01-02 19h UTC\n0:00:00 play again\n1:02:05 votes shown\n"
    )
    assert prints() == "No evening is kept.\n"
    assert asked == [("http://here/api/observe/diary/?last=2", "the-owner")] * 2
