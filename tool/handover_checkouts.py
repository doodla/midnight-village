"""The checkouts a hand-over's pictures are drawn from (tool/handover_pictures.py): each a
commit's own files, never the worktree's, which can be edited while they are drawn.

They stand inside the worktree (frontend/build/look/), so an edit of every file under
frontend/ reaches them too: `touched` says after a drawing what in them is no longer their
commit's, and nothing drawn from such a one is kept or shown.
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


def touched(held: Path, commit: str, given: dict[str, str]) -> str:
    """What in `held` is no longer `commit`'s, but for the files the drawing put there
    itself (`given`: path to text); '' when nothing is."""
    if not holds(held, commit):
        return f"it no longer stands at {commit[:10]}"
    said = git(held, "status", "--porcelain", "--untracked-files=all", "--no-renames")
    if said is None:
        return "git cannot read it"
    changed = {line.split(maxsplit=1)[1] for line in said.splitlines()} - set(given)
    for path, text in given.items():
        if not (held / path).is_file() or (held / path).read_text() != text:
            changed.add(path)
    return ", ".join(sorted(changed))


def no_longer(held: Path, commit: str, given: dict[str, str]) -> str:
    """The refusal of what was drawn from `held`; '' when it held its commit throughout."""
    what = touched(held, commit, given)
    return what and (
        f"{held}: changed while the pictures were drawn from it ({what}), so none is kept."
        f" Fix: leave {held.parent} alone (an edit of every file under frontend/ reaches"
        " it) and run `just handover --again <file>`; if it is pubspec.lock,"
        f" {commit[:10]}'s is behind its pubspec.yaml: `flutter pub get`, and commit it"
    )
