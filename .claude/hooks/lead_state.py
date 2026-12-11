#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
"""Lead mode: the owner's memory and the lead's state note, put back into its context (off unless switched on).

The lead keeps its files outside git, in `.claude/lead/` (the repo is public; they quote the
owner): `memory.md`, a cache of the owner's memory (a private artifact only the lead can read,
named in `memory.json` as {"slug": ...}); `standing.md`, the older notes, used when there is
no cache; `state.md`, what is in flight. A compaction replaces what the lead knew with a
summary; these come back after it.

Nothing here acts unless lead mode is on for THIS session: `.claude/lead/on` holds the id
of the session that switched it on (`tool/lead_mode.py on`), and a hook acts only when that
id is its input's `session_id` and the input has no `agent_id` (a subagent's).

- `lead_state.py standing` and `lead_state.py state` (SessionStart: startup, resume,
  compact): print one part each as context, header first. Two hooks, because Claude Code
  cuts each hook's text at 10,000 characters and the two limits together pass it. The first
  shows memory.md up to its "## Full record" heading, else standing.md; when the cache is
  missing or over a day old and memory.json exists, it tells the lead to refresh it.
- `lead_state.py remind` (UserPromptSubmit, which adds context without blocking): keeps the
  prompt in `.claude/lead/inbox.jsonl` (`{"at", "text"}` a line, verbatim); then says, in one
  line each, that earlier prompts are unsorted (`tool/lead_mode.py sorted` marks them: the
  count is kept in `inbox.sorted`) and that state.md is over 30 minutes old after work since
  (at most once per 30 minutes). A reminder, never a block.

A missing standing.md or state.md is copied in from `.claude/lead-templates/`. A part over
its limit is cut and says so. Any failure lets the session go on (exit 0, one line on stderr).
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
MEMORY = "memory.md"
MEMORY_REF = "memory.json"
MEMORY_AGE = 24 * 60 * 60
FULL_RECORD = "\n## Full record"
INBOX = "inbox.jsonl"
SORTED = "inbox.sorted"
HOOK_CAP = 10_000
STALE = 30 * 60
GRACE = 120
MARKER = "on"
REMINDED = ".reminded"

HEADER = (
    "Lead mode: your own notes, kept outside git in .claude/lead/, put back after a"
    " compaction, resume or start. Where state.md differs from the summary's account of work"
    " in flight, it wins. You will forget: the conversation gets summarised, and the summary"
    " loses things the owner said. So:\n"
    "- The issue tracker is the durable state of the work: a spec, a ticket, a decision, an"
    " outcome goes there, where the next agent finds it.\n"
    "- state.md is what is in your hands now, as pointers (issues, pull requests), what you"
    " owe the owner and what you said you would do next. Update it when you hand work out,"
    " when work comes back and when the owner decides something.\n"
    "- The owner's memory (his lasting directions, verbatim and dated) is a private artifact"
    " only you can read; memory.md is its cache. Add a direction to the artifact the same"
    " turn he says it, then refresh the cache. Every message he types is also kept in"
    " inbox.jsonl; when you are reminded, move any lasting direction into the memory, then"
    " run tool/lead_mode.py sorted.\n"
    "- Write history, not the present: every line dated; a change is a new dated line and"
    " the old one marked superseded, not rewritten.\n"
    "- Before a decision and before briefing a helper, look it up: standing, state, the issue.\n"
    "- About one helper session in five gets a retro (.claude/skills/retro/SKILL.md).\n"
    "- When your context is large or a big piece has landed, hand over to a fresh chief of"
    " staff on purpose: both files up to date, tell the owner, stop. A fresh lead starts"
    " from these files, the issues and docs/dev/status.md.\n"
    "Part 1 of 2: the owner's lasting directions in his words."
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


def clip(name: str, text: str, file: str) -> str:
    limit = LIMITS[name]
    if len(text) <= limit:
        return text
    return (
        f"{text[:limit]}\n\n{file} is {len(text):,} characters, over its limit of"
        f" {limit:,}: only the first {limit:,} are above. Cut it below {limit:,} now."
    )


def refresh_line(folder: Path, cached: Path, now: float) -> str:
    try:
        slug = json.loads((folder / MEMORY_REF).read_text())["slug"]
    except (FileNotFoundError, ValueError, KeyError, TypeError):
        return ""
    if cached.exists() and now - cached.stat().st_mtime < MEMORY_AGE:
        return ""
    state = "is over a day old" if cached.exists() else "is missing"
    return (
        f"\n\nThe cache {MEMORY} {state}: refresh it now from the memory artifact"
        f" ({slug}), saving its text as .claude/lead/{MEMORY}."
    )


def standing_part(folder: Path, now: float) -> str:
    cached = folder / MEMORY
    if cached.exists():
        body = clip("standing", cached.read_text().split(FULL_RECORD)[0], MEMORY)
    else:
        path = folder / "standing.md"
        body = clip("standing", path.read_text(), path.name)
    return f"{HEADER}\n\n{body}{refresh_line(folder, cached, now)}"


def part(name: str, folder: Path, now: float) -> str:
    if name == "standing":
        return standing_part(folder, now)
    path = folder / f"{name}.md"
    text = path.read_text()
    body = clip(name, text, path.name)
    if text == (TEMPLATES / f"{name}.md").read_text():
        age = "still its empty template: fill it in"
    else:
        age = f"last updated {age_text(now - path.stat().st_mtime)} ago"
    return f"{STATE_HEADER.format(age=age)}\n\n{body}"


def context(folder: Path, now: float) -> str:
    ensure(folder)
    return "\n\n".join(part(name, folder, now) for name in LIMITS)


def stale_state(hook: dict, folder: Path, now: float) -> str | None:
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


def count_sorted(folder: Path) -> int:
    try:
        return int((folder / SORTED).read_text().strip() or 0)
    except (FileNotFoundError, ValueError):
        return 0


def inbox_size(folder: Path) -> int:
    try:
        return len((folder / INBOX).read_text().splitlines())
    except FileNotFoundError:
        return 0


def mark_sorted(folder: Path) -> int:
    folder.mkdir(parents=True, exist_ok=True)
    total = inbox_size(folder)
    (folder / SORTED).write_text(f"{total}\n")
    return total


def keep_prompt(hook: dict, folder: Path, now: float) -> bool:
    text = hook.get("prompt")
    if not isinstance(text, str) or not text:
        return False
    folder.mkdir(parents=True, exist_ok=True)
    line = json.dumps({"at": round(now, 3), "text": text}, ensure_ascii=False)
    with open(folder / INBOX, "a", encoding="utf-8") as inbox:
        inbox.write(line + "\n")
    return True


def unsorted_line(folder: Path, just_kept: bool) -> str | None:
    waiting = inbox_size(folder) - count_sorted(folder) - (1 if just_kept else 0)
    if waiting < 1:
        return None
    return (
        f"{waiting} of the owner's earlier messages in .claude/lead/inbox.jsonl are not yet"
        " sorted: move any lasting direction, verbatim and dated, into his memory artifact,"
        " then run tool/lead_mode.py sorted."
    )


def reminder(hook: dict, folder: Path, now: float) -> str | None:
    if not is_on(hook, folder):
        return None
    kept = keep_prompt(hook, folder, now)
    lines = [unsorted_line(folder, kept), stale_state(hook, folder, now)]
    return "\n".join(line for line in lines if line) or None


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
