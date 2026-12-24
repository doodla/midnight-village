"""WebSocket URL routing for core app."""

from django.urls import path

from . import consumers, converters  # noqa: F401  (converters: ``<code:code>``)

websocket_urlpatterns = [
    path("ws/lobby/<code:code>/", consumers.LobbyConsumer.as_asgi()),
]
