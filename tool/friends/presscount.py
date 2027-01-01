# needs the output folder of press2.cjs under press/
import glob
import json
import os
import sys

from PIL import Image, ImageChops

for run in sys.argv[1:]:
    print("==", run)
    for line in open(f"press/{run}/out.jsonl"):
        o = json.loads(line)
        d = glob.glob(f"press/{run}/*-{o['off']}")[0]
        F = sorted(glob.glob(f"{d}/{o['who']}-f*.jpg"))
        T = [int(os.path.basename(f).split("-f")[1][:5]) - 10000 for f in F]
        shots = [Image.open(f).convert("RGB").resize((411, 915)) for f in F]
        but = [i.getpixel((60, 863)) for i in shots]
        B = [
            k for k, b in enumerate(but) if T[k] > 0 and b[2] > b[0] + 30 and b[2] > 75
        ]
        if not B:
            print(o["who"], "no board seen", T[:8])
            continue
        n = B[0]
        base = shots[min(n + 1, len(shots) - 1)].crop((110, 848, 300, 880)).convert("L")
        tick = None
        for k in range(n + 1, len(shots)):
            h = ImageChops.difference(
                base, shots[k].crop((110, 848, 300, 880)).convert("L")
            ).histogram()
            if sum(h[60:]) > 120:
                tick = T[k]
                break
        print(
            o["who"],
            "finger",
            o["down"],
            "heard",
            o["handled"],
            "board seen",
            T[n],
            "| finger minus board",
            o["down"] - T[n],
            "|",
            f"TICKED at {tick}" if tick else "-",
        )
