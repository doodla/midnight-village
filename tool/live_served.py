#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Waits until both live addresses serve what their branches hold, before the live game is
tried; a newer release ends the wait, and the live game is not tried then.

Run by .github/workflows/deployed-check.yml when a try is due. Overtaken, it writes
`overtaken` to $GITHUB_OUTPUT: the job that tries shows as skipped, which is no try, so the
try is still due for the newest release. A build that does not arrive within `WAIT` is no
failure here: the live check that follows says so in red, and tries what players are on.

usage: tool/live_served.py <server's address> <app's address> <server's commit> <app's commit>
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import deployed_check
import promote_live

WAIT = 15 * 60


def look(seconds: float) -> None:
    if newer := promote_live.overtaken():
        raise promote_live.Overtaken(newer)
    promote_live.sleep(seconds)


def main(argv: list[str]) -> int:
    api, app, server, page = argv
    try:
        deployed_check.wait_for_commit(
            api, app, server, WAIT, look, promote_live.clock, app_commit=page
        )
    except promote_live.Overtaken as newer:
        return promote_live.step_aside(
            str(newer), "the live game is not tried here, a try is still due"
        )
    except deployed_check.Failed as late:
        print(late)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
