"""Phones drop, come back and do their part in any order: the two rules hold.

Seeded walks over the real code (the models in ``docs/dev/models`` drop one phone only).
A stage goes on without a friend only while somebody is there, and only once that friend
had a whole grace period, counted from the first return to a table they all had left.
Who leaves the table is waited for no more, and is nobody who is there.
And it does go on: one phone that is there is enough.
"""

from __future__ import annotations

import os
import random
from typing import Any

from django.urls import reverse

import pytest

from apps.onuw.game_presence import register_connection
from apps.onuw.models import SocketPresence
from tests.onuw.test_a_stage_without_a_clock import BEAT, STEP, Slow, reach
from tests.onuw.test_first_one_back import part, table  # noqa: F401
from tests.onuw.test_never_opened import GRACE, PEOPLE, STAGES
from tests.onuw.test_nobody_there import silent

pytestmark = pytest.mark.integration

WALKS = int(os.environ.get("DROP_WALKS", "12"))
STEPS = 14


class Walk:
    """One evening's accidents, and what they entitle each friend to."""

    def __init__(self, t: Slow, stage: str, seed: int) -> None:
        self.t, self.stage, self.dice = t, stage, random.Random(seed)  # noqa: S311
        self.here, self.done = set(PEOPLE), set()
        self.waited_from: dict[str, int] = {}  # whose wait began when
        self.renewed: set[str] = set()
        self.left: set[str] = set()  # the table, for good
        self.silent: set[str] = set()  # dead lines the server has not given up yet
        self.story: list[str] = []

    def open(self) -> bool:
        return self.t.stage() == STAGES[self.stage][0]

    def hush(self, name: str) -> None:
        self.story.append(f"{name} silent")
        self.here.remove(name)
        self.silent.add(name)
        silent(self.t, name, 32)

    def drop(self, name: str) -> None:
        self.story.append(f"{name} drops")
        self.here.discard(name)
        self.silent.discard(name)
        self.waited_from[name] = self.t.clock
        self.renewed.discard(name)
        self.t.drop(name)

    def back(self, name: str) -> None:
        self.story.append(f"{name} back")
        if not self.here:
            for other in set(PEOPLE) - {name} - self.renewed - self.silent - self.left:
                self.waited_from[other] = self.t.clock
                self.renewed.add(other)
        self.here.add(name)
        if name in self.silent:
            self.silent.remove(name)
            with self.t.committed():  # a new socket beside the dead one
                register_connection(self.t.gid, self.t.people[name].id, f"{name} again")
            SocketPresence.objects.filter(  # the dead one goes a moment later
                user_id=self.t.people[name].id
            ).exclude(channel_name=f"{name} again").delete()
        else:
            self.t.open(name)

    def leave(self, name: str) -> None:
        door = reverse("core:lobby-leave", kwargs={"code": self.t.code})
        away = self.t.post(name, door, {})
        if away.status_code == 409:
            return  # the host stays
        self.story.append(f"{name} leaves")
        self.here.discard(name)
        self.left.add(name)

    def act(self, name: str) -> None:
        self.story.append(f"{name} done")
        self.done.add(name)
        part(self.t, self.stage, name)

    def step(self) -> None:
        name = self.dice.choice([p for p in PEOPLE if p not in self.left])
        does = self.dice.choice([*2 * ["time", "line", "hush", "part"], "leave"])
        if does == "time":
            does = str(seconds := STEP * self.dice.randint(1, 4))
            self.story.append(f"{does} s")
            for _ in range(seconds // STEP):
                self.t.passes(STEP)
                self.judge()
                if not self.open():
                    return
            return
        if does == "part" and (name in self.done or name not in self.here):
            return
        if does == "leave" and name not in self.here:
            return
        if does == "hush" and name not in self.here:
            does = "drop" if name in self.silent else "back"
        if does == "line":
            does = "drop" if name in self.here else "back"
        moves = {"drop": self.drop, "back": self.back, "hush": self.hush}
        moves = {**moves, "leave": self.leave, "part": self.act}
        moves[does](name)
        self.judge()

    def judge(self) -> None:
        if self.open():
            return
        story = ", ".join(self.story)
        for name in set(PEOPLE) - self.done - self.left:
            assert self.here, f"ended with nobody there: {story}"
            assert name not in self.here, f"ended before {name}: {story}"
            assert name not in self.silent, f"ended before {name} was missed: {story}"
            waited = self.t.clock - self.waited_from[name]
            assert waited >= GRACE, f"{name} had {waited} s: {story}"


@pytest.mark.parametrize("seed", range(WALKS))
@pytest.mark.parametrize("stage", ["look", "talk", "vote"])
def test_any_order_keeps_every_vote_and_ends(
    table: Any,  # noqa: F811
    stage: str,
    seed: int,
) -> None:
    lengths = {"card_look_seconds": 120} if stage == "look" else {}
    t = table(stage, **lengths)
    t.open(*PEOPLE)
    reach(t, stage)
    walk = Walk(t, stage, seed)
    for name in walk.dice.sample(PEOPLE, walk.dice.randint(1, len(PEOPLE) - 1)):
        walk.act(name)
    for name in walk.dice.sample(PEOPLE, len(PEOPLE)):  # they all drop, in any order
        walk.dice.choice([walk.drop, walk.drop, walk.hush])(name)
        if walk.dice.random() < 0.5:
            t.passes(STEP)
    for _ in range(STEPS):
        walk.step()
        if not walk.open():
            return

    if not walk.here:
        walk.back(walk.dice.choice([p for p in PEOPLE if p not in walk.left]))
    for name in sorted(walk.here - walk.done):
        walk.act(name)
    for name in sorted(walk.silent):
        walk.drop(name)
    t.passes(2 * GRACE + BEAT + STEP)
    walk.judge()
    assert not walk.open(), f"never ended: {', '.join(walk.story)}"
