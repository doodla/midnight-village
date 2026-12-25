"""
Core app views.
"""

from typing import cast

from django.db import transaction

from rest_framework import status
from rest_framework.generics import CreateAPIView, RetrieveAPIView
from rest_framework.permissions import IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from . import after_game, again, keeps_nothing, practice, take_over, too_late
from . import asked as ask
from .effects import send_after_commit
from .games import hooks_for, hooks_for_type, known_only
from .lobbies import (
    LobbyFullError,
    add_member,
    announce_lobby,
    other_active_table,
    told_body,
    touch,
)
from .models import Lobby, LobbyMember, User
from .seed import BadSeedError, debug_seed, seeded_code
from .serializers import LobbyCreateSerializer, LobbySerializer

# The views that are not about one table live in views_home.py; they are offered
# here too, so urls.py and anything that imports them from here need not know.
from .views_home import (  # noqa: F401
    GuestCreateView,
    LogoutView,
    MyTableView,
    OnlineStatsView,
    health_check,
)


class LobbyCreateView(CreateAPIView):
    """Create a new lobby."""

    serializer_class = LobbyCreateSerializer
    permission_classes = [IsAuthenticated]

    def perform_create(self, serializer, seed=None):
        # The host takes the first seat (and token) in the caller's transaction. A
        # person has practice players at one table at a time: a new table clears
        # theirs from the others (``practice.clear_elsewhere``). A DEBUG server's
        # ``debug.seed`` names the code (``apps.core.seed``).
        user_id = cast(int, self.request.user.id)
        cleared = practice.clear_elsewhere(user_id)
        made = {} if seed is None else {"code": seeded_code(seed)}
        lobby = serializer.save(host=self.request.user, **made)
        seat = add_member(lobby, user_id)
        if keeps_nothing.said(self.request):
            keeps_nothing.note(lobby, seat)
        for other in cleared:
            announce_lobby(other)

    def create(self, request, *args, **kwargs):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        try:
            seed = debug_seed(request.data)
        except BadSeedError as exc:
            return Response(
                {"detail": str(exc), "code": "bad_request"},
                status=status.HTTP_400_BAD_REQUEST,
            )

        given = serializer.validated_data.get("settings", {})
        if not isinstance(given, dict):
            return Response(
                {"detail": "Settings must be an object.", "code": "bad_request"},
                status=status.HTTP_400_BAD_REQUEST,
            )

        # ``defaults`` (optional) names a set of settings the game offers for a new
        # table; the settings given in the body win over it. Nothing is written
        # unless the body asks.
        if "defaults" in request.data:
            name = request.data["defaults"]
            offered = (
                hooks_for_type(serializer.validated_data["game_type"]).default_settings(
                    name
                )
                if isinstance(name, str)
                else None
            )
            if offered is None:
                return Response(
                    {"detail": "Unknown defaults.", "code": "bad_request"},
                    status=status.HTTP_400_BAD_REQUEST,
                )
            serializer.validated_data["settings"] = {**offered, **given}

        # What the table starts with is checked now, not at the deal: a combination
        # the game refuses is refused here. Who will sit at the table is not known
        # yet, so the card list is not checked against a player count.
        if "settings" in serializer.validated_data:
            hooks = hooks_for_type(serializer.validated_data["game_type"])
            given = known_only(hooks, serializer.validated_data["settings"])
            serializer.validated_data["settings"] = given
            errors = hooks.validate_settings(given, 0, changed=set(given))
            if errors:
                return Response(
                    # one message, a string, as every refusal's is
                    {"detail": errors[0], "code": "bad_request"},
                    status=status.HTTP_400_BAD_REQUEST,
                )
        with transaction.atomic():
            self.perform_create(serializer, seed)
            # The answer is read before the commit: slow here, it is too late as well.
            data = LobbySerializer(serializer.instance).data
            too_late.check()
        return Response(data, status=status.HTTP_201_CREATED)


class LobbyDetailView(RetrieveAPIView):
    """Retrieve or update (host-only) a lobby by code."""

    serializer_class = LobbySerializer
    permission_classes = [IsAuthenticated]
    lookup_field = "code"
    queryset = Lobby.objects.all()

    def patch(self, request: Request, code: str) -> Response:
        """Merge settings into the lobby's (host only), validate, broadcast lobby_update.

        The keys given are merged over the stored settings, so a screen that sends
        only its own keys cannot drop another screen's. The Lobby row is locked from
        the checks to the save (two host taps cannot interleave), the merged result
        is what the game's validator checks, and nothing is stored if it refuses.
        An optional ``asked`` drops keys a newer tap set (``apps.core.asked``).
        """
        with transaction.atomic():
            try:
                lobby = Lobby.objects.select_for_update().get(code=code)
            except Lobby.DoesNotExist:
                return Response(
                    {"detail": "Lobby not found."},
                    status=status.HTTP_404_NOT_FOUND,
                )

            if not lobby.is_host(request.user.id):
                return Response(
                    {"detail": "Only the host can update lobby settings."},
                    status=status.HTTP_403_FORBIDDEN,
                )

            if lobby.status == Lobby.Status.IN_GAME:
                return Response(
                    {
                        "detail": "Settings cannot change while a game is in progress.",
                        "code": "lobby_in_game",
                    },
                    status=status.HTTP_409_CONFLICT,
                )

            given = (
                request.data.get("settings") if isinstance(request.data, dict) else None
            )
            if given is None:
                return Response(
                    {"detail": "settings field is required."},
                    status=status.HTTP_400_BAD_REQUEST,
                )
            if not isinstance(given, dict):
                return Response(
                    {"detail": "Settings must be an object.", "code": "bad_request"},
                    status=status.HTTP_400_BAD_REQUEST,
                )

            asked, refusal = ask.read(request.data)
            if refusal is not None:
                return refusal
            hooks = hooks_for(lobby)
            given = known_only(hooks, given)
            # A key a newer tap of this user set is dropped; all dropped is 409.
            kept, newest = ask.fresh(lobby.asked, given, request.user.id, asked)
            if newest is not None and not kept:  # every key given was stale
                return ask.stale_response(newest)
            given = kept
            stored = lobby.settings if isinstance(lobby.settings, dict) else {}
            merged = {**stored, **given}
            errors = hooks.validate_settings(
                merged,
                lobby.players.count(),
                changed=set(given),
                max_players=lobby.max_players,
            )
            if errors:
                return Response(
                    {"detail": errors[0], "code": "bad_request"},
                    status=status.HTTP_400_BAD_REQUEST,
                )

            lobby.settings = merged
            lobby.asked = ask.noted(lobby.asked, list(given), request.user.id, asked)
            lobby.save(update_fields=["settings", "asked", "updated_at"])
            data = told_body(lobby)  # one bump: the answer and lobby_update
            send_after_commit(
                [(f"lobby_{lobby.code}", {"type": "lobby.update", "data": data})]
            )

        return Response(data, status=status.HTTP_200_OK)


class LobbyJoinView(APIView):
    """Join an existing lobby. A guest whose browser keeps nothing may get the seat they
    had back (``apps.core.take_over``)."""

    permission_classes = [IsAuthenticated]

    def post(self, request, code):
        # The joining user's row is locked first, so two joins by one user to
        # two tables cannot both pass the one-table check; then the Lobby row,
        # from the checks to the insert, so two joins cannot both take the last
        # seat or the same token. (Lock order: User, then Lobby.) ``no_key``: who
        # holds the Lobby row may write a row that points at this user, which a
        # plain FOR UPDATE stops; each would then wait for the other (a deadlock).
        keeps = keeps_nothing.said(request)
        with transaction.atomic():
            me = (
                User.objects.select_for_update(no_key=True)
                .filter(pk=request.user.pk)
                .first()
            )
            try:
                lobby = Lobby.objects.select_for_update().get(code=code)
            except Lobby.DoesNotExist:
                return Response(
                    {"detail": "Lobby not found.", "code": "lobby_not_found"},
                    status=status.HTTP_404_NOT_FOUND,
                )

            if LobbyMember.objects.filter(lobby=lobby, user=request.user).exists():
                return Response(
                    {
                        "detail": "You are already in this lobby.",
                        "code": "already_in_lobby",
                    },
                    status=status.HTTP_400_BAD_REQUEST,
                )

            if lobby.status != Lobby.Status.WAITING:
                return Response(
                    {
                        "detail": "Lobby is not accepting players.",
                        "code": "lobby_closed",
                    },
                    status=status.HTTP_400_BAD_REQUEST,
                )

            # One table at a time (tables that opt in): a member of another table
            # still waiting is pointed at it instead of getting a second seat.
            other = (
                other_active_table(request.user.id, lobby.pk)
                if hooks_for(lobby).shows_table_extras(lobby)
                else None
            )
            if other is not None:
                return Response(
                    {
                        "detail": "You are already at another table.",
                        "code": "already_at_table",
                        "lobby_code": other.code,
                    },
                    status=status.HTTP_409_CONFLICT,
                )

            old = take_over.take_seat(lobby, me) if keeps and me else None
            if old is None:
                try:
                    seat = self._new_seat(lobby, request.user.id)
                except LobbyFullError:
                    return Response(
                        {"detail": "Lobby is full.", "code": "lobby_full"},
                        status=status.HTTP_400_BAD_REQUEST,
                    )
                if keeps:
                    keeps_nothing.note(lobby, seat)

            data = announce_lobby(lobby)  # one bump: the answer and lobby_update
            # `username` stays in this internal message: a server instance of the
            # build before this one reads it. No phone is sent it.
            joined = {"type": "player.joined", "username": request.user.username}
            send_after_commit([(f"lobby_{lobby.code}", joined)])
            if old is not None:
                take_over.tell(lobby, old)

        return Response(data, status=status.HTTP_200_OK)

    @staticmethod
    def _new_seat(lobby: Lobby, user_id: int) -> LobbyMember:
        try:
            return add_member(lobby, user_id)
        except LobbyFullError:
            # A person takes a practice player's seat at a full table.
            if not practice.make_room(lobby):
                raise
            return add_member(lobby, user_id)


class LobbyLeaveView(APIView):
    """Leave a lobby.

    One decision, under the Lobby lock, from rows read under it: of two copies of
    one tap the later finds what a late one finds, 400 ``not_in_lobby`` or 404. One
    held up past a deal (``apps.core.after_game``) is 409 ``game_dealt``.
    """

    permission_classes = [IsAuthenticated]

    def post(self, request, code):
        from apps.core.host import member_leaving, transfer_ownership

        after, refusal = after_game.read(request.data)
        if refusal is not None:
            return refusal
        with transaction.atomic():
            lobby = Lobby.objects.select_for_update().filter(code=code).first()
            if lobby is None:
                return Response(
                    {"detail": "Lobby not found."},
                    status=status.HTTP_404_NOT_FOUND,
                )
            member = LobbyMember.objects.filter(lobby=lobby, user=request.user).first()
            if member is None:
                return Response(
                    {"detail": "You are not in this lobby.", "code": "not_in_lobby"},
                    status=status.HTTP_400_BAD_REQUEST,
                )

            if after is not None and after.dealt_since(lobby, request.user.id):
                return Response(
                    {
                        "detail": after_game.DEALT_DETAIL,
                        "code": after_game.DEALT_CODE,
                    },
                    status=status.HTTP_409_CONFLICT,
                )

            seat_id = member.pk
            # The owner leaving: never while a game is in progress. Otherwise the
            # table survives if anyone else is still in it (ownership moves for good
            # to the next member), and is deleted only when the owner was the last.
            if lobby.host_id == request.user.id:
                if lobby.status == Lobby.Status.IN_GAME:
                    return Response(
                        {"detail": "Cannot leave while a game is in progress."},
                        status=status.HTTP_409_CONFLICT,
                    )
                if transfer_ownership(lobby, request.user.id) is None:
                    # Nobody else, or only practice players: the table closes.
                    practice.close_table(lobby)
                    return Response(
                        {"detail": "Lobby deleted."}, status=status.HTTP_200_OK
                    )
            else:
                member.delete()
                touch(lobby.pk)
                member_leaving(lobby, request.user.id)
            keeps_nothing.forget(lobby, seat_id)
            self._tell_left(lobby, request.user)

        return Response({"detail": "Left lobby."}, status=status.HTTP_200_OK)

    @staticmethod
    def _tell_left(lobby: Lobby, user: User) -> None:
        """After the commit, tell everyone at the table that ``user`` left it."""
        announce_lobby(lobby)
        again.tell_left(lobby, user.pk)
        left = {"type": "player.left", "username": user.username}
        send_after_commit([(f"lobby_{lobby.code}", left)])


class LobbyPlayAgainView(APIView):
    """Reopen a lobby after its game has finished so the host can deal again.

    Host only (403). The lobby's newest game must be in the results phase
    (409 otherwise, including while a game is running), and still the one the tap
    was made after (``apps.core.after_game``: 409 ``game_dealt``). Members and settings
    (the deck) are kept; the lobby goes back to ``waiting`` with everyone
    ready. Returns the lobby, same body as the lobby detail. The finished game
    and its results stay readable.
    """

    permission_classes = [IsAuthenticated]

    def post(self, request, code):
        from apps.core.lobbies import PlayAgainError, play_again

        after, refusal = after_game.read(request.data)
        if refusal is not None:
            return refusal
        try:
            data = play_again(code, request.user.id, after)
        except PlayAgainError as exc:
            coded = {} if exc.code is None else {"code": exc.code}
            return Response({"detail": exc.detail, **coded}, status=exc.status_code)
        return Response(data, status=status.HTTP_200_OK)


class LobbyAgainView(APIView):
    """A member's "Play again" mark on the end board: ``{"again": true | false}``
    sets or clears it (a target: the same value twice is as once). Answers
    ``{"player_id", "again"}`` as stored; the game's phones hear ``again_mark``.
    400 ``bad_request`` (anything but a JSON bool); 403 ``not_in_lobby``; 404
    unknown table; 409 ``wrong_stage`` unless the table's newest game is over and
    the host has not reopened it (``apps.core.again``)."""

    permission_classes = [IsAuthenticated]

    def post(self, request: Request, code: str) -> Response:
        body = request.data if isinstance(request.data, dict) else {}
        value = body.get("again")
        if type(value) is not bool:
            return Response(
                {"detail": "again must be true or false.", "code": "bad_request"},
                status=status.HTTP_400_BAD_REQUEST,
            )
        try:
            stored = again.set_mark(code, cast(int, request.user.id), value)
        except again.MarkError as refused:
            return Response(
                {"detail": refused.detail, "code": refused.code},
                status=refused.status_code,
            )
        return Response(stored, status=status.HTTP_200_OK)


class LobbyPracticeView(APIView):
    """Practice players (host, waiting table): ``{"on": bool}`` switches them on or
    off for the table (off takes every one away), ``{"count": n}`` sets how many
    sit at it (a target, so a request sent twice leaves the table as once; above
    0 switches them on). Either or both. Answers the lobby body, like a PATCH,
    and the table hears ``lobby_update``. 400 ``bad_request`` (malformed),
    ``lobby_full`` (more than the free seats); 403 not the host; 404 unknown table
    or a game with no practice players; 409 ``lobby_closed`` once dealt
    (``apps.core.practice``).
    """

    permission_classes = [IsAuthenticated]

    def post(self, request: Request, code: str) -> Response:
        body = request.data if isinstance(request.data, dict) else None
        on = None if body is None else body.get("on")
        count = None if body is None else body.get("count")
        if (
            body is None
            or (on is None and count is None)
            or (on is not None and type(on) is not bool)
            or (count is not None and (type(count) is not int or count < 0))
        ):
            return Response(
                {"detail": "Send on (true or false) or count.", "code": "bad_request"},
                status=status.HTTP_400_BAD_REQUEST,
            )
        asked, refusal = ask.read(body)
        if refusal is not None:
            return refusal
        switching_on = on is True or (on is None and bool(count))
        with transaction.atomic():
            # With the caller's other tables (pk order): switching on clears
            # theirs there (a person has practice players at one table at a time).
            lobby = practice.lock_with_theirs(code, request.user.id)
            if lobby is None or not hooks_for(lobby).practice_seats(lobby):
                return Response(
                    {"detail": "Lobby not found.", "code": "lobby_not_found"},
                    status=status.HTTP_404_NOT_FOUND,
                )
            if not lobby.is_host(request.user.id):
                return Response(
                    {"detail": "Only the host can seat practice players."},
                    status=status.HTTP_403_FORBIDDEN,
                )
            if lobby.status != Lobby.Status.WAITING:
                return Response(
                    {
                        "detail": "Lobby is not accepting players.",
                        "code": "lobby_closed",
                    },
                    status=status.HTTP_409_CONFLICT,
                )
            newest = ask.newer(
                lobby.asked, practice.SETTING_KEY, request.user.id, asked
            )
            if newest is not None:
                return ask.stale_response(newest)
            cleared = (
                practice.clear_elsewhere(request.user.id, keep=lobby)
                if switching_on
                else []
            )
            try:
                practice.set_practice(lobby, on=on, count=count)
            except practice.PracticeError as exc:
                transaction.set_rollback(True)
                return Response(
                    {"detail": exc.detail, "code": exc.code}, status=exc.status
                )
            practice.note_asked(lobby, request.user.id, asked)
            data = announce_lobby(lobby)  # one bump: the answer and lobby_update
            for other in cleared:
                announce_lobby(other)
        return Response(data, status=status.HTTP_200_OK)
