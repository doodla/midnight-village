"""`just brief <screen>` (tool/brief.py): the facts come from the sources, word for word.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import re
import subprocess
import sys
import tempfile
import unittest
import unittest.mock
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
import by_path  # noqa: E402

SPEC = """\
## 3. Screens

### Per-screen sheet

**08 Talk**
- **Copy:** "Ready to vote".

**09 Vote**
- **One thing:** pick a player.
- The voter's own row is never shown.

**10 and 11: the end board** (one screen)
- **Pass:** "Who won."

### Banners and errors

Not part of any screen.
"""

FEEDBACK = """\
# What the owner said

## 23 November 2026, a play-through (spoken, verbatim)

- "On 09 I could not tell my vote was locked."
- The talk timer felt long. 9 of us played.
- Took 09 November 2026 off the list.

## 21 November 2026, from the live lobby

- "Start the game" should not look dead.
"""


def load():
    return by_path.load(REPO / "tool" / "brief.py")


class FromTheSources(unittest.TestCase):
    def setUp(self):
        self.tool = load()
        self.sections = self.tool.spec_sections(SPEC)
        self.states = [
            "08-talk",
            "09-vote",
            "09-vote-locked",
            "12-end-village",
            "06-night-board",
            "c-buttons",
        ]

    def test_a_screens_section_is_its_block_word_for_word_and_no_more(self):
        line, block = self.sections["09"]
        self.assertEqual(line, 8)
        self.assertEqual(
            block,
            "**09 Vote**\n- **One thing:** pick a player.\n- The voter's own row is never shown.",
        )

    def test_a_section_for_two_screens_is_found_under_both_and_stops_at_a_heading(self):
        self.assertEqual(self.sections["10"], self.sections["11"])
        self.assertNotIn("Banners", self.sections["11"][1])

    def test_a_screen_is_named_by_number_by_digit_or_by_a_word_of_its_states(self):
        which = lambda asked: self.tool.which_screens(asked, self.states, self.sections)  # noqa: E731
        self.assertEqual(which("09"), ["09"])
        self.assertEqual(which("9"), ["09"])
        self.assertEqual(which("vote"), ["09"])
        self.assertEqual(which("nothing-like-it"), [])

    def test_a_spec_name_finds_its_numbers_and_its_states_not_a_common_word(self):
        found = self.tool.which_screens("end-board", self.states, self.sections)
        self.assertEqual(found, ["10", "11", "12"])  # not 06, the night BOARD

    def test_the_owners_lines_about_a_screen_come_with_their_date(self):
        said = self.tool.said_by_owner(FEEDBACK, ["09"], [])
        self.assertEqual(
            [(under[:16], line) for under, _, line in said],
            [("23 November 2026", '- "On 09 I could not tell my vote was locked."')],
        )

    def test_a_date_or_a_count_is_not_a_screen_number(self):
        said = self.tool.said_by_owner(FEEDBACK, ["09"], [])
        self.assertFalse(any("off the list" in line for _, _, line in said))

    def test_a_screens_name_finds_lines_that_do_not_say_its_number(self):
        said = self.tool.said_by_owner(FEEDBACK, ["08"], ["Talk"])
        self.assertTrue(any("talk timer" in line for _, _, line in said))

    def test_a_state_says_what_its_fixture_did(self):
        widgets = {
            "06-night-board": ["NightBoard", "FaceDownCard"],
            "06-night-board-follow-up": [
                "NightBoard",
                "FaceDownCard",
                "HeldFace",
                "RoleHead",
                "_Words",
            ],
            "06-night-board-x1.6": ["NightBoard", "FaceDownCard"],
            "03b-role-sheet": ["SheetScaffold"],
        }
        kit = {"NightBoard", "FaceDownCard", "HeldFace", "RoleHead", "SheetScaffold"}
        line = lambda s: self.tool.state_line(s, sorted(widgets), widgets, kit)  # noqa: E731
        self.assertEqual(line("06-night-board"), "06-night-board")
        held = line("06-night-board-follow-up")
        self.assertIn("HELD", held)
        self.assertIn("beyond 06-night-board: HeldFace, RoleHead", held)
        self.assertNotIn("_Words", held)
        self.assertIn("text x1.6", line("06-night-board-x1.6"))
        self.assertIn("SHEET", line("03b-role-sheet"))

    def test_a_parked_fault_is_printed_whole_with_the_constant_it_names(self):
        parked = (
            "const _over =\n    'its story lies over Ready '\n    '(a long story)';\n\n"
            "const notYetSwept = <String, String>{\n"
            "  '06-night-board-follow-up':\n      \"the copied role's card lies over the names \"\n"
            "      'while it asks for a pick',\n"
            "  '08-talk-held-tanner': _over,\n};\n"
        )
        (whole,) = self.tool.parked_faults(parked, ["06-night-board-follow-up"])
        self.assertIn("while it asks for a pick", whole)
        (named,) = self.tool.parked_faults(parked, ["08-talk-held-tanner"])
        self.assertIn("its story lies over Ready", named)
        self.assertIn("(a long story)", named)

    def test_a_rule_about_a_part_is_found_by_its_words_with_the_list_under_it(self):
        import tempfile

        with tempfile.TemporaryDirectory() as tmp:
            docs = self.tool.DOCS
            before = docs.root
            docs.root = Path(tmp)
            self.addCleanup(setattr, docs, "root", before)
            (Path(tmp) / "spec.md").write_text(
                "## 2. Cues\n\n**The held-face frame** is the same on every face:\n"
                "- Always the same fixed size.\n- Drawn above the touch point, never under the thumb.\n\n"
                "Nothing about it here.\n"
            )
            ((where, text),) = self.tool.part_rules("HeldFace", ["spec.md"])
        self.assertEqual(where, "spec.md:3")
        self.assertIn("Drawn above the touch point, never under the thumb.", text)

    def test_the_real_spec_has_a_section_for_every_screen_a_state_belongs_to(self):
        sections = self.tool.spec_sections((REPO / self.tool.SPEC).read_text())
        for number in ("01", "02", "03", "04", "05", "06", "07", "08", "09", "10"):
            self.assertIn(number, sections, f"no per-screen section for {number}")


class WhoElse(unittest.TestCase):
    def test_a_server_that_never_answers_does_not_hold_the_brief(self):
        tool, real = load(), subprocess.run

        def run(command, **how):
            if "fetch" in command:
                raise subprocess.TimeoutExpired(command, how["timeout"])
            return real(command, **how)

        said = io.StringIO()
        with (
            unittest.mock.patch.object(tool.subprocess, "run", run),
            contextlib.redirect_stderr(said),
        ):
            self.assertEqual(tool.others_in(set()), {})
        self.assertIn("GitHub did not answer", said.getvalue())

    def test_every_branch_is_compared_with_the_branch_it_was_cut_from(self):
        """In a real repository: a ticket that takes out what its spec added differs from
        the spec and not from main. Only tickets are asked where they were cut from."""
        tool, asked = load(), []
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)

            def git(*args):
                who = ["-c", "user.name=t", "-c", "user.email=t@t"]
                subprocess.run(
                    ["git", "-C", folder, *who, *args], check=True, capture_output=True
                )

            def branch(name, start, files):
                git("checkout", "-q", "-B", "work", start)
                for file, text in files.items():
                    (root / file).unlink() if text is None else (
                        root / file
                    ).write_text(text)
                git("add", "-A")
                git("commit", "-q", "--allow-empty", "-m", name)
                git("update-ref", f"refs/remotes/origin/{name}", "HEAD")

            git("init", "-q", "-b", "start")
            git("commit", "-q", "--allow-empty", "-m", "first")
            branch("main", "start", {"a.py": "1", "b.py": "1"})
            branch("spec/one", "origin/main", {"new.py": "1"})
            branch("undoes", "origin/spec/one", {"new.py": None})
            branch("builds", "origin/spec/one", {"b.py": "2"})
            branch("plain", "origin/main", {"a.py": "2"})
            branch("release/1-2-on-x", "origin/main", {"a.py": "3"})
            real = tool.base_ref

            def base_ref(where, ref):
                asked.append(ref)
                return real(where, ref)

            with (
                unittest.mock.patch.object(tool, "ROOT", root),
                unittest.mock.patch.object(tool, "base_ref", base_ref),
            ):
                found = tool.others_in({"a.py", "b.py", "new.py"})
        self.assertEqual(
            found,
            {
                "builds": ["b.py"],
                "plain": ["a.py"],
                "spec/one": ["new.py"],
                "undoes": ["new.py"],
            },
        )
        self.assertNotIn("origin/plain", asked)


class TheScreensBrief(unittest.TestCase):
    def test_a_screens_brief_is_printed_whole_down_to_its_files_and_tests(self):
        tool = load()
        self.addCleanup(setattr, tool, "others_in", tool.others_in)
        tool.others_in = lambda files: {"someone": sorted(files)[:1]}
        owners = tool.tool("piece_screens").owners()
        widget, path = next(
            (name, path)
            for name, paths in sorted(owners.items())
            for path in paths
            if "/features/" in path
        )
        text = tool.screen_brief("09", ["09"], {"09-vote": [widget]})
        self.assertIn(path, text)
        for part in ("## Catalogue states (1)", "## Tests", "someone:", "## Handing"):
            self.assertIn(part, text)


class EverydayNames(unittest.TestCase):
    """`just brief lobby` once found nothing: a builder says what the owner says."""

    def setUp(self):
        self.names = load().tool("brief_names")

    def test_the_apps_own_name_of_a_screen_finds_it(self):
        table = (
            "enum AppScreen {\n  join('01', 'Join'),\n  yourCard('04', 'Your card'),\n"
        )
        for asked in ("your card", "your-card", "yourCard", "Your Card"):
            self.assertEqual(self.names.by_app_name(asked, table), ["04"], asked)
        self.assertEqual(self.names.by_app_name("card", table), [])

    def test_a_feature_folder_finds_the_screens_that_draw_its_widgets(self):
        widgets = {
            "01-join": ["JoinPage"],
            "02-table": ["TablePage"],
            "09-vote": ["VoteBoard"],
        }
        owners = {
            "JoinPage": {"frontend/lib/features/lobby/presentation/join.dart"},
            "TablePage": {"frontend/lib/features/lobby/presentation/table.dart"},
            "VoteBoard": {"frontend/lib/features/game/presentation/vote.dart"},
        }
        found = self.names.by_feature("lobby", widgets, owners, lambda s: s[:2])
        self.assertEqual(found, ["01", "02"])

    def test_a_spec_sections_own_words_find_it(self):
        tool = load()
        sections = tool.spec_sections(
            "**03 Tonight's game** (host; the set-up page)\n- x\n"
        )
        self.assertEqual(tool.which_screens("set-up page", [], sections), ["03"])


class Quoted(unittest.TestCase):
    """A line that names a screen is quoted with the paragraph or list item it
    sits in: the sentence after it is often the rule."""

    def setUp(self):
        self.tool = load()

    def test_the_sentence_after_the_one_that_names_the_screen_comes_with_it(self):
        feedback = "## 23 November\n\n- The names are too small on 09.\n  A name must never be cut.\n- Something about 04.\n"
        said = self.tool.said_by_owner(feedback, ["09"], [])
        self.assertEqual(
            [line for _, _, line in said],
            ["- The names are too small on 09. A name must never be cut."],
        )

    def test_a_block_is_quoted_once_however_many_of_its_lines_match(self):
        feedback = "## A day\n\nOn 09 the bar is thin.\nAlso on 09 the seal is late.\n"
        said = self.tool.said_by_owner(feedback, ["09"], [])
        self.assertEqual(len(said), 1)
        self.assertIn("the seal is late", said[0][2])

    def test_a_long_block_is_cut_around_the_line_and_says_so(self):
        lines = ["- The board (06) opens the list."] + [
            f"  Sentence {n}." for n in range(1, 12)
        ]
        lines[6] = "  On 09 the slip lifts."
        text, last = self.tool.quoted(lines, 6)
        self.assertTrue(text.startswith("[...] Sentence 5."), text)
        self.assertIn("On 09 the slip lifts. Sentence 7. Sentence 8.", text)
        self.assertTrue(text.endswith("[...]"), text)
        self.assertEqual(last, 8)

    def test_a_list_item_stops_at_the_next_item_and_a_paragraph_at_a_blank_line(self):
        lines = [
            "- one about 09.",
            "  its rule.",
            "- another item.",
            "",
            "A paragraph.",
        ]
        self.assertEqual(self.tool.quoted(lines, 0)[0], "- one about 09. its rule.")
        self.assertEqual(self.tool.quoted(lines, 4)[0], "A paragraph.")


class Areas(unittest.TestCase):
    """`just brief <area>`: every row of the table still points at something."""

    def setUp(self):
        self.areas = load().tool("brief_areas")

    def test_every_glob_of_every_area_matches_a_file(self):
        for name, area in self.areas.AREAS.items():
            for pattern in [*area["files"], *area["tests"]]:
                self.assertTrue(
                    self.areas.files_of([pattern]),
                    f"{name}: nothing matches {pattern} any more",
                )

    def test_every_rule_is_still_where_the_row_says(self):
        for name, area in self.areas.AREAS.items():
            for document, kind, start in area["rules"]:
                self.assertIsNotNone(
                    self.areas.rule_text(document, kind, start),
                    f"{name}: {document} has no {kind} starting '{start}'",
                )

    def test_every_model_folder_is_there(self):
        for name, area in self.areas.AREAS.items():
            if area["model"]:
                self.assertTrue((REPO / area["model"]).is_dir(), name)

    def test_a_bullet_is_printed_whole_and_a_section_stops_at_the_next(self):
        _line, bullet = self.areas.rule_text("backend/CLAUDE.md", "bullet", "No waits")
        self.assertIn("never", bullet)
        self.assertEqual(bullet.count("- **"), 1)
        _, section = self.areas.rule_text(
            "backend/CLAUDE.md", "section", "Deploy-safe changes"
        )
        self.assertEqual(
            sum(line.startswith("## ") for line in section.splitlines()), 1
        )

    def test_a_brief_names_files_tests_and_who_else(self):
        text = self.areas.brief("copy", lambda files: {"someone": sorted(files)[:1]})
        for part in ("## The rules that bite here", "## Files", "## Tests", "someone:"):
            self.assertIn(part, text)

    def test_the_server_brief_names_who_may_see_what_and_the_samples(self):
        text = self.areas.brief("server", lambda files: {}, code=False)
        self.assertIn("docs/specs/onuw/api-contract-v2.md", text)
        self.assertIn("contract_samples/", text)

    def test_a_long_list_is_a_line_a_folder(self):
        paths = [f"a/b/f{i}.py" for i in range(60)]
        self.assertEqual(self.areas.listed(paths, lambda p: p), "   60 files  a/b/")


class TheAppsRules(unittest.TestCase):
    """A screen or design-system builder is given every rule of the app's rules page
    (each is in bold there), not only a pointer to a page it may not open."""

    def setUp(self):
        self.tool = load()
        self.areas = self.tool.tool("brief_areas")
        self.rules = re.findall(
            r"\*\*(.+?)\*\*", (REPO / "frontend/docs/app-rules.md").read_text()
        )

    def carries_every_rule(self, text: str, who: str):
        for rule in self.rules:
            self.assertIn(
                rule[1:], text, f"{who} does not quote the app's rule '{rule}'"
            )

    def test_a_screens_brief_quotes_every_rule(self):
        tool = self.tool
        sections = tool.spec_sections(tool.DOCS.text(tool.SPEC))
        text = tool.screen_brief("09", tool.which_screens("09", [], sections), None)
        self.carries_every_rule(text, "brief 09")
        self.assertIn("No uppercase micro-labels", text)
        self.assertIn("never amber", text)

    def test_a_screens_brief_points_at_the_pictures_the_words_and_the_payloads(self):
        tool = self.tool
        sections = tool.spec_sections(tool.DOCS.text(tool.SPEC))
        text = tool.screen_brief("09", tool.which_screens("09", [], sections), None)
        for where in ("just look", "just copy-page", "contract_samples/"):
            self.assertIn(where, text)

    def test_every_brief_for_the_apps_code_quotes_every_rule_once(self):
        app = [
            name
            for name, area in self.areas.AREAS.items()
            if any(f.startswith("frontend/lib/") for f in area["files"])
        ]
        self.assertIn("lobby-queue", app)
        for name in app:
            text = self.areas.brief(name, None, code=False)
            self.carries_every_rule(text, f"brief {name}")
            self.assertEqual(text.count("A change that adds words says why"), 1, name)


if __name__ == "__main__":
    unittest.main()
