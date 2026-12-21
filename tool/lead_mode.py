#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Switch lead mode on or off for the Claude Code session that runs this (.claude/hooks/lead_state.py).

on      first, where memory.json is missing or state.md is only its template (a new machine),
        print the steps that get the notes back from the owner's private memory page; then
        make `.claude/lead/` from the templates where a file is missing, write the marker
        with this session's id (`CLAUDE_CODE_SESSION_ID`, which Claude Code sets in every
        Bash call), print what the hooks will put back after a compaction, and how to
        install the lead's compaction mod (mods/lead-compact/).
off     remove the marker: no hook acts for any session.
status  on (for this session or another) or off, the age and size of both files, and how many
        of the owner's inbox messages are unsorted.
sorted  mark the inbox messages (.claude/lead/inbox.jsonl) the last reminder showed as sorted, or
        up to the `at` you give: run it after moving any lasting direction into the owner's
        memory. A message that arrived meanwhile stays unsorted.

usage: tool/lead_mode.py on|off|status|sorted [at]
"""

import os
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / ".claude" / "hooks"))
import lead_state

RESTORE = (
    "This machine has no lead notes yet. Get them back first:\n"
    '1. Find the owner\'s private memory page: list_artifacts, query "Your taste".\n'
    "2. Copy its files memory.md, owner-feedback.md and lead/state.md into .claude/lead/"
    " (lead/state.md becomes .claude/lead/state.md), and lead/inbox.jsonl and lead/inbox.sorted"
    " where the page has them.\n"
    '3. Write .claude/lead/memory.json: {"slug": "<the page\'s slug>"}. Never put the slug or'
    " the page's address anywhere in the repository.\n"
    f"4. Run `touch .claude/lead/{lead_state.COPIED}`: the copy and the page now agree."
)

COMPACT_MOD = (
    "The lead can compact itself (compact_now; mods/lead-compact/). Install once:\n"
    "  /plugin install lead-compact --marketplace doodla/midnight-village"
)


def session() -> str:
    return os.environ.get("CLAUDE_CODE_SESSION_ID", "").strip()


def switch_on(folder: Path, *_: str) -> int:
    me = session()
    if not me:
        print(
            "CLAUDE_CODE_SESSION_ID is not set, so this is not a Claude Code session's Bash"
            " call. Fix: run tool/lead_mode.py on from the lead's own session."
        )
        return 1
    if not lead_state.memory_slug(folder) or lead_state.state_is_template(folder):
        print(RESTORE + "\n")
    before = lead_state.holder(folder)
    lead_state.ensure(folder)
    (folder / lead_state.MARKER).write_text(me + "\n")
    if before and before != me:
        print(f"Lead mode moves from session {before} to this one ({me}).\n")
    print(lead_state.context(folder, time.time()))
    print(COMPACT_MOD)
    return 0


def switch_off(folder: Path, *_: str) -> int:
    (folder / lead_state.MARKER).unlink(missing_ok=True)
    print("Lead mode is off: no hook acts until tool/lead_mode.py on.")
    return 0


def status(folder: Path, *_: str) -> int:
    held = lead_state.holder(folder)
    if not held:
        print("Lead mode: off.")
    elif held == session():
        print("Lead mode: on for this session.")
    else:
        print(f"Lead mode: on for another session ({held}), not this one.")
    now = time.time()
    for name, limit in lead_state.LIMITS.items():
        path = folder / f"{name}.md"
        if not path.exists():
            print(f"{name}.md: missing (made from its template by on).")
            continue
        size = len(path.read_text())
        age = lead_state.age_text(now - path.stat().st_mtime)
        over = " OVER, cut it" if size > limit else ""
        print(f"{name}.md: {age} old, {size:,} of {limit:,} characters{over}.")
    cached = folder / lead_state.MEMORY
    if cached.exists():
        age = lead_state.age_text(now - cached.stat().st_mtime)
        print(f"memory.md (cache): {age} old.")
    else:
        print("memory.md (cache): missing.")
    ref = "present" if lead_state.memory_slug(folder) else "missing or without a slug"
    print(f"memory.json: {ref}.")
    print(f"inbox: {len(lead_state.unsorted_times(folder))} unsorted.")
    return 0


def mark(folder: Path, at: str | None = None) -> int:
    print(f"inbox: {lead_state.mark_sorted(folder, at)} messages marked sorted.")
    return 0


def main(argv: list[str]) -> int:
    commands = {"on": switch_on, "off": switch_off, "status": status, "sorted": mark}
    ok = len(argv) == 2 or (len(argv) == 3 and argv[1] == "sorted")
    if not ok or argv[1] not in commands:
        print(__doc__.strip().splitlines()[-1])
        return 2
    return commands[argv[1]](lead_state.lead_dir(), *argv[2:])


if __name__ == "__main__":
    sys.exit(main(sys.argv))
