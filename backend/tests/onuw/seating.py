"""The one game builder of the ONUW tests: a table seated straight into a game.

``seat_game(roles, center)`` makes the players, their lobby and a game dealt exactly
``roles`` (name to card, the host first, in seat order) and ``center``, in ``phase``
at ``wave``, from ``seed`` (``SEED`` unless the test names its own). ``make_night``
(conftest.py) drives the same table through the real service and API layers with its
effects recorded; a test that needs the real channel layer or a phase the night never
reaches calls ``seat_game`` itself. Timers are the suite's no-op by default
(tests/conftest.py) either way.

Seat order is the REVERSE of user-id order, so a list that comes back in user-id order
is not mistaken for one in seat order; every player's name is its own and not its
username, so a body that named anyone by username would show.
"""

from __future__ import annotations

from typing import Any, NamedTuple

from apps.core.lobbies import add_member
from apps.core.models import Lobby, User
from apps.onuw.look_stage import set_look_clock
from apps.onuw.models import Game, Phase, PlayerRole

SEED = 42
CENTER = ["Villager", "Tanner", "Hunter"]


class Seated(NamedTuple):
    game: Game
    users: dict[str, User]
    host: User


def seat_game(
    roles: dict[str, str],
    center: list[str] | None = None,
    *,
    phase: str = Phase.NIGHT,
    wave: int = 0,
    seed: int = SEED,
    settings: dict[str, Any] | None = None,
    host: str | None = None,
    **fields: Any,
) -> Seated:
    """A lobby of ``roles``' players in a game of ``phase``; ``fields`` are the
    game's other columns (``results``, ``finished_at``, ...)."""
    created = {
        name: User.objects.create_user(
            username=f"nw_{name}", password="pass", display_name=f"Named {name}"
        )
        for name in reversed(list(roles))
    }
    users = {name: created[name] for name in roles}
    owner = users[host or next(iter(roles))]
    lobby = Lobby.objects.create(
        host=owner, game_type="onuw", max_players=10, settings={"roles": {}}
    )
    members = {user.id: add_member(lobby, user.id) for user in users.values()}
    lobby.status = Lobby.Status.IN_GAME
    lobby.save()
    game = Game(
        lobby=lobby,
        phase=phase,
        current_wave=wave,
        random_seed=seed,
        settings={"roles": {}} if settings is None else settings,
        center_cards=list(center or CENTER),
        **fields,
    )
    if phase == Phase.NIGHT and wave == 0 and not fields:
        set_look_clock(game)  # as the deal stores it
    game.save(force_insert=True)
    for seat, (name, role) in enumerate(roles.items()):
        user = users[name]
        PlayerRole.objects.create(
            game=game,
            user=user,
            original_role=role,
            current_role=role,
            seat=seat,
            token=members[user.id].token,
        )
    return Seated(game, users, owner)
