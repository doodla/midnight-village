import sys

from PIL import Image

out, *F = sys.argv[1:]
W = Image.new("RGB", (300 * len(F), 668))
for k, f in enumerate(F):
    W.paste(Image.open(f).convert("RGB").resize((300, 668)), (300 * k, 0))
W.save(out)
