"""Reads the numbers of every_phone_bench_test.dart: argument one is its file."""

import collections
import json
import sys

A = [json.loads(line) for line in open(sys.argv[1])]
for name, R in (
    ("phones", [r for r in A if r["w"] <= 430]),
    ("wider", [r for r in A if r["w"] > 430]),
):
    b = [r for r in R if r["bad"]]
    print(
        "==",
        name,
        len(b),
        "of",
        len(R),
        collections.Counter(x for r in b for x in r["bad"]).most_common(),
    )
    for x in sorted({x for r in b for x in r["bad"]}):
        q = [r for r in b if x in r["bad"]]

        def f(k, q=q):
            return dict(sorted(collections.Counter(r[k] for r in q).items()))

        print(
            " ",
            x,
            len(q),
            "| h",
            int(min(r["h"] for r in q)),
            "-",
            int(max(r["h"] for r in q)),
            "| w",
            f("w"),
            "| n",
            f("n"),
            "| t",
            f("t"),
            "| set",
            f("set"),
            "| inset",
            f("inset"),
        )
P = [r for r in A if r["w"] <= 430 and r["inset"] == 0]
for t in (1.0, 1.3, 1.6, 2.0):
    print(
        "size at text",
        t,
        {
            s: dict(
                sorted(
                    collections.Counter(
                        int(r["size"]) for r in P if r["t"] == t and r["set"] == s
                    ).items()
                )
            )
            for s in ("short", "usual", "mixed", "long", "oneword")
        },
    )
low = [r for r in P if r["size"] < 14]
print("under 14:", len(low))
D = {(r["set"], r["w"], r["h"], r["n"], r["t"]): r for r in P}
sm = [
    (k, D[k]["size"], D[(*k[:4], 1.0)]["size"])
    for k in D
    if k[4] > 1 and D[k]["size"] < D[(*k[:4], 1.0)]["size"] - 0.05
]
print("larger text, smaller name:", len(sm), sm[:4])
print(
    "smallest card",
    min(r["card"] for r in P),
    "center",
    min(r["center"] for r in P),
    "moon",
    min(r["moon"] for r in A if r["w"] <= 430),
    "hand",
    min(r["hand"] for r in P),
)
# jumps: neighbour heights
