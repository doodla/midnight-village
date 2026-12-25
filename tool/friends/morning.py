# morning.py ev : contact sheet, every friend's last picture before and first three after each morning
import glob
import json
import os
import sys

from PIL import Image, ImageDraw

for e in sys.argv[1:]:
    L = [json.loads(line) for line in open(e + "/ref/log.jsonl")]
    off = os.path.getmtime(e + "/ref/tokens.json")
    D = [x["t"] for x in L if x["ev"] == "phase" and x["phase"] == "discussion"]
    names = json.load(open(e + "/ref/tokens.json"))
    names = list(names) if isinstance(names, dict) else [n.get("name") for n in names]
    for g, d in enumerate(D, 1):
        o = Image.new("RGB", (len(names) * 2 * 210, 3 * 480))
        for i, w in enumerate(names):
            F = sorted(
                [
                    (os.path.getmtime(f) - off - d, f)
                    for f in glob.glob(f"{e}/ref/{w}-*.jpg")
                ]
            )
            c = [x for x in F if x[0] < 0][-3:] + [x for x in F if 0 <= x[0] < 25][:3]
            for k, (t, f) in enumerate(c[:6]):
                m = Image.open(f).convert("RGB").resize((205, 456))
                x = (i * 2 + (k // 3)) * 210
                y = (k % 3) * 480
                o.paste(m, (x, y))
                ImageDraw.Draw(o).text(
                    (x + 4, y + 458), f"{w} g{g} {t:+.1f}", fill="yellow"
                )
        o.save(f"morning-{e}-g{g}.png")
