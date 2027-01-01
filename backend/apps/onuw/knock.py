"""
A knock on the phone of the one friend the talk or the vote still waits for.

The table hears who is knocked, never who knocked. The knock changes nothing but the
moment it keeps on the target's row (``PlayerRole.asked[KNOCKED]``): it is no tap, no
sign of life of theirs and no timer.
"""

from __future__ import annotations

from datetime import datetime, timedelta

from django.db import transaction
from django.utils import timezone

from apps.core.practice import is_practice

from . import basics, readiness
from .models import Game, Phase, PlayerRole
from .protocol import TALK, VOTE, require_stage

# ``PlayerRole.asked[KNOCKED]``: when this player's phone was last knocked on.
KNOCKED = "knocked"
BETWEEN_KNOCKS = timedelta(seconds=5)


class NotDoneError(Exception):
    """Whoever knocks is not ready (the talk) or has given no vote (the vote)."""


class NoSuchTargetError(Exception):
    """Nobody to knock on: oneself, a practice player, or no player of this game."""


def knock(game: Game, sender_id: int, target_id: int, stage: str) -> bool:
    """Knock on ``target_id``'s phone. True when the event went out; False, with
    nothing stored, when they are not the only one waited for, their phone has no open
    line, or the last knock, whoever's, was under ``BETWEEN_KNOCKS`` ago.

    The Game row is locked first, as by every tap, socket and timer that moves a stage:
    a knock is either before the target's own last tap or sees the stage is over
    (``WrongStageError``). ``asked`` has writers that hold only the player's row, so it
    is read again under that row's lock.
    """
    with transaction.atomic():
        game = Game.objects.select_for_update().get(id=game.id)
        require_stage(game, stage, expected=(TALK, VOTE))
        prs = readiness._player_roles(game)
        # Matched here and not in a query: a number too large for the column is only
        # one more id that nobody has.
        seats = {pr.user_id: pr for pr in prs}
        target = seats.get(target_id)
        if target is None or target_id == sender_id or is_practice(target.user):
            raise NoSuchTargetError
        voting = game.phase == Phase.VOTING
        sender = seats[sender_id]
        if not (sender.has_acted if voting else sender.phase_ready):
            raise NotDoneError
        count = readiness.vote_progress if voting else readiness.talk_progress
        if count(game, prs)["pending"] != [target_id]:
            return False
        if not readiness._pr_connected(target):
            return False

        row = PlayerRole.objects.select_for_update().get(pk=target.pk)
        now = timezone.now()
        last = row.asked.get(KNOCKED)
        if last is not None and now - datetime.fromisoformat(last) < BETWEEN_KNOCKS:
            return False
        row.asked = {**row.asked, KNOCKED: now.isoformat()}
        row.save(update_fields=["asked"])
        basics._send_after_commit(
            [(f"game_{game.id}", {"type": "knock", "player_id": target_id})]
        )
    return True
