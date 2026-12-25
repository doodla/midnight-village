"""The quick checks on what main would be after a change that goes alone.

A group is checked joined; one change alone may have been checked before the last merges, and
then nothing had tried it together with them: it can merge cleanly and still not build (it
removes what a newer test uses). tool/release.py asks this before such a merge.

What runs is the commit gate (.claude/hooks/git/pre-commit), in a throwaway worktree that
stands on main with the change staged: the fast checks a commit of it would get, one to two
minutes. No tests of the game: main's own checks run them.
"""

import contextlib
import os
import signal
import subprocess
import tempfile
from collections.abc import Generator
from pathlib import Path

GATE = ".claude/hooks/git/pre-commit"
LINES = 25  # the end of what the gate said, where a failing check's own words are
# Nobody waits for a commit here, and a busy machine is not the change's fault: room enough.
LIMIT = 600
OUT_OF_TIME = ("TOO SLOW", "ran out of time")  # gate.sh's and guardrail_run.py's words
SIGNALS = (signal.SIGTERM, signal.SIGHUP)  # a stop that would leave the worktree behind


class NotJudged(Exception):
    """The checks did not get to an answer: nothing is known about the change."""


def own_env() -> dict[str, str]:
    """Without what a caller's hook or shell says about its own commit."""
    env = {k: v for k, v in os.environ.items() if not k.startswith(("GIT_", "GATE_"))}
    return env | {"GATE_BLOCK_TIMEOUT": str(LIMIT)}


def git(*args: str, at: Path) -> None:
    subprocess.run(
        ("git", *args),
        cwd=at,
        env=own_env(),
        check=True,
        capture_output=True,
        text=True,
    )


@contextlib.contextmanager
def stops_cleanly() -> Generator[None]:
    def stop(number: int, _frame: object) -> None:
        raise SystemExit(128 + number)

    before = {number: signal.signal(number, stop) for number in SIGNALS}
    try:
        yield
    finally:
        for number, was in before.items():
            signal.signal(number, was)


def gate(place: Path) -> tuple[int, str]:
    """How the gate ended in this worktree, and what it said; all of it ends with us."""
    ran = subprocess.Popen(
        [str(place / GATE)],
        cwd=place,
        env=own_env(),
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        start_new_session=True,
    )
    try:
        said, _ = ran.communicate()
    except BaseException:
        with contextlib.suppress(ProcessLookupError):
            os.killpg(ran.pid, signal.SIGKILL)
        ran.wait()
        raise
    return ran.returncode, said


def what_breaks(repo: Path, main: str, merged: str) -> str:
    """What the gate says against `merged` on top of `main`; "" when it passes."""
    with stops_cleanly(), tempfile.TemporaryDirectory(prefix="joined-") as folder:
        place = Path(folder) / "main"
        try:
            git("worktree", "add", "-q", "--detach", str(place), main, at=repo)
            git("read-tree", "-u", "--reset", merged, at=place)
            code, said = gate(place)
        finally:
            git("worktree", "remove", "--force", str(place), at=repo)
    if code == 0:
        return ""
    lines = said.strip().splitlines()
    kept = [line for line in lines[:-LINES] if line.startswith("BLOCKED")]
    short = "\n".join(kept + lines[-LINES:])
    if any(words in said for words in OUT_OF_TIME):
        raise NotJudged(short)
    return short or f"the gate ended with {code} and no word"
