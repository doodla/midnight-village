"""WebSocket authentication middleware for Django Channels."""

from typing import Any
from urllib.parse import parse_qs

from django.contrib.auth import get_user_model
from django.contrib.auth.models import AnonymousUser

from channels.db import database_sync_to_async
from channels.middleware import BaseMiddleware
from rest_framework_simplejwt.tokens import AccessToken

User = get_user_model()


def query_values(scope: dict[str, Any], name: str) -> list[str]:
    """Every value of ``name`` in the address a socket was opened with. Any bytes can
    be read: one that is not UTF-8 stands as U+FFFD."""
    query = scope.get("query_string", b"").decode("utf-8", errors="replace")
    return parse_qs(query, keep_blank_values=True).get(name, [])


@database_sync_to_async
def get_user_from_token(token_str: str):
    """Validate a JWT access token and return the associated user."""
    try:
        # simplejwt's own annotation wants a Token here; it takes the encoded string too.
        token = AccessToken(token_str)  # ty: ignore[invalid-argument-type]
        return User.objects.get(id=token["user_id"])
    except Exception:
        return AnonymousUser()


class JWTAuthMiddleware(BaseMiddleware):
    """
    Channels middleware that authenticates WebSocket connections via JWT.

    Expects the token in the query string: ws://host/path/?token=<jwt>. The phone may
    add where it was (``at``), which the consumer reads (``query_values``).
    """

    async def __call__(self, scope, receive, send):
        # Skip if user is already authenticated (e.g., set by test harness)
        existing_user = scope.get("user")
        if existing_user is not None and not existing_user.is_anonymous:
            return await super().__call__(scope, receive, send)

        token_list = [token for token in query_values(scope, "token") if token]

        if token_list:
            scope["user"] = await get_user_from_token(token_list[0])
            if len(token_list) == 1 and scope["user"].is_authenticated:
                # Only a real JWT sign-in can opt in to game actions. Each
                # action checks this same credential again through DRF.
                scope["authenticated_token"] = token_list[0]
        else:
            scope["user"] = AnonymousUser()

        return await super().__call__(scope, receive, send)
