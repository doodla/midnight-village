# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""Lead mode (.claude/hooks/lead_state.py, tool/lead_mode.py): the lead's notes come back.

Off unless the lead's own session switched it on; never for a subagent or another session;
cut at its limits and saying so; a missing file made from its template; one reminder line
when state.md is stale and work happened since; never blocks the session.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import json
import os
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
HOOK = ROOT / ".claude" / "hooks" / "lead_state.py"
SWITCH = ROOT / "tool" / "lead_mode.py"
TEMPLATES = ROOT / ".claude" / "lead-templates"
sys.path.insert(0, str(HOOK.parent))

import lead_state  # noqa: E402

LEAD = "lead-session-0001"
DESIGN = "design-session-0002"
HOUR = 3600


class Checkout:
    """A checkout of its own: CLAUDE_PROJECT_DIR points the hook at it."""

    def __init__(self, test: unittest.TestCase):
        tmp = tempfile.TemporaryDirectory()
        test.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.lead = self.root / ".claude" / "lead"
        self.transcript = self.root / "transcript.jsonl"

    def switch_on(self, session: str = LEAD) -> None:
        self.lead.mkdir(parents=True, exist_ok=True)
        (self.lead / "on").write_text(session + "\n")

    def write(self, name: str, text: str, age: float = 0) -> Path:
        self.lead.mkdir(parents=True, exist_ok=True)
        path = self.lead / name
        path.write_text(text)
        when = time.time() - age
        os.utime(path, (when, when))
        return path

    def touch_transcript(self, age: float = 0) -> None:
        self.transcript.write_text("{}\n")
        when = time.time() - age
        os.utime(self.transcript, (when, when))

    def run(self, what: str, hook: dict | str) -> subprocess.CompletedProcess:
        text = hook if isinstance(hook, str) else json.dumps(hook)
        env = {**os.environ, "CLAUDE_PROJECT_DIR": str(self.root)}
        return subprocess.run(
            [sys.executable, str(HOOK), what],
            input=text,
            capture_output=True,
            text=True,
            env=env,
        )

    def context(self, what: str, hook: dict) -> str:
        done = self.run(what, hook)
        if done.returncode != 0:
            raise AssertionError(done.stderr)
        if not done.stdout.strip():
            return ""
        return json.loads(done.stdout)["hookSpecificOutput"]["additionalContext"]

    def start(self, source: str, **extra) -> str:
        hook = {
            "hook_event_name": "SessionStart",
            "source": source,
            "session_id": LEAD,
            **extra,
        }
        return self.context("standing", hook) + self.context("state", hook)

    def prompt(self, **extra) -> str:
        hook = {
            "hook_event_name": "UserPromptSubmit",
            "session_id": LEAD,
            "transcript_path": str(self.transcript),
            **extra,
        }
        return self.context("remind", hook)


class PutBackForTheLead(unittest.TestCase):
    def setUp(self):
        self.co = Checkout(self)
        self.co.switch_on()
        self.co.write("standing.md", "Never truncate a name. (owner, 20 Nov)")
        self.co.write("state.md", "PR 231 waits on review.", age=3 * HOUR)

    def test_after_a_compaction_a_resume_or_a_start_the_lead_gets_header_standing_then_state(
        self,
    ):
        for source in ("compact", "resume", "startup"):
            text = self.co.start(source)
            self.assertIn("outranks the summary", text, source)
            self.assertIn("meta/lead-standing, meta/lead-state", text, source)
            header = text.index("Lead mode:")
            standing = text.index("Never truncate a name.")
            state = text.index("PR 231 waits on review.")
            self.assertLess(header, standing, source)
            self.assertLess(standing, state, source)
            self.assertIn("last updated 3 h ago", text, source)

    def test_each_part_says_whether_it_is_the_first_or_the_second(self):
        hook = {"source": "compact", "session_id": LEAD}
        self.assertIn("Part 1 of 2", self.co.context("standing", hook))
        self.assertIn("part 2 of 2", self.co.context("state", hook))


class NobodyElse(unittest.TestCase):
    def setUp(self):
        self.co = Checkout(self)

    def test_nothing_acts_while_lead_mode_is_off_not_even_a_folder_is_made(self):
        self.assertEqual(self.co.start("compact"), "")
        self.co.write("state.md", "old", age=2 * HOUR)
        self.co.touch_transcript()
        self.assertEqual(self.co.prompt(), "")
        self.assertFalse((self.co.lead / "standing.md").exists())

    def test_a_subagent_of_the_lead_gets_nothing(self):
        self.co.switch_on()
        self.co.write("state.md", "old", age=2 * HOUR)
        self.co.touch_transcript()
        self.assertEqual(
            self.co.start("compact", agent_id="agent-7", agent_type="worker"), ""
        )
        self.assertEqual(self.co.prompt(agent_id="agent-7"), "")

    def test_another_session_on_the_same_checkout_is_not_touched_by_the_lead_marker(
        self,
    ):
        self.co.switch_on(LEAD)
        self.co.write("state.md", "old", age=2 * HOUR)
        self.co.touch_transcript()
        self.assertEqual(self.co.start("compact", session_id=DESIGN), "")
        self.assertEqual(self.co.prompt(session_id=DESIGN), "")
        self.assertNotEqual(self.co.start("compact"), "")


class Limits(unittest.TestCase):
    def setUp(self):
        self.co = Checkout(self)
        self.co.switch_on()

    def test_a_file_over_its_limit_is_cut_there_and_says_it_must_be_cut(self):
        limit = lead_state.LIMITS["standing"]
        self.co.write("standing.md", "a" * limit + "TAIL" + "b" * 500)
        self.co.write("state.md", "fine")
        text = self.co.context("standing", {"source": "compact", "session_id": LEAD})
        self.assertIn("a" * limit, text)
        self.assertNotIn("TAIL", text)
        self.assertIn(f"over its limit of {limit:,}", text)
        self.assertIn("Cut it", text)

    def test_both_limits_hold_and_each_part_fits_under_what_claude_code_keeps(self):
        self.assertEqual(lead_state.LIMITS, {"standing": 6_000, "state": 8_000})
        for name in lead_state.LIMITS:
            self.co.write(f"{name}.md", "x" * 50_000)
        for name in lead_state.LIMITS:
            text = self.co.context(name, {"source": "compact", "session_id": LEAD})
            self.assertIn("over its limit", text)
            self.assertLessEqual(len(text), lead_state.HOOK_CAP, name)

    def test_a_missing_file_is_made_from_its_template(self):
        text = self.co.start("compact")
        for name in ("standing", "state"):
            made = (self.co.lead / f"{name}.md").read_text()
            self.assertEqual(made, (TEMPLATES / f"{name}.md").read_text())
        self.assertIn("still its empty template: fill it in", text)
        self.assertIn("## In flight", text)


class TheReminder(unittest.TestCase):
    def setUp(self):
        self.co = Checkout(self)
        self.co.switch_on()

    def test_stale_state_and_work_since_gives_one_line(self):
        self.co.write("state.md", "in flight", age=45 * 60)
        self.co.touch_transcript()
        line = self.co.prompt()
        self.assertEqual(
            line,
            "state.md is 45 min old: update it (in flight, owed, next) before you go on.",
        )

    def test_fresh_state_says_nothing(self):
        self.co.write("state.md", "in flight", age=10 * 60)
        self.co.touch_transcript()
        self.assertEqual(self.co.prompt(), "")

    def test_stale_state_with_no_work_since_says_nothing(self):
        self.co.write("state.md", "in flight", age=3 * HOUR)
        self.co.touch_transcript(age=3 * HOUR - 30)
        self.assertEqual(self.co.prompt(), "")

    def test_it_says_it_at_most_once_in_thirty_minutes(self):
        self.co.write("state.md", "in flight", age=2 * HOUR)
        self.co.touch_transcript()
        self.assertNotEqual(self.co.prompt(), "")
        self.assertEqual(self.co.prompt(), "")
        self.co.write(lead_state.REMINDED, "", age=31 * 60)
        self.assertNotEqual(self.co.prompt(), "")


class NeverInTheWay(unittest.TestCase):
    def test_a_broken_input_or_a_broken_folder_lets_the_session_go_on(self):
        co = Checkout(self)
        done = co.run("standing", "not json")
        self.assertEqual(done.returncode, 0)
        self.assertIn("the session goes on", done.stderr)
        (co.lead / "on").mkdir(parents=True)
        for what in ("standing", "state", "remind"):
            done = co.run(what, {"session_id": LEAD, "transcript_path": "/nowhere"})
            self.assertEqual((done.returncode, done.stdout), (0, ""), what)

    def test_registered_for_compact_resume_startup_and_every_prompt(self):
        settings = json.loads((ROOT / ".claude" / "settings.json").read_text())["hooks"]
        start = [
            (entry.get("matcher", ""), hook["command"])
            for entry in settings["SessionStart"]
            for hook in entry["hooks"]
            if "lead_state.py" in hook["command"]
        ]
        self.assertEqual({c.split()[-1] for _, c in start}, {"standing", "state"})
        for matcher, command in start:
            self.assertEqual(set(matcher.split("|")), {"startup", "resume", "compact"})
            self.assertIn("$CLAUDE_PROJECT_DIR", command)
        prompt = [
            h["command"] for e in settings["UserPromptSubmit"] for h in e["hooks"]
        ]
        self.assertTrue(
            any("lead_state.py" in c and c.endswith(" remind") for c in prompt), prompt
        )

    def test_the_notes_never_reach_git(self):
        for name in ("standing.md", "state.md", "on"):
            done = subprocess.run(
                ["git", "check-ignore", "-q", f".claude/lead/{name}"], cwd=ROOT
            )
            self.assertEqual(done.returncode, 0, name)


class TheSwitch(unittest.TestCase):
    def setUp(self):
        self.co = Checkout(self)

    def switch(
        self, what: str, session: str | None = LEAD
    ) -> subprocess.CompletedProcess:
        env = {**os.environ, "CLAUDE_PROJECT_DIR": str(self.co.root)}
        env.pop("CLAUDE_CODE_SESSION_ID", None)
        if session:
            env["CLAUDE_CODE_SESSION_ID"] = session
        return subprocess.run(
            [sys.executable, str(SWITCH), what], capture_output=True, text=True, env=env
        )

    def test_on_makes_the_files_marks_this_session_and_prints_what_comes_back(self):
        done = self.switch("on")
        self.assertEqual(done.returncode, 0, done.stdout)
        self.assertEqual((self.co.lead / "on").read_text().strip(), LEAD)
        self.assertIn("Part 1 of 2", done.stdout)
        self.assertIn("## In flight", done.stdout)
        self.assertNotEqual(self.co.start("compact"), "")
        self.assertIn("on for this session", self.switch("status").stdout)
        self.assertIn("on for another session", self.switch("status", DESIGN).stdout)

    def test_on_prints_the_install_line_of_the_compaction_mod_the_marketplace_lists(
        self,
    ):
        mod = json.loads(
            (ROOT / "mods/lead-compact/.claude-plugin/plugin.json").read_text()
        )["name"]
        listed = json.loads((ROOT / ".claude-plugin/marketplace.json").read_text())
        self.assertIn(mod, [p["name"] for p in listed["plugins"]])
        install = f"/plugin install {mod} --marketplace doodla/midnight-village"
        self.assertIn(install, self.switch("on").stdout)

    def test_off_stops_every_hook(self):
        self.switch("on")
        self.switch("off")
        self.assertFalse((self.co.lead / "on").exists())
        self.assertEqual(self.co.start("compact"), "")
        self.assertIn("off", self.switch("status").stdout)

    def test_on_outside_a_claude_code_session_refuses_and_says_why(self):
        done = self.switch("on", session=None)
        self.assertEqual(done.returncode, 1)
        self.assertIn("CLAUDE_CODE_SESSION_ID", done.stdout)
        self.assertFalse((self.co.lead / "on").exists())


if __name__ == "__main__":
    unittest.main()
