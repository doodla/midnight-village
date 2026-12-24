"""``POST /api/repeat/``: an ordinary request in an envelope (``apps/core/repeat.py``).

It is the ordinary request and nothing more: the same answer, the same limits, for the
few requests that are harmless twice. Nobody is signed in by it but the token inside.
"""

from __future__ import annotations

import json
import logging
import re
import sys
from collections.abc import Callable
from datetime import UTC, datetime
from typing import Any

from django.contrib.sessions.models import Session
from django.core.cache import cache
from django.db import transaction
from django.http import HttpResponse
from django.test import Client, override_settings
from django.urls import reverse
from django.views.debug import ExceptionReporter

import pytest
from rest_framework.throttling import SimpleRateThrottle
from rest_framework_simplejwt.tokens import AccessToken

from apps.core import repeat
from apps.core.models import Lobby, User
from apps.core.throttles import ClientAddressThrottle
from apps.onuw.models import Game, Phase, PlayerRole
from apps.onuw.protocol import stage_token
from apps.onuw.views import GameMeView
from apps.onuw.views_play import VoteView
from apps.onuw.voting import reveal_votes
from tests.core.test_open_routes import HOSTILE, ROUTES
from tests.onuw.seating import Seated, seat_game

pytestmark = [pytest.mark.integration, pytest.mark.django_db]

APP = "https://app.example"
ELSEWHERE = "https://elsewhere.example"
GONE = "8f14e45f-ceea-467a-9b36-5b2ba8d5b3a1"
DEALT = {"Ana": "Seer", "Ben": "Werewolf", "Cleo": "Villager"}
MEASURED = re.compile(r"dur=[0-9.]+")
ALLOW_CREDENTIALS = "Access-Control-Allow-Credentials"
ALLOW_ORIGIN = "Access-Control-Allow-Origin"


@pytest.fixture(autouse=True)
def app_origin():
    with override_settings(CORS_ALLOWED_ORIGINS=[APP], CORS_ALLOW_ALL_ORIGINS=False):
        yield


def token_of(user: User) -> str:
    return str(AccessToken.for_user(user))


def ordinary(
    method: str, path: str, token: str | None, body: Any = None, **extra: Any
) -> Any:
    """The request as the app sends it on its ordinary address."""
    client = Client(enforce_csrf_checks=True, raise_request_exception=False)
    if token is not None:
        extra["HTTP_AUTHORIZATION"] = f"Bearer {token}"
    if body is not None:
        extra["content_type"] = "application/json"
    data = b"" if body is None else json.dumps(body)
    return client.generic(method, path, data, HTTP_ORIGIN=APP, **extra)


def send(raw: str | bytes, *, client: Client | None = None, **extra: Any):
    """``raw`` to the address, as a page's simple request."""
    client = client or Client(enforce_csrf_checks=True, raise_request_exception=False)
    extra = {"content_type": "text/plain;charset=UTF-8", "HTTP_ORIGIN": APP, **extra}
    return client.post(repeat.ADDRESS, raw, **extra)


def repeated(
    method: str, path: str, token: Any, body: Any = None, **extra: Any
) -> HttpResponse:
    """The same request in an envelope."""
    envelope = {"token": token, "method": method, "path": path, "body": body}
    return send(json.dumps(envelope), **extra)


def undone(answer: Callable[[], HttpResponse]) -> HttpResponse:
    """The answer, with whatever the request wrote taken back."""
    with transaction.atomic():
        got = answer()
        transaction.set_rollback(True)
    return got


def told(answer: HttpResponse) -> tuple[int, bytes, dict[str, str]]:
    """Status, body and every header, but for measured times and the one header that
    is this address's own."""
    headers = {k.lower(): MEASURED.sub("dur=?", v) for k, v in answer.items()}
    headers.pop(ALLOW_CREDENTIALS.lower(), None)
    return answer.status_code, answer.content, headers


def table(phase: str) -> Seated:
    seated = seat_game(DEALT, phase=phase)
    if phase == Phase.RESULTS:
        Game.objects.filter(id=seated.game.id).update(phase=Phase.VOTING)
        seated.game.refresh_from_db()
        reveal_votes(seated.game)
        seated.game.refresh_from_db()
        assert seated.game.phase == Phase.RESULTS
    return seated


def of(game: Game | str, what: str) -> str:
    return f"/api/onuw/games/{getattr(game, 'id', game)}/{what}/"


def ready(game: Game, asked: int = 2000) -> dict[str, Any]:
    return {"ready": True, "stage": stage_token(game), "asked": asked}


def vote(seated: Seated, asked: int = 2000) -> dict[str, Any]:
    return {
        "target_player_id": seated.users["Ben"].id,
        "lock": True,
        "stage": stage_token(seated.game),
        "asked": asked,
    }


def listed(seated: Seated) -> dict[str, tuple[str, str, Any]]:
    game = seated.game
    return {
        "me": ("GET", of(game, "me"), None),
        "results": ("GET", of(game, "results"), None),
        "lobby": ("GET", f"/api/lobbies/{game.lobby.code}/", None),
        "ready": ("POST", of(game, "ready"), ready(game)),
        "vote": ("POST", of(game, "vote"), vote(seated)),
    }


STAGES = [Phase.NIGHT, Phase.DISCUSSION, Phase.VOTING, Phase.RESULTS]
WORKS_IN = {
    "me": set(STAGES),
    "lobby": set(STAGES),
    "results": {Phase.RESULTS},
    "ready": {Phase.DISCUSSION},
    "vote": {Phase.VOTING},
}


@pytest.mark.parametrize("phase", STAGES)
@pytest.mark.parametrize("name", WORKS_IN)
def test_a_repeat_is_answered_as_the_ordinary_request_is(name: str, phase: str) -> None:
    seated = table(phase)
    request = listed(seated)[name]
    token = token_of(seated.users["Ana"])

    first = undone(lambda: ordinary(request[0], request[1], token, request[2]))
    again = undone(lambda: repeated(request[0], request[1], token, request[2]))

    assert told(again) == told(first)
    assert (first.status_code == 200) == (phase in WORKS_IN[name]), first.content
    assert first.headers["Server-Timing"]
    assert again.headers["Access-Control-Expose-Headers"] == "Date, Server-Timing"


@pytest.mark.parametrize(
    ("name", "phase"), [("ready", "discussion"), ("vote", "voting")]
)
def test_a_repeat_of_a_tap_that_arrived_changes_nothing_and_a_late_one_is_stale(
    name: str, phase: str
) -> None:
    seated = table(phase)
    token = token_of(seated.users["Ana"])
    method, path, body = listed(seated)[name]
    row = PlayerRole.objects.filter(game=seated.game, user=seated.users["Ana"])

    assert ordinary(method, path, token, body).status_code == 200
    stored = row.values().get()
    first, again = (
        ordinary(method, path, token, body),
        repeated(method, path, token, body),
    )
    assert first.status_code == 200
    assert told(again) == told(first)
    assert row.values().get() == stored

    late = {**body, "asked": 1000}
    first, again = (
        ordinary(method, path, token, late),
        repeated(method, path, token, late),
    )
    assert first.status_code == 409
    assert first.json()["code"] == "stale_request"
    assert told(again) == told(first)
    assert row.values().get() == stored


@pytest.mark.parametrize("name", WORKS_IN)
def test_a_repeat_is_refused_as_the_ordinary_request_is(name: str) -> None:
    """Not a player, a game that is gone, a token that has expired or is no token of
    ours, an account that is gone."""
    seated = table(Phase.VOTING)
    method, path, body = listed(seated)[name]
    stranger = User.objects.create_user(username="stranger", password="x")
    expired = AccessToken.for_user(seated.users["Ana"])
    expired.set_exp(from_time=datetime(2020, 1, 1, tzinfo=UTC))
    ghost = User.objects.create_user(username="ghost", password="x")
    of_ghost = token_of(ghost)
    ghost.delete()
    nowhere = (
        "/api/lobbies/ZZZZZZ/"
        if name == "lobby"
        else path.replace(str(seated.game.id), GONE)
    )
    asks = {
        "stranger": (path, token_of(stranger), 200 if name == "lobby" else 403),
        "game gone": (nowhere, token_of(seated.users["Ana"]), 404),
        "expired": (path, str(expired), 401),
        "not ours": (path, "abc.def.ghi", 401),
        "account gone": (path, of_ghost, 401),
    }
    for why, (where, token, status) in asks.items():
        first = ordinary(method, where, token, body)
        assert first.status_code == status, (why, first.content)
        assert told(repeated(method, where, token, body)) == told(first), why


def test_a_repeat_shows_a_player_their_own_view_and_no_one_elses() -> None:
    seated = table(Phase.DISCUSSION)
    for name, user in seated.users.items():
        got = repeated("GET", of(seated.game, "me"), token_of(user)).json()
        assert got["your_role"]["original_role"] == DEALT[name]
        others = {role for who, role in DEALT.items() if who != name}
        assert not [r for r in others if f'"{r}"' in json.dumps(got["your_role"])]


def test_a_repeat_counts_in_the_ordinary_requests_limit(monkeypatch) -> None:
    class Three(ClientAddressThrottle):
        scope = "three"

    monkeypatch.setattr(SimpleRateThrottle, "THROTTLE_RATES", {"three": "3/minute"})
    monkeypatch.setattr(GameMeView, "throttle_classes", [Three])
    cache.clear()
    seated = table(Phase.DISCUSSION)
    ask = ("GET", of(seated.game, "me"), token_of(seated.users["Ana"]))
    try:
        got = [f(*ask).status_code for f in (ordinary, repeated, repeated)]
        first, again = ordinary(*ask), repeated(*ask)
    finally:
        cache.clear()

    assert got == [200, 200, 200]
    assert first.status_code == again.status_code == 429
    assert again.content == first.content
    assert abs(int(again["Retry-After"]) - int(first["Retry-After"])) <= 1


def test_the_list_is_what_the_contract_says() -> None:
    from django.conf import settings

    assert settings.REPEATABLE_REQUESTS == {
        "core:lobby-detail": "GET",
        "onuw:game-me": "GET",
        "onuw:results": "GET",
        "onuw:ready": "POST",
        "onuw:vote": "POST",
    }
    assert reverse("core:repeat") == repeat.ADDRESS


def _refusal(answer: HttpResponse) -> tuple[int, bytes]:
    assert answer.status_code == 400, answer.content
    assert answer.json()["code"] == "not_repeatable"
    return answer.status_code, answer.content


def test_every_route_but_the_listed_ones_is_refused_alike() -> None:
    seated = table(Phase.VOTING)
    token = token_of(seated.host)
    game, code = seated.game, seated.game.lobby.code
    may = {(method, path) for method, path, _ in listed(seated).values()}
    real = {
        r.replace("ABCDEF", str(game.id) if "/games/" in r else code) for r in ROUTES
    }
    assert {path for _, path in may} <= real, "the scan finds the listed routes"
    asked = vote(seated)
    tried = [
        repeated(method, path, token, None if method == "GET" else asked)
        for path in sorted(real | {"/admin/", "/api/nothing/here/", repeat.ADDRESS})
        for method in (
            "GET",
            "POST",
            "PATCH",
            "PUT",
            "DELETE",
            "HEAD",
            "OPTIONS",
            "get",
        )
        if (method, path) not in may
    ]
    assert len({_refusal(answer) for answer in tried}) == 1
    assert len(tried) > 100
    assert Lobby.objects.filter(code=code).exists()


def test_a_path_with_a_trick_in_it_is_refused_alike() -> None:
    seated = table(Phase.VOTING)
    token = token_of(seated.users["Ana"])
    me = of(seated.game, "me")
    game = str(seated.game.id)
    tricks = [
        "",
        "/",
        me[1:],
        me[:-1],
        me + "?x=1",
        me + "#x",
        me + "\n",
        me + "\x00",
        me + " ",
        "/" + me,
        me.replace("/me/", "//me/"),
        me.replace("/me/", "/./me/"),
        me.replace("/me/", "/x/../me/"),
        me.replace("/me/", "%2Fme/"),
        me.replace("/me/", "/%6de/"),
        me.replace("/me/", "/me;x/"),
        me.replace("/", "\\"),
        f"http://testserver{me}",
        f"https://elsewhere.example{me}",
        f"//elsewhere.example{me}",
        me.replace(game, "٣"),
        me.upper(),
    ]
    assert len({_refusal(repeated("GET", path, token)) for path in tricks}) == 1


@pytest.mark.parametrize("name", ["ready", "vote"])
def test_a_tap_without_asked_is_not_repeated(name: str) -> None:
    seated = table(Phase.DISCUSSION if name == "ready" else Phase.VOTING)
    method, path, body = listed(seated)[name]
    token = token_of(seated.users["Ana"])
    del body["asked"]

    for sent in (body, None, [], "asked", 1):
        _refusal(repeated(method, path, token, sent))
    role = PlayerRole.objects.get(game=seated.game, user=seated.users["Ana"])
    assert role.asked in ({}, None)
    assert ordinary(method, path, token, body).status_code == 200


@pytest.fixture
def admin_at_the_table() -> tuple[Client, Seated]:
    """A browser signed in to the admin pages, whose account also plays."""
    seated = table(Phase.VOTING)
    admin = seated.users["Ana"]
    User.objects.filter(id=admin.id).update(is_staff=True, is_superuser=True)
    client = Client(enforce_csrf_checks=True, raise_request_exception=False)
    client.force_login(User.objects.get(id=admin.id))
    # the cookie is a real sign-in: the ordinary address takes it
    assert client.get(of(seated.game, "me")).status_code == 200
    return client, seated


def _rows() -> list[Any]:
    models = (Game, PlayerRole, Lobby, User, Session)
    return [sorted(map(repr, m.objects.values())) for m in models]


def test_another_site_with_an_admins_cookie_does_nothing_and_learns_nothing(
    admin_at_the_table,
) -> None:
    client, seated = admin_at_the_table
    before = _rows()
    requests = [
        *listed(seated).values(),
        ("GET", of(GONE, "me"), None),
        ("GET", "/admin/", None),
        ("POST", "/api/lobbies/", {}),
        ("GET", "/api/nothing/here/", None),
    ]
    answers = [
        repeated(*request[:2], token, request[2], client=client, HTTP_ORIGIN=ELSEWHERE)
        for request in requests
        for token in (None, "", "Bearer x", "é", 7, {"a": 1})
    ]
    answers.append(send(b"{}", client=client, HTTP_ORIGIN=ELSEWHERE))

    assert {a.status_code for a in answers} == {401}
    assert len({a.content for a in answers}) == 1
    for answer in answers:
        assert ALLOW_ORIGIN not in answer
        assert ALLOW_CREDENTIALS not in answer
        assert not answer.cookies
    assert _rows() == before


def test_without_a_token_the_answer_is_the_ordinary_one_to_nobody() -> None:
    seated = table(Phase.VOTING)
    ask = ("GET", of(seated.game, "me"), None)
    first, again = ordinary(*ask), repeated(*ask)
    assert again.status_code == first.status_code == 401
    assert again.json() == first.json()
    assert again["WWW-Authenticate"] == first["WWW-Authenticate"]


def test_only_the_token_inside_says_who_asks(admin_at_the_table, monkeypatch) -> None:
    """The cookie and the header around the envelope are Ana's; the token is Ben's."""
    client, seated = admin_at_the_table
    path = of(seated.game, "me")
    outside = {"HTTP_AUTHORIZATION": f"Bearer {token_of(seated.users['Ana'])}"}
    assert repeated("GET", path, None, client=client, **outside).status_code == 401

    seen = []
    real = GameMeView.dispatch

    def dispatch(self, request, *args, **kwargs):
        seen.append(request)
        return real(self, request, *args, **kwargs)

    monkeypatch.setattr(GameMeView, "dispatch", dispatch)
    of_ben = token_of(seated.users["Ben"])
    got = repeated("GET", path, of_ben, client=client, **outside)

    assert got.json()["your_role"]["original_role"] == DEALT["Ben"]
    (request,) = seen
    assert request.COOKIES == {}
    assert "HTTP_COOKIE" not in request.META
    assert request.session.session_key is None
    assert request.headers["Authorization"] == f"Bearer {of_ben}"


def test_the_listed_origin_may_read_every_answer_a_refusal_too() -> None:
    seated = table(Phase.VOTING)
    token = token_of(seated.users["Ana"])
    client = Client(HTTP_ORIGIN=APP)
    answers = {
        200: repeated("GET", of(seated.game, "me"), token),
        404: repeated("GET", of(GONE, "me"), token),
        401: repeated("GET", of(seated.game, "me"), None),
        400: repeated("GET", "/api/nothing/", token),
        405: client.get(repeat.ADDRESS),
    }
    for status, answer in answers.items():
        assert answer.status_code == status, answer.content
        assert answer[ALLOW_ORIGIN] == APP
        assert answer[ALLOW_CREDENTIALS] == "true"
        assert "origin" in answer["Vary"].lower()
        assert "Set-Cookie" not in answer
        assert answer["Server-Timing"]


def test_no_other_address_allows_credentials() -> None:
    client = Client(HTTP_ORIGIN=APP, raise_request_exception=False)
    for path in {*ROUTES, "/admin/login/", "/nothing/"} - {repeat.ADDRESS}:
        for answer in (
            client.get(path),
            client.options(path, HTTP_ACCESS_CONTROL_REQUEST_METHOD="GET"),
        ):
            assert answer[ALLOW_ORIGIN] == APP, path
            assert ALLOW_CREDENTIALS not in answer, path


def test_in_development_every_origin_is_named_never_a_star() -> None:
    with override_settings(CORS_ALLOW_ALL_ORIGINS=True):
        here = send(b"{}", HTTP_ORIGIN=ELSEWHERE)
        elsewhere = Client().get(reverse("core:health-check"), HTTP_ORIGIN=ELSEWHERE)
    assert here[ALLOW_ORIGIN] == ELSEWHERE
    assert here[ALLOW_CREDENTIALS] == "true"
    assert elsewhere[ALLOW_ORIGIN] == "*"
    assert ALLOW_CREDENTIALS not in elsewhere


def test_a_cookie_an_ordinary_view_sets_is_not_passed_on(monkeypatch) -> None:
    real = GameMeView.get

    def get(self, request, *args, **kwargs):
        answer = real(self, request, *args, **kwargs)
        answer.set_cookie("sessionid", "x")
        return answer

    monkeypatch.setattr(GameMeView, "get", get)
    seated = table(Phase.VOTING)
    ask = ("GET", of(seated.game, "me"), token_of(seated.users["Ana"]))
    assert ordinary(*ask).cookies
    assert not repeated(*ask).cookies


@pytest.mark.parametrize("method", ["get", "put", "patch", "delete", "options"])
def test_the_address_takes_a_post_only(method: str) -> None:
    answer = getattr(Client(enforce_csrf_checks=True), method)(repeat.ADDRESS)
    assert answer.status_code == 405
    assert answer["Allow"] == "POST"


@pytest.mark.parametrize(
    "raw",
    [
        *(body for body, _ in HOSTILE),
        b"",
        b"null",
        b"[]",
        b'"x"',
        b"{",
        b'{"token": "' + b"a" * repeat.MOST_BYTES + b'"}',
    ],
    ids=lambda raw: repr(raw[:12]),
)
def test_a_hostile_envelope_is_a_400(raw: bytes) -> None:
    answer = send(raw)
    # an object with no token in it is asked for one first
    assert answer.status_code in (400, 401), answer.content
    assert (answer.status_code == 401) == (raw[:5] == b'{"v":' and b"NaN" not in raw)


def test_an_envelope_has_a_most_size_whatever_fills_it() -> None:
    seated = table(Phase.VOTING)
    whole = json.dumps(
        {
            "token": token_of(seated.users["Ana"]),
            "method": "GET",
            "path": of(seated.game, "me"),
        }
    )
    assert send(whole.ljust(repeat.MOST_BYTES)).status_code == 200
    over = send(whole.ljust(repeat.MOST_BYTES + 1))
    assert (over.status_code, over.json()["code"]) == (400, "bad_request")


INSIDE = [
    "[" * 2000 + "]" * 2000,
    '{"asked": 1, "ready": ' + "[" * 2000 + "]" * 2000 + "}",
    '{"asked": 1, "ready": ' + '{"a":' * 1200 + "1" + "}" * 1200 + "}",
    '{"asked": ' + "9" * 5000 + "}",
    '{"asked": 1e999, "ready": true}',
    '{"asked": NaN, "ready": true}',
    '{"asked": 1, "stage": "\\u0000\\ud800", "ready": true}',
    '{"asked": 1, "asked": 2}',
]


@pytest.mark.parametrize("inside", INSIDE, ids=lambda body: body[:24])
@pytest.mark.parametrize("name", ["ready", "vote"])
def test_a_hostile_body_inside_an_envelope_is_a_400(name: str, inside: str) -> None:
    seated = table(Phase.VOTING)
    token = token_of(seated.users["Ana"])
    raw = '{"token": "%s", "method": "POST", "path": "%s", "body": %s}'
    answer = send(raw % (token, of(seated.game, name), inside))
    assert answer.status_code in (400, 409), answer.content
    if answer.status_code == 409:
        assert answer.json()["code"] == "wrong_stage"


@pytest.mark.parametrize("kind", ["application/json", "", "multipart/form-data"])
def test_a_type_that_asks_a_preflight_is_refused(kind: str) -> None:
    seated = table(Phase.VOTING)
    envelope = {
        "token": token_of(seated.users["Ana"]),
        "method": "GET",
        "path": of(seated.game, "me"),
    }
    answer = send(json.dumps(envelope), content_type=kind)
    assert (answer.status_code, answer.json()["code"]) == (400, "bad_request")


def test_the_parts_of_an_envelope_have_their_types() -> None:
    seated = table(Phase.VOTING)
    good = {
        "token": token_of(seated.users["Ana"]),
        "method": "GET",
        "path": of(seated.game, "me"),
    }
    assert send(json.dumps(good)).status_code == 200
    for wrong in ({"method": 1}, {"method": None}, {"path": ["x"]}, {"path": None}):
        answer = send(json.dumps({**good, **wrong}))
        assert (answer.status_code, answer.json()["code"]) == (400, "bad_request")
    _refusal(send(json.dumps({**good, "body": {}})))


class _Kept(logging.Handler):
    """Every line and every error report the server would write."""

    def __init__(self) -> None:
        super().__init__(logging.INFO)
        self.setFormatter(logging.Formatter("{levelname} {message}", style="{"))
        self.lines: list[str] = []

    def emit(self, record: logging.LogRecord) -> None:
        self.lines.append(self.format(record))
        self.lines.append(repr(vars(record)))
        report = ExceptionReporter(
            getattr(record, "request", None), *(record.exc_info or (None, None, None))
        )
        self.lines += [report.get_traceback_text(), report.get_traceback_html()]


@pytest.fixture
def written():
    kept = _Kept()
    root = logging.getLogger()
    before = root.level
    root.setLevel(logging.INFO)  # as the live server's; the reports below log at DEBUG
    root.addHandler(kept)
    yield kept.lines
    root.removeHandler(kept)
    root.setLevel(before)


def _boom(*args: Any, **kwargs: Any) -> Any:
    raise RuntimeError("a fault of our own")


@pytest.mark.parametrize("fault", ["none", "in the view", "unwrapping"])
def test_the_token_is_in_no_log_line_and_no_error_report(
    fault: str, written: list[str], monkeypatch
) -> None:
    seated = table(Phase.VOTING)
    token = token_of(seated.users["Ana"])
    if fault == "in the view":
        monkeypatch.setattr(GameMeView, "get", _boom)
        monkeypatch.setattr(VoteView, "post", _boom)
    if fault == "unwrapping":
        monkeypatch.setattr(repeat, "resolve", _boom)
    whole = json.dumps({"token": token, "method": "GET", "path": of(seated.game, "me")})
    answers = [
        repeated("GET", of(seated.game, "me"), token),
        repeated("POST", of(seated.game, "vote"), token, vote(seated)),
        repeated("GET", of(GONE, "results"), token),
        repeated("GET", "/api/nothing/", token),
        repeated("GET", of(seated.game, "me"), token + " é"),
        repeated("GET", of(seated.game, "me"), token + "x"),
        send(whole[:-1]),
        send(whole.encode() + b"\xff"),
        send(whole.replace("GET", "\\ud800")),
        send(f'{{"token": "{token}", "body": {"[" * 3000}'),
        send(whole, content_type="application/json"),
        send(whole + " " * repeat.MOST_BYTES),
    ]

    codes = [a.status_code for a in answers]
    assert (
        codes[:2]
        == {
            "none": [200, 200],
            "in the view": [500, 500],
            "unwrapping": [400, 400],
        }[fault]
    )
    text = "\n".join(written)
    assert repeat.ADDRESS in text, (
        "the refusals are logged, so this looked at something"
    )
    if fault != "none":
        assert "RuntimeError" in text, "the fault is told"
    secret = token.split(".")
    assert token not in text
    assert secret[1] not in text
    assert secret[2] not in text
    assert not any(token.encode() in a.content for a in answers)
    assert sys.exc_info() == (None, None, None)
