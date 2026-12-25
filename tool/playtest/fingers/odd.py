"""The strangest stills: each one's distance to its nearest likeness in OTHER games, by its
picture and by its words. Nothing here knows what a fault is."""

import glob
import json
import re
import sys

import numpy as np
from PIL import Image

NAMES = "Ada|Bea|Cal|Dan|Eve|Fay|Gil|Hal|Ivy|Jon"
ROLES = "Doppelganger|Werewolf|Werewolves|Minion|Mason|Seer|Robber|Troublemaker|Drunk|Insomniac|Villager|Hunter|Tanner|Village"


def words(t):
    out = set()
    for line in t.splitlines():
        line = re.sub(NAMES, "N", line)
        line = re.sub(ROLES, "R", line)
        line = re.sub(r"\d+", "#", line)
        line = re.sub(r"^[A-Z0-9#]{5,6}$", "CODE", line)
        line = re.sub(r"(N, )+N|(R, )+R", lambda m: m[0][0] + "s", line)
        if line.strip():
            out.add(line.strip())
    return frozenset(out)


fs = [f[:-4] for f in sorted(glob.glob("frontend/build/playtest_table*/*/*/*.txt"))]
pic, ws, game, keep = [], [], [], []
for f in fs:
    try:
        im = Image.open(f + ".png").convert("RGB").resize((20, 44))
    except OSError:
        continue
    pic.append(np.asarray(im, np.float32).ravel() / 255)
    ws.append(words(open(f + ".txt").read()))
    game.append(f.rsplit("/", 1)[0])
    keep.append(f)
X = np.stack(pic)
g = np.array(game)
n = len(keep)
vocab = {w: i for i, w in enumerate(sorted(set().union(*ws)))}
B = np.zeros((n, len(vocab)), np.float32)
for i, w in enumerate(ws):
    for x in w:
        B[i, vocab[x]] = 1
df = B.sum(0)
idf = np.log(n / df)
W = B * idf
W /= np.linalg.norm(W, axis=1, keepdims=True) + 1e-6
sq = (X**2).sum(1)
P = np.sqrt(np.maximum(sq[:, None] + sq[None] - 2 * X @ X.T, 0)) / np.sqrt(X.shape[1])
T = 1 - W @ W.T
D = P / np.median(P) + T
D[g[:, None] == g[None]] = 9
near = np.sort(D, axis=1)[:, :3].mean(1)
order = np.argsort(-near)
seen = {}
out = []
for i in order:
    k = ws[i]
    if any(len(k & o) / max(1, len(k | o)) > 0.6 for o in seen):
        continue
    seen[k] = 1
    out.append((float(near[i]), keep[i]))
    if len(out) == int(sys.argv[1]):
        break
print(n, "stills", len(set(game)), "games", len(vocab), "kinds of line")
for s, f in out:
    print(
        f"{s:.2f}",
        f.replace("", ""),
        "|",
        open(f + ".txt").read().replace("\n", " / ")[:170],
    )
json.dump(out, open(sys.argv[2], "w"))
