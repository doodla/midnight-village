import datetime as d
import json
import statistics as s


def when(x):
    return d.datetime.fromisoformat(x.replace("Z", "+00:00"))


A = json.load(open("flow.json"))
A.sort(key=lambda x: x["merged"])
seen = set()
R = []
for x in A:
    k = list(json.load(open(f"gh2/c{x['n']}.json")))
    own = [
        c
        for c in k
        if len(c["parents"]) == 1
        and (c["commit"]["author"]["date"], c["commit"]["message"].split("\n")[0])
        not in seen
    ]
    seen |= {
        (c["commit"]["author"]["date"], c["commit"]["message"].split("\n")[0])
        for c in k
    }
    if not own or not x["felt"]:
        continue
    t = sorted(when(c["commit"]["author"]["date"]) for c in own)
    m = when(x["merged"])
    o = m - d.timedelta(minutes=x["green2merge"] + x["open2green"])

    def f(a, b):
        return (b - a).total_seconds() / 60

    R.append(
        {
            "n": x["n"],
            "total": f(t[0], m),
            "first2last": f(t[0], t[-1]),
            "last2merge": f(t[-1], m),
            "first2open": max(0, f(t[0], o)),
            "open2merge": f(o, m),
            "own": len(own),
            "app": x["app"],
            "red": x["red"],
            "title": x["title"],
            "merged": x["merged"],
        }
    )
json.dump(R, open("own2.json", "w"))
for nm, S in (
    ("all", R),
    ("last20", R[-20:]),
    ("app<=60", [r for r in R if r["app"] <= 60]),
):
    print(
        nm,
        len(S),
        {
            k: (
                round(s.median(r[k] for r in S)),
                round(sorted(r[k] for r in S)[int(0.8 * len(S))]),
            )
            for k in (
                "total",
                "first2open",
                "open2merge",
                "first2last",
                "last2merge",
                "own",
            )
        },
    )
print(
    "one own commit:",
    sum(r["own"] == 1 for r in R),
    "2-3:",
    sum(r["own"] in (2, 3) for r in R),
    "4+:",
    sum(r["own"] > 3 for r in R),
)
