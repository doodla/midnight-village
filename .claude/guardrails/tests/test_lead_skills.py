# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""The chief-of-staff skill keeps the owner's own sections word for word.

His text is kept beside this test (`owner_chief_of_staff.txt`). Every paragraph of it must
stand in the skill, whole and in his order, a heading as a Markdown heading of the same words.
Lines are added around his, never inside them.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SKILL = ".claude/skills/chief-of-staff/SKILL.md"
OWNER = Path(__file__).with_name("owner_chief_of_staff.txt")


def paragraphs(text: str) -> list[tuple[int, str]]:
    """(first line number, text) of each blank-line-separated block, headings unmarked."""
    found, block, start = [], [], 0
    for n, line in enumerate([*text.splitlines(), ""], 1):
        if line.strip():
            block.append(re.sub(r"^#+ ", "", line.rstrip()))
            start = start or n
        elif block:
            found.append((start, "\n".join(block)))
            block, start = [], 0
    return found


def owner_paragraphs(text: str) -> list[str]:
    """His paragraphs: the fixture's first line is a note of where it came from."""
    return [p for _, p in paragraphs(text.split("\n", 1)[1])]


def problems(skill: str, owner: str, where: str = SKILL) -> list[str]:
    """Why `skill` does not carry every paragraph of `owner`, whole and in order."""
    found = paragraphs(skill)
    at, out = 0, []
    for wanted in owner_paragraphs(owner):
        hits = [i for i in range(at, len(found)) if found[i][1] == wanted]
        if hits:
            at = hits[0] + 1
            continue
        line = found[at][0] if at < len(found) else len(skill.splitlines())
        first = wanted.splitlines()[0][:60]
        out.append(
            f'{where}:{line}: the owner\'s paragraph "{first}" is not here word for word, in'
            f" his order. Fix: copy it back from {OWNER.name} beside"
            " .claude/guardrails/tests/test_lead_skills.py; add your lines around his."
        )
    return out


class TheOwnersWords(unittest.TestCase):
    def test_chief_of_staff_carries_every_paragraph_of_the_owners_text_in_his_order(
        self,
    ):
        skill = (ROOT / SKILL).read_text()
        self.assertGreater(len(owner_paragraphs(OWNER.read_text())), 10)
        self.assertEqual(problems(skill, OWNER.read_text()), [])

    def test_a_reworded_a_dropped_and_a_moved_paragraph_each_fail(self):
        owner = "# note\n\nWho\n\nAll work in subagents.\n\n- One\n- Two\n\nBe relentless.\n"
        good = "---\nname: x\n---\n\n## Who\n\nMine.\n\nAll work in subagents.\n\n- One\n- Two\n\nBe relentless.\n"
        self.assertEqual(problems(good, owner), [])
        for broken in (
            good.replace("All work in subagents.", "All work in helpers."),
            good.replace("- One\n- Two\n\n", ""),
            good.replace("- One\n- Two", "- Two\n- One"),
            good.replace("## Who\n\n", "") + "\n## Who\n",
        ):
            found = problems(broken, owner, "skill.md")
            self.assertTrue(found, broken)
            self.assertRegex(
                found[0], r"^skill\.md:\d+: the owner's paragraph .* Fix: "
            )

    def test_his_one_off_last_line_is_not_kept(self):
        self.assertNotIn("Introduce yourself", OWNER.read_text())


if __name__ == "__main__":
    unittest.main()
