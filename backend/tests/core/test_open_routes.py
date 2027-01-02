"""Every route and socket, asked oddly: without an account and signed in.

Three rules, over every route the server has (a new route is checked the day it is added):

* A hostile body never makes the server fail: deep nesting, huge numbers, NaN,
  duplicate keys, a NUL character, bytes that are not UTF-8. Each answers below 500.
* Nothing a caller sends comes back to anyone without an account. Text sent to every
  route (and inside a speed summary, in every place a phone writes words) never
  appears in what any route answers without an account, nor in the owner's report:
  a route that keeps client input and serves it back openly fails here.
* Signed in, as the host, a guest at the table and a stranger, an odd value in any
  place of an ordinary body (``ORDINARY``: the host's is taken, so the odd ones get as
  far), an odd piece of a path or an odd query answers below 500, and opens or refuses
  a socket like any other.
"""

from __future__ import annotations

import copy
import json
import re
from collections.abc import Iterator
from typing import Any, NamedTuple
from urllib.parse import unquote

from django.core.cache import cache
from django.db import transaction
from django.test import override_settings
from django.urls import get_resolver
from django.urls.resolvers import URLPattern, URLResolver

import pytest
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.core.lobbies import add_member
from apps.core.models import Lobby, User
from apps.core.routing import websocket_urlpatterns as core_sockets
from apps.onuw.engine.validation import TIMER_SETTING_KEYS
from apps.onuw.models import Game, Phase
from apps.onuw.protocol import stage_token
from apps.onuw.routing import websocket_urlpatterns as onuw_sockets
from tests.observe.summaries import summary
from tests.onuw.seating import seat_game
from tests.sockets import (
    dialled,
    heard,
    signed,
    up_to_the_beat,
)

pytestmark = [pytest.mark.integration, pytest.mark.django_db]

CANARY = "Zqcanary"
KEY = "owner-key-for-the-test"
FILL = {
    "str": "ABCDEF",
    "slug": "abcdef",
    "int": "1",
    "uuid": "8f14e45f-ceea-467a-9b36-5b2ba8d5b3a1",
    "path": "ABCDEF",
}
HOSTILE: list[tuple[bytes, str]] = [
    (b"[" * 16000, "application/json"),
    (b"[" * 16000, "text/plain"),
    (b'{"a": ' * 8000 + b"1" + b"}" * 8000, "application/json"),
    (b"9" * 5000, "application/json"),
    (b'{"v": 1e999, "n": NaN, "x": -Infinity}', "application/json"),
    (b'{"v": 1, "v": 2, "taps": {"a": 1, "a": 2}}', "application/json"),
    (b'{"v": 1, "s": "\\u0000\\ud800"}', "application/json"),
    (
        b'{"v": 1, "requests": {"GET /api/me/table/": {"n": 1' + b"0" * 400 + b"}}}",
        "text/plain",
    ),
    (b"\xff\xfe\x00", "application/json"),
    (b"\xff\xfe\x00", "text/plain"),
]


PARAMETER = re.compile(r"<(?:(\w+):)?(\w+)>")


def _views() -> dict[str, Any]:
    """Every route as it is written (``/api/lobbies/<code:code>/``), and its view."""

    def walk(patterns: list, prefix: str) -> Iterator[tuple[str, Any]]:
        for entry in patterns:
            route = prefix + str(entry.pattern)
            if isinstance(entry, URLResolver):
                yield from walk(entry.url_patterns, route)
            elif isinstance(entry, URLPattern) and not route.startswith("admin/"):
                yield "/" + route, entry.callback

    return dict(walk(get_resolver().url_patterns, ""))


VIEWS = _views()
# The parameters filled with plain values.
ROUTES = sorted(
    {PARAMETER.sub(lambda m: FILL.get(m[1] or "str", "ABCDEF"), r) for r in VIEWS}
)


def test_the_scan_finds_the_routes() -> None:
    assert "/api/observe/summary/" in ROUTES
    assert "/api/auth/guest/" in ROUTES
    assert "/api/lobbies/ABCDEF/join/" in ROUTES


@pytest.mark.parametrize("route", ROUTES)
def test_a_hostile_body_never_makes_a_route_fail(route: str) -> None:
    client = APIClient()
    for body, kind in HOSTILE:
        for method in (client.post, client.patch, client.put):
            answer = method(route, body, content_type=kind)
            assert answer.status_code < 500, (route, body[:20], kind)


def _canary_bodies() -> list[tuple[str, str]]:
    planted = summary(
        commit=CANARY,
        env={"agent": CANARY, "renderer": CANARY, "gpu": CANARY},
    )
    planted["taps"][f"talk tap main_button POST /api/lobbies/{CANARY}/join/"] = {
        "n": 9,
        "screen": [1.0],
    }
    planted["taps"][f"talk tap {CANARY}"] = {"n": 9, "screen": [1.0]}
    planted["frames"][CANARY] = {"frames": 9}
    planted["screens"][f"talk > vote (socket {CANARY})"] = {"n": 9, "first": [1.0]}
    planted["requests"][f"GET /api/{CANARY}/"] = {"n": 9, "round": [1.0]}
    planted["cold"].append({"kind": "boot", "path": f"GET /api/{CANARY}/"})
    planted[CANARY] = CANARY
    words = {
        "display_name": CANARY,
        "name": CANARY,
        "code": CANARY,
        "refresh": CANARY,
        "username": CANARY,
        "password": CANARY,
        "settings": {CANARY: CANARY},
        CANARY: CANARY,
    }
    return [
        (json.dumps(planted), "text/plain"),
        (json.dumps(planted), "application/json"),
        (json.dumps(words), "application/json"),
    ]


@override_settings(FIELD_REPORT_KEY=KEY)
def test_nothing_a_caller_sends_is_served_back_without_an_account() -> None:
    client = APIClient()
    for route in ROUTES:
        for body, kind in _canary_bodies():
            for method in (client.post, client.patch, client.put):
                method(route, body, content_type=kind)

    for route in ROUTES:
        answer = client.get(route)
        assert CANARY.lower() not in answer.content.decode(errors="replace").lower(), (
            route
        )
    report = client.get("/api/observe/report/", HTTP_X_FIELD_REPORT_KEY=KEY)
    assert report.status_code == 200
    assert report.json()["summaries"] >= 1, "the planted summary was kept"
    assert CANARY.lower() not in report.content.decode().lower()


SEATS = {"host": "Werewolf", "guest": "Seer", "third": "Robber", "fourth": "Villager"}
CALLERS = ("host", "guest", "stranger")
DECK = {"Werewolf": 2, "Seer": 1, "Robber": 1, "Villager": 3}
EVERY_SETTING = {
    "deck": "custom",
    "roles": DECK,
    "deck_chip": "simple",
    "seats": 4,
    "pace": "normal",
    **dict.fromkeys(TIMER_SETTING_KEYS, 60),
}


class At(NamedTuple):
    """Where the table is, and what a phone of the app sends there."""

    phase: str
    body: dict[str, Any]


WAITING = Phase.LOBBY
# What the host's phone sends to each route that takes a body. "<...>": see ``_said``.
ORDINARY: dict[str, At] = {
    "/api/auth/token/": At(WAITING, {"username": "nw_host", "password": "pass"}),
    "/api/auth/token/refresh/": At(WAITING, {"refresh": "<refresh>"}),
    "/api/auth/guest/": At(WAITING, {"display_name": "Ann"}),
    "/api/auth/logout/": At(WAITING, {"refresh": "<refresh>"}),
    "/api/lobbies/": At(
        WAITING,
        {
            "game_type": "onuw",
            "max_players": 10,
            "defaults": "v2",
            "settings": EVERY_SETTING,
        },
    ),
    "/api/lobbies/<code>/": At(WAITING, {"settings": EVERY_SETTING, "asked": 5}),
    "/api/lobbies/<code>/join/": At(WAITING, {}),
    "/api/lobbies/<code>/leave/": At(WAITING, {}),
    "/api/lobbies/<code>/take-off/": At(
        WAITING, {"user_id": "<guest>", "joined_at": "<joined>"}
    ),
    "/api/lobbies/<code>/rename/": At(WAITING, {"display_name": "Ann"}),
    "/api/lobbies/<code>/use-offer/": At(
        WAITING,
        {"offer": {"seats": None, "out": {"Villager": 1}, "in": {}}, "asked": 5},
    ),
    "/api/lobbies/<code>/play-again/": At(Phase.RESULTS, {}),
    "/api/lobbies/<code>/again/": At(Phase.RESULTS, {"again": True}),
    "/api/lobbies/<code>/practice/": At(WAITING, {"on": True, "count": 1, "asked": 5}),
    "/api/onuw/lobbies/<code>/start/": At(WAITING, {}),
    "/api/onuw/lobbies/<code>/play-again/": At(Phase.RESULTS, {}),
    "/api/onuw/internal/sweep-timers/": At(WAITING, {}),
    "/api/onuw/games/<game_id>/action/": At(
        Phase.NIGHT,
        {"action_type": "choose", "picks": [], "chosen": 0, "stage": "<stage>"},
    ),
    "/api/onuw/games/<game_id>/asks/": At(Phase.NIGHT, {"open": True}),
    "/api/onuw/games/<game_id>/night-results/seen/": At(Phase.NIGHT, {"seen": 1}),
    "/api/onuw/games/<game_id>/advance-wave/": At(Phase.NIGHT, {"stage": "<stage>"}),
    "/api/onuw/games/<game_id>/end-discussion/": At(
        Phase.DISCUSSION, {"stage": "<stage>"}
    ),
    "/api/onuw/games/<game_id>/ready/": At(
        Phase.DISCUSSION, {"ready": True, "stage": "<stage>", "asked": 5}
    ),
    "/api/onuw/games/<game_id>/knock/": At(
        Phase.DISCUSSION, {"player_id": "<guest>", "stage": "<stage>"}
    ),
    "/api/onuw/games/<game_id>/vote/": At(
        Phase.VOTING,
        {"target_player_id": "<guest>", "lock": True, "stage": "<stage>", "asked": 5},
    ),
    "/api/onuw/games/<game_id>/reveal-votes/": At(Phase.VOTING, {"stage": "<stage>"}),
    "/api/onuw/games/<game_id>/debug-fire-timer/": At(Phase.NIGHT, {"key": "current"}),
    "/api/observe/summary/": At(WAITING, summary()),
}
# The host's ordinary request is not taken here, and why.
NOT_FOR_THE_HOST = {
    "/api/lobbies/<code>/join/": 400,  # at the table already
    "/api/lobbies/<code>/use-offer/": 409,  # this table's cards fit: nothing offered
    "/api/onuw/internal/sweep-timers/": 403,  # the platform's cron only
    "/api/onuw/games/<game_id>/knock/": 409,  # the host is not ready itself
    "/api/onuw/games/<game_id>/debug-fire-timer/": 403,  # a DEBUG server only
}

INFINITE = "(1e999)"  # written as the number JSON lets through and Postgres does not
ODD: list[Any] = [
    None,
    True,
    -1,
    1.5,
    10**30,
    10**4299,
    INFINITE,
    "",
    "\x00",
    "\ud800",
    "x" * 5000,
    [],
    ["\x00"],
    [[1], {"a": 1}],
    {},
    {"\x00": 1},
    {"zzz": "\ud800"},
    {"Werewolf": 10**4299, "Seer": 10**4299},
    {"Werewolf": INFINITE},
]
# One level down, where there are many places: those that broke something once.
ODD_INSIDE = [None, 10**4299, INFINITE, "\x00", "\ud800", ["\x00"], {"\x00": 1}]
DEEP = "[" * 900 + "]" * 900
ODD_PIECES = [
    "AB%00CD",
    "%00",
    "%ED%A0%80",
    "%FF",
    "%0A",
    "%27%22%5C%25",
    "%F0%9F%90%BA",
    "A" * 3000,
    "00000000-0000-0000-0000-000000000000",
    "9" * 5000,
]
ODD_QUERIES = [
    f"{name}={value}"
    for name in ("last", "groups", "commit", "renderer", "format", "at", "page")
    for value in ("%00", "%ED%A0%80", "%FF", "-1", "9" * 5000, "")
]


def _written(body: Any) -> bytes:
    return json.dumps(body).replace(f'"{INFINITE}"', "1e999").encode()


JSON = "application/json"
FORM = "application/x-www-form-urlencoded"
PARTS = "multipart/form-data; boundary=x"


def _odd_forms(ordinary: dict[str, Any]) -> Iterator[tuple[bytes, str]]:
    """The same keys as a form has them, which the app never sends."""
    for value in ("%00", "%ED%A0%80", "%FF", "1", ""):
        yield "&".join(f"{key}={value}" for key in [*ordinary, "%00"]).encode(), FORM
    head = b'--x\r\nContent-Disposition: form-data; name="'
    for key in ordinary:
        yield head + key.encode() + b'"\r\n\r\n\x00\xff\r\n--x--\r\n', PARTS
        yield head + key.encode() + b'"; filename="a"\r\n\r\n1\r\n--x--\r\n', PARTS
    yield b"--x\r\n\x00", PARTS


def _odd_bodies(ordinary: dict[str, Any]) -> Iterator[bytes]:
    """``ordinary`` with one thing odd: each value, those one level down too, and a
    key nobody knows (a plain, an odd and a deep one) in each object."""
    for odd in ODD:
        yield _written(odd)
    places = [(), *((k,) for k, v in ordinary.items() if isinstance(v, dict))]
    for place in places:
        inside = ordinary[place[0]] if place else ordinary
        changes = [
            (key, odd)
            for key in [*inside, "zzz"]
            for odd in (ODD_INSIDE if place else ODD)
        ]
        changes += [("\x00", 1), ("\ud800", 1), ("x" * 5000, 1)]
        for key, odd in changes:
            body = copy.deepcopy(ordinary)
            (body[place[0]] if place else body)[key] = odd
            yield _written(body)
        for key in [*list(inside)[:3], "zzz"]:
            body = copy.deepcopy(ordinary)
            (body[place[0]] if place else body)[key] = "(deep)"
            yield _written(body).replace(b'"(deep)"', DEEP.encode())


class Asked:
    """A table of four in ``phase``, and anyone's request to it, undone after."""

    def __init__(self, phase: str) -> None:
        in_game = Phase.RESULTS if phase == WAITING else phase  # its last game
        wave = 1 if in_game == Phase.NIGHT else 0
        game, users, _host = seat_game(
            SEATS, phase=in_game, wave=wave, settings={"roles": DECK}
        )
        lobby = game.lobby
        if phase == WAITING:
            lobby.status = Lobby.Status.WAITING
        elif phase == Phase.RESULTS:
            lobby.status = Lobby.Status.FINISHED
        lobby.settings = {"roles": DECK}
        lobby.save()
        self.game: Game = game
        self.users = {
            **users,
            "stranger": User.objects.create_user(username="nw_stranger"),
        }
        guest = lobby.players.get(user=self.users["guest"])
        self.joined = guest.joined_at.isoformat()
        self.pieces = {"code": lobby.code, "game_id": str(game.id)}

    def path(self, route: str, **odd: str) -> str:
        return PARAMETER.sub(lambda m: {**self.pieces, **odd}[m[2]], route)

    def said(self, body: dict[str, Any]) -> dict[str, Any]:
        """``body`` with what only this table knows in it."""
        known = {
            "<stage>": stage_token(self.game),
            "<guest>": self.users["guest"].id,
            "<joined>": self.joined,
            "<refresh>": str(RefreshToken.for_user(self.users["host"])),
        }
        return {
            key: known.get(value, value) if isinstance(value, str) else value
            for key, value in body.items()
        }

    def answer(
        self, who: str, method: str, path: str, body: bytes = b"", kind: str = JSON
    ) -> int:
        client = APIClient(raise_request_exception=False)
        client.credentials(
            HTTP_AUTHORIZATION=f"Bearer {signed(self.users[who])}",
            HTTP_X_FIELD_REPORT_KEY=KEY,
        )
        cache.clear()  # an allowance used up would answer before the route does
        with transaction.atomic():
            reply = client.generic(method, path, body, content_type=kind)
            transaction.set_rollback(True)
        assert reply.status_code != 429, (method, path)
        return reply.status_code


def _plain(route: str) -> str:
    return PARAMETER.sub(r"<\2>", route)


def _methods(route: str) -> list[str]:
    return [
        method
        for method in ("get", "post", "put", "patch", "delete")
        if hasattr(VIEWS[route].cls, method)
    ]


TAKING = sorted(r for r in VIEWS if set(_methods(r)) - {"get"})


def _ordinary(route: str) -> At:
    assert _plain(route) in ORDINARY, (
        f"{route} takes a body: add what the app sends it to ORDINARY"
    )
    return ORDINARY[_plain(route)]


@pytest.mark.parametrize("route", TAKING)
def test_the_hosts_ordinary_request_is_taken(route: str) -> None:
    at = _ordinary(route)
    asked = Asked(at.phase)
    for method in set(_methods(route)) - {"get"}:
        status = asked.answer(
            "host", method, asked.path(route), _written(asked.said(at.body))
        )
        refused = NOT_FOR_THE_HOST.get(_plain(route))
        assert status == refused if refused else status < 300, status


@pytest.mark.parametrize("route", TAKING)
def test_no_odd_body_makes_a_route_fail_for_anyone_signed_in(route: str) -> None:
    at = _ordinary(route)
    asked = Asked(at.phase)
    said = asked.said(at.body)
    bodies = [*HOSTILE, *((b, JSON) for b in _odd_bodies(said)), *_odd_forms(said)]
    failed = [
        (who, method, body[:200], kind)
        for body, kind in bodies
        for method in set(_methods(route)) - {"get"}
        for who in CALLERS
        if asked.answer(who, method, asked.path(route), body, kind) >= 500
    ]
    assert not failed, (len(failed), failed[:12])


@override_settings(FIELD_REPORT_KEY=KEY)
@pytest.mark.parametrize("route", sorted(VIEWS))
def test_no_odd_address_makes_a_route_fail_for_anyone_signed_in(route: str) -> None:
    at = ORDINARY.get(_plain(route), At(Phase.RESULTS, {}))
    asked = Asked(at.phase)
    body = _written(asked.said(at.body))
    names = [found[2] for found in PARAMETER.finditer(route)]
    paths = [
        asked.path(route, **{name: odd}) for name in names for odd in ODD_PIECES
    ] + [f"{asked.path(route)}?{query}" for query in ODD_QUERIES]
    failed = [
        (who, method, path[:80])
        for path in paths
        for method in _methods(route)
        for who in CALLERS
        if asked.answer(who, method, path, body) >= 500
    ]
    assert not failed, (len(failed), failed[:12])


SOCKETS = [f"/{socket.pattern}" for socket in [*core_sockets, *onuw_sockets]]


@pytest.fixture
def table(transactional_db: None) -> Asked:
    return Asked(Phase.NIGHT)


async def _asked_of(path: str, token: str, query: bytes = b"") -> bool:
    """Whether the socket opens; an error in the server is raised here."""
    socket = dialled(path, token, query)
    connected, _code = await socket.connect(timeout=10)
    await socket.disconnect()
    return connected


@pytest.mark.parametrize("route", SOCKETS)
async def test_no_odd_address_makes_a_socket_fail(route: str, table: Asked) -> None:
    whole = table.path(route)
    [name] = [found[2] for found in PARAMETER.finditer(route)]
    for who in CALLERS:
        token = signed(table.users[who])
        assert await _asked_of(whole, token) is (who != "stranger")
        for odd in ODD_PIECES:
            path = unquote(table.path(route, **{name: odd}))
            assert not await _asked_of(path, token), (who, odd)
        for query in (b"&at=%00", b"&at=%ED%A0%80", b"&at=" + b"9" * 5000, b"&\xff"):
            opened = await _asked_of(whole, token, query)
            assert opened is (who != "stranger"), (who, query)
    for token in ("", "%00", "%ED%A0%80", "x" * 5000):
        assert not await _asked_of(whole, token), token


@pytest.mark.parametrize("path", ["/", "/ws/", "/ws/lobby/AB/CD/", "/ws/x/\x00/"])
async def test_an_address_no_socket_has_is_refused(path: str, table: Asked) -> None:
    assert not await _asked_of(path, signed(table.users["host"]))


@pytest.mark.parametrize("route", SOCKETS)
async def test_a_server_under_a_root_path_finds_its_sockets(
    route: str, table: Asked
) -> None:
    for path, opens in (("/api" + table.path(route), True), (table.path(route), False)):
        socket = dialled(path, signed(table.users["host"]))
        socket.scope["root_path"] = "/api"
        connected, _code = await socket.connect(timeout=10)
        await socket.disconnect()
        assert connected is opens, path


@pytest.mark.parametrize("route", SOCKETS)
async def test_any_frame_gets_the_one_refusal_and_the_socket_stays(
    route: str, table: Asked
) -> None:
    for who in ("host", "guest"):
        socket = dialled(table.path(route), signed(table.users[who]))
        await up_to_the_beat(socket)
        for text in ("{", "null", "[]", "1e999", '"\\ud800"', "\x00", DEEP * 9):
            await socket.send_to(text_data=text)
            await _until_refused(socket)
        for raw in (b"\x00\xff", b"{}"):
            await socket.send_to(bytes_data=raw)
            await _until_refused(socket)
        await socket.disconnect()


async def _until_refused(socket: Any) -> None:
    while (await heard(socket, timeout=10))["type"] != "error":
        pass


@pytest.mark.django_db
@pytest.mark.parametrize("odd", [1, "\x00", "\ud800", {"\x00": 1}])
def test_a_settings_key_the_game_does_not_know_is_dropped(odd: Any) -> None:
    host = User.objects.create_user(username="nw_host")
    client = APIClient()
    client.force_authenticate(host)

    def asked(method: str, path: str, body: Any) -> Any:
        return client.generic(method, path, _written(body), "application/json")

    given = {"zzz": odd, "pace": "quick"}
    made = asked("POST", "/api/lobbies/", {"game_type": "onuw", "settings": given})
    assert made.status_code == 201, made.data
    lobby = Lobby.objects.get(code=made.data["code"])
    assert lobby.settings == {"pace": "quick"}

    for settings in ({"zzz": odd, "\x00": 1, "pace": "long"}, {"zzz": odd}):
        told = asked("PATCH", f"/api/lobbies/{lobby.code}/", {"settings": settings})
        assert told.status_code == 200, told.data
        lobby.refresh_from_db()
        assert lobby.settings == {"pace": "long"}


@pytest.mark.django_db
@pytest.mark.parametrize("stored", [{"night_protocol": 2, "zzz": 1}, []])
def test_a_table_stored_before_the_rule_goes_on(stored: Any) -> None:
    host = User.objects.create_user(username="nw_host")
    lobby = Lobby.objects.create(host=host, game_type="onuw", settings=stored)
    for name in ("nw_host", "nw_b", "nw_c"):
        add_member(lobby, User.objects.get_or_create(username=name)[0].pk)
    client = APIClient()
    client.force_authenticate(host)
    path = f"/api/lobbies/{lobby.code}/"

    assert client.get(path).status_code == 200
    given = {"deck": "auto", "deck_chip": "simple"}
    assert client.patch(path, {"settings": given}, format="json").status_code == 200
    lobby.refresh_from_db()
    assert lobby.settings == {**dict(stored), **given}
    dealt = client.post(f"/api/onuw/lobbies/{lobby.code}/start/", {}, format="json")
    assert dealt.status_code < 300, dealt.data


@pytest.mark.django_db
@pytest.mark.parametrize("deck", ["auto", "custom"])
def test_a_card_list_is_checked_whichever_way_it_comes(deck: str) -> None:
    host = User.objects.create_user(username="nw_host")
    client = APIClient()
    client.force_authenticate(host)
    lobby = Lobby.objects.create(host=host, game_type="onuw")
    for roles in ({"\x00": 1}, {"Werewolf": 10**30}, "\x00", [1]):
        settings = {"deck": deck, "roles": roles}
        body = {"game_type": "onuw", "settings": settings}
        assert client.post("/api/lobbies/", body, format="json").status_code == 400
        told = client.patch(
            f"/api/lobbies/{lobby.code}/", {"settings": settings}, format="json"
        )
        assert told.status_code == 400, roles
