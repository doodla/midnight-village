# tab.py a.json b.json: both sides per moment, then who draws and which papers were made
import collections
import json
import sys


def say(*w):
    sys.stdout.write(" ".join(map(str, w)) + "\n")


S = {p: json.load(open(p)) for p in sys.argv[1:]}


def total(p, i):
    return sum(v[i] for q in p for v in q["ops"].values()) / len(p)


for name, X in S.items():
    say("==", name)
    say(
        "moment | pictures | commands | points | kept max MiB | papers made | most made in one picture"
    )
    for m, p in X.items():
        made = [len(q["made"]) for q in p]
        say(
            m,
            "|",
            len(p),
            "|",
            f"{total(p, 0):.0f} | {total(p, 1):.0f} | {max(q['kept'] for q in p) * 4 / 2**20:.2f} | {sum(made)} | {max(made)}",
        )
    for m in ("vote", "change"):
        if m not in X:
            continue
        by = collections.Counter()
        for q in X[m]:
            for k, v in q["ops"].items():
                by[k[:70]] += v[0] / len(X[m])
        say(m, "draws:", *[f"\n  {n:6.1f} {k}" for k, n in by.most_common(12)])
        say(
            m,
            "made:",
            *[
                f"\n  picture {i}: {w[:110]}"
                for i, q in enumerate(X[m])
                for w in q["made"]
            ],
        )
