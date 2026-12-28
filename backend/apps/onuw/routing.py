"""WebSocket URL routing for ONUW app."""

from django.urls import path

from apps.core.middleware import JWTAuthMiddleware
from apps.core.models import User

from . import consumers


class GameAuth(JWTAuthMiddleware):
    """A single join authenticates the account and proves its seat."""

    def lookup(self, scope, user_id):
        game_id = scope["url_route"]["kwargs"]["game_id"]
        user = User.objects.get(id=user_id, is_active=True, onuw_roles__game_id=game_id)
        scope["verified_seat"] = (game_id, user.pk)
        return user


websocket_urlpatterns = [
    path("ws/game/<str:game_id>/", GameAuth(consumers.GameConsumer.as_asgi())),
]
