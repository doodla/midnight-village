"""Players read what is in the notes on a slip (``NotesCopy`` in the app). It is true:
all that the diary writes is said there, and nothing is said that it does not write."""

from __future__ import annotations

import re
from pathlib import Path

import pytest

from apps.observe import diary, vocabulary

pytestmark = pytest.mark.unit

COPY = Path(__file__).resolve().parents[3] / (
    "frontend/lib/design_system/copy/notes_copy.dart"
)
SET, PARTS = (
    "The roles and times you set.",
    "How long each part took. Not the night, not the vote.",
)
HOST, AGAIN = "Who hosted,", "and who wanted another game."
AWAY, LONG = "Whose phone was away.", "Who took long."
LETTER = "You are a letter, not a name."
# Written beside the diary, by the phones' own speed reports (``apps.observe.summary``).
SPEED = "How fast the app was. What kind of phone."
# Where the slip tells each thing the diary can write: an event of ``_says``, or a word
# of the table's line. A new one fails here until the slip tells it too.
TOLD = {
    "game.started": PARTS,
    "night.window": PARTS,
    "phase.change": PARTS,
    "vote.reveal": PARTS,
    "game.results": PARTS,
    "progress": LONG,
    "player.presence": AWAY,
    "phones here": AWAY,
    "again.mark": AGAIN,
    "play.again": AGAIN,
    "host.changed": HOST,
    "host": HOST,
    "seated": LETTER,
    "practice players": SET,
    "deck": SET,
    "kind": SET,
    "cards": SET,
    **dict.fromkeys(vocabulary.LENGTHS, SET),
}


def _slip() -> dict[str, str]:
    """Each text of ``NotesCopy``, by name."""
    code = COPY.read_text(encoding="utf-8")
    texts = re.findall(r"static const (\w+) = Words\._\((.*?)\);", code, re.DOTALL)
    return {name: "".join(re.findall(r"'([^']*)'", text)) for name, text in texts}


def _written() -> set[str]:
    """All that ``_says`` keeps, the table's line taken apart."""
    ana = {"user": {"id": 7}, "connected": True, "practice": True}
    settings = {"deck": "auto", "deck_chip": "simple", "roles": {"Seer": 1}}
    lengths = dict.fromkeys(vocabulary.LENGTHS, 30)
    data = {
        "players": [ana],
        "host": ana["user"],
        "settings": settings,
        "lengths": lengths,
    }
    table = {name for name, _ in diary._table({"data": data}, 0.0)}
    return (diary._says.keys() - {"lobby.update"}) | table


def test_the_slip_tells_all_that_the_diary_writes_and_nothing_else():
    assert _written() == TOLD.keys()
    kept = _slip()["kept"]
    assert {said for said in TOLD.values() if said not in kept} == set()
    unwritten = kept
    for said in (*TOLD.values(), "New letters every evening.", SPEED):
        unwritten = unwritten.replace(said, "")
    assert unwritten.strip() == "", "the slip says what the diary does not write"


def test_the_days_it_names_are_the_days_it_is_kept():
    slip = _slip()
    days = diary.KEEP_SECONDS // (24 * 3600)
    assert f"for {days} days" in slip["line"]
    assert f"Deleted after {days} days" in slip["why"]


def test_the_slip_tells_what_the_speed_reports_write():
    assert SPEED in _slip()["kept"]
