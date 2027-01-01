"""WebSocket URL routing for core app."""

from django.urls import path

from channels.routing import URLRouter

from . import consumers, converters  # noqa: F401  (converters: ``<code:code>``)
from .middleware import JWTAuthMiddleware

websocket_urlpatterns = [
    path("ws/lobby/<code:code>/", JWTAuthMiddleware(consumers.LobbyConsumer.as_asgi())),
]


class SocketRouter(URLRouter):
    """An address no socket has is refused, as an unknown table is (Channels' own answer
    is an exception, a 500 to the phone)."""

    async def __call__(self, scope, receive, send):
        root = scope.get("root_path", "")
        path = scope["path"].removeprefix(root).lstrip("/")
        under_root = scope["path"].startswith(root)
        if under_root and any(route.pattern.match(path) for route in self.routes):
            return await super().__call__(scope, receive, send)
        await send({"type": "websocket.close", "code": 4004})
