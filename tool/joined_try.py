"""The quick checks on what main would be after a change that goes alone.

A group is checked joined; one change alone may have been checked before the last merges, and
then nothing had tried it together with them: it can merge cleanly and still not build (it
removes what a newer test uses). tool/release.py asks this before such a merge, and for a
group as soon as it is joined: what the quick checks see, nobody waits ten minutes for.

What runs is the commit gate (.claude/hooks/git/pre-commit), in a throwaway worktree that
stands on main with the change staged: the fast checks a commit of it would get, one to two
minutes. No tests of the game: main's own checks run them.
"""

import contextlib
import os
import signal
import subprocess
import tempfile
import time
from collections.abc import Generator
from pathlib import Path

GATE = ".claude/hooks/git/pre-commit"
LINES = 25  # the end of what the gate said, where a failing check's own words are
# Nobody waits for a commit here, and a busy machine is not the change's fault: room enough.
LIMIT = 600
GROUP_LIMIT = (
    180  # for a group, all of it together: GitHub is checking the same meanwhile
)
OUT_OF_TIME = ("TOO SLOW", "ran out of time")  # gate.sh's and guardrail_run.py's words
PATIENCE = 5  # seconds a stopped gate gets to tidy up, and then to be gone
SIGNALS = (signal.SIGTERM, signal.SIGHUP)  # a stop that would leave the worktree behind


class NotJudged(Exception):
    """The checks ran out of time; what they had found until then is in the words."""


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


def end_all_of(leader: subprocess.Popen) -> None:
    """Every process of the gate's session: `timeout` in gate.sh gives its checks a group of
    their own. Asked to stop first: the guardrail runner then ends its tests and folders."""
    until = time.monotonic() + PATIENCE
    while time.monotonic() < until + PATIENCE:
        how = "-TERM" if time.monotonic() < until else "-KILL"
        leader.poll()  # an ended child still counts as there until it is asked for
        if subprocess.run(["pkill", how, "-s", str(leader.pid)]).returncode:
            return
        time.sleep(0.1)


def gate(place: Path, within: float | None) -> tuple[int, str]:
    """How the gate ended in this worktree, and what it said; all of it ends with us, or
    after `within` seconds (`NotJudged`)."""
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
        said, _ = ran.communicate(timeout=within)
    except subprocess.TimeoutExpired as late:
        end_all_of(ran)
        ran.communicate()  # ended: this closes what it was writing to
        raise NotJudged(f"no answer within {within:.0f} s") from late
    except BaseException:
        end_all_of(ran)
        ran.wait()
        raise
    return ran.returncode, said


def what_breaks(repo: Path, main: str, merged: str, within: float | None = None) -> str:
    """What the gate says against `merged` on top of `main`; "" when it passes."""
    with stops_cleanly(), tempfile.TemporaryDirectory(prefix="joined-") as folder:
        place = Path(folder) / "main"
        git("worktree", "add", "-q", "--detach", str(place), main, at=repo)
        try:
            git("read-tree", "-u", "--reset", merged, at=place)
            code, said = gate(place, within)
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
