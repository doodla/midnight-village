#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""May main skip its checks of a merge? Only while the short way live is open for it
(tool/live_proof.py `prove`): every required check already passed, at the first attempt, on
exactly these files, and nothing else is in doubt. The release asks the same question, so it
never waits for a round that was skipped. At any doubt the round runs in full, and so it
does while the issue "main is red" is open.

The first job of backend-tests.yml and flutter-tests.yml, on a push to main. It hands on
`proved=true` or `proved=false`, and says why in the run's summary.
"""

import os
import sys
from collections.abc import Mapping

import promote_live
from live_proof import Doubt, _list, _text
from main_red import TITLE

# only what the workflows opened: all open issues and pull requests may not fit one page
ISSUES = "issues?state=open&creator=github-actions%5Bbot%5D&per_page=100"


def proved(commit: str) -> str:
    """What proves this merge, with the links of the runs; or a doubt."""
    proof = promote_live.proof()
    if any(_text(i, "title").startswith(TITLE) for i in _list(proof.api(ISSUES))):
        raise Doubt(f'the issue "{TITLE}" is open')
    server, app = (promote_live.remote_head(s[0]) for s in promote_live.SIDES.values())
    if commit in (server, app):
        # the release was quicker, and nothing says what was live before it: ask from
        # further back, main's last full round
        server = app = proof.last_full(commit)
    return proof.prove(commit, server, app, promote_live.FLOOR)


def main(env: Mapping[str, str]) -> int:
    try:
        why, yes = f"Proved by {proved(env['GITHUB_SHA'])}", "true"
    except (Doubt, promote_live.Refused, *promote_live.UNKNOWN_SHAPE) as doubt:
        why, yes = f"The full round runs: {doubt}", "false"
    print(why)
    with open(env["GITHUB_STEP_SUMMARY"], "a") as summary:
        summary.write(f"{why}\n")
    with open(env["GITHUB_OUTPUT"], "a") as output:
        output.write(f"proved={yes}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(os.environ))
