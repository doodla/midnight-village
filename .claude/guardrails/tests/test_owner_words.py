"""The owner's play reports are a local copy, never in the repository (tool/owner_words.py).

A worktree under `.claude/worktrees/` finds the main checkout's copy; with no copy a reader says
so in one line and carries on. Every text here is made up. No network.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
import by_path  # noqa: E402
import owner_words  # noqa: E402

COPY_TEXT = """\
# Reports (made up)

## 3 January 2026, a test table

- The seals on 09 were too small.
- Something about 04.
"""


def git(where: Path, *args: str) -> None:
    subprocess.run(
        ["git", "-c", "user.name=t", "-c", "user.email=t@example.com", *args],
        cwd=where,
        check=True,
        capture_output=True,
    )


def make_main(base: Path, with_copy: bool) -> Path:
    main = base / "main"
    main.mkdir()
    git(main, "init", "-q", "-b", "main")
    (main / "a.txt").write_text("a")
    git(main, "add", "a.txt")
    git(main, "commit", "-q", "-m", "first")
    if with_copy:
        (main / owner_words.COPY).parent.mkdir(parents=True)
        (main / owner_words.COPY).write_text(COPY_TEXT)
    return main


class TheLocalCopy(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.base = Path(self.tmp.name)

    def worktree(self, main: Path) -> Path:
        under = main / ".claude" / "worktrees" / "piece"
        git(main, "worktree", "add", "-q", "-b", "piece", str(under))
        return under

    def test_a_checkouts_own_copy_is_read(self):
        main = make_main(self.base, with_copy=True)
        self.assertEqual(owner_words.text(main), COPY_TEXT)

    def test_a_worktree_finds_the_main_checkouts_copy(self):
        main = make_main(self.base, with_copy=True)
        under = self.worktree(main)
        self.assertFalse((under / owner_words.COPY).exists())
        self.assertEqual(owner_words.main_checkout(under), main.resolve())
        self.assertEqual(
            owner_words.local_copy(under), main.resolve() / owner_words.COPY
        )
        self.assertEqual(owner_words.text(under), COPY_TEXT)

    def test_no_copy_is_none_and_never_an_error(self):
        main = make_main(self.base, with_copy=False)
        under = self.worktree(main)
        self.assertIsNone(owner_words.text(main))
        self.assertIsNone(owner_words.text(under))

    def test_a_folder_that_is_no_repository_is_read_as_its_own(self):
        plain = self.base / "plain"
        plain.mkdir()
        self.assertIsNone(owner_words.text(plain))
        (plain / owner_words.COPY).parent.mkdir(parents=True)
        (plain / owner_words.COPY).write_text(COPY_TEXT)
        self.assertEqual(owner_words.text(plain), COPY_TEXT)


class TheBrief(unittest.TestCase):
    """`just brief <screen>` prints the screen's lines from the copy, or says there is none."""

    def brief(self, root: Path | None) -> str:
        tool = by_path.load(REPO / "tool" / "brief.py")
        owner_words.ROOT = root if root is not None else owner_words.ROOT
        sections = tool.spec_sections(tool.DOCS.text(tool.SPEC))
        return tool.screen_brief("09", tool.which_screens("09", [], sections), None)

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.addCleanup(setattr, owner_words, "ROOT", owner_words.ROOT)
        self.base = Path(self.tmp.name)

    def test_with_a_copy_the_screens_lines_come_with_their_date(self):
        text = self.brief(make_main(self.base, with_copy=True))
        self.assertIn("3 January 2026, a test table", text)
        self.assertIn("The seals on 09 were too small.", text)
        self.assertNotIn("Something about 04.", text)
        self.assertNotIn("Carrying on without", text)

    def test_without_a_copy_it_says_so_in_one_line_and_carries_on(self):
        text = self.brief(make_main(self.base, with_copy=False))
        self.assertEqual(text.count("Carrying on without"), 1)
        self.assertIn("ask the lead for it", text)
        self.assertIn("## Commands", text)

    def test_from_a_worktree_the_brief_reads_the_main_checkouts_copy(self):
        main = make_main(self.base, with_copy=True)
        under = main / ".claude" / "worktrees" / "piece"
        git(main, "worktree", "add", "-q", "-b", "piece", str(under))
        self.assertIn("The seals on 09 were too small.", self.brief(under))


if __name__ == "__main__":
    unittest.main()
