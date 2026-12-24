"""The checkouts a hand-over's pictures are drawn from (tool/handover_pictures.py): each a
commit's own files, never the worktree's, which can be edited while they are drawn.

They stand inside the worktree (frontend/build/look/), so an edit of every file under
frontend/ reaches them too: `untouched` says after a drawing whether they still held their
commit, and nothing drawn from one that did not is kept or shown.
"""

import shutil
import subprocess
from pathlib import Path


def git(at: Path, *args: str) -> str | None:
    """What git says in `at`; None when it refuses."""
    done = subprocess.run(["git", "-C", str(at), *args], capture_output=True, text=True)
    return done.stdout.strip() if done.returncode == 0 else None


def holds(held: Path, commit: str) -> bool:
    """`held` is a checkout of its own, at `commit`. A folder that lost its `.git` is not:
    git would answer for, and reset, the worktree around it."""
    return (
        git(held, "rev-parse", "--show-toplevel") == str(held.resolve())
        and git(held, "rev-parse", "HEAD") == commit
    )


def checkout(root: Path, name: str, commit: str) -> Path:
    """`commit`'s own files under `root`, checked out once and reused, nothing edited."""
    held = root / "frontend" / "build" / "look" / name
    if not (
        holds(held, commit)
        and git(held, "reset", "-q", "--hard") is not None
        and git(held, "clean", "-fdq") is not None
    ):
        git(root, "worktree", "remove", "--force", str(held))
        shutil.rmtree(held, ignore_errors=True)
        git(root, "worktree", "prune")
        held.parent.mkdir(parents=True, exist_ok=True)
        # twice -f: also where a killed `add` left its lock
        add = ("worktree", "add", "-q", "-f", "-f", "--detach", str(held), commit)
        subprocess.run(
            ["git", "-C", str(root), *add],
            check=True,
            capture_output=True,
            text=True,
        )
    return held


def untouched(held: Path, commit: str, given: dict[str, str]) -> bool:
    """Whether `held` still has `commit`'s files and nothing else, but for the ones the
    drawing put there itself (`given`: path to text)."""
    if not holds(held, commit):
        return False
    said = git(held, "status", "--porcelain", "--untracked-files=all", "--no-renames")
    if said is None:
        return False
    changed = {line.split(maxsplit=1)[1] for line in said.splitlines()}
    return changed <= set(given) and all(
        (held / path).read_text() == text for path, text in given.items()
    )
