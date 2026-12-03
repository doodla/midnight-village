#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
"""Lead mode: the lead's own two notes, put back into its context (off unless switched on).

The lead keeps two files outside git, in `.claude/lead/` (the repo is public; they quote
the owner): `standing.md`, the owner's lasting directions, and `state.md`, what is in
flight. A compaction replaces what the lead knew with a summary; these come back after it.

Nothing here acts unless lead mode is on for THIS session: `.claude/lead/on` holds the id
of the session that switched it on (`tool/lead_mode.py on`), and a hook acts only when that
id is its input's `session_id` and the input has no `agent_id` (a subagent's).

- `lead_state.py standing` and `lead_state.py state` (SessionStart: startup, resume,
  compact): print one part each as context, header first. Two hooks, because Claude Code
  cuts each hook's text at 10,000 characters and the two limits together pass it.
- `lead_state.py remind` (UserPromptSubmit, which adds context without blocking): one line
  when state.md is over 30 minutes old and the session's transcript was written to after
  it (the lead worked since), at most once per 30 minutes.

A missing file is copied in from `.claude/lead-templates/`. A file over its limit is cut
and says so. Any failure lets the session go on (exit 0, one line on stderr).
Tests: `.claude/guardrails/tests/test_lead_state.py`.
"""

import json
import os
import shutil
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TEMPLATES = ROOT / ".claude" / "lead-templates"
LIMITS = {"standing": 6_000, "state": 8_000}
HOOK_CAP = 10_000
STALE = 30 * 60
GRACE = 120
MARKER = "on"
REMINDED = ".reminded"

HEADER = (
    "Lead mode: your own notes, kept outside git in .claude/lead/, put back after a"
    " compaction, resume or start. Where they differ from the summary's account of work in"
    " flight, they win. You will forget: the conversation gets summarised, and the summary"
    " loses things the owner said. So:\n"
    "- The issue tracker is the durable state of the work: a spec, a ticket, a decision, an"
    " outcome goes there, where the next agent finds it.\n"
    "- state.md is what is in your hands now, as pointers (issues, pull requests), what you"
    " owe the owner and what you said you would do next. Update it when you hand work out,"
    " when work comes back and when the owner decides something.\n"
    "- standing.md is the owner's lasting directions in his words, written the same turn he"
    " says them.\n"
    "- Write history, not the present: every line dated; a change is a new dated line and"
    " the old one marked superseded, not rewritten.\n"
    "- Before a decision and before briefing a helper, look it up: standing, state, the issue.\n"
    "- About one helper session in five gets a retro (.claude/skills/retro/SKILL.md).\n"
    "- When your context is large or a big piece has landed, hand over to a fresh chief of"
    " staff on purpose: both files up to date, tell the owner, stop. A fresh lead starts"
    " from these files, the issues and docs/dev/status.md.\n"
    "After changing either file, mirror it to the board (meta/lead-standing, meta/lead-state).\n\n"
    "Part 1 of 2: standing.md, the owner's lasting directions in his words."
)
STATE_HEADER = (
    "Lead mode, part 2 of 2: state.md, what is in flight, {age}. It outranks the"
    " summary's account of work in flight."
)


def lead_dir() -> Path:
    project = os.environ.get("CLAUDE_PROJECT_DIR") or str(ROOT)
    return Path(project) / ".claude" / "lead"


def holder(folder: Path) -> str:
    try:
        return (folder / MARKER).read_text().strip()
    except FileNotFoundError:
        return ""


def is_on(hook: dict, folder: Path) -> bool:
    if hook.get("agent_id"):
        return False
    session = hook.get("session_id") or ""
    return bool(session) and holder(folder) == session


def ensure(folder: Path) -> None:
    folder.mkdir(parents=True, exist_ok=True)
    for name in LIMITS:
        path = folder / f"{name}.md"
        if not path.exists():
            shutil.copyfile(TEMPLATES / f"{name}.md", path)


def age_text(seconds: float) -> str:
    minutes = int(seconds // 60)
    if minutes < 1:
        return "under a minute"
    if minutes < 120:
        return f"{minutes} min"
    if minutes < 48 * 60:
        return f"{minutes // 60} h"
    return f"{minutes // (24 * 60)} d"


def clip(name: str, text: str) -> str:
    limit = LIMITS[name]
    if len(text) <= limit:
        return text
    return (
        f"{text[:limit]}\n\n{name}.md is {len(text):,} characters, over its limit of"
        f" {limit:,}: only the first {limit:,} are above. Cut it below {limit:,} now."
    )


def part(name: str, folder: Path, now: float) -> str:
    path = folder / f"{name}.md"
    text = path.read_text()
    body = clip(name, text)
    if name == "standing":
        return f"{HEADER}\n\n{body}"
    if text == (TEMPLATES / f"{name}.md").read_text():
        age = "still its empty template: fill it in"
    else:
        age = f"last updated {age_text(now - path.stat().st_mtime)} ago"
    return f"{STATE_HEADER.format(age=age)}\n\n{body}"


def context(folder: Path, now: float) -> str:
    ensure(folder)
    return "\n\n".join(part(name, folder, now) for name in LIMITS)


def reminder(hook: dict, folder: Path, now: float) -> str | None:
    if not is_on(hook, folder):
        return None
    try:
        written = (folder / "state.md").stat().st_mtime
    except FileNotFoundError:
        return None
    if now - written < STALE:
        return None
    reminded = folder / REMINDED
    if reminded.exists() and now - reminded.stat().st_mtime < STALE:
        return None
    transcript = hook.get("transcript_path") or ""
    if not transcript or not Path(transcript).exists():
        return None
    if Path(transcript).stat().st_mtime <= written + GRACE:
        return None
    reminded.touch()
    minutes = int((now - written) // 60)
    return f"state.md is {minutes} min old: update it (in flight, owed, next) before you go on."


def answer(event: str, text: str) -> str:
    return json.dumps(
        {"hookSpecificOutput": {"hookEventName": event, "additionalContext": text}}
    )


def main(argv: list[str]) -> int:
    what = argv[1] if len(argv) > 1 else ""
    hook = json.loads(sys.stdin.read() or "{}")
    folder = lead_dir()
    now = time.time()
    if what == "remind":
        line = reminder(hook, folder, now)
        if line:
            print(answer("UserPromptSubmit", line))
        return 0
    if what in LIMITS and is_on(hook, folder):
        ensure(folder)
        print(answer("SessionStart", part(what, folder, now)))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv))
    except (ValueError, OSError, KeyError, IndexError, TypeError, AttributeError) as e:
        print(
            f".claude/hooks/lead_state.py failed ({e!r}); the session goes on.",
            file=sys.stderr,
        )
        sys.exit(0)
