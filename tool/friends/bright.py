import sys

from PIL import Image

im = Image.open(sys.argv[1]).convert("L")


def q(x, y):
    c = im.crop((x - 45, y - 10, x + 45, y + 10))
    h = c.histogram()
    n = 0
    t = c.width * c.height
    for v in range(255, -1, -1):
        n += h[v]
        if n > t * 0.3:
            return v


b = sorted(((q(x, y), x, y) for x in (142, 262) for y in (619, 661)), reverse=True)
print(b[0][1], b[0][2], b[0][0], b[1][0])
