# follow.py <evening> <from second> <wait>: what was said and felt, and the stages
import json
import os
import sys
import time

e, since, wait = sys.argv[1], float(sys.argv[2]), float(sys.argv[3])
time.sleep(wait)
for line in open(f"{os.environ['FRIENDS_DIR']}/{e}/ref/log.jsonl"):
    x = json.loads(line)
    if x["t"] < since:
        continue
    if x["ev"] in ("say", "feel"):
        print(
            round(x["t"]), x["who"], "~" if x["ev"] == "feel" else ":", x["text"][:230]
        )
    elif x["ev"] == "phase":
        print(round(x["t"]), "=====", x["phase"], x.get("wave") or "")
    elif x["ev"] in ("pageerror", "http", "ref-error"):
        print(round(x["t"]), x["ev"], str(x)[:200])
print("END", round(x["t"]))
