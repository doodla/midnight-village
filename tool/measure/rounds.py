import datetime as d
import json
import subprocess

R = "repos/doodla/midnight-village"


def when(x):
    return d.datetime.fromisoformat(x.replace("Z", "+00:00"))


def g(p):
    return json.loads(
        subprocess.run(["gh", "api", p], capture_output=True, text=True).stdout
    )


runs = [
    r
    for pg in (1, 2, 3)
    for r in g(f"{R}/actions/runs?per_page=100&page={pg}")["workflow_runs"]
]
runs = [
    r
    for r in runs
    if r["name"] in ("Flutter Tests", "Backend Tests")
    and r["created_at"] > "2026-12-24T23:30"
]
for r in sorted(runs, key=lambda r: r["created_at"]):
    J = [
        j
        for j in g(f"{R}/actions/runs/{r['id']}/jobs?per_page=100")["jobs"]
        if j["conclusion"] != "skipped"
    ]
    if not J:
        continue
    w = [
        (when(j["started_at"]) - when(j["created_at"])).total_seconds()
        if j["started_at"] and j["status"] != "queued"
        else None
        for j in J
    ]
    k = [x for x in w if x is not None]
    m = (
        sum(
            (when(j["completed_at"]) - when(j["started_at"])).total_seconds()
            for j in J
            if j["completed_at"] and j["started_at"]
        )
        / 60
    )
    print(
        r["created_at"][11:16],
        r["name"][:7],
        r["event"][:4],
        r["head_branch"][-28:].ljust(28),
        (r["conclusion"] or r["status"])[:9].ljust(9),
        "jobs",
        len(J),
        "worst wait",
        round(max(k)) if k else "-",
        "s",
        "queued",
        w.count(None),
        "min",
        round(m),
        "round",
        round((when(r["updated_at"]) - when(r["created_at"])).total_seconds() / 60),
    )
