#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Says so when a hand-over died: a machine that restarts takes the background run and its
warden with it, and the hand-over file would say STILL RUNNING for ever.

    tool/handover_died.py    looks in every worktree of this clone (.claude/hooks/session-start.sh
                             runs it: a session comes back after a restart)

A hand-over died when its state is unfinished, nothing holds its worktree's lock and the
`just handover` that began it is gone. Its file then says STOPPED, and one line here names
the command that goes on from the steps already passed on that commit.
"""

import subprocess
import sys
import time
from collections.abc import Iterator
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import handover_file  # noqa: E402
import handover_run  # noqa: E402

WHY = "the run died with its machine or its session"
# A state that does not say who began it (another version of the tool wrote it) may be the
# fast steps of a hand-over that lives: it is left alone for this long.
UNSIGNED = 3600


def worktrees(root: Path) -> list[Path]:
    said = subprocess.run(
        ["git", "-C", str(root), "worktree", "list", "--porcelain"],
        capture_output=True,
        text=True,
    ).stdout
    names = [line[9:] for line in said.splitlines() if line.startswith("worktree ")]
    return [Path(n) for n in names if Path(n).is_dir()]


def unfinished(state: dict | None) -> bool:
    """Steps are left (a failed one ends nothing: the others go on) and nobody wrote down
    that the run ended."""
    if not state or state.get("tree") or (state.get("run") or {}).get("ended"):
        return False
    if (state.get("run") or {}).get("stopped"):
        return False
    if handover_file.verdict(state) == "REVIEW":
        return False
    left = (handover_file.RUNNING, handover_file.WAITING)
    return any(s["status"] in left for s in state["steps"])


def keep_own(path: Path, head: str) -> None:
    """Drops each file whose first line speaks of another commit: a hand-over in another
    worktree, or by an older version of the tool, took it."""
    own = []
    for target in handover_run.targets(path):
        lines = (
            target.read_text(errors="replace").splitlines() if target.is_file() else []
        )
        if not lines or head[:9] in lines[0]:
            own.append(target)
    handover_run.job_run.whole(
        path.parent / "targets.txt", "".join(f"{t}\n" for t in own)
    )


def died(path: Path) -> bool:
    """Marks the hand-over at `path` as stopped when it died. The order matters: once the
    command that starts the run is gone, a run that is not there will not come."""
    state = handover_run.load(path)
    if not state or not unfinished(state):
        return False
    young = time.time() - path.stat().st_mtime < UNSIGNED
    if not state.get("front") and not state.get("run") and young:
        return False
    if handover_run.alive(state.get("front")) or handover_run.holder():
        return False
    state = handover_run.state_at(path)
    if not unfinished(state):
        return False
    state.setdefault("run", {})["stopped"] = WHY
    for step in state["steps"]:
        if step["status"] == handover_file.RUNNING:
            step["status"] = handover_file.WAITING
    keep_own(path, state["head"])
    # the file before the state: cut off in between, the next look does it again
    handover_file.write(state, handover_run.targets(path))
    handover_run.publish(state, path)
    return True


def sweep(root: Path) -> Iterator[str]:
    """A line for each hand-over of a worktree's present commit that died, as it is found."""
    for tree in worktrees(root):
        handover_run.ROOT = tree
        head = handover_run.git("rev-parse", "HEAD").strip()
        for path in sorted(handover_run.home().glob("tips/*/state.json")):
            try:
                if not died(path) or handover_run.state_at(path)["head"] != head:
                    continue
            except (OSError, KeyError, TypeError, AttributeError) as error:
                print(f"handover_died: {path}: {error!r}", file=sys.stderr)
                continue
            files = handover_run.targets(path)
            name = files[-1] if files else "<file>"
            yield (
                f"The hand-over in {tree} stopped with the machine or session it ran on."
                f" Go on from the steps already passed: cd {tree} && just handover {name}"
            )


if __name__ == "__main__":
    if sys.argv[1:]:
        sys.exit("usage: tool/handover_died.py   (it takes nothing)")
    for found in sweep(ROOT):
        print(found, flush=True)
