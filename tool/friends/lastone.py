# lastone.py <evening>: who the table waited for
import itertools
import json
import sys

ev = sys.argv[1]
L = [json.loads(line) for line in open(ev + "/ref/log.jsonl")]
ph = [(d["t"], d["phase"], d["wave"], d["game"]) for d in L if d["ev"] == "phase"]
ph.append((9e9, "end", 0, ""))
for (t, p, w, _g), (t2, _, _, _) in itertools.pairwise(ph):
    if p not in ("night", "discussion", "voting") or t2 > 9e8:
        continue
    if p == "night" and w != 0:
        continue
    T = {}
    for d in L:
        if (
            d.get("ev") == "act"
            and d.get("cmd") == "tap"
            and t < d["t"] < t2 + 1
            and int(float(d["a"][1])) > (840 if p != "night" else 760)
        ):
            T.setdefault(d["who"], []).append(round(d["t"] - t, 1))
    o = sorted(T.items(), key=lambda x: x[1][-1])
    print(f"{p} {w} lasts {t2 - t:.0f}s")
    print("  ", o)
    if len(o) > 1:
        a, b = o[0][1][-1] + t, t2
        nine = o[-2][1][-1] + t
        said = [d for d in L if d["ev"] == "say" and nine - 2 < d["t"] < b + 3]
        print(
            f"   first->end {b - a:.0f}s, last but one->end {b - nine:.0f}s, last {o[-1][0]}"
        )
        for d in said:
            print("     ", d["t"], d["who"], d["text"])
