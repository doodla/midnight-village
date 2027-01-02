"""The four negotiated game POSTs, on signed sockets through the ASGI router."""

from __future__ import annotations

import asyncio
import json
import threading
from contextlib import AsyncExitStack, asynccontextmanager
from unittest.mock import patch

from django.test import override_settings

import pytest
from channels.db import database_sync_to_async
from channels.testing import HttpCommunicator
from rest_framework_simplejwt.exceptions import ExpiredTokenError

from apps.core import failures
from apps.core.models import User
from apps.observe.models import ServerCount
from apps.onuw import game_presence, socket_actions
from apps.onuw.consumers import GameConsumer
from apps.onuw.groups import player_group
from apps.onuw.models import Phase, PlayerRole, SocketPresence
from apps.onuw.protocol import stage_token
from config.asgi import application
from tests.onuw.seating import seat_game
from tests.sockets import dialled, heard, news_so_far, signed, up_to_the_beat

pytestmark = [pytest.mark.integration, pytest.mark.django_db(transaction=True)]

ROLES = {"Ana": "Seer", "Ben": "Werewolf", "Cid": "Robber"}


@asynccontextmanager
async def phone(game, user, options=b"&actions=1"):
    socket = dialled(f"/ws/game/{game.id}/", signed(user), options)
    await up_to_the_beat(socket)
    try:
        if options == b"&actions=1":
            assert await heard(socket) == {"type": "actions", "version": 1}
        await news_so_far(socket, player_group(game.id, user.id))
        yield socket
    finally:
        await socket.disconnect()


def action(kind, body, number=1):
    return {"type": "action", "id": number, "kind": kind, "body": body}


async def send(socket, frame):
    """The answer to ``frame``, whatever else the table says before it."""
    await socket.send_json_to(frame)
    while True:
        reply = await heard(socket)
        if reply["type"] in ("action_reply", "error", "pong"):
            return reply


async def counted():
    """What the server has counted of its own failures, once it has finished."""
    await asyncio.gather(*failures._telling)
    return [row async for row in ServerCount.objects.values_list("word", "n")]


async def over_http(game, user, frame):
    # Exercise the deployed ASGI handler, including middleware and DRF rendering.
    data = json.dumps(frame["body"]).encode()
    client = HttpCommunicator(
        application,
        "POST",
        f"/api/onuw/games/{game.id}/{frame['kind']}/",
        body=data,
        headers=[
            (b"host", b"testserver"),
            (b"authorization", f"Bearer {signed(user)}".encode()),
            (b"content-type", b"application/json"),
            (b"content-length", str(len(data)).encode()),
        ],
    )
    response = await client.get_response()
    await client.wait()
    headers = {name.lower() for name, _ in response["headers"]}
    assert {b"server-now", b"server-timing"} <= headers
    return {
        "type": "action_reply",
        "id": frame["id"],
        "status": response["status"],
        "body": json.loads(response["body"]),
    }


@pytest.mark.parametrize(
    ("phase", "kind", "body"),
    [
        (Phase.VOTING, "vote", {"lock": True, "target_player_id": None, "asked": 2}),
        (Phase.DISCUSSION, "ready", {"ready": True, "asked": 8}),
        (Phase.DISCUSSION, "night-results/seen", {"seen": 1}),
        (Phase.NIGHT, "action", {"action_type": "choose", "chosen": 0}),
    ],
)
async def test_only_sender_gets_reply_and_retry_by_http_agrees(phase, kind, body):
    game, users, ana = await database_sync_to_async(seat_game)(
        ROLES, phase=phase, wave=2 if phase == Phase.NIGHT else 0
    )
    if kind != "night-results/seen":
        body = {**body, "stage": stage_token(game)}
    if kind == "action":
        body["picks"] = [{"player_id": users["Ben"].id}]
    frame = action(kind, body)
    async with phone(game, ana) as one, phone(game, users["Ben"]) as other:
        await news_so_far(one, player_group(game.id, ana.id))
        reply = await send(one, frame)
        assert reply.get("status") == 200, reply
        if kind == "action":
            assert reply["body"]["night_results"]
        assert reply == await over_http(game, ana, frame)
        events = await news_so_far(other, player_group(game.id, users["Ben"].id))
        assert all(event["type"] in ("progress", "player_presence") for event in events)


async def test_an_earlier_vote_cannot_undo_a_newer_one_even_on_another_transport():
    game, users, ana = await database_sync_to_async(seat_game)(
        ROLES, phase=Phase.VOTING
    )
    body = {
        "stage": stage_token(game),
        "target_player_id": users["Ben"].id,
        "lock": True,
    }
    async with phone(game, ana) as socket:
        newest = action("vote", {**body, "asked": 9})
        assert (await over_http(game, ana, newest))["status"] == 200
        await news_so_far(socket, player_group(game.id, ana.id))
        late = action("vote", {**body, "asked": 8, "target_player_id": None}, 2)
        reply = await send(socket, late)
        assert reply == await over_http(game, ana, late)
        assert reply["status"] == 409 and reply["body"]["code"] == "stale_request"
        assert await send(socket, newest) == await over_http(game, ana, newest)
        row = await PlayerRole.objects.aget(game=game, user=ana)
        assert row.has_acted and row.vote_target_id == users["Ben"].id


@pytest.mark.parametrize("options", [b"", b"&actions=2", b"&actions=1&actions=1"])
async def test_without_negotiation_the_same_action_is_ignored(options):
    game, _, ana = await database_sync_to_async(seat_game)(
        ROLES, phase=Phase.DISCUSSION
    )
    async with phone(game, ana, options) as socket:
        frame = action("ready", {"stage": stage_token(game), "ready": True, "asked": 8})
        assert (await send(socket, frame))["type"] == "error"
        assert not (await PlayerRole.objects.aget(game=game, user=ana)).phase_ready


async def test_invalid_frames_and_arbitrary_routes_never_act_or_close_the_socket():
    game, _, ana = await database_sync_to_async(seat_game)(
        ROLES, phase=Phase.DISCUSSION
    )
    frame = action("ready", {"stage": stage_token(game), "ready": True, "asked": 8})
    async with phone(game, ana) as socket:
        for bad in (
            {"id": True},
            {"id": 0},
            {"id": 2**53},
            {"kind": "end-discussion"},
            {"kind": []},
            {"user_id": ana.id},
            {"body": []},
            {"type": "player.left"},
        ):
            assert (await send(socket, {**frame, **bad}))["type"] == "error"
        for text in ("{", "[" * 5000, "x" * 16385):
            await socket.send_to(text_data=text)
            assert (await heard(socket))["type"] == "error"
        await socket.send_to(bytes_data=b"{}")
        assert (await heard(socket))["type"] == "error"
        for bad in ({"stage": "old", "ready": True, "asked": 9}, {"ready": True}):
            assert (await send(socket, action("ready", bad)))["status"] in (400, 409)
        assert not (await PlayerRole.objects.aget(game=game, user=ana)).phase_ready
        assert (await send(socket, frame))["status"] == 200


async def test_authentication_and_membership_are_checked_after_the_socket_opens():
    game, _, ana = await database_sync_to_async(seat_game)(
        ROLES, phase=Phase.DISCUSSION
    )
    frame = action("ready", {"stage": stage_token(game), "ready": True, "asked": 8})
    async with phone(game, ana) as socket:
        with patch(
            "rest_framework_simplejwt.tokens.AccessToken.check_exp",
            side_effect=ExpiredTokenError("expired"),
        ):
            assert (await send(socket, frame))["status"] == 401
        await User.objects.filter(pk=ana.id).aupdate(is_active=False)
        assert (await send(socket, frame))["status"] == 401
        assert not (await PlayerRole.objects.aget(game=game, user=ana)).phase_ready
        await User.objects.filter(pk=ana.id).aupdate(is_active=True)
        await PlayerRole.objects.filter(game=game, user=ana).adelete()
        assert (await send(socket, frame))["status"] == 403


async def test_server_switch_suppresses_capability_and_does_not_affect_http():
    game, _, ana = await database_sync_to_async(seat_game)(
        ROLES, phase=Phase.DISCUSSION
    )
    frame = action("ready", {"stage": stage_token(game), "ready": True, "asked": 8})
    with override_settings(ONUW_SOCKET_ACTIONS=False):
        socket = dialled(f"/ws/game/{game.id}/", signed(ana), b"&actions=1")
        await up_to_the_beat(socket)
        try:
            events = await news_so_far(socket, player_group(game.id, ana.id))
            assert not any(event["type"] == "actions" for event in events)
            assert (await send(socket, frame))["type"] == "error"
            assert not (await PlayerRole.objects.aget(game=game, user=ana)).phase_ready
            assert (await over_http(game, ana, frame))["status"] == 200
        finally:
            await socket.disconnect()


async def test_only_ordered_votes_and_ready_and_only_confirmed_night_choices():
    game, _, ana = await database_sync_to_async(seat_game)(ROLES, phase=Phase.VOTING)
    async with phone(game, ana) as socket:
        for kind, body in (
            ("vote", {"target_player_id": None, "lock": True}),
            ("ready", {"ready": True}),
        ):
            for missing in ({}, {"asked": None}):
                frame = action(kind, {**body, **missing, "stage": stage_token(game)})
                assert (await send(socket, frame))["status"] == 400
        pick = action(
            "action",
            {
                "stage": stage_token(game),
                "action_type": "pick",
                "chosen": 0,
                "picks": [],
                "asked": 2,
            },
        )
        assert (await send(socket, pick))["status"] == 400
        assert not (await PlayerRole.objects.aget(game=game, user=ana)).has_acted


async def test_failure_is_private_and_socket_can_still_answer():
    game, _, ana = await database_sync_to_async(seat_game)(
        ROLES, phase=Phase.DISCUSSION
    )
    frame = action("ready", {"stage": stage_token(game), "ready": True, "asked": 8})
    async with phone(game, ana) as socket:
        with patch(
            "apps.onuw.views_play.set_ready", side_effect=RuntimeError("internal")
        ):
            reply = await send(socket, frame)
            assert reply["status"] == 500 and "internal" not in str(reply)
        assert (await send(socket, frame))["status"] == 200
    assert await counted() == [("request_failed", 1)]


async def test_a_tap_that_fails_on_the_socket_is_counted_in_the_database():
    game, _, ana = await database_sync_to_async(seat_game)(
        ROLES, phase=Phase.DISCUSSION
    )
    frame = action("ready", {"stage": stage_token(game), "ready": True, "asked": 8})
    async with phone(game, ana) as socket:
        with patch.object(socket_actions, "_post", side_effect=RuntimeError("ours")):
            assert (await send(socket, frame))["status"] == 500
        assert await counted() == [("request_failed", 1)]


async def test_eight_concurrent_voters_with_identical_http_fallback_reveal_once():
    """One copy may arrive after the reveal. The other must have counted."""
    roles = {str(i): "Werewolf" if i < 2 else "Villager" for i in range(8)}
    game, users, _ = await database_sync_to_async(seat_game)(roles, phase=Phase.VOTING)
    seats = list(users.values())
    async with AsyncExitStack() as stack:
        sockets = [await stack.enter_async_context(phone(game, user)) for user in seats]

        events = [[] for _ in seats]

        async def vote(seat):
            socket = sockets[seat]
            frame = action(
                "vote",
                {
                    "stage": stage_token(game),
                    "target_player_id": seats[(seat + 1) % 8].id,
                    "lock": True,
                    "asked": 7,
                },
                seat + 1,
            )

            async def on_socket():
                await socket.send_json_to(frame)
                while True:
                    event = await heard(socket, timeout=10)
                    events[seat].append(event)
                    if event["type"] == "action_reply":
                        assert event["id"] == frame["id"]
                        return event

            replies = await asyncio.gather(
                on_socket(), over_http(game, seats[seat], frame)
            )
            assert 200 in [reply["status"] for reply in replies]
            for reply in replies:
                assert reply["status"] == 200 or (
                    reply["status"] == 409 and reply["body"]["code"] == "wrong_stage"
                )

        await asyncio.gather(*(vote(i) for i in range(8)))
        for i, socket in enumerate(sockets):
            events[i].extend(
                await news_so_far(socket, player_group(game.id, seats[i].id))
            )
            kinds = [event["type"] for event in events[i]]
            assert kinds.count("action_reply") == kinds.count("vote_reveal") == 1
        await game.arefresh_from_db()
        assert game.phase == Phase.RESULTS
        assert [
            row.vote_target_id async for row in game.player_roles.order_by("seat")
        ] == [user.id for user in seats[1:] + seats[:1]]


async def test_voting_and_pings_work_while_registration_is_blocked():
    """Wait for a real vote reply before unblocking the registration worker."""
    game, users, ana = await database_sync_to_async(seat_game)(
        ROLES, phase=Phase.VOTING
    )
    started, release = asyncio.Event(), threading.Event()
    loop = asyncio.get_running_loop()
    register = game_presence.register_connection

    def stall(*args):
        loop.call_soon_threadsafe(started.set)
        assert release.wait(10)
        return register(*args)

    with patch.object(game_presence, "register_connection", stall):
        async with phone(game, ana) as socket:
            try:
                await asyncio.wait_for(started.wait(), 3)
                assert await send(socket, {"type": "ping"}) == {"type": "pong"}
                invalid = await send(socket, {"type": "ping", "id": 1})
                assert invalid["type"] == "error"
                vote = action(
                    "vote",
                    {
                        "stage": stage_token(game),
                        "target_player_id": users["Ben"].id,
                        "lock": True,
                        "asked": 10,
                    },
                )
                assert (await send(socket, vote))["status"] == 200
                row = await PlayerRole.objects.aget(game=game, user=ana)
                assert row.has_acted and row.vote_target_id == users["Ben"].id
            finally:
                release.set()
    assert not await SocketPresence.objects.filter(game=game, user=ana).aexists()


async def test_failed_registration_closes_the_negotiated_socket_and_cleans_up():
    game, _, ana = await database_sync_to_async(seat_game)(ROLES, phase=Phase.VOTING)
    register = game_presence.register_connection

    def fail(*args):
        register(*args)
        raise RuntimeError("registration broke after writing")

    with patch.object(game_presence, "register_connection", fail):
        socket = dialled(f"/ws/game/{game.id}/", signed(ana), b"&actions=1")
        await up_to_the_beat(socket)
        assert (await heard(socket))["type"] == "actions"
        while True:
            message = await socket.receive_output(timeout=3)
            if message["type"] == "websocket.close":
                # The ASGI test client accepts 1011 but Daphne rejects it.
                assert message["code"] == 4011
                break
        await socket.disconnect()
    assert not await SocketPresence.objects.filter(game=game, user=ana).aexists()
    assert await counted() == [("socket_failed", 1)]


@pytest.mark.parametrize("breaks", [False, True])
async def test_a_phone_that_left_while_joining_is_no_failed_socket(breaks):
    game, _, ana = await database_sync_to_async(seat_game)(ROLES, phase=Phase.VOTING)
    started, release = asyncio.Event(), threading.Event()
    loop = asyncio.get_running_loop()
    register = game_presence.register_connection
    wait_for_join = GameConsumer._wait_for_join

    async def let_go(consumer):
        release.set()  # the registration ends after the phone has left
        await wait_for_join(consumer)

    def stall(*args):
        loop.call_soon_threadsafe(started.set)
        assert release.wait(10)
        if breaks:
            raise RuntimeError("registration broke")
        return register(*args)

    with (
        patch.object(game_presence, "register_connection", stall),
        patch.object(GameConsumer, "_wait_for_join", let_go),
    ):
        socket = dialled(f"/ws/game/{game.id}/", signed(ana), b"&actions=1")
        try:
            await up_to_the_beat(socket)
            assert (await heard(socket))["type"] == "actions"
            await asyncio.wait_for(started.wait(), 3)
            await socket.disconnect(timeout=5)
        finally:
            release.set()
    assert not await SocketPresence.objects.filter(game=game, user=ana).aexists()
    assert await counted() == []


async def test_missed_vote_reaches_its_player_before_the_first_offer():
    game, users, _ = await database_sync_to_async(seat_game)(ROLES, phase=Phase.VOTING)
    ben = users["Ben"]
    socket = dialled(f"/ws/game/{game.id}/", signed(ben), b"&actions=1&at=discussion.0")
    try:
        opening = await up_to_the_beat(socket)
        assert [event["type"] for event in opening] == ["me", "beat"]
        assert opening[0]["me"]["player_id"] == ben.id
        assert opening[0]["me"]["stage"] == stage_token(game)
        assert (await heard(socket))["type"] == "actions"
    finally:
        await socket.disconnect()


async def test_cancelled_while_joining_drains_registration_before_removing_the_row():
    game, _, ana = await database_sync_to_async(seat_game)(ROLES, phase=Phase.VOTING)
    started, release = asyncio.Event(), threading.Event()
    loop = asyncio.get_running_loop()
    register = game_presence.register_connection

    def stall(*args):
        loop.call_soon_threadsafe(started.set)
        assert release.wait(10)
        return register(*args)

    with patch.object(game_presence, "register_connection", stall):
        socket = dialled(f"/ws/game/{game.id}/", signed(ana), b"&actions=1")
        try:
            await up_to_the_beat(socket)
            assert (await heard(socket))["type"] == "actions"
            await asyncio.wait_for(started.wait(), 3)
            socket.future.cancel()
            await asyncio.sleep(0)
        finally:
            release.set()
        with pytest.raises(asyncio.CancelledError):
            await socket.future
    assert not await SocketPresence.objects.filter(game=game, user=ana).aexists()
