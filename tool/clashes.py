"""The other pieces not yet in main, and the ones this branch cannot be joined with.

Reads only: `git merge-tree` joins two commits without a branch or a work tree. `just
handover` says the clashes before the review and `just brief` on a branch with commits,
so two pieces that change the same lines hear of it before GitHub's machines are spent.
It never stops anything: what could not be compared is said, in one line.

A piece is an open pull request of this repository, or a branch pushed in the last day
without one. Left out: a branch whose pull request is merged or closed (joined by squash it
still looks unmerged), files that clash with main already (each branch's own trouble), and
files a tool makes (made again, not merged).
"""

import re
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Any

import handover_github
from change_base import MAIN

SECONDS = 10
RECENT = 24 * 3600
MADE = re.compile(r"\.(g|freezed)\.dart$|\.png$|^contract_samples/")
NEWEST = "--sort=-committerdate"
FILES = 4  # named for one piece
LOOSE = 3  # branches without a pull request
NOT_COMPARED = "clashes with other pieces: not compared ({})"


def said(root: Path) -> list[str]:
    """`lines`, in a process of its own: over after SECONDS, and no error of it is ours."""
    command = [sys.executable, str(Path(__file__).resolve()), str(root)]
    why = f"it took over {SECONDS} s"
    try:
        done = subprocess.run(command, capture_output=True, text=True, timeout=SECONDS)
        if done.returncode == 0:
            return done.stdout.splitlines()
        why = (done.stderr.strip().splitlines() or ["no reason given"])[-1][:120]
    except subprocess.TimeoutExpired:
        pass
    return [NOT_COMPARED.format(why)]


class Silent(Exception):
    """GitHub or git gave no answer: nothing was compared, which is not "no clash"."""


def git(root: Path, *arguments: str, ok=(0,)) -> subprocess.CompletedProcess:
    command = ["git", "-C", str(root), *arguments]
    done = subprocess.run(command, capture_output=True, text=True)
    if done.returncode not in ok:
        raise Silent(f"git {arguments[0]}: {done.stderr.strip()[:120]}")
    return done


def pieces(root: Path, ask=handover_github.api) -> dict[str, tuple[str, str]]:
    """{commit: (branch, "#7 " or "")}: every piece under way, as origin has it now."""
    pulls = {}
    try:
        for state in ("closed", "open"):  # an open one counts over a closed one
            asked = f"pulls?state={state}&sort=updated&direction=desc&per_page=100"
            answer: Any = ask(asked)
            for pull in answer:
                pulls[pull["head"]["sha"]] = (state, pull["number"])
    except (handover_github.Doubt, KeyError, TypeError) as error:
        raise Silent(str(error)[:120]) from error
    form = "--format=%(objectname) %(committerdate:unix) %(refname:lstrip=3)"
    where = f"refs/remotes/{MAIN.split('/', 1)[0]}"
    listed = git(root, "for-each-ref", form, "--no-merged", MAIN, NEWEST, where).stdout
    found = {}
    for line in listed.splitlines():
        commit, at, branch = line.split(" ", 2)
        state, number = pulls.get(commit, ("", 0))
        if state == "open":
            found[commit] = (branch, f"#{number} ")
        elif state or branch.startswith("release/"):  # the release's own trains
            continue
        elif time.time() - int(at) < RECENT:
            found.setdefault(commit, (branch, ""))
    return found


def between(root: Path, one: str, other: str) -> set[str]:
    """The files in which two commits cannot be joined."""
    asked = ("merge-tree", "--write-tree", "--name-only", "--no-messages", one, other)
    done = git(root, *asked, ok=(0, 1))
    return {f for f in done.stdout.splitlines()[1:] if f} if done.returncode else set()


def lines(root: Path, ask=handover_github.api) -> list[str]:
    """One line for each piece this branch clashes with: the open pull requests, those only
    in documents last, then the newest branches without one."""
    try:
        git(root, "fetch", "--quiet", "--no-tags", "--prune", "origin")
        head = git(root, "rev-parse", "HEAD").stdout.strip()
        others = pieces(root, ask)
        own = between(root, head, MAIN)

        def files(commit: str) -> list[str]:
            if git(root, "merge-base", head, commit, ok=(0, 1)).returncode:
                return []  # no history in common: git cannot join them
            both = between(root, head, commit) - own
            both = both and both - between(root, commit, MAIN)
            return sorted(f for f in both if not MADE.search(f))

        with ThreadPoolExecutor(4) as pool:
            found = list(zip(others.values(), pool.map(files, others), strict=True))
    except Silent as why:
        return [NOT_COMPARED.format(why)]
    pulls, loose = [], []
    for (branch, number), names in found:
        if names:
            more = f" and {len(names) - FILES} more" if len(names) > FILES else ""
            said = f"clashes with {number}{branch} in {', '.join(names[:FILES])}{more}"
            (pulls if number else loose).append((only_papers(names), said))
    said = [text for _, text in sorted(pulls)] + [text for _, text in loose[:LOOSE]]
    if loose[LOOSE:]:
        said.append(f"clashes with {len(loose) - LOOSE} older branches without one")
    return said


def only_papers(names: list[str]) -> bool:
    return all(name.endswith(".md") for name in names)


def touching(root: Path, files: set[str], ask=handover_github.api) -> dict:
    """{"#7 branch": the files of `files` it changes}, for every piece under way."""
    git(root, "fetch", "--quiet", "--no-tags", "--prune", "origin")
    head = git(root, "rev-parse", "HEAD").stdout.strip()
    found = {}
    for commit, (branch, number) in pieces(root, ask).items():
        if commit != head:
            changed = git(
                root, "diff", "--name-only", f"{MAIN}...{commit}", ok=(0, 128)
            )
            both = sorted(files & set(changed.stdout.split()))
            if both:
                found[f"{number}{branch}"] = both
    return found


if __name__ == "__main__":
    for each in lines(Path(sys.argv[1])):
        print(each)
