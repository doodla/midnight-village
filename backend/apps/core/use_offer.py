"""The host takes up what the game offers for the table's settings
(``POST /lobbies/<code>/use-offer/``).

What is offered is the game's to say (``GameHooks.apply_offer``). The host's phone sends
back the offer it showed, and it counts only while the game still offers the same.
"""

from __future__ import annotations

from typing import Any

from django.db import transaction

from rest_framework import status
from rest_framework.permissions import IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from . import asked as ask
from .games import hooks_for
from .lobbies import announce_lobby
from .models import Lobby
from .serializers import LobbySerializer

# In ``Lobby.asked``, beside the settings keys: the last offer used.
LANE = "use-offer"


def _refused(status_code: int, detail: str, **code: str) -> Response:
    return Response({"detail": detail, **code}, status=status_code)


class LobbyUseOfferView(APIView):
    """``{"offer": <as the lobby body showed it>, "asked": <optional>}``: all of the offer
    is applied, or nothing. Answers the lobby body, as the settings PATCH does.

    A copy of a tap that worked (the same ``asked``) changes nothing and is answered with
    the table as it is.

    409 ``offer_moved`` when the game offers something else now, or nothing; 409 ``stale_request`` when this host changed one of the same
    settings in a later tap (``apps.core.asked``)."""

    permission_classes = [IsAuthenticated]

    def post(self, request: Request, code: str) -> Response:
        with transaction.atomic():
            lobby = Lobby.objects.select_for_update().filter(code=code).first()
            if lobby is None:
                return _refused(404, "Lobby not found.", code="lobby_not_found")
            user_id = request.user.id
            if not lobby.is_host(user_id):
                return _refused(403, "Only the host can use the offer.")
            if lobby.status == Lobby.Status.IN_GAME:
                return _refused(
                    409,
                    "Settings cannot change while a game is in progress.",
                    code="lobby_in_game",
                )
            body: Any = request.data
            offer = body.get("offer") if isinstance(body, dict) else None
            if not isinstance(offer, dict):
                return _refused(
                    400, "Send the offer as it was shown.", code="bad_request"
                )
            asked, refusal = ask.read(body)
            if refusal is not None:
                return refusal

            # A copy of a tap already applied (its answer was lost). The same offer may
            # stand again since, made by another friend who left.
            if asked is not None and lobby.asked.get(LANE) == [user_id, asked]:
                return Response(LobbySerializer(lobby).data)
            changed = hooks_for(lobby).apply_offer(lobby, offer)
            if changed is None:
                return _refused(409, "The table has changed since.", code="offer_moved")
            _, newest = ask.fresh(lobby.asked, changed, user_id, asked)
            if newest is not None:
                return ask.stale_response(newest)

            lobby.settings = {**lobby.settings, **changed}
            lobby.asked = ask.noted(lobby.asked, [*changed, LANE], user_id, asked)
            lobby.save(update_fields=["settings", "asked", "updated_at"])
            data = announce_lobby(lobby)
        return Response(data, status=status.HTTP_200_OK)
