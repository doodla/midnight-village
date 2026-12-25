import datetime as d
import json
import os
import statistics as s
import subprocess
from concurrent.futures import ThreadPoolExecutor
from typing import Any

R = "repos/doodla/midnight-village"


def when(x):
    return d.datetime.fromisoformat(x.replace("Z", "+00:00"))


def g(path, name):
    f = f"gh2/{name}.json"
    if not os.path.exists(f):
        r = subprocess.run(["gh", "api", path], capture_output=True, text=True)
        if r.returncode:
            return []
        open(f, "w").write(r.stdout)
    return json.load(open(f))


prs = [
    p
    for i in (1, 2)
    for p in g(
        f"{R}/pulls?state=all&sort=created&direction=desc&per_page=100&page={i}",
        f"p{i}",
    )
    if p["merged_at"] and p["merged_at"] >= "2026-12-23T20"
]


def one(p):
    n = p["number"]
    f = g(f"{R}/pulls/{n}/files?per_page=100", f"f{n}")
    k = g(f"{R}/pulls/{n}/commits?per_page=100", f"c{n}")
    r = g(
        f"{R}/actions/runs?branch={p['head']['ref']}&event=pull_request&per_page=100",
        f"r{n}",
    )
    r = r["workflow_runs"] if r else []
    return (
        p,
        f,
        k,
        [
            x
            for x in r
            if x["created_at"] >= p["created_at"][:16]
            and x["name"] in ("Flutter Tests", "Backend Tests")
        ],
    )


rows = list(ThreadPoolExecutor(8).map(one, prs))
out: list[dict[str, Any]] = []
for p, f, k, r in rows:
    names = [x["filename"] for x in f]
    felt = any(
        n.startswith(("frontend/lib/", "frontend/assets/", "frontend/web/"))
        or (n.startswith("backend/apps/") and "/tests/" not in n)
        for n in names
    )
    own = [x for x in k if len(x["parents"]) == 1]
    t = [when(x["commit"]["author"]["date"]) for x in own] or [when(p["created_at"])]
    o, m = when(p["created_at"]), when(p["merged_at"])
    heads = []
    for x in sorted(r, key=lambda x: x["created_at"]):
        if x["head_sha"] not in heads:
            heads.append(x["head_sha"])
    red = len({x["head_sha"] for x in r if x["conclusion"] == "failure"})
    lg = max(
        [when(x["updated_at"]) for x in r if x["head_sha"] == (heads or [0])[-1]],
        default=o,
    )
    out.append(
        {
            "n": p["number"],
            "felt": felt,
            "title": p["title"],
            "lines": sum(x["additions"] + x["deletions"] for x in f),
            "app": sum(
                x["additions"] + x["deletions"]
                for x in f
                if x["filename"].startswith(("frontend/lib", "backend/apps"))
            ),
            "test": sum(
                x["additions"] + x["deletions"] for x in f if "test" in x["filename"]
            ),
            "own": len(own),
            "joins": len(k) - len(own),
            "first": min(t).isoformat(),
            "write": (max(x for x in t if x <= o) - min(t)).total_seconds() / 60
            if any(x <= o for x in t)
            else 0,
            "last2open": (o - max([x for x in t if x <= o] or [o])).total_seconds()
            / 60,
            "open2green": (lg - o).total_seconds() / 60,
            "green2merge": (m - lg).total_seconds() / 60,
            "total": (m - min(t)).total_seconds() / 60,
            "heads": len(heads),
            "red": red,
            "merged": p["merged_at"],
            "files": names,
        }
    )
json.dump(out, open("flow.json", "w"))
if __name__ == "__main__":
    print(len(out), "merged; felt", sum(x["felt"] for x in out))
    F = sorted([x for x in out if x["felt"]], key=lambda x: x["merged"])
    for nm, S in (
        ("all felt", F),
        ("last 20 felt", F[-20:]),
        ("not felt", [x for x in out if not x["felt"]]),
    ):
        print("\n", nm, len(S))
        for k in (
            "write",
            "last2open",
            "open2green",
            "green2merge",
            "total",
            "heads",
            "own",
            "joins",
            "lines",
            "app",
            "test",
        ):
            v = sorted(x[k] for x in S)
            print(
                "  ",
                k,
                "median",
                round(s.median(v)),
                "p80",
                round(v[int(0.8 * len(v))]),
                "sum",
                round(sum(v)),
            )
        print("   red PRs", sum(x["red"] > 0 for x in S))
    for x in F[-20:]:
        print(
            x["n"],
            x["title"][:60],
            "|w",
            round(x["write"]),
            "o",
            round(x["last2open"]),
            "g",
            round(x["open2green"]),
            "m",
            round(x["green2merge"]),
            "T",
            round(x["total"]),
            "heads",
            x["heads"],
            "red",
            x["red"],
            "app",
            x["app"],
            "test",
            x["test"],
        )
