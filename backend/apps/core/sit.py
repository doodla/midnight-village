"""A friend who scanned a table's code is seated with one request
(``POST /lobbies/<code>/sit/``): the rough front of ``frontend/web/village_front.html``.

The guest account and the seat are made together or not at all, so a table that is full or
gone leaves no account behind. The name is the animal of the seat's own mark, which nobody
else at the table holds; ``rename`` changes it. A plain request with no body and no header of
its own, so a browser asks no preflight. A phone with an account never comes here: it joins
as itself.

The answer also says when the page should load the app (``first``): ``table`` once the table
is drawn, ``together`` at once. Which one is learned from what phones report
(``Arrivals``), not set by hand.
"""

from __future__ import annotations

import json
import random
import threading
import uuid
from collections import deque
from statistics import median
from typing import Any

from django.db import transaction

from rest_framework import status
from rest_framework.permissions import AllowAny
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView
from rest_framework_simplejwt.tokens import RefreshToken

from . import practice, tokens, too_late
from .lobbies import LobbyFullError, add_member, announce_lobby
from .models import Lobby, User
from .throttles import ClientAddressThrottle, SignUpThrottle

ANIMALS = {
    "crow": "Crow",
    "key": "Magpie",
    "moth": "Moth",
    "bell": "Cat",
    "thorn": "Hedgehog",
    "antler": "Stag",
    "hare": "Hare",
    "lantern": "Firefly",
    "spindle": "Spider",
    "scythe": "Mantis",
}


class SitError(Exception):
    """A seat refused: the HTTP status and join's own generic ``code``."""

    def __init__(self, status_code: int, code: str) -> None:
        super().__init__(code)
        self.status_code = status_code
        self.code = code


def _seat(lobby: Lobby) -> User:
    token = tokens.assign_token(lobby)
    if token is None:
        raise LobbyFullError
    user = User.objects.create_user(
        username=str(uuid.uuid4()),
        password=None,
        display_name=ANIMALS[token],
        is_guest=True,
    )
    add_member(lobby, user.pk, token)
    return user


def sit(code: str) -> dict[str, Any]:
    """Make a guest and seat them at the waiting table ``code``; return what the guest
    sign-up and the join answer. Raises SitError with join's codes."""
    with transaction.atomic():
        lobby = Lobby.objects.select_for_update().filter(code=code).first()
        if lobby is None:
            raise SitError(404, "lobby_not_found")
        if lobby.status != Lobby.Status.WAITING:
            raise SitError(400, "lobby_closed")
        try:
            try:
                with transaction.atomic():
                    user = _seat(lobby)
            except LobbyFullError:
                if not practice.make_room(lobby):
                    raise
                user = _seat(lobby)
        except LobbyFullError:
            raise SitError(400, "lobby_full") from None
        refresh = RefreshToken.for_user(user)
        data = announce_lobby(lobby)
        too_late.check()
    return {
        "access": str(refresh.access_token),
        "refresh": str(refresh),
        "user": {"id": user.pk, "display_name": user.display_name},
        "lobby": data,
    }


class Arrivals:
    """What the last phones measured, and the load order the next one is told.

    Each order is tried ``LEAST`` times, then the one whose phones had both the table and
    the app sooner (medians, added) is told, but for one phone in ``TRY`` which gets the
    other, so a change of phones, line or build is noticed. Kept in this process: the rough
    version forgets on a restart."""

    ORDERS = ("table", "together")
    LEAST, KEEP, TRY = 5, 60, 10

    def __init__(self, seed: int = 0) -> None:
        self._seen: dict[str, deque[float]] = {
            order: deque(maxlen=self.KEEP) for order in self.ORDERS
        }
        self._rng = random.Random(seed)  # noqa: S311 (seeded for replay, not secret)
        self._lock = threading.Lock()

    def heard(self, order: str, table_ms: float, app_ms: float) -> None:
        with self._lock:
            self._seen[order].append(table_ms + app_ms)

    def order(self) -> str:
        with self._lock:
            fewest = min(self.ORDERS, key=lambda o: len(self._seen[o]))
            if len(self._seen[fewest]) < self.LEAST:
                return fewest
            best = min(self.ORDERS, key=lambda o: median(self._seen[o]))
            if self._rng.randrange(self.TRY) == 0:
                return next(o for o in self.ORDERS if o != best)
            return best


arrivals = Arrivals()


class LobbySitView(APIView):
    authentication_classes: list = []
    permission_classes = [AllowAny]
    throttle_classes = [SignUpThrottle]

    def post(self, request: Request, code: str) -> Response:
        try:
            data = sit(code)
        except SitError as refused:
            return Response({"code": refused.code}, status=refused.status_code)
        return Response(
            {**data, "first": arrivals.order()}, status=status.HTTP_201_CREATED
        )


class ArrivalThrottle(ClientAddressThrottle):
    scope = "field_summary"


class ArrivalView(APIView):
    """A phone's own two times, as ``sendBeacon`` sends them: ``{"first", "table_ms",
    "app_ms"}``. No account, no code, nothing that names anyone."""

    authentication_classes: list = []
    permission_classes = [AllowAny]
    throttle_classes = [ArrivalThrottle]
    MOST_BYTES = 256
    MOST_MS = 120_000

    def post(self, request: Request) -> Response:
        try:
            said = json.loads(request.body[: self.MOST_BYTES])
            first = said["first"]
            times = [float(said["table_ms"]), float(said["app_ms"])]
            if first not in Arrivals.ORDERS:
                raise ValueError(first)
            if not all(0 <= t <= self.MOST_MS for t in times):
                raise ValueError(times)
        except ValueError, KeyError, TypeError, RecursionError:
            return Response({"code": "bad_request"}, status=400)
        arrivals.heard(first, *times)
        return Response(status=status.HTTP_204_NO_CONTENT)
