"""The review limit: one closed list of what blocks, every reviewer points to it, the lead's skills cap the rounds.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
LIST = "docs/dev/running-the-work.md"
HEADING = "## What blocks a piece"
REVIEWERS = (
    "frontend-code-reviewer",
    "backend-code-reviewer",
    "critic-art-director",
    "critic-editor",
    "eyes",
    "play-tester",
)


class WhatBlocks(unittest.TestCase):
    def test_the_list_is_in_one_place_with_the_six_reasons_and_the_later_ticket(self):
        text = (ROOT / LIST).read_text()
        self.assertEqual(text.count(HEADING), 1)
        section = " ".join(text.split(HEADING)[1].split("\n## ")[0].split())
        for reason in (
            "failing test or check",
            "player would hit",
            "live data",
            "quoted",
            "stops the work",
            "memory artifact's address",
        ):
            self.assertIn(reason, section)
        self.assertIn("later ticket", section)

    def test_the_architecture_page_points_to_the_list_and_does_not_restate_it(self):
        text = " ".join((ROOT / "docs" / "claude-architecture.md").read_text().split())
        self.assertIn(f'`{LIST}`, "What blocks a piece"', text)
        for reason in ("live data", "player would hit", "failing test or check"):
            self.assertNotIn(reason, text)

    def test_every_reviewer_sorts_into_two_and_points_to_the_list_without_restating_it(
        self,
    ):
        for name in REVIEWERS:
            text = " ".join(
                (ROOT / ".claude" / "agents" / f"{name}.md").read_text().split()
            )
            self.assertIn(f'{LIST}`, "What blocks a piece"', text, name)
            self.assertIn('"blocks"', text, name)
            self.assertIn('"later ticket"', text, name)
            self.assertNotIn("live data", text, name)

    def test_the_lead_stops_at_two_rounds_and_ships_what_passes(self):
        for skill in ("chief-of-staff", "implement-spec"):
            text = " ".join(
                (ROOT / ".claude" / "skills" / skill / "SKILL.md").read_text().split()
            )
            self.assertIn("two rounds of fixes", text.lower(), skill)
            self.assertIn("ship what passes", text, skill)


if __name__ == "__main__":
    unittest.main()
