"""Players read what is in the notes on a slip (``NotesCopy`` in the app). It is true:
all that the diary writes is said there, and nothing is said that it does not write."""

from __future__ import annotations

import inspect
import re
from pathlib import Path

import pytest

from apps.observe import diary, storage, summary, vocabulary

from . import summaries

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
# Kept beside the diary: the phones' own reports (``apps.observe.summary``).
USED = "Which screens and buttons you used."
FAST, BROKE = "How fast the app was.", "Where it broke."
LOST, PHONE = "What got lost on the way.", "Kind of phone and browser."
# Where the slip tells each part of a report. A new part fails here until it does.
REPORTED = {
    "v": FAST,
    "commit": FAST,
    "cause_within_ms": FAST,
    "end": FAST,
    "taps": USED,
    "frames": USED,
    "pace": FAST,
    "screens": USED,
    "requests": FAST,
    "cold": FAST,
    "stalls": FAST,
    "vote_transport": FAST,
    "errors": BROKE,
    "restart": BROKE,
    "failed": LOST,
    "lost_taps": LOST,
    "socket": LOST,
    "env": PHONE,
}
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
    for said in (*TOLD.values(), "New letters every evening.", *REPORTED.values()):
        unwritten = unwritten.replace(said, "")
    assert unwritten.strip() == "", "the slip says what the diary does not write"


def test_the_days_it_names_are_the_days_it_is_kept():
    slip = _slip()
    days = diary.KEEP_SECONDS // (24 * 3600)
    assert f"for {days} days" in slip["line"]
    assert f"Deleted after {days} days" in slip["why"]


def test_the_slip_tells_all_that_a_phones_report_keeps():
    cleaned = summary.clean(summaries.summary())
    assert cleaned is not None
    kept, _ = cleaned
    sometimes = re.findall(r'summary\["(\w+)"\] = ', inspect.getsource(summary.clean))
    assert kept.keys() | set(sometimes) == REPORTED.keys()
    assert {said for said in REPORTED.values() if said not in _slip()["kept"]} == set()


def test_a_phones_report_is_kept_as_long_as_the_diary():
    assert storage.KEEP_DAYS == diary.KEEP_SECONDS // (24 * 3600)
