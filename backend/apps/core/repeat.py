"""An ordinary request in an envelope, for a phone whose line dropped and is back.

``POST /api/repeat/``, ``text/plain``, ``{"token", "method", "path", "body"}``. Why, the
list, the refusals and when the app may use it: ``docs/specs/onuw/api-contract-v2.md``,
section 11.

``RepeatMiddleware`` takes the ordinary request out of the envelope and hands THAT on, so
sessions, CSRF, the URL list, authentication, throttles and the view all meet an ordinary
request and none knows of a repeat. It is a middleware and not a view that calls another
view because a view runs after the session and CSRF layers have read the outer request's
cookies, and because everything between the two would need a second path. The new request
is built, never edited in place: Django keeps what it read of the old one
(``request.headers``, ``request.COOKIES``).

The browser sends the envelope from any site without asking first (no preflight), with this
site's cookies. So the outer cookies and ``Authorization`` never reach the new request: who
asks is the token inside, or nobody.
"""

from __future__ import annotations

import json
import logging
import re
from collections.abc import Callable
from io import BytesIO
from typing import Any

from django.conf import settings
from django.core.handlers.wsgi import WSGIRequest
from django.http import Http404, HttpRequest, HttpResponse, JsonResponse
from django.http.response import HttpResponseBase
from django.urls import Resolver404, resolve
from django.views import View

from corsheaders.middleware import (
    ACCESS_CONTROL_ALLOW_CREDENTIALS,
    ACCESS_CONTROL_ALLOW_ORIGIN,
    CorsMiddleware,
)
from rest_framework.exceptions import NotAuthenticated, ParseError

from .parsers import SafeJSONParser

logger = logging.getLogger(__name__)

ADDRESS = "/api/repeat/"
# A vote with its token is under 1 KB.
MOST_BYTES = 8_192
TOKEN = re.compile(r"[A-Za-z0-9_.-]+")
# Plain names between single slashes: no query, no dots, no percent sign, no host.
PLAIN_PATH = re.compile(r"(?:/[A-Za-z0-9_-]+)+/")
OF_THE_ENVELOPE = (
    "HTTP_COOKIE",
    "HTTP_AUTHORIZATION",
    "CONTENT_TYPE",
    "CONTENT_LENGTH",
    "HTTP_TRANSFER_ENCODING",
)


def _bad_request(detail: str) -> JsonResponse:
    return JsonResponse({"detail": detail, "code": "bad_request"}, status=400)


def _not_repeatable() -> JsonResponse:
    """The one refusal of everything off the list, whether it exists or not."""
    return JsonResponse(
        {"detail": "This request cannot be repeated.", "code": "not_repeatable"},
        status=400,
    )


def _nobody() -> JsonResponse:
    """The ordinary views' answer to a request without a token."""
    error = {"status_code": 401, "detail": NotAuthenticated.default_detail}
    return JsonResponse(
        {"error": error}, status=401, headers={"WWW-Authenticate": 'Bearer realm="api"'}
    )


def _is_listed(method: str, path: str, body: Any) -> bool:
    if not PLAIN_PATH.fullmatch(path):
        return False
    try:
        name = resolve(path).view_name
    except Resolver404:
        return False
    if settings.REPEATABLE_REQUESTS.get(name) != method:
        return False
    if method == "GET":
        return body is None
    return isinstance(body, dict) and "asked" in body


def _unwrap(request: HttpRequest) -> HttpRequest | HttpResponse:
    """The ordinary request in the envelope, or the refusal."""
    if request.content_type != "text/plain":
        return _bad_request("Send text/plain: any other type asks a preflight first.")
    raw = request.read(MOST_BYTES + 1)
    if len(raw) > MOST_BYTES:
        return _bad_request("The envelope is too large.")
    try:
        envelope = SafeJSONParser().parse(BytesIO(raw))
    except ParseError:
        envelope = None
    if not isinstance(envelope, dict):
        return _bad_request("The envelope must be a JSON object.")

    token = envelope.get("token")
    if not isinstance(token, str) or not TOKEN.fullmatch(token):
        return _nobody()
    method, path, body = (envelope.get(key) for key in ("method", "path", "body"))
    if not isinstance(method, str) or not isinstance(path, str):
        return _bad_request("method and path must be text.")
    if not _is_listed(method, path, body):
        return _not_repeatable()

    payload = b"" if body is None else json.dumps(body, allow_nan=False).encode()
    environ = {k: v for k, v in request.META.items() if k not in OF_THE_ENVELOPE}
    environ |= {
        "REQUEST_METHOD": method,
        "PATH_INFO": path,
        "QUERY_STRING": "",
        "HTTP_AUTHORIZATION": f"Bearer {token}",
        "CONTENT_LENGTH": str(len(payload)),
        "wsgi.input": BytesIO(payload),
        "wsgi.url_scheme": request.scheme,
    }
    if payload:
        environ["CONTENT_TYPE"] = "application/json"
    return WSGIRequest(environ)


class RepeatMiddleware:
    """Everything after this one sees the ordinary request."""

    def __init__(self, get_response: Callable[[HttpRequest], HttpResponse]) -> None:
        self.get_response = get_response

    def __call__(self, request: HttpRequest) -> HttpResponse:
        if request.path_info != ADDRESS:
            return self.get_response(request)
        if request.method != "POST":
            return HttpResponse(status=405, headers={"Allow": "POST"})
        try:
            ordinary = _unwrap(request)
        except Exception as error:
            # Only the kind of fault: its text and its traceback's values may hold the
            # token.
            logger.error("a repeat could not be unwrapped: %s", type(error).__name__)
            ordinary = _bad_request("The envelope could not be read.")
        if isinstance(ordinary, HttpResponse):
            return ordinary
        response = self.get_response(ordinary)
        response.cookies.clear()
        return response


class RepeatCorsMiddleware(CorsMiddleware):
    """django-cors-headers, which allows credentials everywhere or nowhere, allowing them
    on ``ADDRESS`` alone: the browser then lets the app read the answer to a request that
    carried them. Which origins are listed stays its decision; in development it answers
    ``*``, which a browser refuses beside credentials, so the origin is named."""

    def add_response_headers(
        self, request: HttpRequest, response: HttpResponseBase
    ) -> HttpResponseBase:
        super().add_response_headers(request, response)
        if (
            request.path_info == ADDRESS
            and ACCESS_CONTROL_ALLOW_ORIGIN in response.headers
        ):
            response[ACCESS_CONTROL_ALLOW_ORIGIN] = request.headers["origin"]
            response[ACCESS_CONTROL_ALLOW_CREDENTIALS] = "true"
        return response


class RepeatView(View):
    """The address's place in the URL list: its name, and the checks that walk every
    route. The middleware answers before any view."""

    def post(self, request: HttpRequest) -> HttpResponse:
        raise Http404
