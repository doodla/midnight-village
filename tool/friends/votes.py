# votes.py <evening>: each vote, from pick to button
import itertools
import json
import sys

ev = sys.argv[1]
L = [json.loads(line) for line in open(ev + "/ref/log.jsonl")]
ph = [(d["t"], d["phase"]) for d in L if d["ev"] == "phase"] + [(9e9, "")]
for (t, p), (u, _) in itertools.pairwise(ph):
    if p == "results":
        print("result", round(t))
    if p == "night":
        print("  deal", round(t))
    if p != "voting":
        continue
    print(f"VOTE {t:.0f} lasts {u - t:.0f}s")
    T = {}
    for d in L:
        if d["ev"] == "act" and d["cmd"] == "tap" and t - 1 < d["t"] < u + 0.5:
            T.setdefault(d["who"], []).append((round(d["t"] - t, 1), *d["a"]))
    for n, x in T.items():
        pr = [a for a in x if int(float(a[2])) > 835]
        pk = [a for a in x if int(float(a[2])) < 835]
        print(
            "  ",
            n,
            "picks",
            [a[0] for a in pk],
            "press",
            [a[0] for a in pr],
            "gap",
            round(pr[0][0] - pk[-1][0], 1) if pr and pk else "?",
        )
