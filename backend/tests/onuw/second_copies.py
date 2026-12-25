"""What the tests of a tap's second, plain copy share (``apps/core/second_copy.py``):
the copy as a browser sends it, with a real key, and the same tap by the usual road."""

from __future__ import annotations

import json
from typing import Any

from django.http import HttpResponse
from django.test import Client
from django.urls import reverse

from rest_framework_simplejwt.tokens import AccessToken

from tests.onuw.stages import current_stage
from tests.onuw.test_night_windows import Night
from tests.onuw.test_resend import pid

APP = "https://app.example"
VOTE = "onuw:vote"
READY = "onuw:ready"
ACTION = "onuw:night-action"
LIMIT = 1024  # bytes: what a copy may weigh


def key_of(user: Any) -> str:
    """A new access key each call: a test that looks for one keeps the one it sent."""
    return str(AccessToken.for_user(user))


def route(night: Night, name: str) -> str:
    return reverse(name, kwargs={"game_id": str(night.game.id)})


def wrapped(key: Any, body: Any) -> str:
    """The copy's body, as the app writes it."""
    return json.dumps({"key": key, "body": body}, separators=(",", ":"))


def plain(url: str, text: str | bytes, client: Client | None = None, **headers: Any):
    """POST ``text`` as a browser's simple request from the app's page."""
    asked: dict[str, Any] = {"HTTP_ORIGIN": APP, **headers}
    kind = "text/plain;charset=UTF-8"
    return (client or Client()).post(url, text, content_type=kind, **asked)


def by_key(url: str, key: str, body: Any, **headers: Any) -> HttpResponse:
    """The usual road: JSON, the key in the header."""
    headers = {"HTTP_ORIGIN": APP, "HTTP_AUTHORIZATION": f"Bearer {key}", **headers}
    return Client().post(url, json.dumps(body), "application/json", **headers)


def copy_of(night: Night, who: str, name: str, body: Any) -> Any:
    """``who``'s phone sends the second copy of a tap."""
    with night.committed():
        return plain(route(night, name), wrapped(key_of(night.users[who]), body))


def first_of(night: Night, who: str, name: str, body: Any) -> Any:
    """``who``'s phone sends the tap by the usual road."""
    with night.committed():
        return by_key(route(night, name), key_of(night.users[who]), body)


def vote_body(
    night: Night, target: str | None, asked: int, *, lock: bool = True
) -> dict[str, Any]:
    return {
        "target_player_id": None if target is None else pid(night, target),
        "lock": lock,
        "stage": current_stage(night.game.id),
        "asked": asked,
    }


def ready_body(night: Night, ready: bool, asked: int) -> dict[str, Any]:
    return {"ready": ready, "stage": current_stage(night.game.id), "asked": asked}


def told(answer: Any) -> tuple[int, str | None]:
    return answer.status_code, answer.json().get("code")
