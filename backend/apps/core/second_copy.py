"""A tap sent a second time as a plain request, for a phone whose line was cut.

A browser may keep a dead connection for many seconds and hang every request on it. A
"simple" cross-origin POST with cookies allowed goes by a connection of its own, at
once. To be simple it is ``text/plain`` and has no ``Authorization`` header, so the
access key is in the body::

    {"key": "<access key>", "body": {<the tap's own body, with its "asked">}}

A view takes one by naming ``TakesSecondCopy`` first among its bases: the vote, Ready
and the night choice do, no other. ``SECOND_COPY`` off (the default), or any other kind
of request: nothing here runs.

* **The key** goes through ``JWTAuthentication`` as if it had come in the header, so it
  is refused for the same reasons in the same words. It is the only way in: a cookie the
  browser sends is not looked at.
* **A request with an ``Authorization`` header is no second copy.** Two keys could name
  two people, and a simple request never has that header. Its body is not read, and it
  is answered as ``text/plain`` always was.
* **``asked`` is required** (``asked.py``): a copy may arrive after a newer tap, and must
  then lose to it.
* **``LIMIT``** is checked before the body is parsed. The largest real one is under
  half of it.
* **The key is dropped once it is judged.** The view gets the tap's body alone,
  ``request.auth`` stays empty (a token's text is the key), and an error raised while the
  key was judged leaves without the frames that held it.
* **The app's page may read the answer** only from an origin in ``CORS_ALLOWED_ORIGINS``,
  never where every origin is allowed.

What it answers: ``docs/specs/onuw/api-contract-v2.md``, section 9.
"""

from __future__ import annotations

from io import BytesIO
from typing import Any

from django.conf import settings
from django.http import HttpRequest

from rest_framework import status
from rest_framework.exceptions import APIException, ParseError
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView
from rest_framework_simplejwt.authentication import (
    AUTH_HEADER_TYPES,
    JWTAuthentication,
)

from . import asked as ask
from .parsers import SafeJSONParser

LIMIT = 1024
KIND = "text/plain"


class TooLargeError(APIException):
    status_code = status.HTTP_413_REQUEST_ENTITY_TOO_LARGE
    default_detail = "The request is too large."
    default_code = "too_large"


class Door(JWTAuthentication):
    """One copy's parser and its only authenticator: the first hands the key to the
    second and the rest of the body to the view."""

    media_type = KIND

    def __init__(self) -> None:
        super().__init__()
        self.key: str | None = None

    def parse(
        self, stream: Any, media_type: Any = None, parser_context: Any = None
    ) -> Any:
        """The tap's own body. One that cannot be read holds no key: the caller is then
        refused as one who showed none."""
        raw = stream.read(LIMIT + 1)
        if len(raw) > LIMIT:
            raise TooLargeError
        try:
            sent = SafeJSONParser().parse(BytesIO(raw), KIND, {})
        except ParseError:
            return {}
        if not isinstance(sent, dict) or not isinstance(sent.get("key"), str):
            return {}
        self.key = sent["key"]
        return sent.get("body")

    def authenticate(self, request: Request) -> tuple[Any, Any] | None:
        try:
            known = super().authenticate(request)
        except Exception as error:
            raise error.with_traceback(None) from None  # its frames hold the key
        return None if known is None else (known[0], None)

    def get_header(self, request: Request) -> Any:
        _ = request.data  # reads the body, once: ``parse``
        key, self.key = self.key, None
        return (
            None
            if key is None
            else f"{AUTH_HEADER_TYPES[0]} {key}".encode("utf-8", "replace")
        )


def _is_copy(request: HttpRequest) -> bool:
    return (
        settings.SECOND_COPY
        and request.method == "POST"
        and request.content_type == KIND
        and "HTTP_AUTHORIZATION" not in request.META
    )


def _is_the_apps(origin: str | None) -> bool:
    if not origin or origin == "null":
        return False
    if getattr(settings, "CORS_ALLOW_ALL_ORIGINS", False):
        return False
    return origin in getattr(settings, "CORS_ALLOWED_ORIGINS", ())


class TakesSecondCopy(APIView):
    """A view whose POST may also come as a second copy. ``door``: this one did."""

    door: Door | None = None

    def initialize_request(
        self, request: HttpRequest, *args: Any, **kwargs: Any
    ) -> Request:
        self.door = Door() if _is_copy(request) else None
        return super().initialize_request(request, *args, **kwargs)

    def get_parsers(self) -> list[Any]:
        return super().get_parsers() if self.door is None else [self.door]

    def get_authenticators(self) -> list[Any]:
        return super().get_authenticators() if self.door is None else [self.door]

    def initial(self, request: Request, *args: Any, **kwargs: Any) -> None:
        super().initial(request, *args, **kwargs)
        if self.door is None:
            return
        if not isinstance(request.data, dict) or ask.FIELD not in request.data:
            raise ParseError("asked is required (when the phone was tapped).")

    def finalize_response(
        self, request: Request, response: Response, *args: Any, **kwargs: Any
    ) -> Response:
        response = super().finalize_response(request, response, *args, **kwargs)
        if self.door is not None and _is_the_apps(request.headers.get("Origin")):
            response["Access-Control-Allow-Credentials"] = "true"
        return response
