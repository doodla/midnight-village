"""The other pieces not yet in main, and the ones this branch cannot be joined with.

Reads only: `git merge-tree` joins two commits without a branch or a work tree. `just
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
from collections.abc import Iterator
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Any, NamedTuple

import handover_github
from change_base import MAIN

SECONDS = 10
RECENT = 24 * 3600
MADE = re.compile(r"\.(g|freezed)\.dart$|\.png$|^contract_samples/")
NEWEST = "--sort=-committerdate"
FILES = 4  # named for one piece
LOOSE = 3  # branches without a pull request
PAGES = 5  # of GitHub's list, 100 pull requests each


def said(root: Path) -> list[str]:
    """The clashes of this branch, a line each (`lines`)."""
    try:
        return in_time("lines", root)
    except Silent as why:
        return [f"clashes with other pieces: not compared ({why})"]


def touching(root: Path, files: set[str]) -> dict[str, list[str]]:
    """{piece under way: the files of `files` it changes} (`changing`)."""
    try:
        return in_time("changing", root, *sorted(files))
    except Silent as why:
        return {"not known, nothing was compared": [str(why)]}


def in_time(what: str, root: Path, *names: str):
    """The answer of a process of its own: over after SECONDS, whatever does not answer."""
    command = [sys.executable, str(Path(__file__).resolve()), what, str(root), *names]
    pipe = subprocess.PIPE
    with subprocess.Popen(
        command, stdout=pipe, stderr=pipe, text=True, start_new_session=True
    ) as run:
        try:
            out, wrong = run.communicate(timeout=SECONDS)
        except subprocess.TimeoutExpired as slow:
            # its git too, which holds the pipes open
            os.killpg(run.pid, signal.SIGKILL)
            raise Silent(f"it took over {SECONDS} s") from slow
    if run.returncode:
        raise Silent((wrong.strip().splitlines() or ["no reason given"])[-1][:120])
    return json.loads(out)


class Silent(Exception):
    """GitHub or git gave no answer: nothing was compared."""


def git(root: Path, *arguments: str, ok=(0,)) -> subprocess.CompletedProcess:
    command = ["git", "-C", str(root), *arguments]
    done = subprocess.run(command, capture_output=True, text=True)
    if done.returncode not in ok:
        why = (done.stderr.strip().splitlines() or ["no reason given"])[0]
        raise Silent(f"git {arguments[0]}: {why[:120]}")
    return done


def names(done: subprocess.CompletedProcess) -> list[str]:
    return [name for name in done.stdout.split("\0") if name]


def listed(state: str, ask) -> Iterator[Any]:
    """GitHub's pull requests, newest first: all the open ones, and the closed ones as far
    back as a branch without one counts."""
    since = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - RECENT))
    for page in range(1, PAGES + 1):
        asked = f"pulls?state={state}&sort=updated&direction=desc&per_page=100"
        some: Any = ask(f"{asked}&page={page}")
        yield from some
        if len(some) < 100 or (state == "closed" and some[-1]["updated_at"] < since):
            return


class Pieces(NamedTuple):
    found: dict[str, str]  # {commit: "#7 branch" or "branch"}, the newest first
    unread: list[str]  # open pull requests with no such commit here (a fork's)


def pieces(root: Path, ask) -> Pieces:
    """Every other piece under way, as origin has it now."""
    git(root, "fetch", "--quiet", "--no-tags", "--prune", "origin")
    mine = git(root, "rev-parse", "--abbrev-ref", "HEAD").stdout.strip()
    pulls: dict[str, tuple[str, int]] = {}
    try:
        for state in ("closed", "open"):  # an open one counts over a closed one
            for pull in listed(state, ask):
                pulls[pull["head"]["sha"]] = (state, pull["number"])
    except (handover_github.Doubt, KeyError, TypeError) as error:
        raise Silent(str(error)[:120]) from error
    form = "--format=%(objectname) %(committerdate:unix) %(refname:lstrip=3)"
    where = f"refs/remotes/{MAIN.split('/', 1)[0]}"
    refs = git(root, "for-each-ref", "--format=%(objectname)", where).stdout.split()
    listing = git(root, "for-each-ref", form, "--no-merged", MAIN, NEWEST, where).stdout
    found: dict[str, str] = {}
    for line in listing.splitlines():
        commit, at, branch = line.split(" ", 2)
        state, number = pulls.get(commit, ("", 0))
        if branch == mine:
            continue
        if state == "open":
            found[commit] = f"#{number} {branch}"
        elif state or branch.startswith("release/"):  # the release's own trains
            continue
        elif time.time() - int(at) < RECENT:
            found.setdefault(commit, branch)
    return Pieces(
        found,
        [
            f"#{number}"
            for commit, (state, number) in pulls.items()
            if state == "open" and commit not in refs
        ],
    )


def between(root: Path, one: str, other: str) -> set[str]:
    """The files in which two commits cannot be joined."""
    asked = ("merge-tree", "--write-tree", "--name-only", "--no-messages", "-z")
    done = git(root, *asked, one, other, ok=(0, 1))
    return set(names(done)[1:]) if done.returncode else set()


def lines(root: Path, ask=handover_github.api) -> list[str]:
    """One line for each piece this branch clashes with: the open pull requests, those only
    in documents last, then the newest branches without one."""
    others, unread = pieces(root, ask)
    own = between(root, "HEAD", MAIN)

    def files(commit: str) -> list[str] | None:
        if git(root, "merge-base", "HEAD", commit, ok=(0, 1)).returncode:
            return None  # a checkout with only the newest history does not reach theirs
        both = between(root, "HEAD", commit) - own
        both = both and both - between(root, commit, MAIN)
        return sorted(f for f in both if not MADE.search(f))

    with ThreadPoolExecutor(4) as pool:
        found = list(zip(others.values(), pool.map(files, others), strict=True))
    pulls, loose = [], []
    for piece, clashing in found:
        if clashing:
            left = len(clashing) - FILES
            more = f" and {left} more" if left > 0 else ""
            text = f"clashes with {piece} in {', '.join(clashing[:FILES])}{more}"
            (pulls if piece[0] == "#" else loose).append((only_papers(clashing), text))
        elif clashing is None:
            unread.append(piece)
    said = [text for _, text in sorted(pulls)] + [text for _, text in loose[:LOOSE]]
    if loose[LOOSE:]:
        said.append(f"clashes with {len(loose) - LOOSE} older branches without one")
    if unread:
        said.append(f"not compared, their history is not here: {', '.join(unread)}")
    return said


def only_papers(files: list[str]) -> bool:
    return all(name.endswith(".md") for name in files)


def changing(root: Path, *files: str, ask=handover_github.api) -> dict:
    """{"#7 branch": the files of `files` it changes}, for every piece under way."""
    others, unread = pieces(root, ask)
    found = {}
    for commit, piece in others.items():
        asked = ("diff", "--name-only", "-z", f"{MAIN}...{commit}")
        changed = git(root, *asked, ok=(0, 128))
        if changed.returncode:
            unread.append(piece)
        elif both := sorted(set(files) & set(names(changed))):
            found[piece] = both
    if unread:
        found["not compared, their history is not here"] = unread
    return found


if __name__ == "__main__":
    what, where, *rest = sys.argv[1:]
    try:
        print(
            json.dumps({"lines": lines, "changing": changing}[what](Path(where), *rest))
        )
    except Silent as why:
        sys.exit(str(why))
