"""A second way to reach four game POSTs on a negotiated game socket.

Only the connection supplies the game and the credential. The actual DRF views
check the access token again (including expiry and active account), membership,
the stage and tap order. The transport id only matches a reply to its sender.
A retry over HTTP carries the same body, including asked, chosen or seen.
"""

from __future__ import annotations

import json
import logging
from io import BytesIO
from typing import Any

from django.core.handlers.asgi import ASGIRequest

from channels.db import database_sync_to_async
from rest_framework.response import Response

from apps.core import failures, frames, timers
from apps.core.asked import MOST
from apps.core.channel_layer import RequestAllowanceMiddleware
from apps.core.middleware import socket_pool

from . import views_play

logger = logging.getLogger(__name__)

CAPABILITY = {"type": "actions", "version": 1}
MAX_BYTES = 16 * 1024
_VIEWS = {
    "vote": views_play.VoteView.as_view(),
    "ready": views_play.ReadyView.as_view(),
    "action": views_play.NightActionView.as_view(),
    "night-results/seen": views_play.NightResultsSeenView.as_view(),
}


def envelope(request_id: int, status: int, body: dict[str, Any]) -> dict[str, Any]:
    return {"type": "action_reply", "id": request_id, "status": status, "body": body}


async def reply(text: str | None, game_id: str, token: str) -> dict[str, Any] | None:
    """None for an unsupported frame. No arbitrary routing or channel dispatch."""
    if not text or len(text) > MAX_BYTES or len(text.encode()) > MAX_BYTES:
        return None
    try:
        frame = json.loads(text)
        if frame == {"type": "ping"}:
            return {"type": "pong"}
        if (
            not isinstance(frame, dict)
            or frame.keys() != {"type", "id", "kind", "body"}
            or frame["type"] != "action"
            or type(frame["id"]) is not int
            or not 0 < frame["id"] <= MOST
            or not isinstance(frame["kind"], str)
            or frame["kind"] not in _VIEWS
            or not isinstance(frame["body"], dict)
        ):
            return None
        data = json.dumps(frame["body"], allow_nan=False).encode()
    except ValueError, RecursionError:
        return None
    kind, request_id = frame["kind"], frame["id"]
    if kind in ("vote", "ready") and frame["body"].get("asked") is None:
        return envelope(
            request_id, 400, {"code": "bad_request", "detail": "asked is required."}
        )
    if kind == "action" and frame["body"].get("action_type") != "choose":
        return envelope(
            request_id, 400, {"code": "bad_request", "detail": "Expected a choose."}
        )
    try:
        status, body = await database_sync_to_async(
            _post, thread_sensitive=False, executor=socket_pool("actions", 6)
        )(game_id, token, kind, data)
    except Exception as error:
        # No request body, credential or internal exception on the wire. The
        # phone can still retry the identical action via HTTP.
        logger.exception("Game socket action failed")
        failures.tell_beside("request_failed", error)  # as an HTTP 500 counts
        return envelope(request_id, 500, {"detail": "Action failed."})
    return envelope(request_id, status, body)


def _post(
    game_id: str, token: str, kind: str, data: bytes
) -> tuple[int, dict[str, Any]]:
    """Use the HTTP view's authentication, validation, rendering and Redis budget.
    No loopback network request. The player is never supplied by the frame."""
    request = ASGIRequest(
        {
            "method": "POST",
            "path": f"/api/onuw/games/{game_id}/{kind}/",
            "headers": [
                (b"authorization", b"Bearer " + token.encode()),
                (b"content-type", b"application/json"),
                (b"content-length", str(len(data)).encode()),
            ],
        },
        BytesIO(data),
    )
    view = _VIEWS[kind]
    ask = RequestAllowanceMiddleware(lambda req: view(req, game_id=game_id))
    try:
        with frames.action_view():
            response = ask(request)
        if isinstance(response, Response):
            response.render()
        return response.status_code, json.loads(response.content)
    finally:
        timers.release_connections()
