#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
"""Keeps a builder's conversation small. A builder is an agent whose definition
(.claude/agents/*.md) sets `autoCompactWindow`; the lead and every other agent are left alone.

    builder_context.py compact   PreCompact: what the summary keeps and drops, with the
                                 branch and the diff from where it left main added here
    builder_context.py read      PreToolUse Read: a whole-file read of a file over CAP lines
                                 gets lines 1 to CAP and a note saying how to read the rest

A read stays whole when it names a range (offset, limit, pages), or reads an instruction
file (any CLAUDE.md), a spec (docs/specs/), an agent or skill definition, a hand-over or
review file (a `.md` with one of those words in its path or a hand-over's
first line), an image or a binary file. It never allows or refuses: it only narrows the
read and says so. Any fault stays silent, so the call goes on as asked.
"""

import json
import os
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "guardrails"))
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tool"))
import itertools

from agent_defs import repo_agents

from change_base import MAIN

BEGAN = time.monotonic()
CAP = 150
PATIENCE = 12  # seconds for all of git's answers: settings.json gives the hook 15
UNKNOWN = "(not known: git did not answer in time)"
DIFF_LINES = 40
NEW_FILES = 40
LINE_CHARS = 200
WHOLE_SUFFIXES = {
    ".png", ".jpg", ".jpeg", ".gif", ".webp", ".bmp", ".svg", ".ico", ".pdf", ".ipynb",
}  # fmt: skip
HAND_OVER_MARKS = ("**READY", "**NOT READY")

KEEP = """Summary instructions for this builder's compaction.
Keep, in short lines:
- the piece and its done-when, as the brief and the task gave them;
- the branch and the worktree;
- the files edited so far, and what each change was for;
- failures still open, each with the command that shows it;
- the hand-over file's path and whether `just handover` has run;
- the next step.
Drop file contents and command output: read again what you need, a range at a time."""


def builder(hook: dict) -> bool:
    kind = hook.get("agent_type")
    if not kind:
        return False
    return bool(repo_agents(hook).get(kind, {}).get("autoCompactWindow"))


def git(cwd: str, *args: str) -> str:
    """What git says, or UNKNOWN: one slow answer must not cost the rest of the summary."""
    left = BEGAN + PATIENCE - time.monotonic()
    try:
        done = subprocess.run(
            ["git", "-C", cwd, *args],
            capture_output=True,
            text=True,
            timeout=max(0.1, left),
        )
    except subprocess.TimeoutExpired:
        return UNKNOWN
    return done.stdout.strip() if done.returncode == 0 else ""


def compact(hook: dict) -> str:
    cwd = hook.get("cwd") or os.getcwd()
    top = git(cwd, "rev-parse", "--show-toplevel")
    branch = git(cwd, "branch", "--show-current") or "(no branch)"
    left = git(cwd, "merge-base", MAIN, "HEAD")
    stat = git(cwd, "diff", "--stat", left).splitlines() if left else []
    if len(stat) > DIFF_LINES:
        stat = [
            *stat[: DIFF_LINES - 1],
            f" ... {len(stat) - DIFF_LINES} more",
            stat[-1],
        ]
    stat = [line[:LINE_CHARS] for line in stat]
    if UNKNOWN in (left, *stat):
        stat = [UNKNOWN]
    elif not left:
        stat = [f"({MAIN} not found, so no base to compare with)"]
    elif not stat:
        stat = [f"(no change from {MAIN})"]
    porcelain = git(cwd, "status", "--porcelain", "--untracked-files=all")
    new = [x[3:] for x in porcelain.splitlines() if x.startswith("?? ")]
    if porcelain == UNKNOWN:
        new = [UNKNOWN]
    if len(new) > NEW_FILES:
        new = [*new[:NEW_FILES], f"... {len(new) - NEW_FILES} more"]
    new = [line[:LINE_CHARS] for line in new]
    facts = [
        "",
        "Facts to carry over as they are:",
        f"- worktree: {cwd if top in ('', UNKNOWN) else top}",
        f"- branch: {branch}",
        f"- `git diff --stat` from where it left {MAIN}:",
        *(f"    {line}" for line in stat),
        *(
            ["- new files, not committed yet:", *(f"    {n}" for n in new)]
            if new
            else []
        ),
    ]
    return KEEP + "\n" + "\n".join(facts)


def stays_whole(path: Path) -> bool:
    parts = [p.lower() for p in path.parts]
    name = path.name.lower()
    if name == "claude.md" or path.suffix.lower() in WHOLE_SUFFIXES:
        return True
    if any(a == "docs" and b == "specs" for a, b in itertools.pairwise(parts)):
        return True
    if any(
        a == ".claude" and b in ("agents", "skills")
        for a, b in itertools.pairwise(parts)
    ):
        return True
    marked = ("handover", "hand-over", "review")
    return path.suffix.lower() == ".md" and any(w in p for p in parts for w in marked)


def lines_of(path: Path) -> int | None:
    """The file's line count, or None for one that is not plain text or cannot be read."""
    try:
        data = path.read_bytes()
    except OSError:
        return None
    if b"\0" in data[:8192]:
        return None
    first = data.split(b"\n", 1)[0].decode("utf-8", "replace")
    if first.startswith(HAND_OVER_MARKS):
        return None
    return data.count(b"\n") + (0 if data.endswith(b"\n") or not data else 1)


def read(hook: dict) -> dict | None:
    asked = hook.get("tool_input") or {}
    if hook.get("tool_name") != "Read" or {"offset", "limit", "pages"} & set(asked):
        return None
    path = Path(str(asked.get("file_path", "")))
    if not path.is_absolute() or stays_whole(path):
        return None
    count = lines_of(path)
    if count is None or count <= CAP:
        return None
    return {
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "updatedInput": {**asked, "limit": CAP},
            "additionalContext": (
                f"{path.name}: this file has {count} lines; you got 1 to {CAP}; "
                "read a range with offset and limit."
            ),
        }
    }


def main(argv: list[str]) -> int:
    try:
        hook = json.load(sys.stdin)
        if not builder(hook):
            return 0
        if argv == ["compact"]:
            print(compact(hook))
        elif argv == ["read"]:
            out = read(hook)
            if out:
                print(json.dumps(out))
    except (
        OSError,
        ValueError,
        TypeError,
        AttributeError,
        subprocess.SubprocessError,
    ) as e:
        print(f"builder_context: {type(e).__name__}: {e}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
