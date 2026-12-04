"""What a phone learns before its window closes: a result already settled.

A result the close will write, and that nothing else in the window can change, is
given as soon as it is fixed and kept in the player's own ``night_action_data``
(``turns.early_key``) until the close logs the same entry; ``night_results`` lists
it from then on. Two moments fix one:

* a choose (``choose_night``): the Seer, the Robber, the Troublemaker, the Drunk, a
  lone Werewolf's centre look, the Doppelganger's follow-up as any of them;
* the opening of a turn that has nothing to choose (``tell``): the teams.
  A Werewolf in a pack, the Minion and a Mason see their team when window 2 opens; a
  Doppelganger who copied one of them when that role wakes (window 2, or right after
  her look for the Minion, whose turn is hers alone in window 1). The teams come from
  the dealt cards and her copy, so they are settled from the start (#341). The
  Insomniac is not: every swap comes first.
"""

from __future__ import annotations

import logging
from typing import Any

from . import basics, night_window, turns
from .engine.choose import Interpretation, is_lone_werewolf, prompt_kind
from .engine.night import action_order_group, resolve_wave, settled_at_choose
from .engine.state import GameState, NightAction
from .models import Game, PlayerRole

logger = logging.getLogger(__name__)


def entry(
    game: Game,
    state: GameState,
    user_id: int,
    window: int,
    acting: str | None,
    reading: Interpretation | None,
) -> dict[str, Any] | None:
    """The night-log entry the window's close will write for the caller, when it is
    already settled (``engine.night.settled_at_choose``): the caller's action as the
    close collects it (their reading, else the role's default, a Drunk's server swap
    included), resolved alone on the table as it is now, exactly as the close
    resolves it. None when it is not settled, or for an action the engine refuses
    (the close then applies its own fallback)."""
    if not settled_at_choose(window, acting) or acting is None:
        return None
    if reading is None:
        action = night_window._timeout_action(game, user_id, acting)
    else:
        action = NightAction(
            player_id=user_id,
            role_acting_as=acting,
            action_type=reading.action_type,
            targets=reading.targets,
        )
    group = 1 if window == 1 else action_order_group(action)
    try:
        resolved, _ = resolve_wave(state, [action], group)
    except Exception:
        logger.exception(
            "No early result for player %s (%s) in game %s", user_id, acting, game.id
        )
        return None
    return resolved.action_log[-1].to_dict()


def tell(game: Game, window: int, rows: list[PlayerRole]) -> list[PlayerRole]:
    """Every phone of ``rows`` (the whole table) with nothing to choose in
    ``window`` whose result is settled is given it, in memory: the rows told,
    for the caller to write."""
    state = basics.game_state_from(game, rows)
    key = turns.early_key(window)
    told: list[PlayerRole] = []
    for pr in rows:
        acting = turns.prompt_role(pr, window)
        if acting is None or key in pr.night_action_data:
            continue
        lone = acting == "Werewolf" and is_lone_werewolf(state, pr.user_id)
        if prompt_kind(acting, lone_werewolf=lone) != "none":
            continue
        settled = entry(game, state, pr.user_id, window, acting, None)
        if settled is not None:
            pr.night_action_data = {**pr.night_action_data, key: settled}
            told.append(pr)
    return told


def tell_after_the_look(game: Game) -> None:
    """In window 1, once the Doppelganger's look has given her a role: her copy of
    the Minion is told its team. The Game row is locked."""
    rows = list(PlayerRole.objects.filter(game=game))
    if told := tell(game, 1, rows):
        PlayerRole.objects.bulk_update(told, ["night_action_data"])
