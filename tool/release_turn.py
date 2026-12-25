#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Is a newer release waiting behind this one? Then this one is overtaken: it moves nothing,
and the newest puts live what both carry.

The first job of .github/workflows/deployed-check.yml. Writes `overtaken` to $GITHUB_OUTPUT:
"true" only when GitHub shows a newer run of that workflow on main that has not ended. When
nobody can say, the release goes on.

usage: tool/release_turn.py
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import promote_live


def main() -> int:
    if newer := promote_live.overtaken():
        return promote_live.step_aside(newer)
    print("No newer release waits: this one goes on.")
    promote_live.tell(overtaken="false")
    return 0


if __name__ == "__main__":
    sys.exit(main())
