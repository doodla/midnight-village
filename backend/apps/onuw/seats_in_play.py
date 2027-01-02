"""A player's seat at the table while their game runs: left, and taken again.

What ``apps.core`` asks of the game as a guest leaves, or is back, during it
(``GameHooks.seat_in_play``). To leave is the end of a grace period at once, by the same
code (``game_presence``); the card, a choice and a vote stay as they are. The mark on the
player's row (``models.LEFT_THE_TABLE``) says that they have no seat, so no count has to
ask the table.
"""

from __future__ import annotations

from apps.core.games import SeatInPlay
from apps.core.timers import Plan

from . import game_presence, groups
from .models import Game, Phase, PlayerRole


class _Seat(SeatInPlay):
    def __init__(self, game: Game, player: PlayerRole) -> None:
        self.game, self.player = game, player
        self.group = groups.game_group(game.id)
        self.is_left, self.token = player.has_left, player.token

    def leave(self) -> None:
        game_presence.leave_the_game(self.game, self.player)

    def go_on(self) -> None:
        game_presence._evaluate_presence(self.game)

    def take_again(self) -> list[Plan]:
        return game_presence.back_in_the_game(self.game, self.player)


def locked(lobby, user_id: int) -> SeatInPlay | None:
    """The seat of ``user_id`` in the game this table plays now, its Game row locked and
    then every player's: a stage that ends writes them all, and by then the caller holds
    the Lobby. None when no game runs or they are not in it."""
    game = (
        Game.objects.select_for_update()
        .filter(lobby=lobby)
        .order_by("-created_at", "-id")
        .first()
    )
    if game is None or game.phase == Phase.RESULTS:
        return None
    rows = PlayerRole.objects.select_for_update().filter(game=game).order_by("pk")
    player = next((row for row in rows if row.user_id == user_id), None)
    return None if player is None else _Seat(game, player)
