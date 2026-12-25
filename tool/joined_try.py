"""The quick checks on what main would be after a change that goes alone.

A group is checked joined; one change alone may have been checked before the last merges, and
then nothing had tried it together with them: it can merge cleanly and still not build (it
removes what a newer test uses). tool/release.py asks this before such a merge.

What runs is the commit gate (.claude/hooks/git/pre-commit), in a throwaway worktree that
stands on main with the change staged: the fast checks a commit of it would get, one to two
minutes. No tests of the game: main's own checks run them.
"""

import os
import subprocess
import tempfile
from pathlib import Path

GATE = ".claude/hooks/git/pre-commit"
LINES = 25  # of what the gate said: its verdict and the errors come last


def git(*args: str, at: Path) -> None:
    subprocess.run(("git", *args), cwd=at, check=True, capture_output=True, text=True)


def what_breaks(repo: Path, main: str, merged: str) -> str:
    """What the gate says against `merged` on top of `main`; "" when it passes."""
    # a hook that calls this has its own index and folder in the environment
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    with tempfile.TemporaryDirectory(prefix="joined-") as folder:
        place = Path(folder) / "main"
        git("worktree", "add", "-q", "--detach", str(place), main, at=repo)
        try:
            git("read-tree", "-u", "--reset", merged, at=place)
            ran = subprocess.run(
                [str(place / GATE)],
                cwd=place,
                env=env,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                check=False,
            )
        finally:
            git("worktree", "remove", "--force", str(place), at=repo)
    if ran.returncode == 0:
        return ""
    said = "\n".join(ran.stdout.strip().splitlines()[-LINES:])
    return said or f"the gate ended with {ran.returncode} and no word"
