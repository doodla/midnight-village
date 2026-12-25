#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Whether Vercel built what each live branch holds: after every release, read from GitHub.

The live game itself is tried only once in ten changes (tool/live_due.py), so a build that
failed would go unseen until then. Vercel writes how each build ended on the commit it
built (`WRITTEN_BY`); this reads that and asks nothing of the live server.

Run by .github/workflows/deployed-check.yml after the live branches moved, for the commit
each branch holds, moved now or by an earlier release. A build that failed is a red run. When
Vercel has not said within `WAIT` how it ended (silent, still going, not readable), that is no
proof of a fault and none of a build: the live game is then tried this time, due or not, and
decides. When a newer release waits, this one stops waiting for a word that has not come (one
that has come still counts): the newest reads the builds of what the branches hold.

usage: tool/live_builds.py <the server's commit> <the app's commit>
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import promote_live

WRITTEN_BY = {
    "server": "Vercel \u2013 midnight-village",
    "app": "Vercel \u2013 midnight-village-app",
}
VERCEL = "vercel[bot]"  # anybody with write access can post a status of that name
WAIT = 15 * 60


def state(commit: str, context: str) -> str:
    """The newest word on this build, or why there is none."""
    status, body = promote_live.ask_github(f"commits/{commit}/statuses?per_page=100")
    if status != 200 or not isinstance(body, list):
        return f"unreadable: GitHub answered {status}"
    mine = [
        s
        for s in body
        if s.get("context") == context
        and (s.get("creator") or {}).get("login") == VERCEL
    ]
    return max(mine, key=lambda s: s["id"])["state"] if mine else "no word from Vercel"


def built(side: str, commit: str, until: float, say=print) -> bool | None:
    """False: the build failed. None: Vercel did not say how it ended."""
    while True:
        now = state(commit, WRITTEN_BY[side])
        if now == "success":
            say(f"{side}: Vercel built {commit[:10]}.")
            return True
        if now in ("failure", "error"):
            say(
                f"FAIL {side}: Vercel's build of {commit[:10]}: {now}. Players keep the"
                " last build that worked. The build's log is in Vercel."
            )
            return False
        if promote_live.clock() >= until or promote_live.overtaken():
            say(
                f"{side}: how Vercel's build of {commit[:10]} ended is not known: {now}."
            )
            return None
        promote_live.sleep(promote_live.POLL)


def main(argv: list[str]) -> int:
    until = promote_live.clock() + WAIT  # for both together: the job's time is counted
    held = dict(zip(WRITTEN_BY, argv, strict=True))
    ended = [built(side, commit, until) for side, commit in held.items()]
    if False in ended:
        return 1
    if None in ended and (newer := promote_live.overtaken()):
        return promote_live.step_aside(newer, "not every build has ended yet")
    promote_live.tell(unsure="true" if None in ended else "false")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
