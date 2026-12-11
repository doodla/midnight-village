"""The chief-of-staff skill keeps its rules.

The skill is in plain words (the owner's own text is private and not in the repository). This
holds each rule it stands for: a section for each, in order, and the sentences that carry the
rule. A rule dropped or turned into its opposite fails here.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SKILL = ".claude/skills/chief-of-staff/SKILL.md"

RULES = (
    (
        "Who you are",
        (
            "coordinate subagents toward one long-running goal",
            "directly responsible",
            "two tracks at once",
            "Tactical:",
            "Strategic:",
        ),
    ),
    (
        "Subagents",
        (
            "Do all work in subagents",
            "Run them in the background",
            "Start every subagent with a fresh context",
            "Point to lasting artifacts",
        ),
    ),
    (
        "Procedures",
        (
            "Write a spec",
            "Split the spec into tickets with explicit dependencies",
            "issue tracker",
            "checking each against the spec",
            "Record decisions and outcomes",
        ),
    ),
    (
        "Strategic View",
        (
            "FIRST ask how the environment",
            "lint rules that force correctness",
            "a browser",
            "no workarounds",
            "Improve the environment relentlessly",
        ),
    ),
)


def sections(text: str) -> list[tuple[str, str]]:
    """(heading, body) of each `## ` section, in order."""
    parts = re.split(r"^## (.+)$", text, flags=re.M)
    return list(zip(parts[1::2], parts[2::2], strict=True))


def problems(skill: str, where: str = SKILL) -> list[str]:
    """Why `skill` does not carry every rule, in order: one line each."""
    found = sections(skill)
    names = [name for name, _ in found]
    out, at = [], 0
    for heading, phrases in RULES:
        if heading not in names[at:]:
            out.append(
                f"{where}:1: no section '{heading}' in its place. Fix: put the section back,"
                " in the order of RULES in .claude/guardrails/tests/test_lead_skills.py."
            )
            continue
        at = names.index(heading, at) + 1
        body = dict(found)[heading]
        for phrase in phrases:
            if phrase not in body:
                out.append(
                    f"{where}:1: section '{heading}' no longer says '{phrase}'. Fix: say it"
                    " again, in your own words if you change this test with it."
                )
    return out


class TheRulesStand(unittest.TestCase):
    def test_chief_of_staff_carries_every_rule_in_its_section(self):
        self.assertEqual(problems((ROOT / SKILL).read_text()), [])

    def test_a_dropped_a_reversed_and_a_moved_section_each_fail(self):
        good = "".join(
            f"## {heading}\n\n" + "\n".join(phrases) + "\n\n"
            for heading, phrases in RULES
        )
        self.assertEqual(problems(good, "skill.md"), [])
        reversed_rule = good.replace(
            "Do all work in subagents", "Do some work in subagents"
        )
        no_section = good.replace("## Procedures", "## Steps")
        moved = "".join(
            f"## {h}\n\n" + "\n".join(p) + "\n\n" for h, p in reversed(RULES)
        )
        for broken in (reversed_rule, no_section, moved):
            found = problems(broken, "skill.md")
            self.assertTrue(found, broken)
            self.assertRegex(found[0], r"^skill\.md:\d+: .* Fix: ")


if __name__ == "__main__":
    unittest.main()
