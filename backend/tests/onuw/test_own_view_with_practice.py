"""Each phone's view is its own at a table of people AND practice players.

Practice players have no phone, so the views sent at a stage's opening are fewer
than the seats: a view matched to its phone by position instead of by its player is
sent to the wrong one, whose socket drops it, and nobody's stage opens by itself.
The practice players sit between the people here, and at
every stage each person's pushed view is compared with that person's own
``GET /me/``.
"""

from __future__ import annotations

import json
from typing import Any

from django.urls import reverse

import pytest

from tests.onuw.test_own_view import OWN_KEYS
from tests.onuw.test_practice_players import PracticeTable, _deck, _person, table

__all__ = ["table"]

pytestmark = pytest.mark.integration

PEOPLE = ("Ana", "Ben", "Cat")
# The view in full but for what the whole table shares and moves on (the count).
OWN = (OWN_KEYS - {"me"}) | {"player_id", "phase", "current_wave", "stage"}


def _seat(t: PracticeTable, name: str) -> None:
    t.people[name] = _person(name)
    joined = t.post(name, reverse("core:lobby-join", kwargs={"code": t.code}), {})
    assert joined.status_code == 200, joined.data


def _own(view: dict[str, Any]) -> dict[str, Any]:
    return {key: view[key] for key in OWN if key in view}


def _act(t: PracticeTable, name: str, me: dict[str, Any]) -> None:
    """What ``name`` does in the stage they are in: ready, choose or vote."""
    others = [t.people[other].id for other in PEOPLE if other != name]
    if me["phase"] == "voting":
        reply = t.vote(name, others[0])
    elif me["phase"] == "discussion" or me["current_wave"] == 0:
        reply = t.ready(name)
    elif (me.get("action_prompt") or {}).get("chooses_left"):
        reply = t.choose(name, [{"player_id": others[0]}])
    else:
        return
    assert reply.status_code == 200, reply.data


def test_at_every_stage_each_phone_is_sent_its_own_view(table: Any) -> None:
    dealt = ["Doppelganger", "Werewolf", "Robber", "Villager", "Seer"]
    center = ["Minion", "Drunk", "Tanner"]
    t = table(["Ana"], seats=5, **_deck(**dict.fromkeys(dealt + center, 1)))
    t.practice(count=1)
    _seat(t, "Ben")
    t.practice(count=2)
    _seat(t, "Cat")
    first, second = t.practice_ids()
    ana, ben, cat = (t.people[name].id for name in PEOPLE)
    seated = [ana, first, ben, second, cat]
    t.deal(dict(zip(seated, dealt, strict=True)), center)
    assert [p["player_id"] for p in t.me("Ana")["players"]] == seated
    ids = {t.people[name].id: name for name in PEOPLE}

    heard = t.recorder.events
    opened: list[tuple[str, int]] = []
    read = len(heard)
    for _ in range(12):
        for name in PEOPLE:
            me = t.me(name)
            if me["phase"] == "results":
                break
            _act(t, name, me)
            views = [(to, m) for to, m in heard[read:] if m["type"] == "own.view"]
            read = len(heard)
            sent_to = []
            for to, message in views:
                pid = int(to.rpartition("_player_")[2])
                assert pid in ids, f"a view for a seat with no phone: {to}"
                sent_to.append(pid)
                mine = json.loads(json.dumps(t.me(ids[pid]), default=str))
                assert _own(message["me"]) == _own(mine), ids[pid]
            if views:
                assert sorted(sent_to) == sorted(ids), "one view for each phone"
                now = views[0][1]["me"]
                opened.append((now["phase"], now["current_wave"]))
    assert opened == [
        ("night", 1),
        ("night", 2),
        ("discussion", 0),
        ("voting", 0),
        ("results", 0),
    ]
