"""WebSocket URL routing for ONUW app."""

from django.db.models import F
from django.urls import path

from apps.core.middleware import JWTAuthMiddleware
from apps.core.models import User

from . import consumers
from .models import LEFT_THE_TABLE


class GameAuth(JWTAuthMiddleware):
    """A single join authenticates the account and proves its seat."""

    def lookup(self, scope, user_id):
        game_id = scope["url_route"]["kwargs"]["game_id"]
        players = User.objects.filter(onuw_roles__game_id=game_id).annotate(
            has_left=F(f"onuw_roles__asked__{LEFT_THE_TABLE}")
        )
        user = players.get(id=user_id, is_active=True)
        # Who left gets no proof: the consumer then says why their line closes.
        if not user.has_left:  # ty: ignore[missing-attribute]
            scope["verified_seat"] = (game_id, user.pk)
        return user


websocket_urlpatterns = [
    path("ws/game/<str:game_id>/", GameAuth(consumers.GameConsumer.as_asgi())),
]
