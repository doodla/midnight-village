"""Lead mode (.claude/hooks/lead_state.py, tool/lead_mode.py): the lead's notes come back.

Off unless the lead's own session switched it on; never for a subagent or another session;
the owner's memory shown from its local cache (memory.md, up to its "## Full record"), standing.md
without one, and a refresh note when the cache is missing or a day old; every prompt the owner
types kept in an inbox with a reminder while earlier ones are unsorted; cut at its limits and saying so; a missing file made from its template; one reminder line
when state.md is stale and work happened since, and one when it has changed since its last copy to the owner's private page (stamp `state.copied`); never blocks the session.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import json
import os
import resource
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
MARK = "[envelope removed]"


class Checkout:
    """A checkout of its own: CLAUDE_PROJECT_DIR points the hook at it."""

    def __init__(self, test: unittest.TestCase):
        tmp = tempfile.TemporaryDirectory()
        test.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.lead = self.root / ".claude" / "lead"
        self.transcript = self.root / "transcript.jsonl"
        self.hook = HOOK

    def switch_on(self, session: str = LEAD) -> None:
        self.lead.mkdir(parents=True, exist_ok=True)
        (self.lead / "on").write_text(session + "\n")

    def sources(self, name: str) -> None:
        self.write("memory.json", json.dumps({"slug": name}))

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
            [sys.executable, str(self.hook), what],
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
            self.assertIn("private artifact", text, source)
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


class TheMemoryCache(unittest.TestCase):
    def setUp(self):
        self.co = Checkout(self)
        self.co.switch_on()
        self.co.write("standing.md", "OLD-STANDING")
        self.co.write("state.md", "in flight")

    def standing(self) -> str:
        return self.co.context("standing", {"source": "startup", "session_id": LEAD})

    def test_a_fresh_cache_is_shown_up_to_its_full_record_in_place_of_standing(self):
        self.co.write("memory.md", "TOP LINE\n\n## Full record\nDEEP LINE")
        self.co.sources("slug-abc")
        text = self.standing()
        self.assertIn("TOP LINE", text)
        self.assertNotIn("DEEP LINE", text)
        self.assertNotIn("OLD-STANDING", text)
        self.assertNotIn("The cache memory.md", text)

    def test_a_cache_over_a_day_old_is_shown_with_a_note_to_refresh_it(self):
        self.co.write("memory.md", "TOP LINE", age=25 * HOUR)
        self.co.sources("slug-abc")
        text = self.standing()
        self.assertIn("TOP LINE", text)
        self.assertIn("over a day old", text)
        self.assertIn("slug-abc", text)

    def test_without_a_cache_standing_is_shown_and_the_lead_is_told_to_make_one(self):
        self.co.sources("slug-abc")
        text = self.standing()
        self.assertIn("OLD-STANDING", text)
        self.assertIn("is missing", text)
        self.assertIn("slug-abc", text)

    def test_without_a_cache_or_a_reference_it_is_standing_alone_and_silent(self):
        text = self.standing()
        self.assertIn("OLD-STANDING", text)
        self.assertNotIn("The cache memory.md", text)

    def test_an_empty_or_blank_cache_falls_back_to_standing(self):
        for blank in ("", "  \n\n"):
            self.co.write("memory.md", blank)
            self.assertIn("OLD-STANDING", self.standing())

    def test_a_cache_or_standing_that_is_not_utf8_still_prints_the_header(self):
        (self.co.lead / "memory.md").write_bytes(b"caf\xe9 top\n")
        text = self.standing()
        self.assertIn("Lead mode:", text)
        self.assertIn("top", text)
        (self.co.lead / "memory.md").unlink()
        (self.co.lead / "standing.md").write_bytes(b"caf\xe9 old\n")
        self.assertIn("Lead mode:", self.standing())

    def test_an_oversize_cache_says_to_trim_the_artifact_and_counts_the_top_part(self):
        limit = lead_state.LIMITS["standing"]
        top = "x" * (limit + 10)
        self.co.write("memory.md", top + "\n## Full record\n" + "y" * 100)
        text = self.standing()
        self.assertIn("The top part of memory.md is", text)
        self.assertIn(f"{len(top):,} characters", text)
        self.assertIn("Trim it in the memory artifact, then refresh the cache.", text)

    def test_a_malformed_reference_gives_no_refresh_line(self):
        for bad in (
            "not json",
            "[]",
            "{}",
            '{"slug": ""}',
            '{"slug": "  "}',
            '{"slug": 5}',
        ):
            self.co.write("memory.json", bad)
            self.assertNotIn("The cache memory.md", self.standing(), bad)

    def test_no_tracked_file_names_a_local_memory_artifact_slug(self):
        for name in ("memory.md", "memory.json", "inbox.jsonl", "inbox.sorted"):
            done = subprocess.run(
                ["git", "check-ignore", "-q", f".claude/lead/{name}"], cwd=ROOT
            )
            self.assertEqual(done.returncode, 0, name)
        ref = ROOT / ".claude" / "lead" / "memory.json"
        if not ref.exists():
            self.skipTest("no local memory.json here")
        slug = lead_state.memory_slug(ref.parent)
        if not slug:
            self.skipTest("no slug in the local memory.json")
        found = subprocess.run(
            ["git", "grep", "-lF", "--", slug], cwd=ROOT, capture_output=True, text=True
        )
        self.assertEqual(found.stdout.strip(), "")


class NobodyElse(unittest.TestCase):
    def setUp(self):
        self.co = Checkout(self)

    def test_nothing_acts_while_lead_mode_is_off_not_even_a_folder_is_made(self):
        self.assertEqual(self.co.start("compact"), "")
        self.co.write("state.md", "old", age=2 * HOUR)
        self.co.touch_transcript()
        self.assertEqual(self.co.prompt(prompt="hello"), "")
        self.assertFalse((self.co.lead / lead_state.INBOX).exists())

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
        self.co.write(lead_state.COPIED, "")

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


class TheCopyToThePrivatePage(unittest.TestCase):
    def setUp(self):
        self.co = Checkout(self)
        self.co.switch_on()

    def test_a_changed_state_is_named_once_then_not_again_within_thirty_minutes(self):
        self.co.write("state.md", "in flight", age=5 * 60)
        first = self.co.prompt()
        self.assertIn("state.md has changed since you last copied it", first)
        self.assertIn("touch .claude/lead/state.copied", first)
        self.assertEqual(len(first.splitlines()), 1)
        self.assertEqual(self.co.prompt(), "")
        self.co.write(lead_state.COPY_REMINDED, "", age=31 * 60)
        self.assertIn("state.copied", self.co.prompt())

    def test_touching_the_stamp_silences_it_until_state_changes_again(self):
        self.co.write("state.md", "in flight", age=10 * 60)
        self.co.write(lead_state.COPIED, "", age=5 * 60)
        self.assertEqual(self.co.prompt(), "")
        self.co.write("state.md", "in flight, and more", age=60)
        self.co.write(lead_state.COPY_REMINDED, "", age=31 * 60)
        self.assertIn("state.copied", self.co.prompt())

    def test_a_state_that_is_only_the_template_is_not_named(self):
        self.co.write("state.md", (TEMPLATES / "state.md").read_text())
        self.assertEqual(self.co.prompt(), "")

    def test_nothing_is_said_for_a_session_that_did_not_switch_lead_mode_on(self):
        self.co.write("state.md", "in flight")
        self.assertEqual(self.co.context("remind", {"session_id": DESIGN}), "")


class TheInbox(unittest.TestCase):
    def setUp(self):
        self.co = Checkout(self)
        self.co.switch_on()

    def sorted_mark(self, *at: str) -> subprocess.CompletedProcess:
        env = {**os.environ, "CLAUDE_PROJECT_DIR": str(self.co.root)}
        return subprocess.run(
            [sys.executable, str(SWITCH), "sorted", *at],
            capture_output=True,
            text=True,
            env=env,
        )

    def test_every_prompt_is_kept_verbatim_and_timestamped_with_nothing_said_for_the_first(
        self,
    ):
        said = 'Two lines,\n  "quotes", ünïcode.'
        self.assertEqual(self.co.prompt(prompt=said), "")
        lines = (self.co.lead / lead_state.INBOX).read_text().splitlines()
        entry = json.loads(lines[0])
        self.assertEqual(entry["text"], said)
        self.assertLess(abs(lead_state.when(entry["at"]) - time.time()), 60)

    def test_earlier_unsorted_prompts_are_reminded_with_how_to_sort_them(self):
        self.co.prompt(prompt="one")
        self.co.prompt(prompt="two")
        line = self.co.prompt(prompt="three")
        self.assertIn("2 of the owner's earlier messages", line)
        self.assertIn("tool/lead_mode.py sorted", line)

    def test_sorted_marks_only_what_the_reminder_showed_so_a_message_in_between_stays(
        self,
    ):
        self.co.prompt(prompt="one")
        self.co.prompt(prompt="two")
        self.co.prompt(prompt="three")
        done = self.sorted_mark()
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertIn("1 of the owner's earlier", self.co.prompt(prompt="four"))
        self.sorted_mark()
        self.assertIn("1 of the owner's earlier", self.co.prompt(prompt="five"))

    def test_sorted_with_an_at_marks_up_to_it(self):
        self.co.prompt(prompt="one")
        self.co.prompt(prompt="two")
        lines = (self.co.lead / lead_state.INBOX).read_text().splitlines()
        at = json.loads(lines[-1])["at"]
        self.sorted_mark(at)
        self.assertEqual(self.co.prompt(prompt="three"), "")

    def test_clearing_the_inbox_never_silences_the_reminder(self):
        self.co.prompt(prompt="one")
        self.co.prompt(prompt="two")
        self.sorted_mark()
        (self.co.lead / lead_state.INBOX).unlink()
        for word in ("three", "four"):
            line = self.co.prompt(prompt=word)
        self.assertIn("1 of the owner's earlier", line)

    def test_a_pasted_line_separator_is_one_message_not_two(self):
        self.co.prompt(prompt="line a\u2028line b")
        self.assertEqual(self.co.prompt(prompt="next")[:2], "1 ")

    def test_lines_with_a_number_for_at_are_still_read(self):
        self.co.lead.mkdir(parents=True, exist_ok=True)
        (self.co.lead / lead_state.INBOX).write_text(
            json.dumps({"at": 1.0, "text": "old"}) + "\n"
        )
        self.assertIn("1 of the owner's earlier", self.co.prompt(prompt="new"))

    def test_the_time_kept_is_an_iso_date_time(self):
        self.co.prompt(prompt="one")
        line = (self.co.lead / lead_state.INBOX).read_text().splitlines()[0]
        at = json.loads(line)["at"]
        self.assertRegex(at, r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d")

    def test_nothing_is_kept_for_another_session_or_a_subagent(self):
        self.co.prompt(prompt="x", session_id=DESIGN)
        self.co.prompt(prompt="x", agent_id="agent-7")
        self.assertFalse((self.co.lead / lead_state.INBOX).exists())

    def kept(self) -> list[str]:
        path = self.co.lead / lead_state.INBOX
        if not path.exists():
            return []
        return [json.loads(line)["text"] for line in path.read_text().splitlines()]

    def test_a_prompt_that_is_only_envelopes_is_not_kept(self):
        notice = (
            "<task-notification>\n<task-id>t1</task-id>\n"
            "<status>completed</status>\n</task-notification>"
        )
        report = '<agent-message from="a1">\n[Subagent hand-back] a made-up report\n</agent-message>'
        for said in (notice, report, notice + "\n\n" + report + "\n"):
            self.co.prompt(prompt=said)
        self.assertEqual(self.kept(), [])

    def test_every_name_on_the_closed_list_is_an_envelope(self):
        for name in lead_state.ENVELOPES:
            self.co.prompt(prompt=f"<{name}>\nmade up\n</{name}>")
        self.assertEqual(self.kept(), [])
        self.assertEqual(
            set(lead_state.ENVELOPES),
            {
                "task-notification",
                "agent-message",
                "cross-session-message",
                "webhook-payload",
                "wake",
                "system-reminder",
            },
        )

    def test_an_envelope_only_prompt_is_not_kept_but_the_stale_state_line_still_comes(
        self,
    ):
        self.co.write("state.md", "x", age=2 * HOUR)
        self.co.touch_transcript()
        line = self.co.prompt(prompt="<wake>\ntick\n</wake>")
        self.assertIn("state.md is", line)
        self.assertEqual(self.kept(), [])

    def test_an_envelope_only_prompt_still_gets_the_line_for_earlier_unsorted_messages(
        self,
    ):
        self.co.prompt(prompt="one")
        line = self.co.prompt(prompt="<wake>\ntick\n</wake>")
        self.assertIn("1 of the owner's earlier", line)
        self.assertEqual(self.kept(), ["one"])
        self.assertIn("1 of the owner's earlier", self.co.prompt(prompt="two"))

    def test_the_owners_words_around_an_envelope_are_kept_without_it(self):
        said = (
            'Please look at this.\n<agent-message from="a9">\nmade-up report\n'
            "</agent-message>\nThen carry on."
        )
        self.co.prompt(prompt=said)
        self.co.prompt(
            prompt="<system-reminder>\nmade up\n</system-reminder>\nJust this.  "
        )
        self.assertEqual(
            self.kept(),
            [
                f"Please look at this.\n{MARK}\nThen carry on.",
                f"{MARK}\nJust this.",
            ],
        )

    def test_an_opening_tag_may_carry_attributes_and_many_envelopes_go(self):
        self.co.prompt(
            prompt='a\n<cross-session-message from="x" id="2">\nm\n</cross-session-message>\n'
            'b\n<webhook-payload kind="pr">\n{"n": 1}\n</webhook-payload>\nc'
        )
        self.assertEqual(self.kept(), [f"a\n{MARK}\nb\n{MARK}\nc"])

    def test_only_whole_envelopes_go_and_only_those_on_the_list(self):
        for said in (
            "<task-notification>never closed",
            "closing only </wake>",
            "<agent-message>mismatched</wake>",
            "<b>bold</b> and <task-notificationx>no</task-notificationx>",
            "an <agent-messages>x</agent-messages> look-alike",
            "<wake>\ntick</wake>",
            "he said <wake>tick</wake> in a note",
            "<wake>tick</wake> and then his words",
            "<wake>\ntick\n</wake> and then his words",
            "<wake>\ntick\n  </wake>",
        ):
            self.co.prompt(prompt=said)
            self.assertEqual(self.kept()[-1], said)

    def test_a_routines_one_line_reminder_goes_and_is_not_kept_alone(self):
        reminder = "<system-reminder>This task fired at 2031-05-06T07:08:09Z.</system-reminder>"
        self.co.prompt(prompt=reminder)
        self.assertEqual(self.kept(), [])
        self.co.prompt(prompt=f"Water the made-up plants.\n\n{reminder}")
        self.assertEqual(self.kept(), [f"Water the made-up plants.\n\n{MARK}"])

    def test_a_one_line_envelope_is_cut_only_where_it_fills_its_line(self):
        said = "first <wake>tick</wake>\n<wake>tock</wake> and then\nlast"
        self.assertEqual(lead_state.owners_words(said), said)

    def test_his_words_naming_a_tag_do_not_pair_with_a_closing_tag_further_down(self):
        said = (
            "How does the <system-reminder> tag end up in my notes?\n"
            "I want a second line kept.\n"
            "<system-reminder>\nmade up\n</system-reminder>"
        )
        self.co.prompt(prompt=said)
        self.assertEqual(
            self.kept(),
            [
                "How does the <system-reminder> tag end up in my notes?\n"
                f"I want a second line kept.\n{MARK}"
            ],
        )

    def test_an_opening_tag_with_no_closing_tag_of_its_own_is_never_paired_up(self):
        said = "a line about <wake> alone\nthe harness ends with\n</wake>\nnext words"
        self.assertEqual(lead_state.owners_words(said), said)

    def test_line_ends_of_a_windows_paste_do_not_stop_a_closing_tag_matching(self):
        self.assertEqual(
            lead_state.owners_words("a\r\n<wake>\r\ntick\r\n</wake>\r\nb"),
            f"a\r\n{MARK}\nb",
        )
        self.assertEqual(
            lead_state.owners_words("<wake>tick</wake>\r\nb"), f"{MARK}\nb"
        )

    def test_pasted_text_inside_the_owners_words_stays(self):
        said = "A comment he relayed:\n> <b>keep</b> this\nand ```code``` too"
        self.co.prompt(prompt=said)
        self.assertEqual(self.kept(), [said])

    def test_a_report_that_quotes_its_own_closing_tag_goes_whole(self):
        said = (
            "Look at this.\n"
            '<agent-message from="a1">\n'
            "[Subagent hand-back] the harness ends a message with </agent-message>\n"
            "    </agent-message>\n"
            "</agent-message> is how it ends\n"
            "more of the report\n"
            "</agent-message>  \n"
            "Then carry on."
        )
        self.co.prompt(prompt=said)
        self.assertEqual(self.kept(), [f"Look at this.\n{MARK}\nThen carry on."])

    def test_his_words_between_two_envelopes_of_one_name_stay(self):
        self.co.prompt(prompt="<wake>\na\n</wake>\nStop the build.\n<wake>\nb\n</wake>")
        self.assertEqual(self.kept(), [f"{MARK}\nStop the build.\n{MARK}"])

    def test_a_plain_prompt_is_kept_verbatim_spaces_and_all(self):
        said = "  \n  two spaces in front, three behind   \n\n"
        self.co.prompt(prompt=said)
        self.assertEqual(self.kept(), [said])

    def test_the_marker_shows_where_an_envelope_was_cut_and_only_when_words_remain(
        self,
    ):
        self.co.prompt(prompt="<wake>\ntick\n</wake>")
        self.assertEqual(self.kept(), [])
        self.co.prompt(prompt="my log:\nline 1\n<wake>\ntick\n</wake>\nline 2")
        self.assertEqual(self.kept(), [f"my log:\nline 1\n{MARK}\nline 2"])

    def test_a_long_paste_of_unclosed_opening_tags_is_cut_in_linear_time(self):
        said = "<wake>" * 30_000 + "\nhis words"
        began = time.perf_counter()
        self.assertEqual(lead_state.owners_words(said), said)
        self.assertLess(time.perf_counter() - began, 1.0)

    def test_many_envelopes_among_his_words_are_cut_in_linear_time(self):
        said = "\n".join("<wake>\nx\n</wake>\nwords" for _ in range(5_000))
        began = time.perf_counter()
        cut = lead_state.owners_words(said)
        self.assertLess(time.perf_counter() - began, 1.0)
        self.assertEqual(cut.count(MARK), 5_000)

    def test_a_blank_prompt_is_not_kept(self):
        self.co.prompt(prompt="  \n\t ")
        self.assertEqual(self.kept(), [])

    def test_the_hook_is_cheap(self):
        """It runs at every prompt. Its own work is counted, not the clock a busy machine
        stretches: processor time, and no call that waits (a sleep, a lock, a program, the
        network). Not seen: a wait inside opening, reading or writing a file, a lock taken
        by `with`, and one in a thread of its own."""
        self.co.write("state.md", "x")
        waits = self.co.root / "waits"
        waits.touch()
        self.co.hook = self.co.root / "watched.py"
        self.co.hook.write_text(
            "import runpy, sys\n"
            "WAITS = {'sleep', 'select', 'poll.poll', 'epoll.poll', 'lock.acquire',"
            " '_ThreadHandle.join', 'flock', 'lockf', 'fork',"
            " 'fork_exec', 'posix_spawn', 'system', 'waitpid', 'getaddrinfo',"
            " 'socket.connect', 'socket.recv'}\n"
            "def heard(frame, event, called):\n"
            "    if event != 'c_call' or frame.f_code.co_name == '_is_owned':\n"
            "        return  # threading asks there whose a lock is, and does not wait\n"
            "    if called.__qualname__ in WAITS:\n"
            f"        with open({str(waits)!r}, 'a') as out:\n"
            "            out.write(called.__qualname__ + ' ')\n"
            "sys.setprofile(heard)\n"
            f"sys.path[0], sys.argv[0] = {str(HOOK.parent)!r}, {str(HOOK)!r}\n"
            "runpy.run_path(sys.argv[0], run_name='__main__')\n"
        )
        self.co.prompt(prompt="warm")

        def worked() -> float:
            used = resource.getrusage(resource.RUSAGE_CHILDREN)
            return used.ru_utime + used.ru_stime

        began = worked()
        for _ in range(5):
            self.co.prompt(prompt="a prompt")
        self.assertLess((worked() - began) / 5, 0.5)
        self.assertEqual(waits.read_text(), "", "the hook waits: every prompt would")
        self.assertEqual(len(self.kept()), 6, "it was the hook that ran")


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

    def test_a_fresh_folder_prints_the_restore_steps_before_anything_else(self):
        out = self.switch("on").stdout
        self.assertTrue(out.startswith("This machine has no lead notes yet."), out)
        for step in (
            "list_artifacts",
            '"Your taste"',
            "memory.md, owner-feedback.md and lead/state.md",
            ".claude/lead/memory.json",
            "touch .claude/lead/state.copied",
        ):
            self.assertIn(step, out)
        self.assertLess(out.index("list_artifacts"), out.index("Part 1 of 2"))

    def test_a_folder_with_memory_json_and_a_real_state_prints_no_steps(self):
        self.co.write("memory.json", '{"slug": "s"}')
        self.co.write("state.md", "PR 231 waits on review.")
        out = self.switch("on").stdout
        self.assertNotIn("list_artifacts", out)
        self.assertIn("Part 1 of 2", out)

    def test_memory_json_alone_or_a_real_state_alone_still_prints_the_steps(self):
        self.co.write("memory.json", '{"slug": "s"}')
        self.assertIn("list_artifacts", self.switch("on").stdout)
        other = Checkout(self)
        other.write("state.md", "PR 231 waits on review.")
        self.co = other
        self.assertIn("list_artifacts", self.switch("on").stdout)

    def test_status_shows_the_cache_age_and_whether_the_reference_is_there(self):
        self.switch("on")
        out = self.switch("status").stdout
        self.assertIn("memory.md (cache): missing.", out)
        self.assertIn("memory.json: missing", out)
        self.co.write("memory.md", "top", age=3 * HOUR)
        self.co.write("memory.json", '{"slug": "s"}')
        out = self.switch("status").stdout
        self.assertIn("memory.md (cache): 3 h old.", out)
        self.assertIn("memory.json: present.", out)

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
