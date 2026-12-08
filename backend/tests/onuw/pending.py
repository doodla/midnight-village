"""Test helpers for ``progress.pending``: player ids in seat order."""

from __future__ import annotations

from typing import Any

from apps.onuw.models import Game, PlayerRole


def seated_at(game: Game, users: dict[str, Any], *names: str) -> list[int]:
    """The ids of ``names`` in seat order (the order ``pending`` comes in)."""
    wanted = {users[name].id for name in names}
    rows = PlayerRole.objects.filter(game=game).order_by("seat", "user_id")
    return [pr.user_id for pr in rows if pr.user_id in wanted]


def seated(night: Any, *names: str) -> list[int]:
    """``seated_at`` for a ``Night``."""
    return seated_at(night.game, night.users, *names)


def all_but(night: Any, *names: str) -> list[int]:
    """Every seat's id but ``names``, in seat order."""
    return seated(night, *(name for name in night.users if name not in names))
