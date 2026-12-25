"""Who a tap's second, plain copy lets in, and where (``apps/core/second_copy.py``).

A copy is a POST of ``text/plain`` holding ``{"key": <access key>, "body": <the tap's
own body>}``. The key is judged by the code that judges the header, so every refusal is
compared with the header's own, byte for byte. No cookie counts. Only the vote, Ready
and the night choice take one, only while ``SECOND_COPY`` is on, and only the app's own
origin may read the answer.
"""

from __future__ import annotations

import json
from datetime import timedelta
from typing import Any

from django.conf import settings
from django.test import Client, override_settings
from django.urls import resolve, reverse

import pytest
from rest_framework_simplejwt.tokens import AccessToken, RefreshToken

from apps.core import second_copy
from apps.core.models import User
from apps.onuw.models import PlayerRole
from tests.core.test_open_routes import HOSTILE, ROUTES
from tests.onuw.picking import pick_body
from tests.onuw.second_copies import (
    ACTION,
    APP,
    LIMIT,
    READY,
    VOTE,
    by_key,
    copy_of,
    first_of,
    key_of,
    plain,
    ready_body,
    route,
    told,
    vote_body,
    wrapped,
)
from tests.onuw.stages import current_stage
from tests.onuw.test_night_windows import Night
from tests.onuw.test_resend import LONE, choose_body, pid, player, to_talk, to_vote

pytestmark = [pytest.mark.integration, pytest.mark.django_db]

CREDENTIALS = "Access-Control-Allow-Credentials"
TIMED = {"night_wave_seconds": 60, "discussion_seconds": 300, "voting_seconds": 120}


@pytest.fixture(autouse=True)
def second_copy_on():
    with override_settings(
        SECOND_COPY=True, CORS_ALLOWED_ORIGINS=[APP], CORS_ALLOW_ALL_ORIGINS=False
    ):
        yield


@pytest.fixture
def voting(make_night) -> Night:
    night = make_night(LONE, **TIMED)
    night.start()
    to_vote(night)
    return night


def same(copy: Any, usual: Any) -> None:
    assert copy.status_code == usual.status_code
    assert copy.content == usual.content
    assert copy.get("WWW-Authenticate") == usual.get("WWW-Authenticate")


def taps(night: Night, stage: str) -> tuple[str, dict[str, Any]]:
    """The Robber's tap at ``stage``: its route and its body."""
    if stage == "night":
        body = choose_body(night, "robber", [player(night, "wolf")])
        return ACTION, {**body, "asked": 1000}
    if stage == "pick":
        return ACTION, pick_body(night, "robber", [player(night, "wolf")])
    if stage == "talk":
        return READY, ready_body(night, True, 1000)
    return VOTE, vote_body(night, "wolf", 1000)


@pytest.mark.parametrize("stage", ["look", "night", "pick", "talk", "vote"])
def test_a_copy_is_taken_as_the_tap_itself_and_answers_alike(make_night, stage) -> None:
    def table() -> Night:
        night = make_night(LONE, **TIMED, card_look_seconds=30)
        if stage == "look":
            night.begin()
            return night
        night.start()
        {"talk": to_talk, "vote": to_vote}.get(stage, lambda _: None)(night)
        return night

    night = table()
    name, body = taps(night, "talk" if stage == "look" else stage)

    taken = copy_of(night, "robber", name, body)

    assert taken.status_code == 200, taken.content
    row = night.role_of("robber")
    kept = {
        "look": row.phase_ready,
        "talk": row.phase_ready,
        "vote": row.vote_target_id == pid(night, "wolf"),
    }
    assert kept.get(stage, bool(row.night_action_data))
    same(first_of(night, "robber", name, body), taken)
    assert taken[CREDENTIALS] == "true"
    assert taken["Access-Control-Allow-Origin"] == APP


def _expired(user: User) -> str:
    token = AccessToken.for_user(user)
    token.set_exp(lifetime=-timedelta(minutes=1))
    return str(token)


def _forged(user: User) -> str:
    head, claims, _ = key_of(user).split(".")
    return ".".join((head, claims, key_of(user).split(".")[2][::-1]))


def _of_nobody(user: User) -> str:
    token = AccessToken.for_user(user)
    token["user_id"] = str(2**40)
    return str(token)


REFUSED = {
    "expired": _expired,
    "renewal": lambda user: str(RefreshToken.for_user(user)),
    "forged": _forged,
    "malformed": lambda user: "Zq.not.a-key",
    "two words": lambda user: f"{key_of(user)} x",
    "empty": lambda user: "",
    "of nobody": _of_nobody,
}


@pytest.mark.parametrize("name", [VOTE, READY, ACTION])
@pytest.mark.parametrize("kind", REFUSED)
def test_a_bad_key_is_refused_as_in_the_header(voting, kind, name) -> None:
    key = REFUSED[kind](voting.users["seer"])
    body = vote_body(voting, "wolf", 1000)
    url = route(voting, name)

    copy = plain(url, wrapped(key, body))

    assert copy.status_code == 401
    same(copy, by_key(url, key, body))
    assert copy[CREDENTIALS] == "true"  # the app may read it, and renew
    assert voting.role_of("seer").vote_target_id is None


def test_an_account_that_was_closed_is_refused_as_in_the_header(voting) -> None:
    seer = voting.users["seer"]
    User.objects.filter(pk=seer.pk).update(is_active=False)
    body, url = vote_body(voting, "wolf", 1000), route(voting, VOTE)

    copy = plain(url, wrapped(key_of(seer), body))

    assert copy.status_code == 401
    same(copy, by_key(url, key_of(seer), body))


def test_after_signing_out_or_renewing_the_two_roads_agree(voting) -> None:
    """The access key's own life is the rule there is: whatever the header answers
    then, the copy answers."""
    seer = voting.users["seer"]
    renewal = RefreshToken.for_user(seer)
    old = str(renewal.access_token)
    body, url = vote_body(voting, "wolf", 1000), route(voting, VOTE)
    for path in ("/api/auth/token/refresh/", "/api/auth/logout/"):
        Client().post(
            path,
            {"refresh": str(renewal)},
            "application/json",
            HTTP_AUTHORIZATION=f"Bearer {old}",
        )
        same(plain(url, wrapped(old, body)), by_key(url, old, body))
        used = plain(url, wrapped(str(renewal), body))
        assert used.status_code == 401
        same(used, by_key(url, str(renewal), body))


@pytest.mark.parametrize("name", [VOTE, READY, ACTION])
def test_a_player_of_another_table_is_refused_as_in_the_header(
    voting, make_night, name
) -> None:
    stranger = User.objects.create_user(username="from_another_table")
    body = {
        VOTE: vote_body(voting, "wolf", 1000),
        READY: ready_body(voting, True, 1000),
        ACTION: {
            "action_type": "choose",
            "picks": [],
            "chosen": 0,
            "stage": current_stage(voting.game.id),
            "asked": 1000,
        },
    }[name]
    url = route(voting, name)

    copy = plain(url, wrapped(key_of(stranger), body))

    assert copy.status_code == 403
    same(copy, by_key(url, key_of(stranger), body))


def test_a_key_acts_for_its_own_player_whoever_the_cookie_names(voting) -> None:
    """Another player's key at the table is that player: no word in the body, and no
    cookie beside it, makes it anyone else."""
    browser = Client()
    browser.force_login(voting.users["wolf"])
    body = {**vote_body(voting, "robber", 1000), "user_id": pid(voting, "hunter")}

    with voting.committed():
        copy = plain(
            route(voting, VOTE), wrapped(key_of(voting.users["seer"]), body), browser
        )

    assert copy.status_code == 200
    voted = PlayerRole.objects.filter(game=voting.game, vote_target__isnull=False)
    assert [row.user_id for row in voted] == [pid(voting, "seer")]


def _bodies_without_a_key(night: Night) -> dict[str, str]:
    body = vote_body(night, "wolf", 1000)
    return {
        "none": json.dumps({"body": body}),
        "null": wrapped(None, body),
        "a number": wrapped(7, body),
        "a list": wrapped(["x"], body),
        "the tap alone": json.dumps(body),
        "not an object": "[1]",
        "not JSON": '{"key": ',
        "nothing": "",
    }


@pytest.mark.parametrize(
    "shape",
    [
        "none",
        "null",
        "a number",
        "a list",
        "the tap alone",
        "not an object",
        "not JSON",
        "nothing",
    ],
)
def test_a_signed_in_cookie_without_a_key_is_refused(voting, shape) -> None:
    browser = Client()
    browser.force_login(voting.users["seer"])
    url = route(voting, VOTE)

    # The test client leaves the kind out when the body is empty; a browser does not.
    text = _bodies_without_a_key(voting)[shape]
    copy = plain(url, text, browser, CONTENT_TYPE="text/plain")

    assert copy.status_code == 401
    same(copy, Client().post(url, {}, "application/json"))
    assert voting.role_of("seer").vote_target_id is None


@pytest.mark.parametrize("kind", ["good", "bad"])
def test_a_key_in_the_header_too_makes_it_no_copy(voting, kind) -> None:
    """Two keys could name two people: the header is the older road and stands, the
    body is not read, and the answer is what ``text/plain`` with a header always got."""
    good = key_of(voting.users["seer"])
    header = f"Bearer {good if kind == 'good' else 'Zq.not.a-key'}"
    text = wrapped(good, vote_body(voting, "wolf", 1000))
    url = route(voting, VOTE)

    both = plain(url, text, HTTP_AUTHORIZATION=header)

    assert both.status_code == (415 if kind == "good" else 401)
    assert CREDENTIALS not in both
    with override_settings(SECOND_COPY=False):
        same(both, plain(url, text, HTTP_AUTHORIZATION=header))
    assert voting.role_of("seer").vote_target_id is None


@pytest.mark.parametrize("stage", ["night", "pick", "talk", "vote"])
def test_the_largest_real_copy_leaves_a_quarter_of_the_limit_free(
    make_night, stage
) -> None:
    """Each tap as a phone builds it, its ids as large as the database holds and two
    cards. A longer key or word turns this red, not a player's tap."""
    night = make_night(LONE, **TIMED)
    night.start()
    {"talk": to_talk, "vote": to_vote}.get(stage, lambda _: None)(night)
    token = AccessToken()
    token["user_id"] = str(2**63 - 1)
    most = {
        "picks": [{"player_id": 2**63 - 1}, {"player_id": 2**63 - 2}],
        "target_player_id": 2**63 - 1,
        "asked": 2**53 - 1,
    }
    _, body = taps(night, stage)
    largest = wrapped(str(token), {k: most.get(k, v) for k, v in body.items()})

    assert second_copy.LIMIT == LIMIT
    assert len(largest) <= LIMIT * 3 // 4


def test_a_body_over_the_limit_is_refused_before_it_is_read(
    voting, monkeypatch
) -> None:
    body = vote_body(voting, "wolf", 1000)
    text = wrapped(key_of(voting.users["seer"]), body)
    url = route(voting, VOTE)
    parsed = []
    parse = second_copy.SafeJSONParser.parse
    monkeypatch.setattr(
        second_copy.SafeJSONParser,
        "parse",
        lambda self, *given: parsed.append(1) or parse(self, *given),
    )

    over = plain(url, text + " " * (LIMIT + 1 - len(text)))

    assert over.status_code == 413
    assert over.json()["error"]["status_code"] == 413
    assert parsed == []
    assert voting.role_of("seer").vote_target_id is None
    assert plain(url, text + " " * (LIMIT - len(text))).status_code == 200


@pytest.mark.parametrize("stage", ["night", "talk", "vote"])
def test_a_copy_without_asked_is_refused(make_night, stage) -> None:
    night = make_night(LONE, **TIMED)
    night.start()
    {"talk": to_talk, "vote": to_vote}.get(stage, lambda _: None)(night)
    name, body = taps(night, stage)
    del body["asked"]

    assert copy_of(night, "robber", name, body).status_code == 400
    for bad in (None, True, -1, "7"):
        assert copy_of(night, "robber", name, {**body, "asked": bad}).status_code == 400

    row = night.role_of("robber")
    assert (row.has_acted, row.phase_ready, row.vote_target_id) == (False, False, None)


@pytest.mark.parametrize("inner", [None, [], "x", 5, {}])
def test_a_body_that_is_no_tap_is_a_bad_request(voting, inner) -> None:
    key = key_of(voting.users["seer"])
    for name in (VOTE, READY, ACTION):
        assert plain(route(voting, name), wrapped(key, inner)).status_code == 400


@pytest.mark.parametrize("origin", ["null", "https://elsewhere.example", "", None])
def test_only_the_apps_origin_may_read_the_answer(voting, origin) -> None:
    text = wrapped(key_of(voting.users["seer"]), vote_body(voting, "wolf", 1000))
    headers = {} if origin is None else {"HTTP_ORIGIN": origin}
    url = route(voting, VOTE)
    client = Client()

    with override_settings(CORS_ALLOWED_ORIGINS=[APP, "null", ""]):
        answer = client.post(url, text, content_type="text/plain", **headers)

    assert answer.status_code == 200
    assert CREDENTIALS not in answer


def test_a_server_open_to_every_origin_never_lets_a_copy_be_read(voting) -> None:
    text = wrapped(key_of(voting.users["seer"]), vote_body(voting, "wolf", 1000))
    with override_settings(CORS_ALLOW_ALL_ORIGINS=True):
        answer = plain(route(voting, VOTE), text)

    assert answer["Access-Control-Allow-Origin"] == "*"
    assert CREDENTIALS not in answer


def test_the_usual_road_and_the_preflight_never_carry_the_credentials_header(
    voting,
) -> None:
    url = route(voting, VOTE)
    body = vote_body(voting, "wolf", 1000)
    usual = by_key(url, key_of(voting.users["seer"]), body)
    asked = Client().options(
        url, HTTP_ORIGIN=APP, HTTP_ACCESS_CONTROL_REQUEST_METHOD="POST"
    )
    for answer in (usual, asked):
        assert answer["Access-Control-Allow-Origin"] == APP
        assert CREDENTIALS not in answer


THREE = ("/action/", "/ready/", "/vote/")


def test_no_other_route_takes_a_copy(voting) -> None:
    """Every route the server has, asked with a good key: only the three read it."""
    key = key_of(voting.users["seer"])
    text = wrapped(key, vote_body(voting, "wolf", 1000))
    others = [r for r in ROUTES if not r.endswith(THREE)]
    assert len(ROUTES) == len(others) + len(THREE)
    game = str(voting.game.id)
    for known in others:
        url = known.replace("8f14e45f-ceea-467a-9b36-5b2ba8d5b3a1", game)
        on = plain(url, text)
        with override_settings(SECOND_COPY=False):
            off = plain(url, text)
        assert CREDENTIALS not in on, url
        assert on.status_code == off.status_code, url


@pytest.mark.parametrize("method", ["put", "patch", "get"])
def test_only_a_post_is_a_copy(voting, method) -> None:
    text = wrapped(key_of(voting.users["seer"]), vote_body(voting, "wolf", 1000))
    answer: Any = Client().generic(
        method.upper(), route(voting, VOTE), text, "text/plain", HTTP_ORIGIN=APP
    )
    assert answer.status_code == 401
    assert CREDENTIALS not in answer


@pytest.mark.parametrize("name", ["action", "ready", "vote"])
def test_a_hostile_copy_never_makes_the_route_fail(voting, name) -> None:
    url = f"/api/onuw/games/{voting.game.id}/{name}/"
    key = key_of(voting.users["seer"])
    odd = [body for body, _ in HOSTILE]
    odd += [b"[" * LIMIT, b'{"key":' * (LIMIT // 7), b"9" * LIMIT, b'{"key":"\\ud800"}']
    odd += [wrapped("\u00e9\u2028", {}).encode(), b'{"key":"' + b"\xff" * 9 + b'"}']
    odd += [wrapped(key, {"asked": 1, "stage": "\x00", "picks": [[]]}).encode()]
    for body in odd:
        assert plain(url, body).status_code in (400, 401, 413), body[:30]


class TestTheSwitch:
    def test_it_is_off_until_the_environment_says_on(self) -> None:
        base = (settings.BASE_DIR / "config" / "settings" / "base.py").read_text()
        assert 'SECOND_COPY = os.environ.get("SECOND_COPY", "") == "on"' in base

    @pytest.mark.parametrize("name", [VOTE, READY, ACTION])
    @pytest.mark.parametrize("cookie", [False, True])
    def test_off_these_requests_get_what_they_got(self, voting, name, cookie) -> None:
        """No key is read: 401 with no cookie, 415 with one, never a credentials
        header, nothing stored."""
        browser = Client()
        if cookie:
            browser.force_login(voting.users["seer"])
        text = wrapped(key_of(voting.users["seer"]), vote_body(voting, "wolf", 1000))
        with override_settings(SECOND_COPY=False):
            answer = plain(route(voting, name), text, browser)
        assert answer.status_code == (415 if cookie else 401)
        assert CREDENTIALS not in answer
        assert voting.role_of("seer").vote_target_id is None

    def test_off_the_usual_road_is_as_ever(self, voting) -> None:
        with override_settings(SECOND_COPY=False):
            answer = first_of(voting, "seer", VOTE, vote_body(voting, "wolf", 1000))
        assert told(answer) == (200, None)


def test_the_three_routes_are_the_only_ones_marked() -> None:
    marked = {
        route
        for route in ROUTES
        if issubclass(
            getattr(resolve(route).func, "cls", object), second_copy.TakesSecondCopy
        )
    }
    assert {r.rsplit("/", 2)[1] for r in marked} == {"action", "ready", "vote"}
    assert reverse("core:health-check") not in marked
