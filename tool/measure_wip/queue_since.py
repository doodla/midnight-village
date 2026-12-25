"""python3 line.py HH:MM : jobs asked for since then today (UTC), their waits, second pushes."""

import collections
import json
import subprocess
import sys
from datetime import UTC, datetime

now = datetime.now(UTC)
f = datetime.fromisoformat
since = datetime.fromisoformat(f"{now:%Y-%m-%d}T{sys.argv[1]}:00+00:00")


def api(p):
    return json.loads(
        subprocess.run(
            ["gh", "api", f"repos/doodla/midnight-village/{p}"],
            capture_output=True,
            text=True,
            check=True,
        ).stdout
    )


runs = [
    r
    for p in (1, 2, 3, 4)
    for r in api(f"actions/runs?per_page=100&page={p}")["workflow_runs"]
]
T = ("Flutter Tests", "Backend Tests")
runs = [r for r in runs if r["name"] in T]
shas = collections.defaultdict(dict)
for r in sorted(runs, key=lambda r: r["created_at"]):
    if r["event"] == "pull_request":
        shas[r["head_branch"]].setdefault(r["head_sha"], r["created_at"])


def nth(r):
    return (
        list(shas[r["head_branch"]]).index(r["head_sha"]) + 1
        if r["event"] == "pull_request"
        else 0
    )


waits = []
queued = []
rel = []
for r in runs:
    if r["status"] == "completed" and f(r["updated_at"]) < since:
        continue
    for j in api(f"actions/runs/{r['id']}/jobs?per_page=100")["jobs"]:
        if j["conclusion"] in ("skipped", "cancelled"):
            continue
        q = j["status"] == "queued"
        w = (
            (now if q else f(j["started_at"])) - f(j["created_at"])
        ).total_seconds() / 60
        if f(j["created_at"]) >= since:
            waits.append((w, q))
        if q:
            queued.append((nth(r), r["head_branch"], w))
        if r["head_branch"].startswith("release/"):
            rel.append((round(w, 1), r["head_branch"], j["name"], q))
x = sorted(w for w, _ in waits)
print(
    f"{now:%H:%M} since {sys.argv[1]}: jobs {len(x)}, median wait {x[len(x) // 2]:.1f} max {x[-1]:.1f}, of them still waiting {sum(q for _, q in waits)}"
    if x
    else "none asked for"
)
n = len(queued)
print(
    "waiting now",
    n,
    "by push:",
    dict(
        collections.Counter(
            "release/main" if k == 0 else "first" if k == 1 else "later"
            for k, *_ in queued
        )
    ),
)
print("release longest waits", sorted(rel, reverse=True)[:3])
C = collections.Counter((b, k) for k, b, _ in queued)
print(
    "per piece (push no.):",
    sorted((b.removeprefix("claude/"), k, n) for (b, k), n in C.items()),
)
r15 = [
    (b, list(s.values()))
    for b, s in shas.items()
    if any(f(t) >= since for t in s.values())
]
print(
    "pieces pushed since then:", [(b.removeprefix("claude/"), len(t)) for b, t in r15]
)
