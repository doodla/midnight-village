"""python3 pushes.py 2026-12-25T00 [2026-12-25T06]: rounds of the app's tests for pull requests in that time,
second or later pushes of a piece, and those not after a red round of the same tests."""

import collections
import json
import subprocess
import sys


def api(p):
    return json.loads(
        subprocess.run(
            ["gh", "api", f"repos/doodla/midnight-village/{p}"],
            capture_output=True,
            text=True,
            check=True,
        ).stdout
    )


lo = sys.argv[1]
hi = sys.argv[2] if len(sys.argv) > 2 else "9"
R = []
for p in range(1, 11):
    w = api(
        f"actions/workflows/flutter-tests.yml/runs?event=pull_request&per_page=100&page={p}"
    )["workflow_runs"]
    R += w
    if len(w) < 100:
        break
R.sort(key=lambda r: r["created_at"])
seen = collections.defaultdict(list)
n = later = red = 0
for r in R:
    b = seen[r["head_branch"]]
    prev = [x for x in b if x["head_sha"] != r["head_sha"]]
    b.append(r)
    if not lo <= r["created_at"] < hi:
        continue
    n += 1
    later += bool(prev)
    red += bool(prev) and prev[-1]["conclusion"] == "failure"
print(
    "oldest read",
    R[0]["created_at"],
    "| rounds",
    n,
    "later pushes",
    later,
    "after a red round",
    red,
    "NOT after red",
    later - red,
    f"= {100 * (later - red) / max(n, 1):.0f} in 100",
)
