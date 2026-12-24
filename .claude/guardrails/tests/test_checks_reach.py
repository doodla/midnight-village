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


def joined(found: dict[str, str]) -> list[str]:
    """What a group would let in of the files `found`."""
    return [f for f in found if not train.why_alone("1", [f])]


def lets_through(root: Path) -> list[str]:
    """What the checks run in `root` and a group would let in."""
    return joined(checks_reach.reached(root))


class TheRealTree(unittest.TestCase):
    found: dict[str, str]

    @classmethod
    def setUpClass(cls):
        cls.found = checks_reach.reached(REPO)

    def test_everything_the_checks_run_goes_alone(self):
        self.assertEqual(
            joined(self.found),
            [],
            "the required checks or the release now run these: add them to ALONE in"
            " tool/train.py",
        )

    def test_the_list_holds_nothing_that_is_gone_or_no_longer_run(self):
        found = set(self.found)
        self.assertEqual(sorted(train.ALONE - found - {"tool/checks_reach.py"}), [])

    def test_what_is_known_to_judge_the_game_is_found(self):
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
                self.assertIn(name, self.found)

    def test_a_hand_over_and_a_report_may_join(self):
        for name in (
            "tool/handover.py",
            "tool/field_report.py",
            ".claude/settings.json",
        ):
            with self.subTest(name):
                self.assertEqual(train.why_alone("1", [name]), "")


class ANewCall(unittest.TestCase):
    """A copy of the scripts, workflows and recipes, in which something new is called.

    One copy for all of these tests (making and scanning it is the slow part): each undoes
    its edit, and none starts on a copy that is not as it was made."""

    root: Path
    made: dict[str, bytes]

    @classmethod
    def setUpClass(cls):
        tmp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(tmp.cleanup)
        cls.root = Path(tmp.name)
        for name in checks_reach.tracked(REPO):
            if (
                name.startswith((".github/", "tool/", "frontend/tool/"))
                or checks_reach.JUDGES.match(name)
                or name.endswith(("justfile", "vercel.json"))
                or name == "docs/dev/main-ruleset.json"
            ) and (REPO / name).is_file():
                (cls.root / name).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(REPO / name, cls.root / name)
        subprocess.run(["git", "init", "-q", str(cls.root)], check=True)
        (cls.root / "tool/new_judge.py").write_text("print('fine')\n")
        found = lets_through(cls.root)
        assert found == [], f"the copy as made already lets in {found}"
        cls.made = cls.files()

    @classmethod
    def files(cls) -> dict[str, bytes]:
        return {
            str(path.relative_to(cls.root)): path.read_bytes()
            for path in cls.root.rglob("*")
            if path.is_file() and ".git" not in path.relative_to(cls.root).parts
        }

    def setUp(self):
        now = self.files()
        left = [f for f in {**self.made, **now} if self.made.get(f) != now.get(f)]
        self.assertEqual(left, [], "an earlier test did not undo its edit of these")

    def edit(self, path: Path, text: str) -> None:
        self.addCleanup(path.write_bytes, path.read_bytes())
        path.write_text(text)

    def adds(self, name: str, before: str, after: str) -> None:
        path = self.root / name
        text = path.read_text()
        self.assertIn(before, text, f"{name} changed: this test must find its place")
        self.edit(path, text.replace(before, after, 1))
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
        self.edit(path, path.read_text() + "\n# as tool/new_judge.py does\n")
        self.assertEqual(lets_through(self.root), [])


if __name__ == "__main__":
    unittest.main()
