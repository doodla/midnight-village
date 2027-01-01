"""A phone back on its game socket says where it was (``at`` in the address) and, when the
table is at a later stage, hears its own view on that socket before the first beat: its
HTTP reads may still hang on the line that died.

Every socket here is dialled as a phone dials it: the whole ASGI server, an access token,
the raw query string.
"""

from __future__ import annotations

import asyncio
import json
import logging
from datetime import timedelta
from typing import Any
from unittest.mock import patch

from django.db import transaction

import pytest
from channels.db import database_sync_to_async
from channels.layers import get_channel_layer
from rest_framework.test import APIClient

from apps.core.models import Lobby, User
from apps.onuw import beat, me, own_view, protocol, voting
from apps.onuw.engine.roles import ROLE_REGISTRY
from apps.onuw.groups import player_group
from apps.onuw.models import Game, Phase, PlayerRole
from tests.onuw.seating import Seated, seat_game
from tests.onuw.test_play_again import Table
from tests.onuw.test_stage_order import IN_ORDER, UNREADABLE
from tests.sockets import (
    Trips,
    dialled,
    signed,
    up_to_a_mark,
    up_to_the_beat,
)

pytestmark = [
    pytest.mark.integration,
    pytest.mark.django_db(transaction=True),
]

in_db = database_sync_to_async
FOUR = {"Ana": "Werewolf", "Ben": "Seer", "Cleo": "Robber", "Dev": "Insomniac"}
# Every role there is, over two tables (ten sit at one).
ROLES = sorted(ROLE_REGISTRY)
TABLES = [
    {f"Seat{n}": role for n, role in enumerate(roles)}
    for roles in (ROLES[: len(ROLES) // 2], ROLES[len(ROLES) // 2 :])
]


def _path(game: Game) -> str:
    return f"/ws/game/{game.id}/"


def _seat(roles: dict[str, str], phase: str, window: int) -> Seated:
    seated = seat_game(roles, phase=phase, wave=window)
    if phase == Phase.RESULTS:
        Lobby.objects.filter(pk=seated.game.lobby_id).update(
            status=Lobby.Status.FINISHED
        )
    return seated


def _read(game: Game, user: User) -> Any:
    """``GET /me/`` as the phone's own request, signed the same way as its socket."""
    client = APIClient()
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {signed(user)}")
    return client.get(f"/api/onuw/games/{game.id}/me/")


async def _opened(game: Game, user: User, query: bytes = b"") -> list[dict[str, Any]]:
    """Everything the socket is sent until it has nothing more to say, then closed."""
    socket = dialled(_path(game), signed(user), query)
    frames = await up_to_the_beat(socket)
    frames += await up_to_a_mark(socket, player_group(game.id, user.id))
    await socket.disconnect()
    return frames


def _kinds(frames: list[dict[str, Any]]) -> list[str]:
    return [frame["type"] for frame in frames]


@pytest.mark.parametrize(("phase", "window"), IN_ORDER)
async def test_a_socket_hears_its_own_view_first_exactly_when_the_table_is_later(
    phase: Phase, window: int
) -> None:
    game, users, _host = await in_db(_seat)(FOUR, phase, window)
    ben = users["Ben"]
    plain = await _opened(game, ben)
    assert _kinds(plain) == ["beat", "player_presence"]
    here = IN_ORDER.index((phase, window))
    for place, (held, at) in enumerate(IN_ORDER):
        heard = await _opened(game, ben, f"&at={held}.{at}".encode())
        if place < here:
            assert heard[0] == {
                "type": "me",
                "me": (await in_db(_read)(game, ben)).json(),
            }
            news = heard[1:]
            if phase == Phase.RESULTS:  # test_game_socket_at_results.py
                assert news.pop(0)["type"] == "game_results"
            assert news == plain, f"at={held}.{at}"
        else:
            assert heard == plain, f"at={held}.{at}"
    heard = await _opened(game, ben, b"&at=none")
    board = ["game_results"] if phase == Phase.RESULTS else []
    assert _kinds(heard) == ["me", *board, *_kinds(plain)]


@pytest.mark.parametrize("phase", [Phase.NIGHT, Phase.VOTING, Phase.RESULTS])
@pytest.mark.parametrize("roles", TABLES)
async def test_every_role_hears_the_bytes_its_own_read_answers(
    roles: dict[str, str], phase: str
) -> None:
    window = 2 if phase == Phase.NIGHT else 0
    game, users, _host = await in_db(_seat)(roles, phase, window)
    for name, user in users.items():
        socket = dialled(_path(game), signed(user), b"&at=none")
        assert (await socket.connect(timeout=10))[0]
        frame = await socket.receive_from(timeout=10)
        read = await in_db(_read)(game, user)
        assert frame == json.dumps({"type": "me", "me": read.json()}), name
        assert read.json()["player_id"] == user.id
        await socket.disconnect()


NOT_ONE_VALUE = [
    b"",
    b"&at",
    b"&at=",
    b"&at=none&at=none",
    b"&at=none&at=",
    b"&AT=none",
    b"&at=%FF%FE",
    b"&at=\xff\xfe",
    b"&at=none%00",
    b"&at=none\xc3",
    b"&at=" + b"n" * 5000,
    b"&" + b"&".join(b"x=1" for _ in range(500)) + b"&at=none;",
    b"&at=" + b"%6e%6f%6e%65" * 20,
]


async def test_what_cannot_be_read_changes_nothing_and_is_never_logged(caplog) -> None:
    game, users, _host = await in_db(_seat)(FOUR, Phase.VOTING, 0)
    ana = users["Ana"]
    plain = await _opened(game, ana)
    words = [
        f"&at={held}".encode("utf-8", "surrogatepass")
        for held in UNREADABLE
        if held is not None
    ]
    with caplog.at_level(logging.DEBUG, logger="apps"):
        for query in [*NOT_ONE_VALUE, *words, b"&at=waiting", b"&at=SECRET-1.0"]:
            assert await _opened(game, ana, query) == plain, query[:40]
    assert not [r for r in caplog.records if r.levelno >= logging.WARNING]
    assert "SECRET" not in caplog.text


async def test_a_view_that_cannot_be_built_costs_the_socket_nothing(caplog) -> None:
    game, users, _host = await in_db(_seat)(FOUR, Phase.VOTING, 0)
    ana = users["Ana"]
    plain = await _opened(game, ana)
    socket = dialled(_path(game), signed(ana), b"&at=none&note=SECRET")
    with patch.object(me, "me_body", side_effect=RuntimeError("no view")):
        frames = await up_to_the_beat(socket)
    frames += await up_to_a_mark(socket, player_group(game.id, ana.id))
    assert frames == plain
    failures = [r for r in caplog.records if r.levelno >= logging.ERROR]
    assert [r.name for r in failures] == ["apps.onuw.consumers"]
    assert "SECRET" not in caplog.text and signed(ana)[:20] not in caplog.text
    await socket.disconnect()


async def test_a_stage_this_server_does_not_know_costs_the_socket_nothing(
    caplog,
) -> None:
    game, users, _host = await in_db(_seat)(FOUR, Phase.VOTING, 0)
    await in_db(Game.objects.filter(pk=game.pk).update)(phase="dusk")
    plain = await _opened(game, users["Ben"])
    assert _kinds(plain) == ["beat", "player_presence"]
    assert plain[0]["phase"] == "dusk"
    assert await _opened(game, users["Ben"], b"&at=night.2") == plain
    failures = [r for r in caplog.records if r.levelno >= logging.ERROR]
    assert [r.name for r in failures] == ["apps.onuw.consumers"]


async def _refused(game: Game, user: User, token: str | None = None) -> int | None:
    socket = dialled(_path(game), token or signed(user), b"&at=none")
    connected, code = await socket.connect(timeout=10)
    assert not connected
    return code


async def test_whoever_the_read_refuses_gets_no_view() -> None:
    game, users, _host = await in_db(_seat)(FOUR, Phase.DISCUSSION, 0)
    other = await in_db(_another_table)()
    ben = users["Ben"]

    async def answer(user: User) -> int:
        return (await in_db(_read)(game, user)).status_code

    bystander = await in_db(User.objects.create_user)(username="by", password="p")
    assert (await answer(bystander), await _refused(game, bystander)) == (403, 4003)
    stranger = other.users["Eve"]
    assert (await answer(stranger), await _refused(game, stranger)) == (403, 4003)
    old = signed(ben, lasts=-timedelta(seconds=1))
    assert await _refused(game, ben, old) == 4003
    assert await _refused(game, ben, "not-a-token") == 4003

    await in_db(PlayerRole.objects.filter(game=game, user=ben).delete)()
    assert (await answer(ben), await _refused(game, ben)) == (403, 4003)


def _another_table() -> Seated:
    return seat_game({"Eve": "Seer", "Flo": "Werewolf", "Gil": "Robber"})


@pytest.mark.parametrize("options", [b"&at=none", b"&at=none&actions=1"])
async def test_an_account_switched_off_cannot_subscribe_to_game_updates(
    options: bytes,
) -> None:
    game, users, _host = await in_db(_seat)(FOUR, Phase.DISCUSSION, 0)
    ben = users["Ben"]
    await in_db(User.objects.filter(pk=ben.pk).update)(is_active=False)
    assert (await in_db(_read)(game, ben)).status_code == 401
    socket = dialled(_path(game), signed(ben), options)
    assert await socket.connect(timeout=10) == (False, 4003)
    await socket.disconnect()


async def test_a_player_taken_out_while_the_socket_opens_gets_no_view() -> None:
    """In the game when the socket is let in, out of it when the view is built: the
    read's own check is asked again, not the socket's earlier one."""
    game, users, _host = await in_db(_seat)(FOUR, Phase.DISCUSSION, 0)
    ben = users["Ben"]
    read = beat.token

    def then_removed(game_id: Any) -> Any:
        token = read(game_id)
        PlayerRole.objects.filter(game=game, user=ben).delete()
        return token

    with patch.object(beat, "token", then_removed):
        socket = dialled(_path(game), signed(ben), b"&at=none")
        assert _kinds(await up_to_the_beat(socket)) == ["beat"]
    await socket.disconnect()


async def test_a_view_of_someone_else_never_leaves_the_socket() -> None:
    game, users, _host = await in_db(_seat)(FOUR, Phase.DISCUSSION, 0)
    ana, ben = users["Ana"], users["Ben"]
    read = me.read
    with patch.object(me, "read", lambda game_id, _user: read(game_id, ana)):
        assert "me" not in _kinds(await _opened(game, ben, b"&at=none"))


class Phone:
    """What the app holds: it takes a view only of a later stage than its own, and would
    have to read over HTTP when an event or a beat is ahead of what it holds."""

    def __init__(self, at: str) -> None:
        self.at = at
        self.reads: list[str] = []

    def hear(self, frame: dict[str, Any]) -> None:
        kind = frame["type"]
        if kind == "me":
            view = frame["me"]
            if protocol.is_later(view["phase"], view["current_wave"], than=self.at):
                self.at = f"{view['phase']}.{view['current_wave']}"
        elif kind == "beat" and "phase" in frame:
            if protocol.is_later(frame["phase"], frame["window"], than=self.at):
                self.reads.append("beat")
        elif kind == "phase_change" and protocol.is_later(
            frame["phase"], 0, than=self.at
        ):
            self.reads.append("phase_change")


def _open_the_vote(game_id: Any) -> None:
    with transaction.atomic():
        game = Game.objects.select_for_update().get(id=game_id)
        if game.phase == Phase.DISCUSSION:
            voting.transition_to_voting(game)


MOMENTS = {
    "before the token is read": (beat, "token", "before"),
    "between the token and the view": (beat, "token", "after"),
    "after the view's game is read": (me, "lazy_repair", "after"),
    "as the view is rendered": (own_view, "as_http", "before"),
    "after the view is built": (me, "read", "after"),
}


@pytest.mark.parametrize("moment", list(MOMENTS))
@pytest.mark.parametrize("at", ["none", "night.2", "discussion.0"])
async def test_a_stage_opening_while_the_socket_opens_is_never_missed(
    moment: str, at: str
) -> None:
    game, users, _host = await in_db(_seat)(FOUR, Phase.DISCUSSION, 0)
    where, name, side = MOMENTS[moment]
    real = getattr(where, name)
    happened = []

    def around(*args: Any, **kwargs: Any) -> Any:
        if side == "before":
            _once()
        out = real(*args, **kwargs)
        if side == "after":
            _once()
        return out

    def _once() -> None:
        if not happened:
            happened.append(True)
            _open_the_vote(game.id)

    ben = users["Ben"]
    phone = Phone(at)
    with patch.object(where, name, around):
        socket = dialled(_path(game), signed(ben), f"&at={at}".encode())
        frames = await up_to_the_beat(socket)
    if not happened:  # nothing was built: the stage opens once the socket is open
        await in_db(_open_the_vote)(game.id)
    frames += await up_to_a_mark(socket, player_group(game.id, ben.id))
    for frame in frames:
        phone.hear(frame)
    assert phone.at == "voting.0"
    assert phone.reads == [], "the news came without a read"
    await socket.disconnect()


async def test_an_older_view_still_queued_changes_nothing() -> None:
    """A view of the stage before, put on the player's group while the socket opens,
    arrives after the newer one: the phone keeps the newer."""
    game, users, _host = await in_db(_seat)(FOUR, Phase.DISCUSSION, 0)
    ben = users["Ben"]
    older = await in_db(me.read_me)(game.id, ben)
    await in_db(_open_the_vote)(game.id)
    read = me.read

    def with_an_older_one_queued(game_id: Any, user: User) -> me.MyRead:
        from asgiref.sync import async_to_sync

        layer = get_channel_layer()
        assert layer is not None
        async_to_sync(layer.group_send)(
            player_group(game_id, user.id), {"type": "own.view", "me": older}
        )
        return read(game_id, user)

    with patch.object(me, "read", with_an_older_one_queued):
        heard = await _opened(game, ben, b"&at=night.2")
    stages = [f["me"]["phase"] for f in heard if f["type"] == "me"]
    assert stages == ["voting", "discussion"]
    phone = Phone("night.2")
    for frame in heard:
        phone.hear(frame)
    assert phone.at == "voting.0"


async def test_a_phone_back_after_the_table_dealt_again_hears_its_finished_game(
    settings,
) -> None:
    """The first game's socket tells the first game: its view, its results, and a beat
    that says the table moved on. Nothing of the game now running."""
    settings.DEBUG = True  # lets the deal take a fixed seed
    table = await in_db(Table)()
    first = await in_db(table.play_to_results)(seed=11)
    await in_db(table.play_again)()
    dealt = await in_db(table.start)(seed=12)
    user = await in_db(User.objects.get)(id=table.ids[1])
    game = await in_db(Game.objects.get)(id=first)
    heard = await _opened(game, user, b"&at=voting.0")
    assert heard[0]["me"]["game_id"] == first
    assert heard[1]["type"] == "game_results"
    assert heard[2]["type"] == "beat" and heard[2]["moved_on"] is True
    assert dealt.data["game_id"] not in str(heard)


async def test_a_frame_that_says_at_is_still_refused() -> None:
    game, users, _host = await in_db(_seat)(FOUR, Phase.VOTING, 0)
    socket = dialled(_path(game), signed(users["Ana"]))
    await up_to_the_beat(socket)
    await socket.send_json_to({"at": "none"})
    frames = []
    while not frames or frames[-1]["type"] != "error":
        frames.append(await socket.receive_json_from(timeout=10))
    assert "me" not in _kinds(frames)
    await socket.disconnect()


@pytest.mark.parametrize("phase", [Phase.NIGHT, Phase.VOTING, Phase.RESULTS])
async def test_only_a_phone_that_is_behind_costs_anything_and_then_one_read(
    phase: str,
) -> None:
    """Nothing said, the same stage and what cannot be read: the very same queries and
    messages. Behind: those, and the queries of one ``GET /me/``; no message. At the end
    one query more, the table's "Play again" marks: the rest of the results is in what
    the view read."""
    window = 2 if phase == Phase.NIGHT else 0
    game, users, _host = await in_db(_seat)(FOUR, phase, window)
    ben = users["Ben"]
    kept = dialled(_path(game), signed(ben))  # the dead line the server still counts
    await up_to_the_beat(kept)

    async def opening(query: bytes) -> tuple[int, list[str]]:
        async with Trips() as trips:
            socket = dialled(_path(game), signed(ben), query)
            await up_to_the_beat(socket)
        await socket.disconnect()
        return len(trips.queries), trips.layer

    async with Trips() as reading:
        await in_db(me.read_me)(game.id, ben)
    plain = await opening(b"")
    assert len(reading.queries) > 0 < plain[0]
    for query in (f"&at={phase}.{window}".encode(), b"&at=results.0", b"&at=junk"):
        assert await opening(query) == plain, query
    marks = 1 if phase == Phase.RESULTS else 0
    behind = (plain[0] + len(reading.queries) + marks, plain[1])
    assert await opening(b"&at=none") == behind
    if phase != Phase.NIGHT:
        assert await opening(b"&at=night.0") == behind
    await kept.disconnect()


async def test_ten_phones_back_at_once_cost_ten_times_one() -> None:
    """No lock is held across the table and nothing is read per seat: a table of ten
    coming back together makes ten times one phone's queries, each its own view."""
    roles = {
        f"P{n}": role for n, role in enumerate([*FOUR.values()] * 2 + ["Mason"] * 2)
    }
    game, users, _host = await in_db(_seat)(roles, Phase.VOTING, 0)
    lines = [dialled(_path(game), signed(user)) for user in users.values()]
    for line in lines:
        await up_to_the_beat(line)

    async def back(query: bytes, people: list[User]) -> tuple[int, list[Any]]:
        sockets = [dialled(_path(game), signed(user), query) for user in people]
        async with Trips() as trips:
            heard = await asyncio.gather(*(up_to_the_beat(s) for s in sockets))
        for socket in sockets:
            await socket.disconnect()
        return len(trips.queries), heard

    everyone = list(users.values())
    for query in (b"", b"&at=voting.0", b"&at=night.2"):
        one, _heard = await back(query, everyone[:1])
        ten, heard = await back(query, everyone)
        assert ten == 10 * one, query
    assert [frames[0]["me"]["player_id"] for frames in heard] == [
        user.id for user in everyone
    ]
    for line in lines:
        await line.disconnect()
