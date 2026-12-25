"""The other pieces not yet in main, and the ones this branch cannot be joined with.

It changes no branch and no file: it fetches, and `git merge-tree` joins two commits
without a work tree. `just
handover` says the clashes before the review and `just brief` on a branch with commits,
so two pieces that change the same lines hear of it before GitHub's machines are spent.
It never stops anything, and is over within SECONDS: what could not be compared is said,
in one line, and is never "no clash".

A piece is an open pull request of this repository, or a branch pushed in the last day
without one. Left out: a branch whose pull request is merged or closed (joined by squash it
still looks unmerged), files that clash with main already (each branch's own trouble), and
files a tool makes (made again, not merged).
"""

import json
import os
import re
import signal
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from pathlib import Path
from typing import Any, NamedTuple

import handover_github
from change_base import MAIN

SECONDS = 10
RECENT = 24 * 3600
MADE = re.compile(r"\.(g|freezed)\.dart$|\.png$|^contract_samples/")
FILES = 4  # named for one piece
ASKED = 100  # pull requests, the newest, open and closed


class Others(NamedTuple):
    clashes: list[str]  # a line each
    changed: dict[str, list[str]]  # {"#7 branch" or "branch": its files}


class Silent(Exception):
    """GitHub or git gave no answer: nothing was compared."""


def others(root: Path) -> Others:
    """`compare`, by a process of its own that ends by itself after SECONDS, its git too:
    also when this one is stopped first."""
    command = [sys.executable, str(Path(__file__).resolve()), str(root), str(SECONDS)]
    done = subprocess.run(
        command, capture_output=True, text=True, start_new_session=True
    )
    if done.returncode == 0:
        return Others(*json.loads(done.stdout))
    why = (done.stderr.strip().splitlines() or [f"it took over {SECONDS} s"])[-1][:120]
    return Others(
        [f"clashes with other pieces: not compared ({why})"], {f"not known ({why})": []}
    )


def git(root: Path, *arguments: str, ok=(0,)) -> subprocess.CompletedProcess:
    command = ["git", "-C", str(root), *arguments]
    done = subprocess.run(command, capture_output=True, text=True, errors="replace")
    if done.returncode not in ok:
        why = (done.stderr.strip().splitlines() or ["no reason given"])[0]
        raise Silent(f"git {arguments[0]}: {why[:120]}")
    return done


def names(done: subprocess.CompletedProcess) -> list[str]:
    return [name for name in done.stdout.split("\0") if name]


def pieces(root: Path, ask) -> tuple[dict[str, str], list[str]]:
    """({commit: "#7 branch" or "branch"}, the newest first, and what was not read)."""
    git(root, "fetch", "--quiet", "--no-tags", "--prune", "origin")
    mine = git(root, "rev-parse", "--abbrev-ref", "HEAD").stdout.strip()
    pulls, since = {}, time.time() - RECENT
    some: Any = []
    try:
        for state in ("closed", "open"):  # an open one counts over a closed one
            some = ask(
                f"pulls?state={state}&sort=updated&direction=desc&per_page={ASKED}"
            )
            for pull in some:
                pulls[pull["head"]["sha"]] = (state, pull["number"])
            if state == "closed" and len(some) == ASKED:
                # a branch from before it: closed or not, unknown
                oldest = datetime.fromisoformat(some[-1]["updated_at"])
                since = max(since, oldest.timestamp())
    except (handover_github.Doubt, KeyError, TypeError) as error:
        raise Silent(str(error)[:120]) from error
    form = "%(objectname) %(committerdate:unix) %(refname:lstrip=3)"
    listing = git(
        *(root, "for-each-ref", f"--format={form}", "--no-merged", MAIN),
        *("--sort=-committerdate", f"refs/remotes/{MAIN.split('/', 1)[0]}"),
    )
    found: dict[str, str] = {}
    for line in listing.stdout.splitlines():
        commit, at, branch = line.split(" ", 2)
        state, number = pulls.get(commit, ("", 0))
        if branch == mine:
            continue
        if state == "open":
            found[commit] = f"#{number} {branch}"
        elif not state and not branch.startswith("release/") and int(at) > since:
            found.setdefault(commit, branch)
    past = [f"open pull requests past the newest {ASKED}"]
    return found, past if len(some) == ASKED else []


def between(root: Path, one: str, other: str) -> set[str]:
    """The files in which two commits cannot be joined."""
    asked = ("merge-tree", "--write-tree", "--name-only", "--no-messages", "-z")
    done = git(root, *asked, one, other, ok=(0, 1))
    return set(names(done)[1:]) if done.returncode else set()


def compare(root: Path, ask=handover_github.api) -> Others:
    """The pieces this branch clashes with, those with a pull request first, and the files
    each piece changes."""
    found, unread = pieces(root, ask)
    own = between(root, "HEAD", MAIN)

    def one(commit: str) -> tuple[list[str], list[str]] | None:
        if git(root, "merge-base", "HEAD", commit, ok=(0, 1)).returncode:
            return None  # a checkout with only the newest history does not reach theirs
        both = between(root, "HEAD", commit) - own
        both = both and both - between(root, commit, MAIN)
        changed = git(root, "diff", "--name-only", "-z", f"{MAIN}...{commit}")
        return sorted(f for f in both if not MADE.search(f)), names(changed)

    with ThreadPoolExecutor(4) as pool:
        read = dict(zip(found.values(), pool.map(one, found), strict=True))
    unread += [piece for piece, known in read.items() if known is None]
    known = {piece: both for piece, both in read.items() if both}
    said = []
    for piece in sorted(known, key=lambda name: name[0] != "#"):
        if clashing := known[piece][0]:
            left = len(clashing) - FILES
            more = f" and {left} more" if left > 0 else ""
            said.append(f"clashes with {piece} in {', '.join(clashing[:FILES])}{more}")
    changed = {piece: files for piece, (_, files) in known.items()}
    if unread:
        line = f"not compared: {', '.join(unread)}"
        said, changed = [*said, line], {line: [], **changed}
    return Others(said, changed)


if __name__ == "__main__":
    # SIGTERM: git takes its lock files away before it ends
    signal.signal(signal.SIGALRM, lambda *_: os.killpg(0, signal.SIGTERM))
    signal.alarm(int(sys.argv[2]))
    try:
        print(json.dumps(compare(Path(sys.argv[1]))))
    except Silent as why:
        sys.exit(str(why))
