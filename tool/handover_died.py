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
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import handover_file  # noqa: E402
import handover_run  # noqa: E402

WHY = "the run died with its machine or its session"


def worktrees(root: Path) -> list[Path]:
    said = subprocess.run(
        ["git", "-C", str(root), "worktree", "list", "--porcelain"],
        capture_output=True,
        text=True,
    ).stdout
    names = [line[9:] for line in said.splitlines() if line.startswith("worktree ")]
    return [Path(n) for n in names if Path(n).is_dir()]


def died(path: Path) -> bool:
    """Marks the hand-over at `path` as stopped when it died. The order matters: once the
    command that starts the run is gone, a run that is not there will not come."""
    state = handover_run.load(path)
    if not state or handover_file.finished(state):
        return False
    if handover_run.alive(state.get("front")) or handover_run.holder():
        return False
    state = handover_run.state_at(path)
    if handover_file.finished(state):
        return False
    state.setdefault("run", {})["stopped"] = WHY
    for step in state["steps"]:
        if step["status"] == handover_file.RUNNING:
            step["status"] = handover_file.WAITING
    handover_run.publish(state, path)
    return True


def sweep(root: Path) -> list[str]:
    said = []
    for tree in worktrees(root):
        handover_run.ROOT = tree
        head = handover_run.git("rev-parse", "HEAD").strip()
        for path in sorted(handover_run.home().glob("tips/*/state.json")):
            if not died(path) or handover_run.state_at(path)["head"] != head:
                continue
            files = handover_run.targets(path)
            name = files[-1] if files else "<file>"
            said.append(
                f"The hand-over in {tree} stopped with the machine or session it ran on."
                f" Go on from the steps already passed: cd {tree} && just handover {name}"
            )
    return said


if __name__ == "__main__":
    for line in sweep(ROOT):
        print(line)
