"""The owner's play reports: a local copy, never in the repository (it is public).

The reports live on a private page; the lead keeps a copy at `.claude/lead/owner-feedback.md`
in the main checkout (git-ignored). A builder works in a worktree under `.claude/worktrees/`,
where that path does not exist, so the copy is found through the main checkout: the parent of
`git rev-parse --git-common-dir`. Every reader goes through here and never fails when the copy
is not there: it says so in one line (`MISSING`) and carries on.
"""

import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
COPY = ".claude/lead/owner-feedback.md"
MISSING = (
    f"(No local copy of the owner's play reports at `{COPY}` in the main checkout:"
    " ask the lead for it. Carrying on without.)"
)


def main_checkout(root: Path | None = None) -> Path:
    """The main checkout `root` belongs to (`root` itself when git cannot say)."""
    root = root or ROOT
    done = subprocess.run(
        ["git", "-C", str(root), "rev-parse", "--git-common-dir"],
        capture_output=True,
        text=True,
    )
    if done.returncode != 0 or not done.stdout.strip():
        return root
    common = Path(done.stdout.strip())
    if not common.is_absolute():
        common = root / common
    return common.resolve().parent


def local_copy(root: Path | None = None) -> Path | None:
    """The copy: this checkout's own first, else the main checkout's. None when absent."""
    root = root or ROOT
    for base in (root, main_checkout(root)):
        found = base / COPY
        if found.is_file():
            return found
    return None


def text(root: Path | None = None) -> str | None:
    """The copy's text, or None when there is no copy."""
    found = local_copy(root)
    return None if found is None else found.read_text(errors="replace")
