#!/usr/bin/env python3
"""What a change was built on: the one answer every "what did this change do?" check
compares with. Every tool asks here; a tool that names main itself takes `MAIN` from
here (test_change_base.py fails one that writes it out).

Not "main as it is now". Main moves while a check runs, and a branch may be behind
it: compared with today's main, everything main gained since looks like something
this change removed (a guard another pull request edited looked edited here, and a
check failed for a change that never touched it).

- The branch it is built on (`base_ref`): on a pull request, its target (main or a spec
  branch). Anywhere else, the spec branch it was cut from: among `origin/spec/*`, the
  nearest one whose own commits (those main does not hold) it holds. A spec branch main
  has taken in whole is main's now; none means main.
- The commit (`change_base`): on a pull request GitHub checks out a merge of the branch
  into its target. Its first parent is the target it was built on: that commit,
  fetched if the checkout is shallow. Anywhere else: where the branch left that branch
  (the merge base), or the branch itself when the history to work that out is not here.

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


def _target() -> str | None:
    """The pull request's target as a ref, when GitHub says it."""
    name = os.environ.get("GITHUB_BASE_REF")
    return f"origin/{name}" if _on_pull_request() and name else None


def _built_on(root: Path) -> str | None:
    """First parent of GitHub's merge commit, read from the commit itself (a shallow
    checkout hides parents from `git log`, not from the object)."""
    raw = _git(root, "cat-file", "-p", "HEAD").stdout
    parents = [
        line.split()[1]
        for line in raw.split("\n\n", 1)[0].splitlines()
        if line.startswith("parent ")
    ]
    if len(parents) != 2:
        return None
    first = parents[0]
    if not _has(root, first):
        _git(root, "fetch", "-q", "--no-tags", "--depth=1", "origin", first)
    return first if _has(root, first) else None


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


def cut_from(root: Path = ROOT, head: str = "HEAD") -> str:
    """The spec branch `head` was cut from, the nearest when several hold it, else MAIN.
    A spec branch is never its own base: on it, it is compared with main."""
    named = _git(root, "rev-parse", "--abbrev-ref", head).stdout.strip()
    in_main = _merge_base(root, MAIN, head)
    nearest, distance = MAIN, None
    specs = _git(
        root, "for-each-ref", "--format=%(refname:short)", SPECS
    ).stdout.split()
    for spec in specs:
        if named in (spec, spec.removeprefix("origin/")):
            continue
        at = _merge_base(root, spec, head)
        if not at:
            continue
        if (
            in_main
            and _git(root, "merge-base", "--is-ancestor", at, in_main).returncode == 0
        ):
            continue
        far = int(
            _git(root, "rev-list", "--count", f"{at}..{head}").stdout.strip() or 0
        )
        if distance is None or far < distance:
            nearest, distance = spec, far
    return nearest


def base_ref(root: Path = ROOT, head: str = "HEAD") -> str:
    """The branch `head` is built on, as a remote ref (`origin/main`, `origin/spec/<name>`)."""
    target = _target()
    if target:
        return target
    fetch(root, MAIN)
    return cut_from(root, head)


def change_base(
    root: Path = ROOT, ref: str | None = None, head: str = "HEAD"
) -> str | None:
    """The commit of `ref` (by default the branch it is built on) that `head` was built
    on, or None when there is nothing to compare with."""
    if _on_pull_request() and ref in (None, _target() or ref):
        built_on = _built_on(root)
        if built_on:
            return built_on
    ref = ref or base_ref(root, head)
    fetch(root, ref)
    if not _has(root, ref):
        return None
    return _merge_base(root, ref, head) or ref


if __name__ == "__main__":
    asked = sys.argv[1:2]
    if asked == ["--ref"]:
        print(base_ref(ROOT))
        sys.exit(0)
    found = change_base(ROOT, MAIN if asked == ["--main"] else (asked or [None])[0])
    if found:
        print(found)
