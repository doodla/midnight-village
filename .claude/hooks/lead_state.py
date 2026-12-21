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
  prompt in `.claude/lead/inbox.jsonl` (`{"at": ISO time, "text"}` a line, verbatim, minus
  whole harness envelopes: the tags in `ENVELOPES`, such as a task notice or a helper's report.
  An envelope runs from an opening tag that starts its line to the first closing tag of that
  name that stands alone at the start of a line (or, on one line, to the closing tag that ends
  it: a routine's "This task fired at ..." reminder), so a report that quotes its own closing
  tag goes whole and his own words naming a tag are never paired with a later one; each
  cut is shown as `[envelope removed]`, so a pasted log he typed is not silently shortened. A
  prompt with nothing else in it is not kept, so it is never counted as unsorted, but the
  lines below still come with it); then says, in one
  line each, that earlier prompts are unsorted (`tool/lead_mode.py sorted` marks them: the
  count is kept in `inbox.sorted`) and that state.md is over 30 minutes old after work since
  (at most once per 30 minutes). A reminder, never a block.
- The same hook says, in one line, when state.md has changed since the lead last copied it to
  the owner's private memory page (as the file `lead/state.md`, with `inbox.jsonl` and
  `inbox.sorted` beside it; the page also holds `memory.md` and `owner-feedback.md`), at most
  once per 30 minutes. The lead records a copy
  by touching `.claude/lead/state.copied`; with no stamp, a state.md that is more than its
  template counts as not copied. On a machine with none of these notes, `tool/lead_mode.py on`
  prints the steps to get them back from that page. Neither the page's slug nor its address is
  ever written to the repository: the slug is only in the ignored `memory.json`.

A missing standing.md or state.md is copied in from `.claude/lead-templates/`. A part over
its limit is cut and says so. Any failure lets the session go on (exit 0, one line on stderr).
Tests: `.claude/guardrails/tests/test_lead_state.py`.
"""

import json
import os
import re
import shutil
import sys
import time
from bisect import bisect_left
from datetime import UTC, datetime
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
SHOWN = "inbox.shown"
HOOK_CAP = 10_000
STALE = 30 * 60
GRACE = 120
ENVELOPES = (
    "task-notification",
    "agent-message",
    "cross-session-message",
    "webhook-payload",
    "wake",
    "system-reminder",
)
NAMES = "|".join(map(re.escape, ENVELOPES))
OPENING = re.compile(rf"^<({NAMES})(?:\s[^<>]*)?>", re.MULTILINE)
CLOSING = re.compile(rf"^</({NAMES})>[ \t\r]*$", re.MULTILINE)
ONE_LINE = re.compile(rf"^<({NAMES})(?:\s[^<>\n]*)?>[^\n]*</\1>[ \t\r]*$", re.MULTILINE)
REMOVED = "[envelope removed]"
MARKER = "on"
REMINDED = ".reminded"
COPIED = "state.copied"
COPY_REMINDED = ".copy-reminded"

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
    "- Before a decision and before briefing a helper, look it up: memory, standing, state, the issue.\n"
    "- About one helper session in five gets a retro (.claude/skills/retro/SKILL.md).\n"
    "- When a big piece has landed, hand over to a fresh chief of staff (the skill's"
    ' "Finish"). A context that grows large before that is compacted. A fresh lead starts'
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


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace")


def clip(name: str, text: str, what: str, fix: str) -> str:
    limit = LIMITS[name]
    if len(text) <= limit:
        return text
    return (
        f"{text[:limit]}\n\n{what} is {len(text):,} characters, over its limit of"
        f" {limit:,}: only the first {limit:,} are above. {fix}"
    )


def memory_slug(folder: Path) -> str:
    try:
        data = json.loads(read(folder / MEMORY_REF))
    except (FileNotFoundError, ValueError):
        return ""
    slug = data.get("slug") if isinstance(data, dict) else None
    return slug.strip() if isinstance(slug, str) else ""


def refresh_line(folder: Path, cached: Path, now: float) -> str:
    slug = memory_slug(folder)
    if not slug:
        return ""
    if cached.exists() and now - cached.stat().st_mtime < MEMORY_AGE:
        return ""
    state = "is over a day old" if cached.exists() else "is missing"
    return (
        f"\n\nThe cache {MEMORY} {state}: refresh it now from the memory artifact"
        f" ({slug}), saving its text as .claude/lead/{MEMORY}."
    )


def memory_top(cached: Path) -> str:
    try:
        return read(cached).split(FULL_RECORD)[0]
    except FileNotFoundError:
        return ""


def standing_part(folder: Path, now: float) -> str:
    cached = folder / MEMORY
    top = memory_top(cached)
    if top.strip():
        body = clip(
            "standing",
            top,
            f"The top part of {MEMORY}",
            "Trim it in the memory artifact, then refresh the cache.",
        )
    else:
        path = folder / "standing.md"
        body = clip("standing", read(path), path.name, "Cut it below its limit now.")
    return f"{HEADER}\n\n{body}{refresh_line(folder, cached, now)}"


def part(name: str, folder: Path, now: float) -> str:
    if name == "standing":
        return standing_part(folder, now)
    path = folder / f"{name}.md"
    text = read(path)
    body = clip(name, text, path.name, "Cut it below its limit now.")
    if text == read(TEMPLATES / f"{name}.md"):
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


def state_is_template(folder: Path) -> bool:
    try:
        return read(folder / "state.md") == read(TEMPLATES / "state.md")
    except FileNotFoundError:
        return True


def uncopied_state(folder: Path, now: float) -> str | None:
    if state_is_template(folder):
        return None
    written = (folder / "state.md").stat().st_mtime
    try:
        if (folder / COPIED).stat().st_mtime >= written:
            return None
    except FileNotFoundError:
        pass
    reminded = folder / COPY_REMINDED
    if reminded.exists() and now - reminded.stat().st_mtime < STALE:
        return None
    reminded.touch()
    return (
        "state.md has changed since you last copied it to the private memory page: copy it"
        f" there as lead/state.md, with {INBOX} and {SORTED} beside it, then run"
        f" `touch .claude/lead/{COPIED}`."
    )


def when(value) -> float:
    try:
        if isinstance(value, (int, float)):
            return float(value)
        text = str(value).strip()
        try:
            return float(text)
        except ValueError:
            return datetime.fromisoformat(text).timestamp()
    except (ValueError, OverflowError, OSError):
        return 0.0


def stamp(now: float) -> str:
    return datetime.fromtimestamp(now, UTC).isoformat(timespec="microseconds")


def inbox_times(folder: Path) -> list[float]:
    try:
        text = read(folder / INBOX)
    except FileNotFoundError:
        return []
    times = []
    for line in text.split("\n"):
        try:
            entry = json.loads(line)
            times.append(when(entry["at"]))
        except (ValueError, KeyError, TypeError):
            continue
    return times


def sorted_until(folder: Path) -> float:
    try:
        return when(read(folder / SORTED))
    except FileNotFoundError:
        return 0.0


def unsorted_times(folder: Path) -> list[float]:
    cut = sorted_until(folder)
    return [t for t in inbox_times(folder) if t > cut]


def mark_sorted(folder: Path, at: str | None = None) -> int:
    folder.mkdir(parents=True, exist_ok=True)
    if at:
        until = when(at)
    else:
        try:
            until = when(read(folder / SHOWN))
        except FileNotFoundError:
            until = max(inbox_times(folder), default=0.0)
    (folder / SORTED).write_text(f"{until!r}\n")
    return len([t for t in inbox_times(folder) if t <= until])


def envelope_spans(text: str) -> list[tuple[int, int]]:
    """Where whole envelopes lie: from an opening tag that starts its line to the first
    closing tag of the same name that stands alone at the start of a line (a helper's
    report is indented, and may quote the tag), or, for one line (a routine's "This task
    fired at ..." reminder), to the closing tag that ends that line. An opening tag in the
    middle of a line is his, so his words about a tag never pair with the harness's closing
    tag further down. Each closing tag is looked up once, so a paste with thousands of
    unclosed opening tags costs one pass."""
    closings: dict[str, list[tuple[int, int]]] = {}
    for found in CLOSING.finditer(text):
        closings.setdefault(found[1], []).append((found.start(), found.end()))
    spans: list[tuple[int, int]] = []
    at = 0
    while found := OPENING.search(text, at):
        if whole := ONE_LINE.match(text, found.start()):
            spans.append((whole.start(), whole.end()))
            at = whole.end()
            continue
        later = closings.get(found[1], [])
        i = bisect_left(later, (found.end(),))
        if i == len(later):
            at = found.end()
            continue
        spans.append((found.start(), later[i][1]))
        at = later[i][1]
    return spans


def owners_words(text: str) -> str:
    """His words with whole envelopes cut out, each cut shown by REMOVED; nothing at all
    when only envelopes were in it; a prompt with no envelope exactly as it came."""
    spans = envelope_spans(text)
    if not spans:
        return text
    pieces, at = [], 0
    for start, end in spans:
        pieces.append(text[at:start])
        at = end
    pieces.append(text[at:])
    if not any(piece.strip() for piece in pieces):
        return ""
    return REMOVED.join(pieces).strip()


def keep_prompt(hook: dict, folder: Path, now: float) -> None:
    text = hook.get("prompt")
    if not isinstance(text, str) or not text:
        return
    text = owners_words(text)
    if not text.strip():
        return
    folder.mkdir(parents=True, exist_ok=True)
    line = json.dumps({"at": stamp(now), "text": text}, ensure_ascii=False)
    with open(folder / INBOX, "a", encoding="utf-8") as inbox:
        inbox.write(line + "\n")


def unsorted_line(folder: Path) -> str | None:
    waiting = unsorted_times(folder)
    if not waiting:
        return None
    (folder / SHOWN).write_text(f"{max(waiting)!r}\n")
    return (
        f"{len(waiting)} of the owner's earlier messages in .claude/lead/inbox.jsonl are not yet"
        " sorted: move any lasting direction, verbatim and dated, into his memory artifact,"
        " then run tool/lead_mode.py sorted (it marks these, not any that arrive meanwhile)."
    )


def reminder(hook: dict, folder: Path, now: float) -> str | None:
    if not is_on(hook, folder):
        return None
    line = unsorted_line(folder)
    keep_prompt(hook, folder, now)
    lines = [line, stale_state(hook, folder, now), uncopied_state(folder, now)]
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
