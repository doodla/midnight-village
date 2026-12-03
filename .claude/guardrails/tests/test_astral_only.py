# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""tool/astral_only.py: Python tooling is Astral's, and nothing names a tool it replaced.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
TOOL = REPO / "tool" / "astral_only.py"


def run(root: Path, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        [str(TOOL), *args, str(root)], capture_output=True, text=True, check=False
    )


class AstralOnly(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        subprocess.run(["git", "init", "-q", str(self.root)], check=True)

    def tearDown(self):
        self.tmp.cleanup()

    def given(self, path: str, text: str) -> subprocess.CompletedProcess:
        file = self.root / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(text)
        return run(self.root)

    def assert_flags(self, path: str, text: str, line: int = 1):
        done = self.given(path, text)
        self.assertEqual(done.returncode, 1, f"{path}: {text!r} passed")
        self.assertIn(f"{path}:{line}: ", done.stdout)
        self.assertIn("Fix: ", done.stdout)
        (self.root / path).unlink()

    def assert_passes(self, path: str, text: str):
        done = self.given(path, text)
        self.assertEqual(done.returncode, 0, done.stdout)
        (self.root / path).unlink()

    def test_every_script_that_runs_by_uv_is_executable(self):
        listed = subprocess.run(
            ["git", "-C", str(REPO), "ls-files", "-s", "*.py"],
            capture_output=True,
            text=True,
            check=True,
        ).stdout.splitlines()
        stuck = []
        for row in listed:
            mode, _, rest = row.partition(" ")
            path = rest.split("\t", 1)[1]
            with (REPO / path).open("rb") as file:
                first = file.readline()
            if first.startswith(b"#!/usr/bin/env -S uv run") and mode != "100755":
                stuck.append(path)
        self.assertEqual(stuck, [], "chmod +x them: their usage runs them directly")

    def test_this_repo_passes(self):
        done = run(REPO, "--all")
        self.assertEqual(done.returncode, 0, done.stdout)

    def test_a_replaced_type_checker_or_linter_is_flagged_anywhere(self):
        self.assert_flags("justfile", "typecheck:\n    uv run pyrefly check\n", 2)
        self.assert_flags(
            "backend/pyproject.toml", '[dependency-groups]\nlint = ["mypy==1.0"]\n', 2
        )
        self.assert_flags("backend/x.py", "x = 1  # pyright: ignore\n")
        self.assert_flags("docs/dev/setup.md", "Run Flake8 before you push.\n")
        self.assert_flags(".github/workflows/ci.yml", "      - run: uvx isort .\n")

    def test_black_is_flagged_as_a_tool_but_not_as_a_colour(self):
        self.assert_flags("justfile", "format:\n    black --check .\n", 2)
        self.assert_flags("backend/pyproject.toml", "[tool.black]\nline-length = 88\n")
        self.assert_flags("backend/pyproject.toml", 'dev = ["black>=24"]\n')
        self.assert_passes("docs/end-board.md", "The hanged wear a black ribbon.\n")
        self.assert_passes("frontend/tool/art.py", 'fill = "black"\nblack(alpha)\n')

    def test_ruff_s_own_isort_settings_pass(self):
        self.assert_passes("ruff.toml", "[lint.isort]\nknown-first-party = []\n")

    def test_a_pip_install_not_run_by_uv_is_flagged(self):
        self.assert_flags(
            "docs/dev/environment.md", "pip install -r requirements.txt\n"
        )
        self.assert_flags("tool/run.sh", "python3 -m pip install httpx\n")
        self.assert_passes("tool/run.sh", "uv pip install --system httpx\n")

    def test_pipx_is_flagged_for_uv_tool(self):
        self.assert_flags("docs/dev/environment.md", "pipx install black\n")
        self.assert_flags("tool/run.sh", "pipx run ruff check .\n")
        self.assert_passes("tool/run.sh", "uv tool install ruff\n")

    def test_a_replaced_tool_s_config_file_is_flagged(self):
        for name in (".flake8", "pyrightconfig.json"):
            done = self.given(name, "{}\n")
            self.assertEqual(done.returncode, 1, name)
            self.assertIn(f"{name}: a replaced tool's config file. Fix: ", done.stdout)
            (self.root / name).unlink()

    def git(self, *args: str):
        subprocess.run(
            [
                "git",
                "-C",
                str(self.root),
                "-c",
                "user.name=t",
                "-c",
                "user.email=t@t",
                *list(args),
            ],
            check=True,
            capture_output=True,
        )

    def test_a_change_is_judged_by_what_it_touches_since_its_base(self):
        (self.root / "old.md").write_text("Run mypy first.\n")
        (self.root / "kept.md").write_text("Fine.\n")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "base")
        self.git("branch", "base")
        (self.root / "new.md").write_text("Fine too.\n")
        done = run(self.root, "--base", "base")
        self.assertEqual(done.returncode, 0, done.stdout)
        self.assertEqual(run(self.root, "--all").returncode, 1)
        (self.root / "kept.md").write_text("Fine.\nThen pyright.\n")
        done = run(self.root, "--base", "base")
        self.assertEqual(done.returncode, 1, done.stdout)
        self.assertIn("kept.md:2: ", done.stdout)
        self.assertNotIn("old.md", done.stdout)
        (self.root / "kept.md").write_text("Fine.\n")
        (self.root / "pyrightconfig.json").write_text("{}\n")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "change")
        done = run(self.root, "--base", "base")
        self.assertIn("pyrightconfig.json: a replaced tool's config file", done.stdout)

    def test_words_like_copyright_are_not_names(self):
        self.assert_passes("LICENSE", "Copyright 2026. AUTHORS OR COPYRIGHT HOLDERS\n")


if __name__ == "__main__":
    unittest.main()
