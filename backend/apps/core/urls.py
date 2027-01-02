"""
Core app URL configuration.
"""

from django.urls import path

from rest_framework_simplejwt.views import TokenObtainPairView

from . import converters, leaving, rename, use_offer, views  # noqa: F401  (converters: ``<code:code>``)
from .auth import AccountTokenRefreshView

app_name = "core"

urlpatterns = [
    path("health/", views.health_check, name="health-check"),
    path("auth/token/", TokenObtainPairView.as_view(), name="token_obtain_pair"),
    path(
        "auth/token/refresh/", AccountTokenRefreshView.as_view(), name="token_refresh"
    ),
    path("auth/guest/", views.GuestCreateView.as_view(), name="guest-create"),
    path("lobbies/", views.LobbyCreateView.as_view(), name="lobby-list"),
    path("lobbies/<code:code>/", views.LobbyDetailView.as_view(), name="lobby-detail"),
    path("lobbies/<code:code>/join/", views.LobbyJoinView.as_view(), name="lobby-join"),
    path(
        "lobbies/<code:code>/leave/", views.LobbyLeaveView.as_view(), name="lobby-leave"
    ),
    path(
        "lobbies/<code:code>/play-again/",
        views.LobbyPlayAgainView.as_view(),
        name="lobby-play-again",
    ),
    path(
        "lobbies/<code:code>/again/", views.LobbyAgainView.as_view(), name="lobby-again"
    ),
    path(
        "lobbies/<code:code>/practice/",
        views.LobbyPracticeView.as_view(),
        name="lobby-practice",
    ),
    path(
        "lobbies/<code:code>/rename/",
        rename.LobbyRenameView.as_view(),
        name="lobby-rename",
    ),
    path(
        "lobbies/<code:code>/take-off/",
        leaving.LobbyTakeOffView.as_view(),
        name="lobby-take-off",
    ),
    path(
        "lobbies/<code:code>/use-offer/",
        use_offer.LobbyUseOfferView.as_view(),
        name="lobby-use-offer",
    ),
    path("stats/online/", views.OnlineStatsView.as_view(), name="online-stats"),
    path("me/table/", views.MyTableView.as_view(), name="my-table"),
    path("auth/logout/", views.LogoutView.as_view(), name="logout"),
]
