"""WebSocket authentication middleware for Django Channels."""

import os
from concurrent.futures import ThreadPoolExecutor
from functools import cache
from typing import Any
from urllib.parse import parse_qs

from django.contrib.auth import get_user_model
from django.contrib.auth.models import AnonymousUser

from channels.db import database_sync_to_async
from channels.middleware import BaseMiddleware
from rest_framework_simplejwt.tokens import AccessToken

from . import timers

User = get_user_model()


@cache
def _pool(_pid: int, name: str, size: int) -> ThreadPoolExecutor:
    """A fork inherits the pool but none of its threads. Each child needs its own."""
    return ThreadPoolExecutor(max_workers=size, thread_name_prefix=name)


def socket_pool(name: str, size: int) -> ThreadPoolExecutor:
    return _pool(os.getpid(), name, size)


def handshake_worker() -> ThreadPoolExecutor:
    """Keep short reads out of Channels' single thread used for dispatch."""
    return socket_pool("handshake", 4)


def query_values(scope: dict[str, Any], name: str) -> list[str]:
    """Every value of ``name`` in the address a socket was opened with. Any bytes can
    be read: one that is not UTF-8 stands as U+FFFD."""
    query = scope.get("query_string", b"").decode("utf-8", errors="replace")
    return parse_qs(query, keep_blank_values=True).get(name, [])


class JWTAuthMiddleware(BaseMiddleware):
    """
    Channels middleware that authenticates WebSocket connections via JWT.

    Expects the token in the query string: ws://host/path/?token=<jwt>. The phone may
    add where it was (``at``), which the consumer reads (``query_values``).
    """

    @property
    def consumer_class(self):
        """Keep the routed Channels consumer visible for introspection."""
        return self.inner.consumer_class

    def lookup(self, scope, user_id):
        return User.objects.get(id=user_id)

    def authenticate(self, scope, token_str: str):
        try:
            token = AccessToken(token_str)  # ty: ignore[invalid-argument-type]
            return self.lookup(scope, token["user_id"])
        except Exception:
            return AnonymousUser()
        finally:
            timers.release_connections()

    async def __call__(self, scope, receive, send):
        scope = dict(scope)
        # Skip if user is already authenticated (e.g., set by test harness)
        existing_user = scope.get("user")
        if existing_user is not None and not existing_user.is_anonymous:
            return await super().__call__(scope, receive, send)

        token_list = [token for token in query_values(scope, "token") if token]

        if token_list:
            scope["user"] = await database_sync_to_async(
                self.authenticate, thread_sensitive=False, executor=handshake_worker()
            )(scope, token_list[0])
            if len(token_list) == 1 and scope["user"].is_authenticated:
                # Only a real JWT sign-in can opt in to game actions. Each
                # action checks this same credential again through DRF.
                scope["authenticated_token"] = token_list[0]
        else:
            scope["user"] = AnonymousUser()

        return await super().__call__(scope, receive, send)
