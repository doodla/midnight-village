"""GitHub's required checks, read from the workflow files and the ruleset
(tool/github_checks.py), so nothing here pins the list: a new job is read, a renamed one
fails the ruleset test in test_workflows.py.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool"))
import by_path  # noqa: E402
import github_checks as gh  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parent))
from release_repo import FILES, with_draft_names  # noqa: E402


def load_handover():
    return by_path.load(ROOT / "tool" / "handover.py")


class ReadFromTheWorkflows(unittest.TestCase):
    def setUp(self):
        self.checks = {c.name: c for c in gh.required_checks(ROOT)}

    def test_every_required_check_is_found_with_something_to_run(self):
        self.assertEqual(sorted(self.checks), sorted(gh.required_names(ROOT)))
        for name, check in self.checks.items():
            self.assertTrue(check.recipes, f"{name} runs no recipe")

    def test_a_matrix_is_one_check_per_value_and_a_gate_holds_its_parts(self):
        self.assertEqual(
            self.checks["Screens strict at 360"].recipes,
            [("screens", ("360", "strict"))],
        )
        self.assertEqual(
            self.checks["Screens strict at 390"].recipes,
            [("screens", ("390", "strict"))],
        )
        parts = {
            args
            for name, args in self.checks["Widget Tests"].recipes
            if name == "test-widgets"
        }
        self.assertEqual(parts, {(str(part), "5") for part in range(1, 6)})

    def test_setup_and_after_failure_steps_are_not_checks(self):
        everything = {name for c in self.checks.values() for name, _ in c.recipes}
        self.assertNotIn("install", everything)
        self.assertNotIn("web-smoke-setup", everything)
        self.assertNotIn(
            "flutter-golden-report", everything
        )  # only after the golden tests failed

    def test_every_recipe_named_exists(self):
        if not shutil.which("just"):
            self.skipTest("just is not installed")
        known = set()
        for justfile in ("justfile", "backend/justfile", "frontend/justfile"):
            known |= set(
                subprocess.run(
                    ["just", "--justfile", str(ROOT / justfile), "--summary"],
                    capture_output=True,
                    text=True,
                    check=True,
                ).stdout.split()
            )
        known.add(
            "flutter-test"
        )  # the frontend's `test`, named apart from the backend's
        for check in self.checks.values():
            for name, _ in check.recipes:
                self.assertIn(name, known, check.name)

    def test_the_draft_names_change_no_check(self):
        """The same checks with the same recipes, from these files and from the same ones
        with the draft expression on the names."""
        plain = {c.name: c.recipes for c in self.checks.values()}
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for path in (*FILES, gh.RULESET):
                (root / path).parent.mkdir(parents=True, exist_ok=True)
                text = with_draft_names(path, (ROOT / path).read_text())
                (root / path).write_text(text)
            self.assertIn(gh.NOT_ON_A_DRAFT, (root / FILES[1]).read_text())
            named = {c.name: c.recipes for c in gh.required_checks(root)}
        self.assertEqual(named, plain)

    def test_a_workflow_with_a_new_job_is_read(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / ".github" / "workflows").mkdir(parents=True)
            (root / "docs" / "dev").mkdir(parents=True)
            (root / "docs" / "dev" / "main-ruleset.json").write_text(
                '{"rules": [{"type": "required_status_checks", "parameters": {"required_status_checks":'
                ' [{"context": "Fresh Check"}]}}]}'
            )
            (root / ".github" / "workflows" / "x.yml").write_text(
                "name: X\njobs:\n  fresh:\n    name: Fresh Check\n    runs-on: ubuntu-latest\n"
                "    steps:\n      - name: Install just\n        uses: extractions/setup-just@v2\n"
                "      - name: Do it\n        run: just brand-new-recipe 7\n"
                "      - name: Pictures\n        if: failure()\n        run: just only-after-failure\n"
            )
            [check] = gh.required_checks(root)
            self.assertEqual(check.recipes, [("brand-new-recipe", ("7",))])


class TheBreaksAreGitHubs(unittest.TestCase):
    """Only GitHub's weekly run and a run by hand prove the recorded breaks: they are too
    slow for a loop at a builder's machine."""

    CHANGED = [
        "frontend/lib/app.dart",
        "backend/apps/core/views.py",
        "tool/breaks_server.py",
        "tool/prove_guards.py",
        ".claude/guardrails/tests/test_prove_guards.py",
    ]

    @classmethod
    def setUpClass(cls):
        cls.handover = load_handover()
        cls.piece = cls.handover.tool("piece_check")
        cls.steps = cls.handover.every_step(
            cls.CHANGED, cls.piece, [], "b" * 40, "a" * 40
        )

    def runs_breaks(self, command):
        return any(
            word == "prove-guards" or Path(word).name == "prove_guards.py"
            for word in command
        )

    def test_neither_the_handover_nor_piece_check_runs_a_break(self):
        plan = self.piece.plan(self.CHANGED)
        for what, _, command in [*self.steps, *plan]:
            self.assertFalse(self.runs_breaks(command), what)


if __name__ == "__main__":
    unittest.main()
