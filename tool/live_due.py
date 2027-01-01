#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Whether the live game is tried after this release: not after every one.

Run by .github/workflows/deployed-check.yml after the live branches moved. The try is due
once `DUE_AFTER` changes went into main since the last one (tool/live_proof.py; at `AT_MOST`
`just release` waits for it, so newer merges cannot put it off for ever). It is also due:

- while the last try, or the release itself, failed: until one passes;
- when a person starts the workflow by hand;
- whenever the last try cannot be read: a doubt tries the game.

When it is not due the job "Live game works after the merge" shows as skipped, and that
never counts as passed. Writes `due` and `suspects` (every change since the last try that
passed: where to look when this one fails) to $GITHUB_OUTPUT, and says it in the summary.

usage: tool/live_due.py
"""

import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import promote_live
from live_proof import AT_MOST, DUE_AFTER, Doubt, Proof

UNREADABLE = (Doubt, promote_live.Refused, *promote_live.UNKNOWN_SHAPE)


def due(proof: Proof, commit: str) -> tuple[bool, str]:
    """Whether to try the live game at `commit`, and why."""
    newest = next(proof.tries(), None)
    if newest is None:
        return True, "no try of the live game is known"
    run, passed = newest
    tried = run["head_sha"]
    if not passed:
        return True, f"the last live check ({tried[:10]}) did not pass"
    if not proof.holds(tried, commit):
        return True, f"the last try was at {tried[:10]}, which this does not hold"
    count = proof.since(tried, commit)
    said = f"{count} change(s) since it was last tried and worked ({tried[:10]})"
    return count >= DUE_AFTER, said


def suspects(proof: Proof, commit: str) -> str:
    """The changes since the newest try that passed, newest first."""
    passed = next((r["head_sha"] for r, works in proof.tries() if works), "")
    if not passed:
        return "No try that passed is known: every recent change may be the cause."
    span = f"{passed}..{commit}"
    log = proof.out("log", "--first-parent", "--format=%h %s", span)
    return f"If it fails, the cause is among the changes since {passed[:10]}:\n{log}"


def decide(commit: str, by_hand: bool) -> tuple[bool, str, str]:
    """(due, why, suspects)."""
    try:
        proof = promote_live.proof()
        is_due, why = due(proof, commit)
        among = suspects(proof, commit)
    except UNREADABLE as doubt:
        is_due, why = True, f"the last try cannot be read ({doubt!r})"
        among = (
            "The last try that passed cannot be read: look at main's newest changes."
        )
    if by_hand:
        is_due, why = True, "started by hand"
    return is_due, why, among


def main() -> int:
    commit = promote_live.git("rev-parse", "HEAD").stdout.strip()
    by_hand = os.environ.get("GITHUB_EVENT_NAME") != "push"
    is_due, why, among = decide(commit, by_hand)
    if not is_due and os.environ.get("BUILD_UNSURE") == "true":
        is_due, why = True, "Vercel did not say how its build ended"
    said = (
        f"DUE: a try of the live game: {why}."
        if is_due
        else f"NOT DUE: the live game is not tried after this release: {why}. It is tried"
        f" at {DUE_AFTER}, at the latest around {AT_MOST}. Nothing here says it works."
    )
    print(f"{said}\n{among}")
    promote_live.tell(due="true" if is_due else "false", suspects=among)
    if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(summary, "a") as handle:
            handle.write(f"{said}\n\n{among}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
