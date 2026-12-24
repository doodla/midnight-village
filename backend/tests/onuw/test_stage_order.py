"""Which stage is later: one order for the whole server (``protocol.is_later``), in the
words of the beat's token, and what a phone may say it holds."""

from __future__ import annotations

import pytest

from apps.onuw import protocol
from apps.onuw.models import Phase

pytestmark = pytest.mark.unit

# Every stage of a game, in the order it goes through them.
IN_ORDER = [
    (Phase.NIGHT, 0),
    (Phase.NIGHT, 1),
    (Phase.NIGHT, 2),
    (Phase.DISCUSSION, 0),
    (Phase.VOTING, 0),
    (Phase.RESULTS, 0),
]
UNREADABLE = [
    None,
    "",
    "night",
    "night.",
    ".2",
    "night.two",
    "night.-1",
    "night.+1",
    "night. 1",
    "night.1.1",
    "night.1\n",
    "night.\u0662",
    "night.100",
    "night." + "9" * 5000,
    "NIGHT.0",
    "dusk.0",
    "lobby.0",
    "waiting",
    "None",
    "w2",
    "\ufffd\x00",
]


def test_every_phase_a_game_goes_through_has_its_place() -> None:
    assert set(protocol.PHASES_IN_ORDER) == set(Phase) - {Phase.LOBBY}


def test_a_table_is_later_than_exactly_the_stages_before_its_own() -> None:
    for here, (phase, window) in enumerate(IN_ORDER):
        later_than = [
            f"{held}.{at}"
            for held, at in IN_ORDER
            if protocol.is_later(phase, window, than=f"{held}.{at}")
        ]
        assert later_than == [f"{held}.{at}" for held, at in IN_ORDER[:here]]


def test_every_table_is_later_than_a_phone_with_no_game() -> None:
    assert all(protocol.is_later(p, w, than="none") for p, w in IN_ORDER)


@pytest.mark.parametrize("held", UNREADABLE)
def test_nothing_is_later_than_what_cannot_be_read(held: str | None) -> None:
    assert not any(protocol.is_later(p, w, than=held) for p, w in IN_ORDER)
