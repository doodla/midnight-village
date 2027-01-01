"""A seeded table: the same code, so the same badges, from the same seed (DEBUG only).

The play-through (`tool/phone_frames/`) films a bot game twice and lays the films side
by side; a table's code is its QR and its players' badges (``tokens.token_order``), so
a code drawn by chance differs on every screen. A DEBUG server reads ``debug.seed`` on
the request that makes a table (and the game's own start reads it on the deal, beside
``debug.forced_assignment``); a real server never reads it.

A seed names a sequence of codes; a table takes the first one no lobby holds. On a
fresh database (the play-through's own, ``HARNESS_DB_NAME``) the same tables made in
the same order get the same codes. A seeded deal names its game's id the same way
(``seeded_id``: the id is the game's look on every phone). Logged, as the badges are.
"""

from __future__ import annotations

import logging
import random
import uuid
from collections.abc import Callable, Iterator
from typing import Any

from django.conf import settings

from apps.core.models import LOBBY_CODE_ALPHABET, Lobby

logger = logging.getLogger(__name__)

TRIES = 1000


class BadSeedError(ValueError):
    """``debug.seed`` is there but not a whole number."""


def debug_seed(data: Any) -> int | None:
    """The request's ``debug.seed`` on a DEBUG server, else None (never read in production).

    Raises BadSeedError when it is there and not an integer.
    """
    if not settings.DEBUG or not hasattr(data, "get"):
        return None
    debug = data.get("debug")
    if not isinstance(debug, dict) or "seed" not in debug:
        return None
    seed = debug["seed"]
    if isinstance(seed, bool):
        raise BadSeedError("Invalid seed.")
    try:
        return int(seed)
    except (TypeError, ValueError) as exc:
        raise BadSeedError("Invalid seed.") from exc


def seeded_codes(seed: int) -> Iterator[str]:
    """The codes a table made from ``seed`` tries, in order."""
    rng = random.Random(f"{seed}:lobby-code")  # noqa: S311 (seeded for replay, not secret)
    while True:
        yield "".join(rng.choice(LOBBY_CODE_ALPHABET) for _ in range(6))


def game_art(game: uuid.UUID) -> tuple[int, int]:
    """Mirror gameHash in card_back.dart for an ASCII id. The two selectors
    are CardBack.forGame and WerewolfPortrait.forGame, in enum order."""
    value = 5381
    for char in str(game):
        value = (value * 33 + ord(char)) & 0x7FFFFFFF
    back = value % 5
    for char in "#werewolf":
        value = (value * 33 + ord(char)) & 0x7FFFFFFF
    return back, value % 3


def seeded_ids(seed: int, code: str) -> Iterator[uuid.UUID]:
    """Distinct ids per table, the same art for the corresponding rounds.

    The measured game gets a different code while the map table exists. Pick
    the look from the seed alone. Keep id retries off both that stream and
    the deal's own random stream. Only an emitted id advances the round.
    """
    rng = random.Random(f"{seed}:{code}:game-id")  # noqa: S311 (seeded for replay)
    looks = random.Random(f"{seed}:game-art")  # noqa: S311 (seeded for replay)
    while True:
        art = looks.randrange(5), looks.randrange(3)
        for _ in range(TRIES):
            candidate = uuid.UUID(int=rng.getrandbits(128), version=4)
            if game_art(candidate) == art:
                yield candidate
                break
        else:
            raise ValueError("Could not match the seeded game art")


def seeded_id(seed: int, code: str, taken: Callable[[uuid.UUID], bool]) -> uuid.UUID:
    """The first id of the sequence ``taken`` says is free, logged. A game's id is its
    look on every phone (the card back, the werewolf's portrait: the app's
    ``gameHash``), so a seeded deal names it too."""
    ids = seeded_ids(seed, code)
    for _ in range(TRIES):
        game_id = next(ids)
        if not taken(game_id):
            logger.info("lobby %s: game %s from seed %s", code, game_id, seed)
            return game_id
    raise ValueError("Could not generate a unique game id")


def seeded_code(seed: int) -> str:
    """The first code of ``seed``'s sequence no lobby holds, logged."""
    codes = seeded_codes(seed)
    for _ in range(TRIES):
        code = next(codes)
        if not Lobby.objects.filter(code=code).exists():
            logger.info("lobby %s: code from seed %s", code, seed)
            return code
    raise ValueError("Could not generate unique lobby code")
