"""A phone back on its game socket at the end hears its own view and then the results, before
the first beat: ``GET .../results/`` may still hang on the line that died.

Dialled as in ``test_game_socket_at.py``, which holds the same line at every other stage.
"""

from __future__ import annotations

import asyncio
import json
import logging
import threading
from collections.abc import Callable
from typing import Any
from unittest.mock import patch

from django.db import connections, transaction

import pytest
from channels.db import database_sync_to_async
from rest_framework.test import APIClient

from apps.core.models import User
from apps.onuw import beat, me, own_view, results, voting
from apps.onuw.groups import player_group
from apps.onuw.models import Game, Phase, PlayerRole
from tests.onuw.seating import Seated, seat_game
from tests.onuw.test_play_again import Table
from tests.onuw.test_stage_order import IN_ORDER
from tests.sockets import (  # noqa: F401  (no_session_left: a fixture, named above the tests)
    Trips,
    dialled,
    no_session_left,
    signed,
    up_to_a_mark,
    up_to_the_beat,
)

pytestmark = [
    pytest.mark.integration,
    pytest.mark.django_db(transaction=True),
    pytest.mark.usefixtures("no_session_left"),
]

in_db = database_sync_to_async
PATIENCE = 20
FIVE = {
    "Ana": "Werewolf",
    "Ben": "Seer",
    "Cleo": "Hunter",
    "Dev": "Insomniac",
    "Esme": "Villager",
}
EARLIER = [place for place in IN_ORDER if place[0] != Phase.RESULTS]
Frames = list[dict[str, Any]]


def _at_the_vote() -> Seated:
    """A vote everyone has cast: Cleo the Hunter dies and takes Ana with her."""
    seated = seat_game(FIVE, phase=Phase.VOTING)
    for name in FIVE:
        target = "Ana" if name == "Cleo" else "Cleo"
        PlayerRole.objects.filter(game=seated.game, user=seated.users[name]).update(
            vote_target=seated.users[target], has_acted=True
        )
    return seated


def _reveal(game_id: Any) -> None:
    with transaction.atomic():
        game = Game.objects.select_for_update().get(id=game_id)
        if game.phase == Phase.VOTING:
            voting.reveal_votes(game)


def _at_the_end() -> Seated:
    seated = _at_the_vote()
    _reveal(seated.game.id)
    return seated


def _get(game_id: Any, user: User, what: str = "results") -> Any:
    client = APIClient()
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {signed(user)}")
    return client.get(f"/api/onuw/games/{game_id}/{what}/")


def _line(game_id: Any, user: User, at: str) -> Any:
    query = f"&at={at}".encode() if at else b""
    return dialled(f"/ws/game/{game_id}/", signed(user), query)


async def _opened(game_id: Any, user: User, at: str) -> Frames:
    """Everything the socket is sent until it has nothing more to say, then closed."""
    socket = _line(game_id, user, at)
    frames = await up_to_the_beat(socket)
    frames += await up_to_a_mark(socket, player_group(game_id, user.id))
    await socket.disconnect()
    return frames


def _kinds(frames: Frames) -> list[str]:
    return [frame["type"] for frame in frames]


@pytest.mark.parametrize("at", ["none", "night.0", "night.2", "voting.0"])
async def test_a_phone_behind_at_the_end_hears_its_view_the_results_then_the_beat(
    at: str,
) -> None:
    game, users, _host = await in_db(_at_the_end)()
    plain = await _opened(game.id, users["Ben"], "")
    for user in users.values():
        heard = await _opened(game.id, user, at)
        assert _kinds(heard[:3]) == ["me", "game_results", "beat"]
        assert heard[0]["me"] == (await in_db(_get)(game.id, user, "me")).json()
        read = await in_db(_get)(game.id, user)
        assert read.status_code == 200
        assert json.dumps(heard[1]["data"]["results"]) == json.dumps(read.json())
        assert heard[2] == plain[0]
        assert "game_results" not in _kinds(heard[2:])


async def test_it_is_the_very_event_the_table_heard_as_the_game_ended() -> None:
    game, users, _host = await in_db(_at_the_vote)()
    ben = users["Ben"]
    socket = _line(game.id, ben, "voting.0")
    await up_to_the_beat(socket)
    await in_db(_reveal)(game.id)
    live = await up_to_a_mark(socket, player_group(game.id, ben.id))
    await socket.disconnect()
    told = [frame for frame in live if frame["type"] in ("me", "game_results")]
    assert _kinds(told) == ["me", "game_results"]
    assert told[1]["data"]["eliminated_players"], "someone died"
    assert (await _opened(game.id, ben, "voting.0"))[:2] == told


@pytest.mark.parametrize("at", ["results.0", "", "junk"])
async def test_a_phone_that_does_not_say_it_is_behind_gets_neither(at: str) -> None:
    game, users, _host = await in_db(_at_the_end)()
    heard = await _opened(game.id, users["Ben"], at)
    assert heard[0]["type"] == "beat"
    assert not {"me", "game_results"} & set(_kinds(heard))


@pytest.mark.parametrize(("phase", "window"), EARLIER)
async def test_before_the_end_no_results_and_not_one_query_more(
    phase: str, window: int
) -> None:
    game, users, _host = await in_db(seat_game)(FIVE, phase=phase, wave=window)
    ben = users["Ben"]
    kept = _line(game.id, ben, "")
    await up_to_the_beat(kept)
    async with Trips() as reading:
        await in_db(me.read_me)(game.id, ben)
    spent = {}
    for at in ("", f"{phase}.{window}", "none"):
        async with Trips() as trips:
            socket = _line(game.id, ben, at)
            frames = await up_to_the_beat(socket)
        assert _kinds(frames) == (["me", "beat"] if at == "none" else ["beat"])
        await socket.disconnect()
        spent[at] = len(trips.queries)
    assert spent[f"{phase}.{window}"] == spent[""]
    assert spent["none"] == spent[""] + len(reading.queries)
    assert not [sql for sql in reading.queries if "again_after" in sql]
    await kept.disconnect()


async def _lets_in(game_id: Any, user: User) -> bool:
    socket = _line(game_id, user, "none")
    connected, _code = await socket.connect(timeout=10)
    if connected:
        await socket.disconnect()
    return connected


def _a_stranger() -> User:
    return seat_game({"Eve": "Seer", "Flo": "Werewolf", "Gil": "Robber"}).users["Eve"]


async def test_whoever_the_read_refuses_hears_no_results() -> None:
    game, users, _host = await in_db(_at_the_end)()
    stranger = await in_db(_a_stranger)()
    assert (await in_db(_get)(game.id, stranger)).status_code == 403
    assert not await _lets_in(game.id, stranger)

    ben = users["Ben"]
    await in_db(User.objects.filter(pk=ben.pk).update)(is_active=False)
    assert (await in_db(_get)(game.id, ben)).status_code == 401
    heard = await _opened(game.id, ben, "none")
    assert not {"me", "game_results"} & set(_kinds(heard))


@pytest.mark.parametrize("change", ["switched off", "taken out"])
async def test_the_right_to_read_is_asked_again_as_the_results_are_read(
    change: str,
) -> None:
    """Let in as the socket is dialled, and no longer allowed when the rows are read."""
    game, users, _host = await in_db(_at_the_end)()
    ben = users["Ben"]
    token = beat.token

    def then_changed(game_id: Any) -> Any:
        found = token(game_id)
        if change == "switched off":
            User.objects.filter(pk=ben.pk).update(is_active=False)
        else:
            PlayerRole.objects.filter(game=game, user=ben).delete()
        return found

    with patch.object(beat, "token", then_changed):
        socket = _line(game.id, ben, "none")
        frames = await up_to_the_beat(socket)
    await socket.disconnect()
    assert "game_results" not in _kinds(frames)


async def test_the_http_read_and_the_socket_ask_the_same_question() -> None:
    game, users, _host = await in_db(_at_the_end)()
    ben = users["Ben"]
    with patch.object(results, "refusal", return_value="Not today."):
        read = await in_db(_get)(game.id, ben)
        heard = await _opened(game.id, ben, "none")
    assert (read.status_code, read.json()) == (403, {"detail": "Not today."})
    assert _kinds(heard[:2]) == ["me", "beat"]
    assert "game_results" not in _kinds(heard)


async def test_results_that_cannot_be_built_leave_the_view_the_beat_and_the_line(
    caplog,
) -> None:
    game, users, _host = await in_db(_at_the_end)()
    ben = users["Ben"]
    socket = _line(game.id, ben, "none")
    with patch.object(results, "results_body", side_effect=RuntimeError("no board")):
        frames = await up_to_the_beat(socket)
    assert _kinds(frames) == ["me", "beat"]
    await up_to_a_mark(socket, player_group(game.id, ben.id))
    failures = [r for r in caplog.records if r.levelno >= logging.ERROR]
    assert [r.name for r in failures] == ["apps.onuw.consumers"]
    await socket.disconnect()


class Beside:
    """The vote ending in a thread and on a connection of its own, committed and told
    before the opening line's own work goes on."""

    def __init__(self, game_id: Any) -> None:
        self.game_id = game_id
        self.start, self.done = threading.Event(), threading.Event()
        self.task = asyncio.ensure_future(in_db(self._work, thread_sensitive=False)())

    def _work(self) -> None:
        try:
            assert self.start.wait(PATIENCE)
            _reveal(self.game_id)
        finally:
            self.done.set()
            connections.close_all()

    def ends_now(self) -> None:
        if not self.start.is_set():
            self.start.set()
            assert self.done.wait(PATIENCE)


MOMENTS: dict[str, tuple[Any, str, str]] = {
    "before the token is read": (beat, "token", "before"),
    "between the token and the view": (beat, "token", "after"),
    "after the view's game is read": (me, "lazy_repair", "before"),
    "as the view is built": (me, "me_body", "before"),
    "as the view is rendered": (own_view, "as_http", "before"),
}


def _hooked(real: Callable[..., Any], side: str, act: Callable[[], None]) -> Any:
    def around(*args: Any, **kwargs: Any) -> Any:
        if side == "before":
            act()
        out = real(*args, **kwargs)
        if side == "after":
            act()
        return out

    return around


async def _ends_up_with_the_board(game: Game, user: User, frames: Frames) -> None:
    """The board came once or twice, never before the phone stood at the results, and
    always the one its own read answers."""
    board = (await in_db(_get)(game.id, user)).json()
    at_results, boards = False, 0
    for frame in frames:
        if frame["type"] == "me" and frame["me"]["phase"] == Phase.RESULTS:
            at_results = True
        if frame["type"] == "game_results":
            assert at_results, _kinds(frames)
            assert frame["data"]["results"] == board
            boards += 1
    assert boards in (1, 2), _kinds(frames)


@pytest.mark.parametrize("moment", list(MOMENTS))
@pytest.mark.parametrize("at", ["none", "night.2", "voting.0"])
async def test_the_vote_ending_while_the_line_opens_brings_the_board(
    moment: str, at: str
) -> None:
    game, users, _host = await in_db(_at_the_vote)()
    ben = users["Ben"]
    beside = Beside(game.id)
    where, name, side = MOMENTS[moment]
    hook = _hooked(getattr(where, name), side, beside.ends_now)
    with patch.object(where, name, hook):
        socket = _line(game.id, ben, at)
        frames = await up_to_the_beat(socket)
    beside.start.set()  # nothing was built: the vote ends once the line is open
    await beside.task
    frames += await up_to_a_mark(socket, player_group(game.id, ben.id))
    await socket.disconnect()
    await _ends_up_with_the_board(game, ben, frames)


async def test_five_lines_opening_as_the_vote_ends_each_get_the_board() -> None:
    """No order is forced: the lines and the last vote's thread run as they come."""
    game, users, _host = await in_db(_at_the_vote)()
    beside = Beside(game.id)
    everyone = list(users.values())
    lines = [_line(game.id, user, "voting.0") for user in everyone]
    beside.start.set()
    heard = await asyncio.gather(*(up_to_the_beat(line) for line in lines))
    await beside.task
    for user, line, frames in zip(everyone, lines, heard, strict=True):
        frames += await up_to_a_mark(line, player_group(game.id, user.id))
        await line.disconnect()
        await _ends_up_with_the_board(game, user, frames)


async def test_a_finished_game_whose_table_opened_again_still_brings_its_own_board(
    settings,
) -> None:
    """Play again, a player gone and back, the next deal: the first game's line brings the
    first game's board as its read answers it each time, and nothing of the next."""
    settings.DEBUG = True  # lets the deal take a fixed seed
    table = await in_db(Table)()
    first = await in_db(table.play_to_results)(seed=11)
    user = await in_db(User.objects.get)(id=table.ids[1])

    async def gone_from_the_board() -> list[int]:
        heard = await _opened(first, user, "voting.0")
        assert _kinds(heard[:3]) == ["me", "game_results", "beat"]
        board = heard[1]["data"]["results"]
        assert board == (await in_db(_get)(first, user)).json()
        return [p["player_id"] for p in board["players"] if p["left"]]

    assert await gone_from_the_board() == []
    await in_db(table.play_again)()
    assert await gone_from_the_board() == []
    leaver = table.clients[-1]
    left = await in_db(leaver.post)(f"/api/lobbies/{table.code}/leave/")
    assert left.status_code < 300
    assert await gone_from_the_board() == [table.ids[-1]]
    back = await in_db(leaver.post)(f"/api/lobbies/{table.code}/join/")
    assert back.status_code < 300
    dealt = await in_db(table.start)(seed=12)
    assert dealt.status_code == 201, dealt.data
    assert await gone_from_the_board() == []
    assert dealt.data["game_id"] not in str(await _opened(first, user, "voting.0"))
