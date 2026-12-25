"""Whether a command merges a pull request into main past `just release`.

`just release --merge` is the one way in: it keeps the turns (a merge while main is still
checking the last one cuts that off) and says how the change goes live. So the Bash guard
(git_guard.py) refuses the merge call typed by hand, and names the command to run instead:

- `gh pr merge <N>`;
- a PUT to `pulls/<N>/merge`, or to turn auto-merge on, by `gh api` or `curl`.

Reading (`pulls/<N>/merge` without a PUT asks whether it was merged) goes on, and so does a
merge into another branch than main (a spec's own branch): the guard asks GitHub which one it
is, and refuses when it gets no answer. `just release` and `just revert-release` are not read
here at all: they are the ways that are wanted.
"""

import re
import subprocess

from push_rules import time_for

CALLERS = {"gh", "curl"}
# no `.*` in front: it would read a long line again from every place in it
MERGE = re.compile(
    r"(?:(repos/[\w.-]+/[\w.-]+)/|/|^)pulls/([^/?]+)/(?:merge|ccr/auto_merge)/?(?:[?>&]|$)"
)
PUT = re.compile(r"(?:-X=?|--method=|--request=|-[a-zA-Z]*X)?PUT", re.IGNORECASE)
HERE = "repos/{owner}/{repo}"  # gh fills in this clone's own


def base_of(repo: str, number: str) -> str:
    """The branch the pull request goes into ('' when GitHub does not say)."""
    if not number.isdigit():
        return ""
    try:
        got = subprocess.run(
            ["gh", "api", f"{repo}/pulls/{number}", "--jq", ".base.ref"],
            capture_output=True,
            text=True,
            timeout=time_for(10),
        )
    except (OSError, subprocess.SubprocessError):
        return ""
    return got.stdout.strip() if got.returncode == 0 else ""


def pr_merge(args: list[str]) -> tuple[str, str] | None:
    """(repository, number) of a `gh pr merge`, or None when it is another call."""
    words, repo, i = [], HERE, 0
    while i < len(args):
        if args[i] in ("-R", "--repo"):
            repo = "repos/" + "".join(args[i + 1 : i + 2])
            i += 1
        elif not args[i].startswith("-"):
            words.append(args[i])
        i += 1
    if words[:2] != ["pr", "merge"] or {"--help", "-h", "--disable-auto"} & set(args):
        return None
    return repo, next((w for w in words if w.isdigit()), "")


def merge_by_hand(name: str, args: list[str]) -> str:
    """Why this `gh` or `curl` call (the words after its name) is refused, or ''."""
    asked = pr_merge(args) if name == "gh" else None
    if not asked and any(PUT.fullmatch(a) for a in args):
        found = next((m for a in args if (m := MERGE.search(a))), None)
        asked = (found[1] or HERE, found[2]) if found else None
    if not asked or base_of(*asked) not in ("", "main"):
        return ""
    number = asked[1] if asked[1].isdigit() else "<N>"
    return (
        f"a merge into main goes through the release tool: `just release --merge {number}`."
        " It keeps the turns and says how the change goes live. If it refuses, do what it"
        " says; do not merge around it. To undo a release: `just revert-release <N>`, then"
        " merge that pull request with the tool too. (Into a spec's own branch: type the"
        " pull request's number itself, so that its branch can be looked up.)"
    )
