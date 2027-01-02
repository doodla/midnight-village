"""
How a game app plugs into the shared lobby.

``apps.core`` owns lobbies, lobby sockets, host handover, play again and durable
timers, and must not import any game app. A game app registers a ``GameHooks``
for its ``game_type`` (from ``AppConfig.ready``); core asks the hooks for the few
things only the game knows: whether its settings are valid, which socket group
the lobby's newest game listens on, who is connected to that game, and whether
that game is over, which game (if any) a member plays in, and their seat in it while it
runs (``SeatInPlay``).
"""

from __future__ import annotations

from collections.abc import Collection
from dataclasses import dataclass
from datetime import datetime
from typing import TYPE_CHECKING, Any

if TYPE_CHECKING:
    from .timers import Plan


@dataclass(frozen=True)
class EndBoard:
    """The lobby's newest game once it is over: its id, the socket group its phones
    listen on (the end board), and the users who played in it."""

    game_id: str
    group: str
    players: frozenset[int]


class SeatInPlay:
    """One player's seat in the game a table plays now, its rows locked until the
    caller's transaction ends (``GameHooks.seat_in_play``)."""

    is_left: bool
    """Whether they left the table during this game and are not back."""
    token: str
    """Their sign in this game ("" for a game dealt before signs)."""
    group: str
    """The socket group this game's phones listen on."""

    def leave(self) -> None:
        """They left the table: the game stops waiting for them, and tells it."""
        raise NotImplementedError

    def go_on(self) -> None:
        """End the stage if it waits for nobody any more, or tell the new count."""
        raise NotImplementedError

    def take_again(self) -> list[Plan]:
        """They sit at the table again: the game waits for them again. Returns the
        timers of that wait, for the caller to store with its own."""
        raise NotImplementedError


class GameHooks:
    """Defaults for a lobby with no game app behind it (everything "nothing")."""

    def validate_settings(
        self,
        settings: Any,
        player_count: int,
        changed: Collection[str] | None = None,
        max_players: int | None = None,
    ) -> list[str]:
        """Errors in the lobby settings for this many players (empty = fine).

        ``changed`` names the keys a PATCH just set (None: validate everything, as a
        deal does), so a game can leave alone checks that depend on who is at the
        table when the change cannot affect them. ``max_players`` is the table's
        capacity (None: not known yet, at create)."""
        return []

    def known_settings(self) -> frozenset[str]:
        """The settings keys a create or a PATCH may give (``known_only``)."""
        return frozenset()

    def noted_settings(
        self, stored: dict[str, Any], merged: dict[str, Any], player_count: int
    ) -> dict[str, Any]:
        """``merged``, what a host's PATCH makes of the ``stored`` settings, with what the
        game notes of the change for itself."""
        return merged

    def default_settings(self, name: str) -> dict[str, Any] | None:
        """The named set of lobby settings a create may ask for (``defaults`` in the
        create body), or None if the game has no set of that name."""
        return None

    def newest_game_group(self, lobby) -> str | None:
        """Channel group of the lobby's newest game, or None if it has none."""
        return None

    def connected_user_ids(self, lobby) -> set[int]:
        """Users with a live socket on the lobby's newest game."""
        return set()

    def disconnect_stamps(self, lobby) -> dict[int, datetime]:
        """When each user of the newest game was noticed disconnected."""
        return {}

    def newest_game_finished(self, lobby) -> bool:
        """True if the lobby's newest game exists and is over (results shown)."""
        return False

    def end_board(self, lobby) -> EndBoard | None:
        """The lobby's newest game if it is over (None: no game, or it still runs)."""
        return None

    def shows_table_extras(self, lobby) -> bool:
        """Whether this table opts into the newer table (cheap: settings only).

        Such a table's lobby body has ``lobby_extras`` and per-member
        ``connected``; it hears a ``lobby_update`` when a member joins, leaves,
        drops or never opens the table (after ``presence_grace_seconds``) or comes
        back after being shown as gone; and a join of it is refused to someone seated
        at another waiting table (``already_at_table``). Any other table is answered
        as before."""
        return False

    def lobby_extras(self, lobby) -> dict[str, Any]:
        """The game's extra keys for the lobby body (only asked when
        ``shows_table_extras``)."""
        return {}

    def apply_offer(self, lobby, offer: dict[str, Any]) -> dict[str, Any] | None:
        """The settings keys that taking up ``offer`` changes, with their new values, or
        None when it is not what the game offers this table now (its ``lobby_extras``
        show the offer). Stores nothing. The caller holds the Lobby row lock."""
        return None

    def seat_limit(self, lobby) -> int | None:
        """The most members the table takes now, below ``max_players`` (None: no
        lower limit). A practice player past it is refused as ``lobby_full``; for a
        person who joins it is raised (``one_more_seat``)."""
        return None

    def one_more_seat(self, lobby, present: int) -> None:
        """Make the table one bigger: a person joins and all ``present`` seats of
        ``seat_limit`` are taken by people, below ``max_players``. Store a limit of
        ``present + 1``. The caller holds the Lobby row lock, seats the person and
        tells the table. A game with no ``seat_limit`` is never asked."""

    def presence_grace_seconds(self, lobby) -> int:
        """How long a member who lost their last socket, or has just sat down and
        opened none yet, still shows as connected."""
        return 0

    def handover_seconds(self, lobby, seconds: int) -> int:
        """How long the host may be away before the role passes on (0: for good), from
        the ``seconds`` the table set. A game whose stages wait for the host gives
        the default for 0."""
        return seconds

    def member_game(self, lobby, user_id: int) -> dict[str, Any] | None:
        """The lobby's newest game as ``{"game_id", "phase"}`` if this user plays in it.

        None if the lobby has no game or the user is not in its newest one. What
        ``GET /me/table/`` names, and what a held-up Leave or Play again is judged by
        (``apps.core.after_game``), so keep it to one query.
        """
        return None

    def practice_seats(self, lobby) -> bool:
        """Whether the game plays practice players at this table
        (``apps.core.practice``): the host may seat them, the game acts for them."""
        return False

    def played_user_ids(self, lobby, username_prefix: str = "") -> set[int]:
        """The users (those whose username starts with ``username_prefix``) who
        hold a seat in one of this table's games: its results keep them until the
        table goes."""
        return set()

    def lock_games(self, lobby, username_prefix: str = "") -> set[int]:
        """Lock the row of every game of this table, before anything of theirs is
        deleted with it: whatever is under way in one of them has ended by then, and
        whatever comes after finds no game. Returns ``played_user_ids``, which is
        all a game without this hook does. The caller holds the Lobby row and no game
        of the table is running."""
        return self.played_user_ids(lobby, username_prefix)

    def forget_sockets(self, lobby, user_id: int) -> list[str]:
        """The user went from the table and their lines are closed: forget their sockets
        on its games, quietly, so that those closing next are no drop. Returns the groups
        of the games they had one on. The caller holds the Lobby row, and before it the
        game that runs, if one does (``seat_in_play``)."""
        return []

    def seat_in_play(self, lobby, user_id: int) -> SeatInPlay | None:
        """The user's seat in the game this table plays now, locked; None if no game runs
        or they are not in it. Asked BEFORE the caller locks the Lobby row: whatever
        happens in a game locks the game first."""
        return None

    def may_come_back(self, lobby, user_id: int) -> bool:
        """Whether the user left this table during the game that still runs. Asked under
        the Lobby lock, with no lock on the game."""
        return False

    def in_running_game(self, user_id: int, since: datetime) -> bool:
        """Whether the user was dealt into a game that still runs, at any table active
        since ``since``, and whether or not they have left that table."""
        return False


def known_only(hooks: GameHooks, given: dict[str, Any]) -> dict[str, Any]:
    """The settings given that the game knows. Any other key is dropped quietly: never
    stored, and never a reason to refuse an app that sends it (one stored before this
    rule stays, unread). ``practice`` is dropped too: its endpoint alone writes it."""
    known = hooks.known_settings()
    return {key: value for key, value in given.items() if key in known}


_NO_GAME = GameHooks()
_registry: dict[str, GameHooks] = {}


def register(game_type: str, hooks: GameHooks) -> None:
    """Plug a game app in for a ``Lobby.game_type``."""
    _registry[game_type] = hooks


def hooks_for(lobby) -> GameHooks:
    """The hooks of the lobby's game app (do-nothing hooks if none registered)."""
    return hooks_for_type(lobby.game_type)


def hooks_for_type(game_type: str) -> GameHooks:
    """The hooks registered for a ``game_type`` (do-nothing hooks if none)."""
    return _registry.get(game_type, _NO_GAME)


def in_running_game(user_id: int, since: datetime) -> bool:
    """Whether the user plays in a running game of any game app
    (``GameHooks.in_running_game``)."""
    return any(hooks.in_running_game(user_id, since) for hooks in _registry.values())
