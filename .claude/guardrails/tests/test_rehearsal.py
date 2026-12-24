"""Rehearsal of a red group of changes: green by itself, red beside wagon 1. Never merged.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import unittest
from pathlib import Path

DOCS = Path(__file__).resolve().parents[3] / "docs" / "dev"


class Rehearsal(unittest.TestCase):
    def test_the_guide_holds_no_rehearsal_line(self):
        guide = DOCS / "running-the-work.md"
        self.assertNotIn("the rehearsal of a red group", guide.read_text())


if __name__ == "__main__":
    unittest.main()
