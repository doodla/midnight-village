# dawn.py ev : touches around each night wave and dawn, per friend
import json
import sys

e = sys.argv[1]
L = [json.loads(line) for line in open(e + "/ref/log.jsonl")]
g = 0
t0 = None
ph = [x for x in L if x["ev"] == "phase"]
for i, p in enumerate(ph):
    if p["phase"] == "night" and p.get("wave") == 0:
        g += 1
    if p["phase"] in ("night", "discussion") and not (
        p["phase"] == "night" and p.get("wave") == 0
    ):
        end = ph[i + 1]["t"] if i + 1 < len(ph) else 1e9
        lim = end if p["phase"] == "night" else p["t"] + 30
        print(
            f"g{g} {p['phase']}:{p.get('wave')} at {p['t']} lasts {round(end - p['t'], 1)}"
        )
        for x in L:
            if (
                p["t"] <= x["t"] < lim
                and x["ev"] == "act"
                and x["cmd"] in ("tap", "hold", "look", "listen", "feel")
            ):
                print(
                    "   +{:.1f} {} {} {}".format(
                        x["t"] - p["t"], x["who"], x["cmd"], str(x["a"])[:60]
                    )
                )
