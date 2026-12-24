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

CALLERS = {"gh", "curl"}
MERGE = re.compile(
    r"(?:(repos/[\w.-]+/[\w.-]+)|.*)/pulls/([^/?]+)/(?:merge|ccr/auto_merge)/?(?:\?|$)"
)
PUT = re.compile(r"(?:-X|--method=|--request=|-[a-zA-Z]*X)?PUT", re.IGNORECASE)


def base_of(repo: str, number: str) -> str:
    """The branch the pull request goes into ('' when GitHub does not say)."""
    if not number.isdigit():
        return ""
    try:
        got = subprocess.run(
            ["gh", "api", f"{repo}/pulls/{number}", "--jq", ".base.ref"],
            capture_output=True,
            text=True,
            timeout=10,
        )
    except (OSError, subprocess.SubprocessError):
        return ""
    return got.stdout.strip() if got.returncode == 0 else ""


def merge_by_hand(name: str, args: list[str]) -> str:
    """Why this `gh` or `curl` call (the words after its name) is refused, or ''."""
    if name == "gh" and [a for a in args if not a.startswith("-")][:2] == [
        "pr",
        "merge",
    ]:
        number = next((a for a in args if a.isdigit()), "<N>")
    else:
        found = next((m for a in args if (m := MERGE.search(a))), None)
        if not found or not any(PUT.fullmatch(a) for a in args):
            return ""
        repo, number = found.groups()
        if base_of(repo or "repos/{owner}/{repo}", number) not in ("", "main"):
            return ""
        number = number if number.isdigit() else "<N>"
    return (
        f"a merge into main goes through the release tool: `just release --merge {number}`."
        " It keeps the turns and says how the change goes live. If it refuses, do what it"
        " says; do not merge around it. To undo a release: `just revert-release <N>`, then"
        " merge that pull request with the tool too."
    )
