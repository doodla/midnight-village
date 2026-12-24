"""A builder (a definition that sets `autoCompactWindow`) is kept cheap: its compaction is told
what to keep and given the branch and the diff, and its whole-file read of a long file
gets the first 150 lines and a note saying how to read the rest (.claude/hooks/builder_context.py).

Run with: uv run --no-project python .claude/guardrails/tests/test_builder_context.py
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parents[3]
HOOK = REPO / ".claude" / "hooks" / "builder_context.py"
sys.path.insert(0, str(REPO / ".claude" / "guardrails"))
sys.path.insert(0, str(REPO / ".claude" / "hooks"))
from agent_defs import frontmatter  # noqa: E402

import builder_context  # noqa: E402


def git(cwd, *args):
    subprocess.run(["git", "-C", str(cwd), *args], check=True, capture_output=True)


class Builder(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.project = Path(self.tmp.name) / "project"
        agents = self.project / ".claude" / "agents"
        agents.mkdir(parents=True)
        (agents / "builder.md").write_text(
            "---\nname: builder\nmodel: opus\nautoCompactWindow: 200000\n---\nBuild.\n"
        )
        (agents / "reviewer.md").write_text(
            "---\nname: reviewer\nmodel: opus\n---\nRead.\n"
        )

    def run_hook(self, mode, hook):
        done = subprocess.run(
            [sys.executable, str(HOOK), mode],
            input=json.dumps({"cwd": str(self.project), **hook}),
            capture_output=True,
            text=True,
            env={**os.environ, "CLAUDE_PROJECT_DIR": str(self.project)},
            timeout=30,
        )
        self.assertEqual(done.returncode, 0, done.stderr)
        return done.stdout


class Compaction(Builder):
    def setUp(self):
        super().setUp()
        git(self.project, "init", "-q", "-b", "main")
        git(
            self.project,
            "-c",
            "user.name=t",
            "-c",
            "user.email=t@t",
            "commit",
            "-q",
            "--allow-empty",
            "-m",
            "base",
        )
        git(self.project, "update-ref", "refs/remotes/origin/main", "HEAD")
        git(self.project, "checkout", "-q", "-b", "my-piece")
        (self.project / "tool.py").write_text("x = 1\n" * 7)
        git(self.project, "add", "tool.py")

    def compact(self, **hook):
        return self.run_hook(
            "compact", {"hook_event_name": "PreCompact", "trigger": "auto", **hook}
        )

    def test_a_builders_summary_keeps_the_piece_and_drops_contents(self):
        out = self.compact(agent_id="a1", agent_type="builder")
        for kept in (
            "done-when",
            "branch",
            "files edited",
            "failures still open",
            "hand-over file",
            "next step",
        ):
            self.assertIn(kept, out)
        self.assertIn("Drop", out)
        self.assertIn("file contents", out)
        self.assertIn("command output", out)

    def test_the_hook_adds_the_branch_and_the_diff_itself(self):
        out = self.compact(agent_id="a1", agent_type="builder")
        self.assertIn("my-piece", out)
        self.assertIn("tool.py", out)
        self.assertIn("1 file changed", out)

    def test_new_files_not_committed_yet_are_listed_and_capped(self):
        for i in range(60):
            (self.project / f"new_{i}.py").write_text("x\n")
        out = self.compact(agent_id="a1", agent_type="builder")
        self.assertIn("new files, not committed yet", out)
        self.assertIn("new_0.py", out)
        self.assertIn("more", out)
        self.assertLess(len(out), 6000)

    def test_a_missing_origin_main_is_said_not_called_no_change(self):
        git(self.project, "update-ref", "-d", "refs/remotes/origin/main")
        out = self.compact(agent_id="a1", agent_type="builder")
        self.assertIn("not found", out)
        self.assertNotIn("no change from", out)

    def test_a_git_that_does_not_answer_costs_only_its_own_lines(self):
        """Once the whole summary was lost with it."""
        slow = self.project.parent / "bin"
        slow.mkdir()
        real = shutil.which("git")
        for silent, kept in (
            ("diff", "my-piece"),
            ("branch", "worktree: "),
            ("rev-parse", f"worktree: {self.project}"),
        ):
            (slow / "git").write_text(
                f'#!/bin/sh\n[ "$3" = {silent} ] && exec sleep 60\nexec {real} "$@"\n'
            )
            (slow / "git").chmod(0o755)
            hook = {"cwd": str(self.project)}
            with (
                self.subTest(silent=silent),
                mock.patch.dict(os.environ, PATH=f"{slow}:{os.environ['PATH']}"),
                mock.patch.object(builder_context, "BEGAN", time.monotonic()),
                mock.patch.object(builder_context, "PATIENCE", 2),
            ):
                said = builder_context.compact(hook)
                self.assertIn(kept, said)
                self.assertIn("done-when", said)
                # the folder is known without git
                unknown = builder_context.UNKNOWN in said
                self.assertEqual(unknown, silent != "rev-parse")
                self.assertNotIn("no change from", said)

    def test_the_lead_and_other_agents_compact_as_before(self):
        self.assertEqual(self.compact(), "")
        self.assertEqual(self.compact(agent_id="a2", agent_type="reviewer"), "")
        self.assertEqual(self.compact(agent_id="a3", agent_type="Explore"), "")


class Reading(Builder):
    def write(self, rel, lines):
        path = self.project / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("".join(f"line {i}\n" for i in range(1, lines + 1)))
        return path

    def read(self, path, agent_type="builder", **extra):
        out = self.run_hook("read", {
            "hook_event_name": "PreToolUse", "tool_name": "Read", "agent_id": "a1",
            "agent_type": agent_type, "tool_input": {"file_path": str(path), **extra},
        })  # fmt: skip
        return json.loads(out) if out.strip() else None

    def test_a_long_whole_read_gets_150_lines_and_how_to_read_more(self):
        path = self.write("tool/long.py", 400)
        out = self.read(path)["hookSpecificOutput"]
        self.assertEqual(out["hookEventName"], "PreToolUse")
        self.assertEqual(out["updatedInput"], {"file_path": str(path), "limit": 150})
        self.assertIn(
            "this file has 400 lines; you got 1 to 150", out["additionalContext"]
        )
        self.assertIn("offset and limit", out["additionalContext"])
        self.assertNotIn(
            "permissionDecision", out, "it never allows past auto mode's checks"
        )

    def test_a_read_with_a_range_or_a_short_file_is_left_alone(self):
        path = self.write("tool/long.py", 400)
        self.assertIsNone(self.read(path, offset=200))
        self.assertIsNone(self.read(path, limit=400))
        self.assertIsNone(self.read(path, pages="1-3"))
        self.assertIsNone(self.read(self.write("tool/short.py", 150)))

    def test_other_agents_and_the_lead_read_whole(self):
        path = self.write("tool/long.py", 400)
        self.assertIsNone(self.read(path, agent_type="reviewer"))
        self.assertIsNone(self.read(path, agent_type=None))

    def test_instructions_specs_definitions_hand_overs_and_images_stay_whole(self):
        for rel in (
            "CLAUDE.md",
            "backend/CLAUDE.md",
            "docs/specs/onuw/index.md",
            ".claude/agents/builder-notes.md",
            ".claude/skills/no-comments/SKILL.md",
            "scratch/handover/cheaper-helpers.md",
            "scratch/review/piece.md",
            "scratch/piece-review.md",
            "art/board.png",
            "art/board.svg",
        ):
            self.assertIsNone(self.read(self.write(rel, 400)), rel)

    def test_a_file_that_says_it_is_a_hand_over_stays_whole(self):
        path = self.write("scratch/notes.md", 400)
        path.write_text("**NOT READY**: STILL RUNNING\n" + path.read_text())
        self.assertIsNone(self.read(path))

    def test_a_missing_or_binary_file_is_left_to_the_tool(self):
        self.assertIsNone(self.read(self.project / "gone.py"))
        blob = self.project / "data.bin"
        blob.write_bytes(b"\0\n" * 400)
        self.assertIsNone(self.read(blob))


class TheRealSetup(unittest.TestCase):
    def test_both_builders_compact_at_200000_and_only_they_are_builders(self):
        found = {}
        for path in sorted((REPO / ".claude" / "agents").glob("*.md")):
            fields = frontmatter(path.read_text())
            if fields.get("autoCompactWindow"):
                found[fields["name"]] = fields["autoCompactWindow"]
        self.assertEqual(
            found, {"backend-developer": "200000", "frontend-developer": "200000"}
        )

    def test_settings_route_precompact_and_read_to_the_hook(self):
        hooks = json.loads((REPO / ".claude" / "settings.json").read_text())["hooks"]
        compact = [h["command"] for e in hooks["PreCompact"] for h in e["hooks"]]
        self.assertTrue(
            any("builder_context.py" in c and c.endswith(" compact") for c in compact)
        )
        read = [
            h["command"]
            for e in hooks["PreToolUse"]
            if e.get("matcher") == "Read"
            for h in e["hooks"]
        ]
        self.assertTrue(
            any("builder_context.py" in c and c.endswith(" read") for c in read)
        )
        for c in compact + read:
            self.assertIn("$CLAUDE_PROJECT_DIR", c)


if __name__ == "__main__":
    unittest.main()
