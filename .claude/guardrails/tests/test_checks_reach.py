"""What the required checks and the release run (tool/checks_reach.py) is never joined with
other changes: `ALONE` in tool/train.py holds it all, and a new call shows at once.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
import checks_reach  # noqa: E402
import train  # noqa: E402


def lets_through(root: Path) -> list[str]:
    """What the checks run in `root` and a group would let in."""
    return [f for f in checks_reach.reached(root) if not train.why_alone("1", [f])]


class TheRealTree(unittest.TestCase):
    def test_everything_the_checks_run_goes_alone(self):
        self.assertEqual(
            lets_through(REPO),
            [],
            "the required checks or the release now run these: add them to ALONE in"
            " tool/train.py",
        )

    def test_the_list_holds_nothing_that_is_gone_or_no_longer_run(self):
        found = set(checks_reach.reached(REPO))
        self.assertEqual(sorted(train.ALONE - found - {"tool/checks_reach.py"}), [])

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
