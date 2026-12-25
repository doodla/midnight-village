import datetime as d
import itertools
import json
import statistics as s
import subprocess

R = "repos/doodla/midnight-village"


def when(x):
    return d.datetime.fromisoformat(x.replace("Z", "+00:00"))


def g(p):
    r = subprocess.run(["gh", "api", p], capture_output=True, text=True)
    return json.loads(r.stdout) if r.returncode == 0 else []


NS = [635, 650, 645, 649, 648, 626, 643, 642, 641, 636, 639, 638, 604, 634, 629]
dep = [
    x
    for i in (1, 2)
    for x in g(f"{R}/deployments?environment=live&per_page=100&page={i}")
]
live = {}
for x in dep:
    if x["created_at"] < "2026-12-25T01:50":
        continue
    st = g(f"{R}/deployments/{x['id']}/statuses?per_page=30")
    ok = [y["created_at"] for y in st if y["state"] == "success"]
    if ok:
        live[x["sha"]] = min(ok)
rows = []
for n in NS:
    p = g(f"{R}/pulls/{n}")
    ref = p["head"]["ref"]
    m = when(p["merged_at"])
    o = when(p["created_at"])
    act = g(f"{R}/activity?ref=refs/heads/{ref}&per_page=100")
    push = sorted(
        (when(a["timestamp"]), a["after"][:8])
        for a in act
        if a["activity_type"] in ("push", "branch_creation", "force_push")
        and when(a["timestamp"]) <= m
    )
    runs = [
        r
        for r in g(f"{R}/actions/runs?branch={ref}&event=pull_request&per_page=100")[
            "workflow_runs"
        ]
        if r["name"] in ("Flutter Tests", "Backend Tests")
    ]
    H = {}
    for r in runs:
        H.setdefault(r["head_sha"][:8], []).append(r)
    L = min([when(t) for sh, t in live.items() if when(t) > m], default=None)
    own = live.get(p["merge_commit_sha"])
    ev = [(t, "push " + h) for t, h in push] + [(o, "PR open")]
    for h, rs in H.items():
        a = min(when(r["created_at"]) for r in rs)
        b = max(when(r["updated_at"]) for r in rs)
        c = (
            "red"
            if any(r["conclusion"] == "failure" for r in rs)
            else "cancel"
            if any(r["conclusion"] == "cancelled" for r in rs)
            else "green"
        )
        ev += [(a, "run " + h), (min(b, m), c + " " + h)]
    ev += [(m, "merged")] + ([(L, "live")] if L else [])
    ev.sort()
    f = push[0][0]
    ev = [e for e in ev if e[0] >= f]
    gaps = sorted(
        ((b[0] - a[0]).total_seconds() / 60, a[1], b[1], a[0].strftime("%H:%M"))
        for a, b in itertools.pairwise(ev)
    )[::-1]
    print(
        n,
        p["title"][:50],
        "| first push",
        f.strftime("%H:%M"),
        "open",
        o.strftime("%H:%M"),
        "merged",
        m.strftime("%H:%M"),
        "live",
        L and L.strftime("%H:%M"),
        f"| hours {(L - f).total_seconds() / 3600:.1f}",
        "pushes",
        len(push),
        "rounds",
        len(H),
    )
    for x in gaps[:3]:
        print(f"     {x[0]:4.0f} min  {x[3]}: {x[1]} -> {x[2]}")
    rows.append((n, (L - f).total_seconds() / 3600, ev))
print("median h", s.median(r[1] for r in rows))
json.dump(
    [(n, h, [(t.isoformat(), w) for t, w in e]) for n, h, e in rows],
    open("ship.json", "w"),
)
