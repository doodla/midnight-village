#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
"""What a change was built on: the one answer every "what did this change do?" check
compares with. Every tool asks here; a tool that names main itself takes `MAIN` from
here (test_change_base.py fails one that writes it out).

Not "main as it is now". Main moves while a check runs, and a branch may be behind
it: compared with today's main, everything main gained since looks like something
this change removed (a guard another pull request edited looked edited here, and a
check failed for a change that never touched it).

- The branch it is built on (`base_ref`): on GitHub's checkout of a pull request, its
  target (main or a spec branch). Anywhere else, the spec branch it is a ticket of
  (`cut_from`), else main.
- The commit (`change_base`): on GitHub's checkout GitHub merged the branch into its
  target; that merge's first parent, fetched if the checkout is shallow. A pull request
  whose head is main itself carries main: nothing in it is its own. Anywhere else: where
  the branch left that branch (the merge base). A shallow checkout is deepened, a
  bounded number of commits, until the merge base is found; past that it stops with
  what to do, never the branch's tip (everything the branch lacks would look removed).

usage: tool/change_base.py [<ref> | --main]   prints the commit, or nothing
       tool/change_base.py --ref               prints the branch it is built on
"""

import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MAIN = "origin/main"
SPECS = "refs/remotes/origin/spec/"
DEEPEN = (64, 448, 3584)


class NotHere(SystemExit):
    """The history that says what a change is built on is not in this checkout."""


def _git(root: Path, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["git", "-C", str(root), *args], capture_output=True, text=True
    )


def _has(root: Path, ref: str) -> bool:
    return (
        _git(root, "rev-parse", "-q", "--verify", f"{ref}^{{commit}}").returncode == 0
    )


def _on_pull_request() -> bool:
    return os.environ.get("GITHUB_EVENT_NAME") == "pull_request"


def _target(root: Path, head: str) -> str | None:
    """The pull request's target as a ref, for the checkout GitHub made of it only (its
    workspace, at HEAD): any other repository or commit is answered from git."""
    name, workspace = (
        os.environ.get("GITHUB_BASE_REF"),
        os.environ.get("GITHUB_WORKSPACE"),
    )
    if not (_on_pull_request() and name and workspace and head == "HEAD"):
        return None
    github_made_it = Path(workspace).resolve() == Path(root).resolve()
    return f"origin/{name}" if github_made_it else None


def _parents(root: Path) -> list[str]:
    """HEAD's parents, read from the commit itself (a shallow checkout hides parents
    from `git log`, not from the object)."""
    raw = _git(root, "cat-file", "-p", "HEAD").stdout
    return [
        line.split()[1]
        for line in raw.split("\n\n", 1)[0].splitlines()
        if line.startswith("parent ")
    ]


def _fetched(root: Path, commit: str) -> str | None:
    if not _has(root, commit):
        _git(root, "fetch", "-q", "--no-tags", "--depth=1", "origin", commit)
    return commit if _has(root, commit) else None


def _built_on(root: Path) -> str | None:
    """First parent of GitHub's merge commit."""
    parents = _parents(root)
    return _fetched(root, parents[0]) if len(parents) == 2 else None


def last_parent(root: Path = ROOT) -> str | None:
    """What HEAD's own commit was built on: on main, the main its last merge left."""
    parents = _parents(root)
    return _fetched(root, parents[0]) if parents else None


def _branch(ref: str) -> tuple[str, str]:
    remote, _, branch = ref.partition("/")
    return remote, branch


def fetch(root: Path, ref: str, *, fresh: bool = False) -> None:
    """Make `origin/<branch>` present: shallowly when it is missing, whole when `fresh`
    asks for the remote's newest (a stale copy blames main's news on the change). Only
    a shallow checkout (GitHub's) fetches shallowly: in a whole clone a shallow fetch
    would cut the history the merge base is found in."""
    remote, branch = _branch(ref)
    if not branch or (_has(root, ref) and not fresh):
        return
    shallow = (
        _git(root, "rev-parse", "--is-shallow-repository").stdout.strip() == "true"
    )
    depth = ["--depth=1"] if shallow and not fresh else []
    _git(
        root,
        "fetch",
        "-q",
        "--no-tags",
        *depth,
        remote,
        f"+refs/heads/{branch}:refs/remotes/{remote}/{branch}",
    )


def _merge_base(root: Path, a: str, b: str) -> str | None:
    found = _git(root, "merge-base", a, b)
    return (
        found.stdout.strip() if found.returncode == 0 and found.stdout.strip() else None
    )


def _count(root: Path, *revs: str) -> int:
    return int(_git(root, "rev-list", "--count", *revs).stdout.strip() or 0)


def cut_from(root: Path = ROOT, head: str = "HEAD") -> str:
    """The spec branch `head` is a ticket of, else MAIN.

    `head` is a ticket of spec branch S when it has work of its own S lacks (a commit,
    not a merge, that neither S nor main holds) and it left S on S's own line (where
    they part is a commit S made since it left main, by first parents). Of several, the
    one it left last, then the one that moved least since: a ticket of the outer of two
    nested specs holds none of the inner's work. Two specs at one commit give the same
    commit under either name. So S itself under any name, a branch S took in, the
    branch S was cut from and S plus a merge of main (its release) are compared with
    main."""
    named = _git(root, "rev-parse", "--abbrev-ref", head).stdout.strip()
    nearest, rank = MAIN, None
    specs = _git(
        root, "for-each-ref", "--format=%(refname:short)", SPECS
    ).stdout.split()
    for spec in specs:
        if named in (spec, spec.removeprefix("origin/")):
            continue
        held = [spec, MAIN] if _has(root, MAIN) else [spec]
        own = _git(root, "rev-list", "--no-merges", "-n1", head, "--not", *held)
        at = _merge_base(root, spec, head) if own.stdout.strip() else None
        if not at:
            continue
        left_main = _merge_base(root, MAIN, spec)
        line = _git(
            root,
            "rev-list",
            "--first-parent",
            spec,
            *([f"^{left_main}"] if left_main else []),
        ).stdout.split()
        if at not in line:
            continue
        here = (_count(root, f"{at}..{head}"), _count(root, f"{at}..{spec}"))
        if rank is None or here < rank:
            nearest, rank = spec, here
    return nearest


def base_ref(root: Path = ROOT, head: str = "HEAD") -> str:
    """The branch `head` is built on, as a remote ref (`origin/main`, `origin/spec/<name>`)."""
    target = _target(root, head)
    if target:
        return target
    fetch(root, MAIN)
    return cut_from(root, head)


def _deepened(root: Path, ref: str, head: str) -> str:
    """The merge base of `ref` and `head` in a shallow checkout, fetching more of both.

    Both tips are asked for by commit: a ref already at the remote's tip is left out of
    what fetch asks for, and since git 2.54 `--deepen` deepens only what was asked for,
    so `ref` would stay one commit deep and never meet `head`."""
    if _git(root, "rev-parse", "--is-shallow-repository").stdout.strip() != "true":
        return ref
    remote, branch = _branch(ref)
    tips = [_git(root, "rev-parse", rev).stdout.strip() for rev in (ref, head)]
    for more in DEEPEN:
        _git(
            root,
            "fetch",
            "-q",
            "--no-tags",
            f"--deepen={more}",
            remote,
            f"+refs/heads/{branch}:refs/remotes/{remote}/{branch}",
            *tips,
        )
        found = _merge_base(root, ref, head)
        if found:
            return found
    raise NotHere(
        f"tool/change_base.py: {ref} and {head} share no commit within {sum(DEEPEN)}"
        " commits of each in this shallow checkout, so what this change is built on is"
        " not known. Fix: `git fetch --unshallow origin`, then run it again."
    )


def change_base(
    root: Path = ROOT, ref: str | None = None, head: str = "HEAD"
) -> str | None:
    """The commit of `ref` (by default the branch it is built on) that `head` was built
    on, or None when there is nothing to compare with."""
    target = _target(root, head)
    if target and ref in (None, target):
        if os.environ.get("GITHUB_HEAD_REF") == _branch(MAIN)[1]:
            return _git(root, "rev-parse", "HEAD").stdout.strip()
        built_on = _built_on(root)
        if built_on:
            return built_on
    ref = ref or base_ref(root, head)
    fetch(root, ref)
    if not _has(root, ref):
        return None
    return _merge_base(root, ref, head) or _deepened(root, ref, head)


if __name__ == "__main__":
    asked = sys.argv[1:2]
    if asked == ["--ref"]:
        print(base_ref(ROOT))
        sys.exit(0)
    found = change_base(ROOT, MAIN if asked == ["--main"] else (asked or [None])[0])
    if found:
        print(found)
