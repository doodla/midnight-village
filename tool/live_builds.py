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
each branch holds, moved now or before: a build whose run a newer merge cut off is read by
the next. A build that failed, or is not done after `WAIT`, is a red run. When Vercel wrote
nothing at all it says so and stops nothing: that is no proof of a fault.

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
SILENCE = 3 * 60  # Vercel's first word comes within half a minute


def state(commit: str, context: str) -> str:
    """The newest word on this build: '' when Vercel wrote none, or it cannot be read."""
    status, body = promote_live.ask_github(f"commits/{commit}/statuses?per_page=100")
    if status != 200 or not isinstance(body, list):
        return ""
    mine = [
        s
        for s in body
        if s.get("context") == context
        and (s.get("creator") or {}).get("login") == VERCEL
    ]
    return max(mine, key=lambda s: s["id"])["state"] if mine else ""


def built(side: str, commit: str, say=print) -> bool:
    """False: the build failed or never ended."""
    begun = promote_live.clock()
    while True:
        now = state(commit, WRITTEN_BY[side])
        waited = promote_live.clock() - begun
        if now == "success":
            say(f"{side}: Vercel built {commit[:10]}.")
            return True
        if now in ("failure", "error"):
            say(
                f"FAIL {side}: Vercel's build of {commit[:10]} failed: players keep the one before. Its log is in Vercel."
            )
            return False
        if not now and waited >= SILENCE:
            say(
                f"{side}: Vercel wrote nothing on {commit[:10]}, so whether it was built is not known."
            )
            return True
        if waited >= WAIT:
            say(
                f"FAIL {side}: Vercel's build of {commit[:10]} is not done after {WAIT // 60} minutes."
            )
            return False
        promote_live.sleep(promote_live.POLL)


def main(argv: list[str]) -> int:
    held = dict(zip(WRITTEN_BY, argv, strict=True))
    ended = [built(side, commit) for side, commit in held.items()]  # both are said
    return 0 if all(ended) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
