"""The key in a second copy's body reaches nothing that is written down or sent back
(``apps/core/second_copy.py``).

Every test plants a key and looks for it, whole and in parts, in: every log record at
DEBUG (its text, its arguments, what it carries, its traceback), every answer of every
status, Django's crash reports (the page a DEBUG server shows and the text one a live
server would mail), the request's own repr, the speed report and the database.
"""

from __future__ import annotations

import logging
import sys
from itertools import chain
from typing import Any
from unittest.mock import patch

from django.apps import apps
from django.core.signals import got_request_exception
from django.db import OperationalError, connection
from django.test import Client, override_settings
from django.views.debug import ExceptionReporter

import pytest
from rest_framework.response import Response
from rest_framework_simplejwt.authentication import JWTAuthentication

from apps.core import second_copy
from apps.onuw.views_play import VoteView
from tests.onuw.second_copies import (
    ACTION,
    APP,
    LIMIT,
    READY,
    VOTE,
    key_of,
    plain,
    ready_body,
    route,
    vote_body,
    wrapped,
)
from tests.onuw.test_night_windows import Night
from tests.onuw.test_resend import LONE, choose_body, player, to_talk, to_vote

pytestmark = [pytest.mark.integration, pytest.mark.django_db]

CANARY = "ZqcanaryZqcanaryZqcanary"
OWNER = "owner-key-for-the-test"


class Kept(logging.Handler):
    """Every record as any handler could write it."""

    def __init__(self) -> None:
        super().__init__(logging.DEBUG)
        self.lines: list[str] = []

    def emit(self, record: logging.LogRecord) -> None:
        self.lines.append(self.format(record))
        self.lines.append(repr(vars(record)))
        request = getattr(record, "request", None)
        if request is not None:
            self.lines.append(repr(vars(request)))


@pytest.fixture(autouse=True)
def second_copy_on():
    with override_settings(
        SECOND_COPY=True,
        CORS_ALLOWED_ORIGINS=[APP],
        CORS_ALLOW_ALL_ORIGINS=False,
        FIELD_REPORT_KEY=OWNER,
    ):
        yield


@pytest.fixture
def logs():
    """Every logger there is, open to DEBUG."""
    kept = Kept()
    names = [None, *logging.root.manager.loggerDict]
    held = [
        (one, one.level, one.propagate, one.disabled)
        for one in map(logging.getLogger, names)
    ]
    for one, *_ in held:
        one.setLevel(logging.DEBUG)
        one.disabled = False
        one.addHandler(kept)
    connection.force_debug_cursor = True
    yield kept.lines
    connection.force_debug_cursor = False
    for one, level, propagate, disabled in held:
        one.removeHandler(kept)
        one.setLevel(level)
        one.propagate, one.disabled = propagate, disabled


@pytest.fixture
def voting(make_night) -> Night:
    night = make_night(LONE, night_wave_seconds=60, voting_seconds=120)
    night.start()
    to_vote(night)
    return night


def clean(where: str, text: str, *keys: str) -> None:
    for key in keys:
        parts = [key] if key.count(".") != 2 else [key, *key.split(".")[1:]]
        for part in parts:
            assert part not in text, f"the key is in {where}"


def everything_stored() -> str:
    rows = []
    for model in apps.get_models():
        rows += [repr(list(model.objects.values()))]
    return "\n".join(rows)


def answered(answer: Any) -> str:
    return f"{answer.status_code} {dict(answer.headers)} {answer.content.decode()}"


def test_no_answer_and_no_log_holds_the_key(voting, make_night, logs) -> None:
    """Taken, refused in every way there is, and too large."""
    key = key_of(voting.users["seer"])
    stage = vote_body(voting, "wolf", 2000)
    outside = key_of(type(voting.host).objects.create_user(username="outside"))
    url = route(voting, VOTE)
    said: dict[int, list[str]] = {}

    def send(text: str, to: str = url, **headers: Any) -> None:
        answer = plain(to, text, **headers)
        said.setdefault(answer.status_code, []).append(answered(answer))

    send(wrapped(key, stage))
    send(wrapped(key, {**stage, "asked": 1000, "lock": True}))  # stale
    send(wrapped(key, {**stage, "stage": "over", "asked": 3000}))  # wrong stage
    send(wrapped(key, {**stage, "target_player_id": "x"}))
    send(wrapped(key, {"asked": 1}))
    send(wrapped(key, "no tap"))
    send(wrapped(outside, stage))
    send(wrapped(key, stage), to=url.replace("/vote/", "/action/"))
    send(wrapped(key, stage), to=url.replace(str(voting.game.id), "ABCDEF"))
    send(wrapped(CANARY, stage))
    send(wrapped(f"{CANARY} {CANARY}", stage))
    send(wrapped(key[:-4], stage))
    send(f'{{"key": "{key}", "body": ')  # cut short
    send(f'{{"{key}": 1}}')
    send(wrapped(key, stage) + " " * LIMIT)
    other = key_of(voting.users["wolf"])
    send(wrapped(key, stage), HTTP_AUTHORIZATION=f"Bearer {other}")
    with override_settings(SECOND_COPY=False):
        send(wrapped(key, stage))

    assert {200, 400, 401, 403, 404, 409, 413, 415} <= set(said)
    clean(
        "an answer", "\n".join(chain.from_iterable(said.values())), key, outside, CANARY
    )
    assert any("Unauthorized" in line for line in logs), "the logs were listened to"
    assert any("SELECT" in line for line in logs)
    clean("a log", "\n".join(logs), key, outside, CANARY)


@pytest.mark.parametrize("name", [VOTE, READY, ACTION])
def test_a_crash_after_the_door_does_not_show_the_key(make_night, logs, name) -> None:
    night = make_night(LONE, night_wave_seconds=60, discussion_seconds=300)
    night.start()
    body = {**choose_body(night, "seer", [player(night, "wolf")]), "asked": 1}
    if name != ACTION:
        (to_vote if name == VOTE else to_talk)(night)
        make = vote_body if name == VOTE else ready_body
        body = make(night, "wolf" if name == VOTE else True, 1)  # ty: ignore[invalid-argument-type]
    broken = {VOTE: "submit_vote", READY: "set_ready", ACTION: "submit_choose"}[name]

    with patch(f"apps.onuw.views_play.{broken}", side_effect=RuntimeError("broken")):
        _crash(night, name, body, logs)


@pytest.mark.parametrize("where", ["get_user", "get_validated_token"])
def test_a_crash_while_the_key_is_judged_does_not_show_it(voting, logs, where) -> None:
    """The database fails as the player is looked up: the frames inside the sign-in
    library hold the key, so they are not in the traceback."""
    body = vote_body(voting, "wolf", 1)
    with patch.object(
        JWTAuthentication, where, autospec=True, side_effect=OperationalError("gone")
    ):
        _crash(voting, VOTE, body, logs)


def _crash(night: Night, name: str, body: Any, logs: list[str]) -> None:
    """The copy ends in a 500, as a live server and as a DEBUG one: look in the answer,
    the logs, and what a crash reporter could make of the error where Django tells it."""
    key = key_of(night.users["seer"])
    url, text = route(night, name), wrapped(key, body)
    seen = []

    def crashed(sender: Any, request: Any, **_: Any) -> None:
        error = sys.exc_info()[1]
        report = ExceptionReporter(request, *sys.exc_info())
        clean("a crash page", report.get_traceback_html(), key)
        clean("a crash mail", report.get_traceback_text(), key)
        frames = _frames(error)
        assert "initialize_request" in frames or "view" in frames
        clean("a frame", frames, key)
        clean("the exception", f"{error!r} {error} {vars(error)}", key)
        seen.append(error)

    got_request_exception.connect(crashed)
    try:
        for debug in (False, True):
            with override_settings(DEBUG=debug):
                answer = plain(url, text, Client(raise_request_exception=False))
            assert answer.status_code == 500
            clean(f"the 500 (DEBUG {debug})", answered(answer), key)
    finally:
        got_request_exception.disconnect(crashed)
    assert len(seen) == 2
    assert any("Internal Server Error" in line for line in logs)
    clean("a log", "\n".join(logs), key)


def _frames(error: BaseException | None) -> str:
    """What a crash reporter that keeps each frame's variables would keep."""
    out = []
    while error is not None:
        step = error.__traceback__
        while step is not None:
            out.append(repr(step.tb_frame.f_locals))
            step = step.tb_next
        error = error.__cause__ or error.__context__
    return "\n".join(out)


def test_the_view_is_handed_the_tap_without_the_key(voting) -> None:
    key = key_of(voting.users["seer"])
    seen = []

    def post(self: Any, request: Any, game_id: str) -> Any:
        seen.append(request)
        return Response({})

    with patch.object(VoteView, "post", post):
        plain(route(voting, VOTE), wrapped(key, vote_body(voting, "wolf", 1)))

    (request,) = seen
    assert request.user == voting.users["seer"]
    assert request.auth is None
    assert request.data == vote_body(voting, "wolf", 1)
    held = [
        vars(request),
        *map(vars, request.parsers),
        *map(vars, request.authenticators),
    ]
    clean("the request", f"{request!r} {request} {held!r}", key)


def test_neither_the_speed_report_nor_the_database_holds_the_key(voting) -> None:
    key = key_of(voting.users["seer"])
    taken = plain(route(voting, VOTE), wrapped(key, vote_body(voting, "wolf", 1)))
    assert taken.status_code == 200
    plain(route(voting, VOTE), wrapped(CANARY, vote_body(voting, "wolf", 2)))

    report = Client().get("/api/observe/report/", HTTP_X_FIELD_REPORT_KEY=OWNER)

    assert report.status_code == 200
    clean("the speed report", report.content.decode(), key, CANARY)
    clean("the database", everything_stored(), key, CANARY)


def test_the_doors_own_objects_say_nothing_of_the_key() -> None:
    door = second_copy.Door()
    door.key = CANARY
    clean("a repr", f"{door!r} {door}", CANARY)
