"""Join heads on today's main as `just release` does, then run the commit gate on the sum. Nothing is pushed."""

import sys
import time
from pathlib import Path

sys.path.insert(0, "tool")

import joined_try
import release


def main(heads: list[str]) -> int:
    """Say what breaks when these heads are joined."""
    release.git("fetch", "-q", "origin", "main")
    pulls = [
        {"number": i, "title": "try", "head": {"sha": head}}
        for i, head in enumerate(heads, 1)
    ]
    try:
        made = release.join(pulls)
    except release.Refused as clash:
        sys.stdout.write(f"CLASH {clash}\n")
        return 1
    began = time.time()
    try:
        broke = joined_try.what_breaks(Path.cwd(), made[0] + "^", made[-1], 280)
    except joined_try.NotJudged as why:
        sys.stdout.write(f"not judged: {str(why)[-600:]}\n")
        return 1
    sys.stdout.write(f"{broke[-900:] or 'clean'}\n{time.time() - began:.0f} s\n")
    return 1 if broke else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
