"""A timer set from an open socket is sent, as on the live host.

Everything runs as there: the whole ASGI app, the queue backend, the host's own library
with its own search for a token. Only the network is replaced (``sent``), and the host's
wrapper stands in as ``Host``: it gives each request and handshake a token in its headers,
and in the library's context until a socket is accepted, no longer.
"""

import asyncio
import base64
import json
import logging
import time
from datetime import timedelta
from typing import Any

from django.utils import timezone

import httpx2
import pytest
from channels.db import database_sync_to_async
from channels.testing import HttpCommunicator, WebsocketCommunicator
from vercel import headers as host_headers
from vercel.oidc import token as host_library

from apps.core import queue_send, timers
from apps.core.consumers import LobbyConsumer
from apps.core.models import Lobby, LobbySocket, ScheduledTimer
from apps.onuw.consumers import GameConsumer
from apps.onuw.models import Game, Phase, PlayerRole, SocketPresence
from apps.onuw.protocol import stage_token
from config.asgi import application
from tests import timer_threads
from tests.onuw.seating import seat_game
from tests.sockets import heard, signed, up_to_the_beat

pytestmark = [
    pytest.mark.integration,
    pytest.mark.uses_timers,
    pytest.mark.django_db(transaction=True),
]

ROLES = {"Ana": "Seer", "Ben": "Werewolf", "Cid": "Villager"}
HOUR = 3600
LENGTHS = {
    "roles": {},
    "voting_seconds": 60,
    "discussion_seconds": 60,
    "night_wave_seconds": 60,
    "night_min_window_seconds": 0,
    "disconnect_grace_seconds": 30,
}


def host_token(lasts: float, mark: str = "a", project: str = "prj_ours") -> str:
    """A token as the host signs one, good for ``lasts`` seconds."""
    says = {"exp": time.time() + lasts, "mark": mark, "project_id": project}
    body = json.dumps(says).encode()
    return f"head.{base64.urlsafe_b64encode(body).decode().rstrip('=')}.signature"


class Host:
    """The host's wrapper (vercel_runtime): see the top of this file."""

    def __init__(self, token: str | None) -> None:
        self.token = token

    async def __call__(self, scope, receive, send):
        scope = dict(scope)
        if self.token:
            brought = (b"x-vercel-oidc-token", self.token.encode())
            scope["headers"] = [*scope["headers"], brought]
        host_headers.set_headers(host_headers.headers_from_asgi_scope(scope))

        async def wrapped(message):
            await send(message)
            if message["type"] == "websocket.accept":
                host_headers.set_headers(None)

        await application(scope, receive, wrapped)


@pytest.fixture
def sent(settings, monkeypatch):
    """What reached the queue: (the token it was signed with, the timer's key).
    ``refuse`` says which tokens the queue turns away, and with what."""
    settings.ONUW_TIMER_BACKEND = "vercel_queue"
    monkeypatch.setenv("VERCEL_REGION", "iad1")
    monkeypatch.setenv("VERCEL_DEPLOYMENT_ID", "dpl_test")
    monkeypatch.setenv("VERCEL_PROJECT_ID", "prj_ours")
    for name in ("VERCEL_OIDC_TOKEN", "VERCEL_QUEUE_TOKEN", "VERCEL_OIDC_TOKEN_FILE"):
        monkeypatch.delenv(name, raising=False)
    previous = timers.set_queue_sender(None)

    class Sent(list):
        refuse: dict
        held: list

        def keys(self):
            return [key for _token, key in self]

    out = Sent()
    out.refuse = {}
    out.held = []

    def network(request):
        token = request.headers["authorization"].removeprefix("Bearer ")
        if token in out.refuse:
            return httpx2.Response(out.refuse[token], json={})
        out.held.append(request.headers.get("vqs-retention-seconds"))
        out.append((token, json.loads(request.content)["key"]))
        return httpx2.Response(201, json={"messageId": "m"})

    real = httpx2.AsyncClient
    monkeypatch.setattr(
        httpx2,
        "AsyncClient",
        lambda *_a, **_k: real(transport=httpx2.MockTransport(network)),
    )
    host_library._clear_cached_oidc_token()
    queue_send.let_go()
    yield out
    host_library._clear_cached_oidc_token()
    queue_send.let_go()
    timers.set_queue_sender(previous)


async def dial(host, path, user, options=""):
    socket = WebsocketCommunicator(host, path)
    socket.scope["headers"] = [(b"origin", b"http://testserver")]
    socket.scope["query_string"] = f"token={signed(user)}{options}".encode()
    await up_to_the_beat(socket)
    return socket


async def seat(phase, host, wave=0, **lengths):
    """A game in ``phase`` with a phone's socket for everyone."""
    game, users, _ = await database_sync_to_async(seat_game)(
        ROLES, phase=phase, wave=wave, settings={**LENGTHS, **lengths}
    )
    path = f"/ws/game/{game.id}/"
    phones = {n: await dial(host, path, u, "&actions=1") for n, u in users.items()}
    return game, users, phones


async def tap(socket, kind, body):
    await socket.send_json_to({"type": "action", "id": 1, "kind": kind, "body": body})
    while True:
        frame = await heard(socket, timeout=10)
        if frame["type"] == "action_reply":
            assert frame["status"] == 200, frame
            return


async def all_ready(game, phones):
    body = {"ready": True, "asked": 1, "stage": stage_token(game)}
    for phone in phones.values():
        await tap(phone, "ready", body)


async def hang_up(phones):
    for phone in phones.values():
        await phone.disconnect()


async def row(key):
    return await ScheduledTimer.objects.filter(key=key).afirst()


async def until(true, seconds=10):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if await true():
            return
        await asyncio.sleep(0.05)
    raise AssertionError("it never came true")


async def test_the_last_ready_over_a_socket_sends_the_votes_timer(sent):
    token = host_token(HOUR)
    game, _, phones = await seat(Phase.DISCUSSION, Host(token))

    await all_ready(game, phones)

    await until(lambda: _published(f"{game.id}:voting"))
    assert (token, f"{game.id}:voting") in sent
    await hang_up(phones)


async def _published(key):
    found = await row(key)
    return found is not None and found.published_at is not None


async def test_the_last_choice_over_a_socket_sends_the_next_stages_timer(sent):
    game, users, phones = await seat(Phase.NIGHT, Host(host_token(HOUR)), wave=2)
    stage = stage_token(game)

    def choose(*picks):
        return {
            "action_type": "choose",
            "picks": list(picks),
            "chosen": 0,
            "stage": stage,
        }

    await tap(phones["Ben"], "action", choose({"center_index": 0}))
    await tap(phones["Ana"], "action", choose({"player_id": users["Ben"].id}))

    await until(lambda: _published(f"{game.id}:discussion"))
    await hang_up(phones)


@pytest.mark.parametrize("token", ["missing", "run out"])
async def test_a_stage_whose_timer_could_not_be_sent_still_ends_at_zero(
    token, sent, caplog
):
    """No token anywhere: this process keeps the timer and ends the vote itself, with no
    phone asking."""
    host = Host(None if token == "missing" else host_token(-10))
    game, _, phones = await seat(Phase.DISCUSSION, host, voting_seconds=3)

    await all_ready(game, phones)
    await until(lambda: _exists(f"{game.id}:voting"))
    kept = await row(f"{game.id}:voting")

    assert kept.published_at is None and sent == []
    assert await database_sync_to_async(timers.is_scheduled)(kept.key)

    await until(lambda: Game.objects.filter(id=game.id, phase=Phase.RESULTS).aexists())
    late = (timezone.now() - kept.due_at).total_seconds()
    assert late < 2, late
    assert "signature" not in caplog.text
    await hang_up(phones)


async def _exists(key):
    return await row(key) is not None


async def test_a_game_with_no_clock_is_told_of_a_drop_it_could_not_time(sent):
    """The closing line sets the dropped player's grace period. Unsent, it is kept, and
    the table no longer waits for them once it is over."""
    game, users, phones = await seat(
        Phase.VOTING, Host(None), voting_seconds=0, disconnect_grace_seconds=2
    )
    body = {"target_player_id": None, "lock": True, "asked": 1}
    for name in ("Ana", "Ben"):
        await tap(phones[name], "vote", {**body, "stage": stage_token(game)})

    await phones.pop("Cid").disconnect()

    await until(lambda: Game.objects.filter(id=game.id, phase=Phase.RESULTS).aexists())
    assert sent == []
    gone = await PlayerRole.objects.aget(game=game, user=users["Cid"])
    assert gone.disconnected_at is not None
    await hang_up(phones)


@pytest.mark.parametrize("token", [HOUR, None])
async def test_a_gone_host_hands_on_in_the_lobby_with_or_without_a_token(token, sent):
    host = Host(token and host_token(token))
    _, users, _ = await database_sync_to_async(seat_game)(ROLES, phase=Phase.RESULTS)
    await Lobby.objects.aupdate(
        status=Lobby.Status.WAITING,
        settings={**LENGTHS, "host_handover_seconds": 2},
    )
    lobby = await Lobby.objects.aget()
    path = f"/ws/lobby/{lobby.code}/"
    phones = {n: await dial(host, path, u) for n, u in users.items()}

    await phones.pop("Ana").disconnect()

    key = f"lobby:{lobby.id}:host"
    if token:
        await until(lambda: _published(key))
        assert key in sent.keys()
    else:
        await until(lambda: Lobby.objects.filter(acting_host__isnull=False).aexists())
        assert sent == []
    await hang_up(phones)


@pytest.mark.parametrize("place", ["lobby", "talk", "results"])
async def test_whoever_is_here_sends_a_gone_hosts_handover(place, sent):
    """The process that kept it is gone too: a friend's next beat, on any server, in the
    lobby, in the game or at the end board."""
    host = Host(host_token(HOUR))
    phase = Phase.DISCUSSION if place == "talk" else Phase.RESULTS
    game, users, _ = await database_sync_to_async(seat_game)(ROLES, phase=phase)
    lobby = await Lobby.objects.aget()
    key = f"lobby:{lobby.id}:host"
    where = f"lobby/{lobby.code}" if place == "lobby" else f"game/{game.id}"
    ben = await dial(host, f"/ws/{where}/", users["Ben"])
    await ScheduledTimer.objects.acreate(
        key=key,
        token="left",
        job="host_handover",
        params={"lobby_id": lobby.id},
        due_at=timezone.now() + timedelta(seconds=30),
        scheduled_at=timezone.now() - timedelta(seconds=6),
    )
    sockets = LobbySocket if place == "lobby" else SocketPresence
    consumer: Any = LobbyConsumer() if place == "lobby" else GameConsumer()
    consumer.channel_name = await sockets.objects.values_list(
        "channel_name", flat=True
    ).aget()
    consumer.scope = {"user": users["Ben"]}
    consumer.user_id = users["Ben"].id
    consumer.game_id = str(game.id)
    consumer.lobby_code = lobby.code

    await database_sync_to_async(consumer._beat_work)()

    assert key in sent.keys()
    await ben.disconnect()


async def test_a_line_opened_long_ago_sends_with_the_token_a_later_request_brought(
    sent,
):
    """Only long-open sockets, and their token runs out: the next request or handshake
    brings one, whoever makes it."""
    host = Host(host_token(4))
    game, users, phones = await seat(Phase.DISCUSSION, host)
    host.token = newer = host_token(HOUR, "newer")
    await over_http(host, game, users["Ana"])

    await all_ready(game, phones)

    await until(lambda: _published(f"{game.id}:voting"))
    assert (newer, f"{game.id}:voting") in sent
    await hang_up(phones)


async def over_http(host, game, user):
    asks = HttpCommunicator(
        host,
        "GET",
        f"/api/onuw/games/{game.id}/me/",
        headers=[
            (b"host", b"testserver"),
            (b"authorization", f"Bearer {signed(user)}".encode()),
        ],
    )
    answer = await asks.get_response(timeout=10)
    assert answer["status"] == 200
    assert b"signature" not in answer["body"]


async def test_another_server_sends_what_one_could_not_and_its_time_stands(sent):
    """The process that kept the timer is gone. A read anywhere sends the same timer, due
    when it was: the clock the table sees does not move."""
    host = Host(None)
    game, users, phones = await seat(Phase.DISCUSSION, host, voting_seconds=12)
    await all_ready(game, phones)
    await until(lambda: _exists(f"{game.id}:voting"))
    kept = await row(f"{game.id}:voting")
    await game.arefresh_from_db()
    timers._cancel_thread(kept.key)
    await ScheduledTimer.objects.filter(pk=kept.pk).aupdate(
        scheduled_at=timezone.now() - timedelta(seconds=6)
    )

    host.token = host_token(HOUR)
    await over_http(host, game, users["Ana"])

    now_sent = await row(kept.key)
    assert kept.key in sent.keys()
    assert (now_sent.token, now_sent.due_at) == (kept.token, kept.due_at)
    assert now_sent.published_at is not None
    ends = await Game.objects.values_list("phase_deadline", flat=True).aget(id=game.id)
    assert ends == game.phase_deadline
    await hang_up(phones)


class TestTheKeptToken:
    def test_an_older_one_never_replaces_a_newer(self, sent):
        newer, older = host_token(HOUR, "n"), host_token(HOUR / 2, "o")
        queue_send.keep(newer)
        queue_send.keep(older)
        assert queue_send.usable()[0] == newer
        queue_send.let_go(older)
        assert queue_send.usable()[0] == newer

    def test_one_made_for_another_project_is_not_kept(self, sent):
        queue_send.keep(host_token(HOUR, project="prj_theirs"))
        assert queue_send.usable() == []

    def test_nor_is_it_sent_with_when_there_is_no_other(self, sent):
        """The library by itself would take it from the request it came with."""
        theirs = host_token(HOUR, project="prj_theirs")
        host_headers.set_headers({"x-vercel-oidc-token": theirs})
        try:
            timers.schedule("game:1:x", 60, "presence_check", {})
        finally:
            host_headers.set_headers(None)
        assert sent == []
        assert timer_threads.armed("game:1:x")

    @pytest.mark.parametrize("odd", ["\xe9", " ", "\r\n"])
    def test_forged_ones_cost_a_table_nothing(self, odd, sent):
        """More of them than are kept, each said to outlast ours, which every other
        request brings again."""
        ours = host_token(HOUR)
        for n in range(20):
            forged = host_token(1000 * HOUR, f"forged {n}")
            sent.refuse[forged] = [400, 401, 403, 431][n % 4]
            queue_send.keep(forged)
            queue_send.keep(forged + odd)
            queue_send.keep(ours)

        timers.schedule("game:1:x", 60, "presence_check", {})

        assert sent == [(ours, "game:1:x")]
        assert ScheduledTimer.objects.get().published_at is not None
        assert queue_send.usable()[-1] == ours

    def test_a_message_the_queue_will_not_have_costs_no_token(self, sent):
        ours = host_token(HOUR)
        queue_send.keep(ours)
        sent.refuse[ours] = 400
        timers.schedule("game:1:x", 60, "presence_check", {})
        assert timer_threads.armed("game:1:x")
        assert queue_send.usable() == [ours]

    @pytest.mark.parametrize("unnamed", ["by the host", "in the token"])
    def test_with_no_project_to_compare_it_is_kept_and_said_once(
        self, unnamed, sent, monkeypatch, caplog
    ):
        """Better than a table whose clocks, set from an open socket, never fire."""
        queue_send._say_nothing_to_compare.cache_clear()
        if unnamed == "by the host":
            monkeypatch.delenv("VERCEL_PROJECT_ID")
        named = "prj_ours" if unnamed == "by the host" else ""
        token = host_token(HOUR, project=named)
        for _ in range(2):
            queue_send.let_go()
            queue_send.keep(token)
        timers.schedule("game:1:x", 60, "presence_check", {})
        assert sent == [(token, "game:1:x")]
        said = [r.message for r in caplog.records if "VERCEL_PROJECT_ID" in r.message]
        assert len(said) == 1 and token not in caplog.text

    def test_a_far_off_timer_is_held_until_it_is_due(self, sent):
        queue_send.keep(host_token(HOUR))
        day = 24 * HOUR
        for delay in (60, 6 * day):
            timers.send_message("k", "t", delay)
        assert sent.held == [None, str(7 * day)]

    def test_a_busy_queue_costs_no_token(self, sent):
        ours = host_token(HOUR)
        queue_send.keep(ours)
        for trouble in (429, 500, 503):
            sent.refuse[ours] = trouble
            timers.schedule("game:1:x", 60, "presence_check", {})
            assert timer_threads.armed("game:1:x")
            assert queue_send.usable()[-1] == ours

    def test_one_with_little_time_left_is_still_used(self, sent):
        """The library by itself gives up a quarter of an hour early."""
        queue_send.keep(host_token(60))
        timers.send_message("k", "t", 0)
        assert sent.keys() == ["k"]

    @pytest.mark.parametrize("odd", ["", "a.b", "a.!.c", "a.e30.c", "a.bnVsbA.c"])
    def test_what_is_no_token_is_not_kept(self, odd, sent):
        queue_send.keep(odd)
        assert queue_send.usable() == []

    def test_one_the_queue_refuses_is_let_go_and_named_nowhere(self, sent, caplog):
        refused = host_token(HOUR)
        sent.refuse[refused] = 401
        queue_send.keep(refused)
        caplog.set_level(logging.DEBUG)

        timers.schedule("game:1:x", 60, "presence_check", {})

        assert queue_send.usable() == []
        assert "Could not send timer game:1:x" in caplog.text
        assert refused not in caplog.text and "signature" not in caplog.text
        assert timer_threads.armed("game:1:x")
        queue_send.keep(host_token(HOUR, "next"))
        ScheduledTimer.objects.update(scheduled_at=timezone.now() - timedelta(0, 6))
        assert timers.sweep() == 1
