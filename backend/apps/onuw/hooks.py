"""What the shared lobby (``apps.core``) asks the ONUW app (see ``apps.core.games``)."""

from __future__ import annotations

from datetime import datetime
from typing import Any

from django.conf import settings as django_settings
from django.db.models import Exists, OuterRef

from apps.core.games import EndBoard, GameHooks, SeatInPlay
from apps.core.host import DEFAULT_HOST_HANDOVER_SECONDS

from . import deal, groups, presence, readiness, seats_in_play
from .basics import DEFAULT_DISCONNECT_GRACE_SECONDS
from .engine.offer import with_by_hand, with_offer
from .engine.validation import SETTING_KEYS, as_played, seats_of, validate_onuw_settings
from .models import LEFT_THE_TABLE, Game, Phase, PlayerRole, SocketPresence

# What a lobby made with ``defaults: "v2"`` (the app's name for its starting set)
# starts with: a look at the cards and the automatic Simple deck. It writes no timer
# value the server already defaults and never the Doppelganger's window: every length
# is the table's own setting or the server's existing default. Nothing is written
# unless the create body asks for it.
APP_DEFAULTS: dict[str, Any] = {
    "card_look_seconds": 30,
    "deck": "auto",
    "deck_chip": "simple",
}


def _newest_game(lobby) -> Game | None:
    return lobby.games.order_by("-created_at", "-id").first()


class OnuwHooks(GameHooks):
    def validate_settings(
        self, settings, player_count: int, changed=None, max_players=None
    ) -> list[str]:
        return validate_onuw_settings(
            settings,
            player_count,
            max_players=max_players,
            check_deck=changed is None or "roles" in changed,
            allow_untimed=getattr(django_settings, "ONUW_ALLOW_UNTIMED_NIGHT", False),
            changed=None if changed is None else frozenset(changed),
        )

    def known_settings(self) -> frozenset[str]:
        return SETTING_KEYS

    def noted_settings(
        self, stored: dict[str, Any], merged: dict[str, Any], player_count: int
    ) -> dict[str, Any]:
        size = deal.table_size(stored, player_count)
        return with_by_hand(merged, deal.deck_cards(stored, size))

    def default_settings(self, name: str) -> dict[str, Any] | None:
        return dict(APP_DEFAULTS) if name == "v2" else None

    def newest_game_group(self, lobby) -> str | None:
        game = _newest_game(lobby)
        return None if game is None else f"game_{game.id}"

    def connected_user_ids(self, lobby) -> set[int]:
        game = _newest_game(lobby)
        return set() if game is None else presence.connected_user_ids(game_id=game.id)

    def disconnect_stamps(self, lobby) -> dict[int, datetime]:
        game = _newest_game(lobby)
        if game is None:
            return {}
        # Not the stamps of phones that never opened a socket on the game: they are no
        # sign the person left the table, whose lobby socket is what says so.
        return {
            pr.user_id: left
            for pr in PlayerRole.objects.filter(
                game=game, disconnected_at__isnull=False
            )
            if (left := readiness.left_at(pr))
            and not readiness._no_socket_yet(game, pr)
        }

    def newest_game_finished(self, lobby) -> bool:
        game = _newest_game(lobby)
        return game is not None and game.phase == Phase.RESULTS

    def end_board(self, lobby) -> EndBoard | None:
        game = _newest_game(lobby)
        if game is None or game.phase != Phase.RESULTS:
            return None
        players = PlayerRole.objects.filter(game=game).values_list("user_id", flat=True)
        return EndBoard(str(game.id), groups.game_group(game.id), frozenset(players))

    def shows_table_extras(self, lobby) -> bool:
        return True  # every ONUW table: deck_preview, deal and presence

    def lobby_extras(self, lobby) -> dict[str, Any]:
        return deal.lobby_extras(lobby)

    def apply_offer(self, lobby, offer: dict[str, Any]) -> dict[str, Any] | None:
        now = deal.offer_now(lobby, list(lobby.players.all()))
        if now is None or now != offer:
            return None
        return with_offer(lobby.settings, now)

    def seat_limit(self, lobby) -> int | None:
        """The number of players the table is set for (``seats``; None when open)."""
        return seats_of(lobby.settings)

    def one_more_seat(self, lobby, present: int) -> None:
        """``seats`` becomes ``present + 1``; the cards the host chose stay."""
        lobby.settings = {**lobby.settings, "seats": present + 1}
        lobby.save(update_fields=["settings"])

    def presence_grace_seconds(self, lobby) -> int:
        """The table's ``disconnect_grace_seconds`` (the game's own grace), as it is
        played (``as_played``)."""
        stored = (
            lobby.settings.get("disconnect_grace_seconds")
            if isinstance(lobby.settings, dict)
            else None
        )
        if isinstance(stored, int) and not isinstance(stored, bool) and stored >= 0:
            return as_played(
                lobby.settings,
                "disconnect_grace_seconds",
                stored,
                DEFAULT_DISCONNECT_GRACE_SECONDS,
            )
        return DEFAULT_DISCONNECT_GRACE_SECONDS

    def handover_seconds(self, lobby, seconds: int) -> int:
        return as_played(
            lobby.settings,
            "host_handover_seconds",
            seconds,
            DEFAULT_HOST_HANDOVER_SECONDS,
        )

    def member_game(self, lobby, user_id: int) -> dict[str, Any] | None:
        plays = PlayerRole.at_the_table().filter(game=OuterRef("pk"), user_id=user_id)
        newest = lobby.games.annotate(plays=Exists(plays)).order_by(
            "-created_at", "-id"
        )
        game = newest.values("id", "phase", "plays").first()
        if game is None or not game["plays"]:
            return None
        return {"game_id": str(game["id"]), "phase": game["phase"]}

    def practice_seats(self, lobby) -> bool:
        """Every ONUW table may seat practice players (``apps/onuw/practice.py``
        plays them)."""
        return True

    def played_user_ids(self, lobby, username_prefix: str = "") -> set[int]:
        return set(
            PlayerRole.objects.filter(
                game__lobby=lobby, user__username__startswith=username_prefix
            ).values_list("user_id", flat=True)
        )

    def lock_games(self, lobby, username_prefix: str = "") -> set[int]:
        """One query: a game always has players, so their rows lead to every game."""
        seats = (
            PlayerRole.objects.select_for_update(of=("game",))
            .filter(game__lobby=lobby)
            .select_related("game", "user")
            .only("game__id", "user__username")
            .order_by("game_id")
        )
        return {
            seat.user_id
            for seat in seats
            if seat.user.username.startswith(username_prefix)
        }

    def forget_sockets(self, lobby, user_id: int) -> list[str]:
        its_games = Game.objects.filter(lobby=lobby)
        rows = SocketPresence.objects.filter(game__in=its_games, user_id=user_id)
        taken = presence.locked(rows)
        rows.filter(pk__in=[row.pk for row in taken]).delete()
        return [groups.game_group(row.game_id) for row in taken]

    def seat_in_play(self, lobby, user_id: int) -> SeatInPlay | None:
        return seats_in_play.locked(lobby, user_id)

    def may_come_back(self, lobby, user_id: int) -> bool:
        left = PlayerRole.objects.filter(
            game__lobby=lobby, user_id=user_id, asked__has_key=LEFT_THE_TABLE
        )
        return left.exclude(game__phase=Phase.RESULTS).exists()

    def in_running_game(self, user_id: int, since: datetime) -> bool:
        return (
            PlayerRole.objects.filter(
                user_id=user_id, game__lobby__updated_at__gte=since
            )
            .exclude(game__phase=Phase.RESULTS)
            .exists()
        )
