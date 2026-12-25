#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Is there a newer release than this one? Then this one is overtaken: it moves nothing, and
the newest puts live what both carry.

The first job of .github/workflows/deployed-check.yml. Writes `overtaken` to $GITHUB_OUTPUT:
"true" only when GitHub shows a newer run of that workflow on main, waiting or ended (runs
may start out of order), whose commit holds this one's. When nobody can say, the release goes
on: forward only. A release by hand with `--skip-waits` yields only to a newer one that has
ended.

usage: tool/release_turn.py [--skip-waits]
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import promote_live


def main(argv: list[str]) -> int:
    if newer := promote_live.overtaken(ended="--skip-waits" in argv):
        return promote_live.step_aside(newer)
    print("No newer release takes over: this one goes on.")
    promote_live.tell(overtaken="false")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
