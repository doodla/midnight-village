import os
import sys

from PIL import Image

d, out = sys.argv[1:]
F = sorted(os.listdir(d))
T = [int(f[:5]) for f in F]
end = T[-1]
want = [end - 450 * i for i in range(15, -1, -1)]
P = []
for w in want:
    k = [i for i, t in enumerate(T) if t <= w]
    P.append(F[k[-1] if k else 0])
s = Image.new("RGB", (8 * 206, 2 * 460))
for i, f in enumerate(P):
    s.paste(
        Image.open(os.path.join(d, f)).convert("RGB").resize((200, 445)),
        (206 * (i % 8), 460 * (i // 8)),
    )
s.save(out)
