"""What the required checks and the release run (tool/checks_reach.py) is never joined with
other changes: `ALONE` in tool/protected.py holds it all, and a new call shows at once.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parents[3]
SENT = "frontend/lib/main.dart"  # players get this
sys.path.insert(0, str(REPO / "tool"))
import checks_reach  # noqa: E402
import protected  # noqa: E402
import train  # noqa: E402


def lets_through(root: Path) -> list[str]:
    """What the checks run in `root` and a group, or the short way live, would let in."""
    return [
        f
        for f in checks_reach.reached(root)
        if not train.why_alone("1", [f]) or not protected.protects(f)
    ]


class TheRealTree(unittest.TestCase):
    def test_everything_the_checks_run_goes_alone(self):
        self.assertEqual(
            lets_through(REPO),
            [],
            "the required checks or the release now run these: add them to ALONE in"
            " tool/protected.py",
        )

    def test_the_list_holds_nothing_that_is_gone_or_no_longer_run(self):
        found = set(checks_reach.reached(REPO))
        self.assertEqual(sorted(protected.ALONE - found - {"tool/checks_reach.py"}), [])

    def test_what_is_known_to_judge_the_game_is_found(self):
        found = checks_reach.reached(REPO)
        for name in (
            "tool/heavy.py",  # a prefix of nearly every recipe
            "tool/failed_tests.py",  # named by a workflow and by recipes
            "tool/deployed_sockets.py",  # loaded by its path
            "tool/previous_build_check.sh",
            "tool/promote_live.py",
            "tool/train.py",
            "frontend/tool/run_harness.sh",
            "frontend/tool/web_smoke/smoke.cjs",
            "frontend/tool/vercel_build.sh",
            "tool/repo_files.py",  # only the backend's own tests import it
        ):
            with self.subTest(name):
                self.assertIn(name, found)

    def test_each_name_missing_from_the_list_shows(self):
        """The list is all that keeps such a file out of a group with players' changes."""
        found = checks_reach.reached(REPO)
        with mock.patch.object(checks_reach, "reached", return_value=found):
            for name in protected.ALONE & set(found):
                with (
                    self.subTest(name),
                    mock.patch.object(protected, "ALONE", protected.ALONE - {name}),
                ):
                    self.assertEqual(lets_through(REPO), [name])

    def test_what_may_ride_with_players_changes(self):
        """One answer in both places: the group (train) and the short way live (live_proof)."""
        tests = ".claude/guardrails/tests"
        for name, may in (
            ("tool/phone_frames/moments.py", True),
            ("tool/tap_hold/check.py", True),
            (f"{tests}/test_play_through_tables.py", True),
            (f"{tests}/test_heavy.py", False),  # judges tool/heavy.py
            (f"{tests}/test_release_assets.py", False),
            (f"{tests}/waits.py", False),  # judges use it
            ("tool/phone_frames/names.json", False),  # no script: the reach is blind
            (".claude/settings.json", False),
            (".claude/hooks/git_guard.py", False),
            ("frontend/tool/skin_art.py", False),
            ("frontend/tool/web_smoke/smoke.cjs", False),
            ("backend/tests/conftest.py", True),
            ("backend/tests/onuw/conftest.py", True),
            ("frontend/pubspec.yaml", True),
            ("frontend/pubspec.lock", True),
            ("backend/tests/tiers.py", False),
            ("backend/uv.lock", False),
            ("backend/pyproject.toml", False),
            (".github/workflows/backend-tests.yml", False),
            ("justfile", False),
            ("docs/dev/main-ruleset.json", False),
            ("tool/heavy.py", False),
        ):
            with self.subTest(name):
                self.assertIs(protected.protects(name), not may)
                self.assertEqual(train.why_alone("1", [name, SENT]) == "", may)

    def test_no_judge_of_the_release_leans_on_what_may_ride(self):
        """A test that is alone, importing one that is not, would be weakened by it."""
        tests = REPO / ".claude/guardrails/tests"
        for file in sorted(tests.glob("*.py")):
            if protected.idle(file.relative_to(REPO).as_posix()):
                continue
            for used in re.findall(r"(?m)^\s*(?:from|import) (\w+)", file.read_text()):
                if (tests / f"{used}.py").is_file():
                    with self.subTest(file.name, uses=used):
                        name = f".claude/guardrails/tests/{used}.py"
                        self.assertTrue(protected.protects(name))

    def test_a_hand_over_and_a_report_may_join(self):
        for name in (
            "tool/handover.py",
            "tool/field_report.py",
            ".claude/settings.json",
        ):
            with self.subTest(name):
                self.assertEqual(train.why_alone("1", [name]), "")


class ANewCall(unittest.TestCase):
    """A copy of the scripts, workflows and recipes, in which something new is called."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        for name in checks_reach.tracked(REPO):
            if (
                name.startswith((".github/", "tool/", "frontend/tool/"))
                or checks_reach.JUDGES.match(name)
                or name.endswith(("justfile", "vercel.json"))
                or name == "docs/dev/main-ruleset.json"
            ) and (REPO / name).is_file():
                (self.root / name).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(REPO / name, self.root / name)
        subprocess.run(["git", "init", "-q", str(self.root)], check=True)
        (self.root / "tool/new_judge.py").write_text("print('fine')\n")
        self.assertEqual(lets_through(self.root), [])

    def adds(self, name: str, before: str, after: str) -> None:
        path = self.root / name
        text = path.read_text()
        self.assertIn(before, text, f"{name} changed: this test must find its place")
        path.write_text(text.replace(before, after, 1))
        self.assertEqual(lets_through(self.root), ["tool/new_judge.py"])

    def test_by_a_recipe(self):
        self.adds(
            "justfile",
            "    @just guard-edits",
            "    @just guard-edits\n    @tool/new_judge.py",
        )

    def test_by_a_workflow(self):
        self.adds(
            ".github/workflows/backend-tests.yml",
            "run: just check",
            "run: tool/new_judge.py && just check",
        )

    def test_by_an_import_in_a_script(self):
        self.adds(
            "tool/heavy.py",
            "from heavy_uses import",
            "import new_judge\nfrom heavy_uses import",
        )

    def test_by_a_script_that_starts_it(self):
        self.adds(
            "tool/heavy.py",
            "from heavy_uses import",
            'JUDGE = ["uv", "run", "tool/new_judge.py"]\nfrom heavy_uses import',
        )

    def test_by_a_command_written_as_one_string(self):
        self.adds(
            "tool/heavy.py",
            "from heavy_uses import",
            'JUDGE = "../tool/new_judge.py junit a"\nfrom heavy_uses import',
        )

    def test_by_a_shell_script(self):
        self.adds(
            "tool/previous_build_check.sh",
            "set -euo pipefail",
            'set -euo pipefail\n"$root/tool/new_judge.py"',
        )

    def test_by_the_live_check(self):
        self.adds(
            "tool/deployed_check.py",
            "import by_path",
            'import by_path\nX = lambda: beside("new_judge")',
        )

    def test_by_a_composite_action(self):
        self.adds(
            ".github/actions/install-just/action.yml",
            "  steps:\n",
            "  steps:\n    - run: tool/new_judge.py\n      shell: bash\n",
        )

    def test_by_a_backend_test(self):
        self.adds(
            "backend/tests/test_migration_rules.py",
            "from repo_files import",
            "import new_judge\nfrom repo_files import",
        )

    def test_by_a_widget_test(self):
        self.adds(
            "frontend/test/design_system/skin/raw_values_test.dart",
            "'../tool/change_base.py'",
            "'../tool/new_judge.py'",
        )

    def test_a_comment_calls_nothing(self):
        path = self.root / "tool/previous_build_check.sh"
        path.write_text(path.read_text() + "\n# as tool/new_judge.py does\n")
        self.assertEqual(lets_through(self.root), [])


if __name__ == "__main__":
    unittest.main()
