"""A tap that worked is answered as done, whether or not its message could be sent.

The deal, a settings change, a join and a leave each tell the table over the sockets
once they have committed. When that send fails, the change has still happened: an error
would have the phone say "Not sent." about it, and its "Try again" would be refused.
So nothing sends for itself: every message goes through ``apps.core.effects``, which
sends after the commit and logs what it could not send.

Real commits, the real views, and a channel layer whose sends can be made to fail; for a
Redis that says nothing, the live layer itself.
"""

from __future__ import annotations

import ast
import socket
import time
from pathlib import Path
from typing import Any

from django.db import connections
from django.test import override_settings
from django.urls import reverse

import pytest
from channels.layers import InMemoryChannelLayer
from rest_framework.test import APIClient

import apps
from apps.core import channel_layer
from apps.core.models import Lobby, LobbyMember, User
from apps.onuw.models import Game

pytestmark = pytest.mark.integration

ROLES = {"Werewolf": 2, "Seer": 1, "Robber": 1, "Villager": 2}
APPS = Path(apps.__path__[0])
# The only modules that send: the after-commit effects, and the layer they send with.
SENDERS = {"core/effects.py", "core/channel_layer.py"}


class Layer(InMemoryChannelLayer):
    """Remembers every message, and which were sent before the tap's change was
    committed; or fails every send while ``down``."""

    down = False
    sent: list[tuple[str, dict[str, Any]]] = []
    too_early: list[str] = []
    # The tap's own: a send runs in another thread, where ``connection`` is a new one.
    database: Any = None

    async def group_send(self, group: str, message: dict[str, Any]) -> None:
        if Layer.database.in_atomic_block:
            Layer.too_early.append(message["type"])
        if Layer.down:
            raise ConnectionError("the message store does not answer")
        Layer.sent.append((group, message))


@pytest.fixture
def layer():
    Layer.down, Layer.sent, Layer.too_early = False, [], []
    Layer.database = connections["default"]
    backend = f"{Layer.__module__}.{Layer.__qualname__}"
    with override_settings(CHANNEL_LAYERS={"default": {"BACKEND": backend}}):
        yield Layer


class Table:
    """Ada's table with Bo and Cy; Dee has not joined."""

    def __init__(self) -> None:
        self.users = {
            name: User.objects.create_user(username=name, display_name=name.title())
            for name in ("ada", "bo", "cy", "dee")
        }
        self.lobby = Lobby.objects.create(
            host=self.users["ada"], game_type="onuw", settings={"roles": ROLES}
        )
        for name in ("ada", "bo", "cy"):
            LobbyMember.objects.create(lobby=self.lobby, user=self.users[name])

    def tap(self, tap: str) -> Any:
        who, method, view, body = TAPS[tap]
        client = APIClient(raise_request_exception=False)
        client.force_authenticate(user=self.users[who])
        url = reverse(view, kwargs={"code": self.lobby.code})
        return getattr(client, method)(url, body, format="json")

    def state(self) -> dict[str, Any]:
        lobby = Lobby.objects.get(pk=self.lobby.pk)
        members = lobby.players.values_list("user__username", flat=True)
        return {
            "host": lobby.host.username,
            "look": lobby.settings.get("card_look_seconds"),
            "members": list(members),
            "games": Game.objects.filter(lobby=lobby).count(),
        }


BEFORE = {"host": "ada", "look": None, "members": ["ada", "bo", "cy"], "games": 0}
TAPS: dict[str, tuple[str, str, str, dict[str, Any]]] = {
    "deal": ("ada", "post", "onuw:game-start", {}),
    "settings": (
        "ada",
        "patch",
        "core:lobby-detail",
        {"settings": {"card_look_seconds": 45}},
    ),
    "join": ("dee", "post", "core:lobby-join", {}),
    "owner leaves": ("ada", "post", "core:lobby-leave", {}),
    "guest leaves": ("bo", "post", "core:lobby-leave", {}),
}
# What each tap answers, what it changes, and the last thing the table is told.
DONE: dict[str, tuple[int, dict[str, Any], str]] = {
    "deal": (201, {"games": 1}, "game.started"),
    "settings": (200, {"look": 45}, "lobby.update"),
    "join": (200, {"members": ["ada", "bo", "cy", "dee"]}, "player.joined"),
    "owner leaves": (200, {"host": "bo", "members": ["bo", "cy"]}, "player.left"),
    "guest leaves": (200, {"members": ["ada", "cy"]}, "player.left"),
}


@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize("tap", TAPS)
class TestATapThatWorked:
    def test_is_answered_as_done_when_its_message_cannot_be_sent(self, layer, tap):
        table = Table()
        status, changed, _ = DONE[tap]
        layer.down = True

        reply = table.tap(tap)

        assert table.state() == {**BEFORE, **changed}, "the tap did not happen"
        assert reply.status_code == status

    def test_tells_the_table_last_of_all_what_happened(self, layer, tap):
        table = Table()
        status, _, last = DONE[tap]

        assert table.tap(tap).status_code == status

        to_lobby = [m for g, m in layer.sent if g == f"lobby_{table.lobby.code}"]
        assert [m["type"] for m in to_lobby].count(last) == 1
        assert layer.sent[-1] == (f"lobby_{table.lobby.code}", to_lobby[-1])
        assert to_lobby[-1]["type"] == last
        assert layer.too_early == [], "sent before the change was committed"


@pytest.fixture
def silent_redis(monkeypatch):
    """The live layer, to a Redis that lets it connect and never answers."""
    monkeypatch.setattr(channel_layer, "ANSWER_SECONDS", 1.0)
    monkeypatch.setattr(channel_layer, "SILENT_ANSWER_SECONDS", 0.05)
    live = channel_layer.BatchingRedisChannelLayer
    with socket.create_server(("127.0.0.1", 0)) as silent:
        config = {"hosts": [f"redis://127.0.0.1:{silent.getsockname()[1]}/0"]}
        backend = f"{live.__module__}.{live.__qualname__}"
        with override_settings(
            CHANNEL_LAYERS={"default": {"BACKEND": backend, "CONFIG": config}}
        ):
            yield


@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize("tap", ["join", "deal"])  # two tries to send, and four
def test_a_silent_redis_holds_a_tap_for_one_long_wait_however_much_it_sends(
    silent_redis, tap
):
    table = Table()
    status, changed, _ = DONE[tap]

    began = time.monotonic()
    reply = table.tap(tap)
    took = time.monotonic() - began

    assert reply.status_code == status
    assert table.state() == {**BEFORE, **changed}
    assert 1.0 <= took < 2.0


@pytest.mark.django_db(transaction=True)
def test_the_practice_players_a_tap_plays_add_no_wait_for_a_silent_redis(
    silent_redis, monkeypatch
):
    monkeypatch.setattr(channel_layer, "SILENT_ANSWER_SECONDS", 0.25)
    monkeypatch.setattr(channel_layer, "REQUEST_SECONDS", 2.0)
    table = Table()
    for name in ("bo", "cy"):
        LobbyMember.objects.filter(user=table.users[name]).delete()
    roles = {"Werewolf": 2, "Villager": 3, "Seer": 1, "Robber": 1, "Drunk": 1}
    roles |= {"Troublemaker": 1, "Insomniac": 1, "Minion": 1, "Mason": 2}
    table.lobby.settings = {"roles": roles, "card_look_seconds": 45}
    table.lobby.save()
    client = APIClient()
    client.force_authenticate(user=table.users["ada"])
    url = reverse("core:lobby-practice", kwargs={"code": table.lobby.code})
    memory = {"BACKEND": "channels.layers.InMemoryChannelLayer"}
    with override_settings(CHANNEL_LAYERS={"default": memory}):
        assert client.post(url, {"count": 9}, format="json").status_code == 200
    waits: list[float] = []
    send = channel_layer.BatchingRedisChannelLayer.group_send_many

    async def timed(self: Any, messages: Any) -> None:
        began = time.monotonic()
        try:
            await send(self, messages)
        finally:
            waits.append(time.monotonic() - began)

    monkeypatch.setattr(
        channel_layer.BatchingRedisChannelLayer, "group_send_many", timed
    )

    assert table.tap("deal").status_code == 201

    assert len(waits) > 9, "too few sends to prove it"
    assert 1.0 <= sum(waits) < 2.4  # 3.5 s if each waited its own short wait


def _sends(source: str) -> list[int]:
    """The lines that reach for a channel layer's send."""
    return [
        node.lineno
        for node in ast.walk(ast.parse(source))
        if isinstance(node, ast.Attribute)
        and node.attr in ("group_send", "group_send_many")
    ]


def test_only_the_after_commit_effects_send_to_a_group():
    files = {p.relative_to(APPS).as_posix(): p for p in APPS.rglob("*.py")}
    assert SENDERS <= set(files), "a sender moved: this test would check nothing"
    assert _sends(files["core/effects.py"].read_text()), "the search finds no send"

    direct = {
        name: lines
        for name, path in files.items()
        if name not in SENDERS and (lines := _sends(path.read_text()))
    }

    assert direct == {}, "send with apps.core.effects.send_after_commit instead"
