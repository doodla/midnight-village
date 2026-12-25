# away.py ev... : phones put away >25 s, in which stage; what others say/feel with "left"/"gone"; did the friend vote after
import json
import re
import sys

n = 0
for e in sys.argv[1:]:
    try:
        L = [json.loads(line) for line in open(f"{e}/ref/log.jsonl")]
    except FileNotFoundError:
        continue
    ph = ""
    P = {}
    for x in L:
        if x["ev"] == "phase":
            ph = x["phase"]
        if x["ev"] == "act" and x["cmd"] == "pocket":
            P[x["who"]] = (x["t"], ph)
        if x["ev"] == "act" and x["cmd"] == "open" and x["who"] in P:
            t, p = P.pop(x["who"])
            if x["t"] - t > 25 and p in ("discussion", "voting", "night"):
                n += 1
                print(
                    e,
                    x["who"],
                    p,
                    round(t),
                    "->",
                    round(x["t"]),
                    f"{x['t'] - t:.0f}s back in",
                    ph,
                )
        if x["ev"] in ("say", "feel") and re.search(
            r'says? .{0,20}\bleft\b|\bleft\b.{0,12}(game|table)|"left"|\'left\'|you left|has left|is gone|0 of 5|[0-9] of 5 ready',
            x["text"],
            re.I,
        ):
            print("   ", e, x["t"], x["ev"], x["who"], ":", x["text"][:230])
print(n)
