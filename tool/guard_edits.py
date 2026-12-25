#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""A pull request that edits a guard says so, and why.

A guard is a test that holds a rule for everyone (privacy, votes, roles, sizes,
words, what may import what); a tool and its tests are none (#364). Twice a guard
was loosened for the whole app to get one change through, and nobody saw it go by.
Editing a guard is sometimes right; doing it quietly is not.

A file is a guard when its first lines carry the words `Guard file` in a comment.
There is no list: a new guard joins by carrying the line. The set-up of the tests and the
app's libraries (`NAMED`, tool/protected.py) need their line too, new ones as well: they weigh
on every test and go live beside other changes.

When a change edits a guard (one that already carried the line on the main it was
built on: tool/change_base.py), the pull
request's description must hold a line for it:

    Guards changed
    - type_guard_test.dart: the discussion clock gets its own role, others keep the floor

On a pull request's run a missing line fails the check; anywhere else it prints
what the description will need and passes (`description`, which words_added.py
reads it through too).

usage: tool/guard_edits.py [--base <ref>]
"""

import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
from change_base import base_ref, change_base  # noqa: E402
from protected import NAMED  # noqa: E402

MARK = re.compile(r"^\s*(#|//)\s*Guard file\b", re.M)
NO_GUARDS = ("tool/", ".claude/")
HEAD_LINES = 30
MIN_REASON = 10
NEEDS = (
    "\nThe pull request's description needs a line per guard, saying why it changed:\n\n"
    "Guards changed\n"
)


def git(*args: str) -> str:
    # A changed file may be a picture: never fail on bytes that are not text.
    return subprocess.run(
        ["git", "-C", str(ROOT), *args],
        capture_output=True,
        text=True,
        errors="replace",
        check=True,
    ).stdout


def is_guard(text: str) -> bool:
    return bool(MARK.search("\n".join(text.splitlines()[:HEAD_LINES])))


def edited_guards(base: str) -> list[tuple[str, int, int]]:
    """(path, lines added, lines removed) for each guard on the base this change edits."""
    found = []
    for line in git(
        "-c", "core.quotePath=false", "diff", "--numstat", "--no-renames", base
    ).splitlines():
        added, removed, path = line.split("\t", 2)
        if NAMED.match(path):  # asked first: marked as binary it has no line count
            found.append(
                (path, int(added.strip("-") or 0), int(removed.strip("-") or 0))
            )
            continue
        if added == "-" or path.startswith(NO_GUARDS):
            continue  # a tool, or a binary file (git counts no lines): a guard is text
        try:
            before = git("show", f"{base}:{path}")
        except subprocess.CalledProcessError:
            continue  # new in this change: it joins as a guard, it is not edited
        if is_guard(before):
            found.append((path, int(added or 0), int(removed or 0)))
    return found


def explained(path: str, body: str) -> bool:
    name = re.escape(Path(path).name)
    return bool(
        re.search(rf"^\W*`?{name}`?\s*:\s*\S.{{{MIN_REASON - 1},}}", body, re.M)
    )


NOT_GIVEN = (
    "this step is not given the description."
    " Fix: its env needs `PR_BODY: ${{ github.event.pull_request.body }}`"
)


def description(env=None) -> tuple[str | None, str]:
    """(the pull request's description, what kept it from this step). A pull request's
    run (GitHub's `pull_request` event) is judged by `PR_BODY`; a step not given it reads
    an empty one and says NOT_GIVEN. A GitHub run of any other event has none (None): its
    changes came through pull requests that were read. Anywhere else `PR_BODY` stands for
    it when set. None: a missing line is said, never failed."""
    env = os.environ if env is None else env
    event = env.get("GITHUB_EVENT_NAME")
    if event == "pull_request":
        return env.get("PR_BODY", ""), "" if "PR_BODY" in env else NOT_GIVEN
    return (env.get("PR_BODY") if event is None else None), ""


def main(argv: list[str]) -> int:
    wanted = argv[argv.index("--base") + 1] if "--base" in argv else None
    base = change_base(ROOT, wanted)
    if base is None:
        print(
            f"guard edits: no {wanted or base_ref(ROOT)} to compare with; nothing checked."
        )
        return 0
    guards = edited_guards(base)
    if not guards:
        print("guard edits: no guard file is edited.")
        return 0
    body, unread = description()
    missing = []
    for path, added, removed in guards:
        said = body is not None and explained(path, body)
        print(
            f"guard edited: {path} (+{added} -{removed}){'' if said else '  <- needs its line'}"
        )
        if not said:
            missing.append(path)
    if not missing:
        return 0
    if body is None:
        print(
            NEEDS
            + "".join(f"- {Path(p).name}: <why, in a sentence>\n" for p in missing)
        )
        print("(no pull request's description here: a reminder, not a failure)")
        return 0
    if os.environ.get("GITHUB_ACTIONS"):
        # shown on the run's own page, above the log
        for path in missing:
            print(
                f"::error file={path},title=Guard edited without its line::Add under"
                f" 'Guards changed' in the pull request's description: - {Path(path).name}:"
                " <why, in a sentence>"
            )
    # last, where a reader of a failed step looks
    print(
        NEEDS
        + "".join(f"- {Path(p).name}: <why, in a sentence>\n" for p in missing)
        + "\nA guard holds a rule for the whole app: say why it moves. Editing the"
        " description runs this check again." + (f"\nBut {unread}" if unread else ""),
        file=sys.stderr,
    )
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
