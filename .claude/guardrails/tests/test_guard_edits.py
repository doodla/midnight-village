"""A pull request that edits a guard test says so (tool/guard_edits.py).

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
import by_path  # noqa: E402

SCRIPT = REPO / "tool" / "guard_edits.py"
GUARD = "// Guard file: a change here needs its line in the pull request.\nconst floor = 14;\n"


def load(root: Path):
    module = by_path.load(SCRIPT, "guard_edits")
    module.ROOT = root
    return module


class GuardEdits(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.git("init", "-q", "-b", "main")
        self.git("config", "user.email", "t@t")
        self.git("config", "user.name", "t")
        self.put("test/type_guard_test.dart", GUARD)
        self.put("test/plain_test.dart", "const x = 1;\n")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "main")
        self.git("checkout", "-q", "-b", "change")
        self.check = load(self.root)
        self.addCleanup(os.environ.pop, "PR_BODY", None)
        self.addCleanup(os.environ.pop, "GITHUB_EVENT_NAME", None)
        event = os.environ.pop("GITHUB_EVENT_NAME", None)
        if event is not None:
            self.addCleanup(os.environ.__setitem__, "GITHUB_EVENT_NAME", event)

    def tearDown(self):
        self.tmp.cleanup()

    def git(self, *args: str) -> None:
        subprocess.run(
            ["git", "-C", str(self.root), *args], check=True, capture_output=True
        )

    def put(self, name: str, text: str) -> None:
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

    def run_check(self, body: str | None, event: str | None = None) -> int:
        for name, value in (("PR_BODY", body), ("GITHUB_EVENT_NAME", event)):
            if value is None:
                os.environ.pop(name, None)
            else:
                os.environ[name] = value
        return self.check.main(["--base", "main"])

    def test_the_tests_set_up_and_the_apps_libraries_need_their_line(self):
        """New or edited: they weigh on every test, and go live beside other changes."""
        for name in ("backend/tests/onuw/conftest.py", "frontend/pubspec.lock"):
            with self.subTest(name):
                self.put(name, "x = 1\n")
                self.git("add", "-A")
                self.assertEqual(self.run_check("nothing said"), 1)
                line = f"Guards changed\n- {Path(name).name}: a table of eight for the votes\n"
                self.assertEqual(self.run_check(line), 0)
                self.git("reset", "-q", "--hard")

    def test_no_mark_and_no_letter_hides_the_tests_set_up(self):
        """Marked as binary git counts no lines, and it quotes a path with an accent."""
        for name in ("backend/tests/conftest.py", "backend/tests/été/conftest.py"):
            with self.subTest(name):
                self.put(name, "x = 1\n")
                if "é" not in name:
                    self.put(".gitattributes", "conftest.py binary\n")
                self.git("add", "-A")
                self.assertEqual(self.run_check("nothing said"), 1)
                self.git("reset", "-q", "--hard")

    def test_a_changed_picture_is_not_read_as_text(self):
        """A golden PNG changed beside a guard: the check crashed decoding it."""
        png = b"\x89PNG\r\n\x1a\n" + bytes(range(256)) * 4
        (self.root / "test" / "goldens").mkdir(parents=True)
        (self.root / "test" / "goldens" / "vote.png").write_bytes(png)
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "a golden")
        self.git("branch", "-f", "main")
        (self.root / "test" / "goldens" / "vote.png").write_bytes(png[::-1])
        self.assertEqual(self.run_check("nothing about guards"), 0)

    def test_a_change_that_leaves_guards_alone_needs_nothing(self):
        self.put("test/plain_test.dart", "const x = 2;\n")
        self.assertEqual(self.run_check(""), 0)

    def test_an_edited_guard_fails_until_the_description_says_why(self):
        self.put("test/type_guard_test.dart", GUARD.replace("14", "12"))
        self.assertEqual(self.run_check("Small fix."), 1)
        self.assertEqual(
            self.run_check("Guards changed\n- type_guard_test.dart: ok"), 1
        )
        self.assertEqual(
            self.run_check(
                "## Guards changed\n- `type_guard_test.dart`: the clock gets its own role; other text keeps the floor\n"
            ),
            0,
        )

    def test_each_edited_guard_needs_its_own_line(self):
        self.put("test/other_guard_test.dart", GUARD)
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "a second guard")
        self.git("branch", "-f", "main")
        self.put("test/type_guard_test.dart", GUARD.replace("14", "12"))
        self.put("test/other_guard_test.dart", GUARD.replace("14", "10"))
        body = "- type_guard_test.dart: the clock gets its own role this time\n"
        self.assertEqual(self.run_check(body), 1)
        body += "- other_guard_test.dart: the same change, for the same reason\n"
        self.assertEqual(self.run_check(body), 0)

    def test_taking_the_guard_line_off_a_file_is_an_edit_of_a_guard(self):
        self.put("test/type_guard_test.dart", "const floor = 14;\n")
        self.assertEqual(self.run_check(""), 1)

    def test_a_tool_or_its_test_is_no_guard(self):
        """#364: the line is for the tests that hold a player's game, not the tools."""
        for name in ("tool/check.py", ".claude/guardrails/tests/test_check.py"):
            self.put(name, "# Guard file: a change here needs its line.\nx = 1\n")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "tools")
        self.git("branch", "-f", "main")
        for name in ("tool/check.py", ".claude/guardrails/tests/test_check.py"):
            self.put(name, "x = 2\n")
        self.assertEqual(self.run_check(""), 0)

    def test_a_new_guard_joins_without_a_line(self):
        self.put("test/new_guard_test.dart", GUARD)
        self.assertEqual(self.run_check(""), 0)

    def test_off_github_it_reminds_and_passes(self):
        self.put("test/type_guard_test.dart", GUARD.replace("14", "12"))
        self.assertEqual(self.run_check(None), 0)

    def test_a_pull_requests_step_not_given_the_description_fails(self):
        """Read as "not on GitHub" it passed, so a step that lost its `PR_BODY` let an
        edited guard through (the review of #336)."""
        self.put("test/type_guard_test.dart", GUARD.replace("14", "12"))
        self.assertEqual(self.run_check(None, event="pull_request"), 1)

    def test_a_push_has_no_description_and_only_reminds(self):
        self.put("test/type_guard_test.dart", GUARD.replace("14", "12"))
        self.assertEqual(self.run_check("", event="push"), 0)

    def test_one_decision_reads_the_description_for_every_run(self):
        said = "- a: a reason long enough"
        not_given = self.check.NOT_GIVEN
        runs = {
            "pull request": (
                {"GITHUB_EVENT_NAME": "pull_request", "PR_BODY": said},
                (said, ""),
            ),
            "pull request, empty": (
                {"GITHUB_EVENT_NAME": "pull_request", "PR_BODY": ""},
                ("", ""),
            ),
            "pull request, not given": (
                {"GITHUB_EVENT_NAME": "pull_request"},
                ("", not_given),
            ),
            "push": ({"GITHUB_EVENT_NAME": "push", "PR_BODY": ""}, (None, "")),
            "by hand": ({"GITHUB_EVENT_NAME": "workflow_dispatch"}, (None, "")),
            "builder's machine": ({}, (None, "")),
            "builder's machine, given": ({"PR_BODY": said}, (said, "")),
        }
        for run, (env, read) in runs.items():
            with self.subTest(run=run):
                self.assertEqual(self.check.description(env), read)

    def test_this_repo_has_guards_and_the_check_runs_on_it(self):
        real = load(REPO)
        marked = [
            p
            for p in (REPO / "frontend" / "test").rglob("*_test.dart")
            if real.is_guard(p.read_text())
        ]
        self.assertGreater(len(marked), 5)


if __name__ == "__main__":
    unittest.main()
