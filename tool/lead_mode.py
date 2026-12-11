#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Switch lead mode on or off for the Claude Code session that runs this (.claude/hooks/lead_state.py).

on      make `.claude/lead/` from the templates where a file is missing, write the marker
        with this session's id (`CLAUDE_CODE_SESSION_ID`, which Claude Code sets in every
        Bash call), print what the hooks will put back after a compaction, and how to
        install the lead's compaction mod (mods/lead-compact/).
off     remove the marker: no hook acts for any session.
status  on (for this session or another) or off, the age and size of both files, and how many
        of the owner's inbox messages are unsorted.
sorted  mark every message now in the inbox (.claude/lead/inbox.jsonl) as sorted: run it after
        moving any lasting direction into the owner's memory.

usage: tool/lead_mode.py on|off|status|sorted
"""

import os
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / ".claude" / "hooks"))
import lead_state

COMPACT_MOD = (
    "The lead can compact itself (compact_now; mods/lead-compact/). Install once:\n"
    "  /plugin install lead-compact --marketplace doodla/midnight-village"
)


def session() -> str:
    return os.environ.get("CLAUDE_CODE_SESSION_ID", "").strip()


def switch_on(folder: Path) -> int:
    me = session()
    if not me:
        print(
            "CLAUDE_CODE_SESSION_ID is not set, so this is not a Claude Code session's Bash"
            " call. Fix: run tool/lead_mode.py on from the lead's own session."
        )
        return 1
    before = lead_state.holder(folder)
    lead_state.ensure(folder)
    (folder / lead_state.MARKER).write_text(me + "\n")
    if before and before != me:
        print(f"Lead mode moves from session {before} to this one ({me}).\n")
    print(lead_state.context(folder, time.time()))
    print(COMPACT_MOD)
    return 0


def switch_off(folder: Path) -> int:
    (folder / lead_state.MARKER).unlink(missing_ok=True)
    print("Lead mode is off: no hook acts until tool/lead_mode.py on.")
    return 0


def status(folder: Path) -> int:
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
    waiting = lead_state.inbox_size(folder) - lead_state.count_sorted(folder)
    print(f"inbox: {max(waiting, 0)} unsorted.")
    return 0


def mark(folder: Path) -> int:
    print(f"inbox: {lead_state.mark_sorted(folder)} messages marked sorted.")
    return 0


def main(argv: list[str]) -> int:
    commands = {"on": switch_on, "off": switch_off, "status": status, "sorted": mark}
    if len(argv) != 2 or argv[1] not in commands:
        print(__doc__.strip().splitlines()[-1])
        return 2
    return commands[argv[1]](lead_state.lead_dir())


if __name__ == "__main__":
    sys.exit(main(sys.argv))
