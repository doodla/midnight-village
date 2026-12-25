"""What the play-tester judges a filmed game by, and the report it is asked for.

rules.md (tool/phone_frames/play_rules.py) holds the two rules of every frame, with no
exception, and the spec of each screen a changed moment shows; the read-me
(tool/phone_frames/beside.py) says what the change is meant to change and the shape of the
report.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import re
import sys
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool"))
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
import beside  # noqa: E402
import play_rules as rules  # noqa: E402

AGENT = ROOT / ".claude" / "agents" / "play-tester.md"
REVEAL = "g1 Drunk: 09 -> end board reveal"
SEER = "guest Seer: night Seer"
RULE = "The board shows every card face down in the seat it keeps"

SHOWN = {
    REVEAL: (
        "One light: the lantern",
        "One death mark: the black ribbon",
        "The banner lies furled on the roof",
        "The banner is taken up off the roof and unrolls down, once",
        "the stamp lifts off and the ribbon is pinned on",
        "Then the dealt cards and seals come out, the pool comes on",
    ),
    "guest Seer: 08 talk": (
        "Deck: in columns, sized to the room under My night",
        "Holding a deck portrait opens 03b",
    ),
    SEER: (
        "A player's name is never truncated",
        "A name is never cut, also in the middle of a motion",
        "Reading floor: body and names 14 px",
    ),
}


def plain(text):
    """Words to compare: no Markdown marks, one space between words."""
    return " ".join(re.sub(r"[*`]", "", text).split()).lower()


class TheReport(unittest.TestCase):
    def test_the_example_the_read_me_shows_has_every_field(self):
        found = re.search(r"^```\n(.*?)^```", beside.REPORT, re.S | re.M)
        assert found, "the report shows no example"
        said, notes, _ = found.group(1).partition("\nNOTES:\n")
        self.assertTrue(notes)
        self.assertEqual(said.splitlines()[0], "FAULTS: 1")
        self.assertEqual(len(re.findall(r"(?m)^ *\d+\. ", said)), 1)
        for field, value in (
            (r"1\. moment", r"\S.*"),
            ("change", r"#\d+.*"),
            ("main", r"#\d+.*"),
            ("sees", r"\S.*"),
            ("main_later", r"#\d+.*"),
            ("rule", r'".+"'),
            ("certainty", "sure"),
        ):
            with self.subTest(field=field):
                self.assertRegex(said, rf"(?m)^ *{field}: {value}$")

    def test_the_definition_ends_on_the_reports_shape_with_its_notes(self):
        text = AGENT.read_text().rstrip()
        self.assertTrue(text.endswith("```"))
        shape = text[: -len("```")].rsplit("```", 1)[1]
        lines = [x.strip() for x in shape.splitlines() if x.strip()]
        self.assertRegex(lines[0], r"^FAULTS: \d+$")
        self.assertIn("NOTES:", lines)

    def test_the_read_me_asks_for_every_frame_and_the_bursts_last(self):
        self.assertIn("every frame (`#n`) that shows it", beside.REPORT)
        self.assertIn("still so at its last frame", beside.REPORT)


class WhatItJudgesBy(unittest.TestCase):
    def test_every_rules_md_has_the_two_rules_of_every_frame(self):
        text = rules.text([])
        self.assertIn(
            "Nobody beside the player can read their role or their night", text
        )
        self.assertIn("A player's name is never truncated (CLAUDE.md", text)
        claude = (ROOT / "CLAUDE.md").read_text()
        self.assertIn("A player's name is never truncated.", claude)
        self.assertIn("No moment differs from main's", text)

    def test_no_frame_at_rest_may_show_a_night_and_the_talk_opens_sealed(self):
        text = rules.text(["guest Seer: 08 talk"])
        every = text.split("## On every frame", 1)[1].split("\n## ", 1)[0]
        self.assertNotIn("exception", every)
        self.assertIn("**Opening (owner, 29 November 2026", text)
        self.assertIn("opens the talk with My night SEALED", text)
        self.assertNotIn("**Opening (owner", rules.text([SEER]))

    def test_a_changed_moment_brings_its_screens_spec_and_the_end_boards_own(self):
        sections = rules.brief.spec_sections(rules.DOCS.text(rules.brief.SPEC))
        self.assertEqual(rules.screens_of(REVEAL, sections), ["09", "10"])
        self.assertEqual(rules.screens_of(SEER, sections), ["05", "06"])
        self.assertEqual(rules.screens_of("guest: join screen", sections), ["01"])
        text = rules.text([REVEAL])
        self.assertIn(RULE, text)
        self.assertIn("**09 Vote**", text)

    def test_a_moments_rules_hold_those_a_reader_may_quote(self):
        for moment, quotes in SHOWN.items():
            text = plain(rules.text([moment]))
            for rule in quotes:
                with self.subTest(moment=moment, rule=rule):
                    self.assertIn(plain(rule), text)

    def test_several_changed_moments_bring_the_rules_of_each(self):
        text = plain(rules.text(list(SHOWN)))
        for moment, quotes in SHOWN.items():
            for rule in quotes:
                with self.subTest(moment=moment, rule=rule):
                    self.assertIn(plain(rule), text)

    def test_a_rule_gone_from_its_source_stops_with_the_line_to_fix(self):
        added = (*rules.FRAME_RULES, "A rule nobody wrote")
        with mock.patch.object(rules, "FRAME_RULES", added):
            with self.assertRaises(rules.Missing) as said:
                rules.frame_rules()
        self.assertIn("FRAME_RULES names 'A rule nobody wrote'", str(said.exception))

    def test_the_read_me_says_what_the_change_is_meant_to_change(self):
        self.assertIn("every difference from main's is unexplained", beside.meant(""))
        said = beside.meant("The talk's deck shows names alone at six seats.")
        self.assertIn("> The talk's deck shows names alone at six seats.", said)
        self.assertIn("judge it against its screen's spec", said)


if __name__ == "__main__":
    unittest.main()
