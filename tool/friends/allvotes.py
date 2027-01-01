# allvotes.py [evenings to leave out]: pick to button over every evening in FRIENDS_DIR
import collections
import glob
import itertools
import json
import os
import sys

S = os.environ["FRIENDS_DIR"] + "/"
N = 0
G = []
nopress = []
runs = set()
clock = []
votes = 0
for f in sorted(glob.glob(S + "ev*/ref/log.jsonl")):
    ev = f.split("/")[-3]
    if ev in sys.argv[1:]:  # evenings to leave out
        continue
    L = []
    for line in open(f):
        try:
            L.append(json.loads(line))
        except ValueError:
            pass
    lim = 120
    for d in L:
        if d.get("ev") == "open" and isinstance(d.get("LENGTHS"), dict):
            lim = d["LENGTHS"].get("voting_seconds", 120)
    ph = [(d["t"], d["phase"]) for d in L if d.get("ev") == "phase" and d.get("phase")]
    for (t, p), (u, q) in itertools.pairwise(ph):
        if p != "voting" or q != "results":
            continue
        votes += 1
        if u - t >= lim - 3:
            clock.append((ev, round(t), round(u - t)))
        T = collections.defaultdict(list)
        for d in L:
            if d.get("ev") == "act" and d.get("cmd") == "tap" and t < d["t"] < u + 0.3:
                try:
                    T[d["who"]].append((d["t"], float(d["a"][0]), float(d["a"][1])))
                except ValueError:
                    pass
        for w, x in T.items():
            pk = [a for a in x if 90 < a[2] < 800]
            pr = [a for a in x if a[2] >= 835]
            if not pk:
                continue
            N += 1
            runs.add(ev)
            first = pk[0][0]
            later = [a[0] for a in pr if a[0] > first]
            if not later:
                nopress.append((ev, round(t), w))
                continue
            last = max(a[0] for a in pk if a[0] < later[0])
            g = later[0] - last
            G.append(g)
            if g > 10:
                call = [
                    d
                    for d in L
                    if d.get("ev") == "say"
                    and d["who"] != w
                    and last + 1 < d["t"] < later[0] + 0.5
                    and w.lower() in d["text"].lower()
                ]
                note = [
                    d["text"][:110]
                    for d in L
                    if d.get("ev") in ("feel",)
                    and d["who"] == w
                    and last < d["t"] < later[0] + 9
                ]
                print(ev, round(t), w, round(g), "s", "CALLED" if call else "-", note)
print(
    "votings",
    votes,
    "votes with pick",
    N,
    "runs",
    len(runs),
    ">10s",
    sum(g > 10 for g in G),
    ">20s",
    sum(g > 20 for g in G),
    "nopress",
    nopress,
    "ended by clock",
    clock,
)
