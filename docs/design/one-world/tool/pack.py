"""Cuts the trial's pictures and packs them into two sheets (site/a/*.webp + site/atlas.js).

The trial: one stretch of the game as one continuous place, in WebGL2. It lives on its own branch;
nothing in the app or the server uses it. site/ is the page (village.html, published as index.html; paper.js draws, world.js is the village
and the night, meter.js is the speed loop's meter, copied unchanged). art/ holds the new pictures on
green (round 1's table, houses and people are kept but no longer used): gpt-image-2, images/edits, quality high, 24 Dec 2026, one call each, two of the game's own
pictures as style references. tool/film.js plays the page in headless Chrome and keeps stills; with
no graphics chip there, its frame times say nothing about a phone.

Run: uv run --with numpy --with pillow --with scipy python docs/design/one-world/tool/pack.py
"""

import json
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as nd

HERE = Path(__file__).resolve().parents[1]
ART = HERE.parent / "art"
OUT = HERE / "site"
rng = np.random.default_rng(7)


def fit(im, h=None, w=None):
    r = (h / im.height) if h else (w / im.width)
    return im.resize(
        (max(1, round(im.width * r)), max(1, round(im.height * r))), Image.LANCZOS
    )


def grade(rgb):
    """The look guide's grade: blues less blue and nearer violet, darks lifted."""
    im = Image.fromarray((np.clip(rgb, 0, 1) * 255).astype("uint8")).convert("HSV")
    a = np.asarray(im).astype(float)
    hue = a[..., 0] * 360 / 255
    blue = (hue > 190) & (hue < 265)
    a[..., 0] = np.where(blue, (hue + 12) * 255 / 360, a[..., 0])
    a[..., 1] = np.where(blue, a[..., 1] * 0.8, a[..., 1])
    out = (
        np.asarray(
            Image.fromarray(a.clip(0, 255).astype("uint8"), "HSV").convert("RGB")
        )
        / 255
    )
    return out**0.9


def key(name):
    a = (
        np.asarray(Image.open(HERE / "art" / f"{name}.png").convert("RGB")).astype(
            float
        )
        / 255
    )
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    spill = g - np.maximum(r, b)
    alpha = np.clip(1 - (spill - 0.08) / 0.42, 0, 1)
    g2 = np.minimum(g, np.maximum(r, b))
    rgb = np.dstack([r, g2, b])
    solid = alpha > 0.97
    idx = nd.distance_transform_edt(~solid, return_distances=False, return_indices=True)
    rgb = np.where(solid[..., None], rgb, rgb[idx[0], idx[1]])
    return np.dstack([grade(rgb), alpha])


def pieces(a, least=4000, join=3):
    on = a[..., 3] > 0.3
    lab, _ = nd.label(nd.binary_dilation(on, iterations=join) if join else on)
    out = []
    for i, s in enumerate(nd.find_objects(lab)):
        m = lab[s] == i + 1
        if m.sum() < least:
            continue
        p = a[s].copy()
        p[..., 3] *= m
        out.append((s[0].start, s[1].start, p))
    return out


def img(p):
    return Image.fromarray((np.clip(p, 0, 1) * 255).astype("uint8"), "RGBA")


def grain(h, w, amount=0.05):
    n = nd.gaussian_filter(rng.standard_normal((h, w)), 0.7)
    n += 1.6 * nd.gaussian_filter(rng.standard_normal((h, w)), 2.2)
    fib = nd.gaussian_filter(rng.standard_normal((h, w)), (0.5, 5)) * 2
    n = n / n.std() + fib / fib.std() * 0.6
    return 1 + amount * n


def wave(w, scale, amp, seed):
    r = np.random.default_rng(seed)
    v = np.zeros(w)
    for o in range(6):
        k = nd.gaussian_filter1d(r.standard_normal(w * 3), scale / 2**o, mode="wrap")[
            w : 2 * w
        ]
        v += k / k.std() * amp / 2.1**o
    return v


def torn(w, h, seed, edges="tblr", rough=2.2, base=(0.95, 0.93, 0.89)):
    """White-ish paper with torn edges: tinted by the page, so one piece serves every colour."""
    y, x = np.mgrid[0:h, 0:w].astype(float)
    d = np.full((h, w), 99.0)
    pad = rough * 2.2
    if "t" in edges:
        d = np.minimum(d, y - pad - wave(w, 26, rough, seed)[None, :])
    if "b" in edges:
        d = np.minimum(d, h - 1 - y - pad - wave(w, 26, rough, seed + 1)[None, :])
    if "l" in edges:
        d = np.minimum(d, x - pad - wave(h, 26, rough, seed + 2)[:, None])
    if "r" in edges:
        d = np.minimum(d, w - 1 - x - pad - wave(h, 26, rough, seed + 3)[:, None])
    a = np.clip(d + 0.5, 0, 1)
    g = grain(h, w, 0.03)
    lip = np.clip(1 - d / 5, 0, 1) * 0.10
    rgb = np.clip(np.array(base)[None, None] * (g * (0.94 + lip))[..., None], 0, 1)
    return img(np.dstack([rgb, a]))


def ridge(w, h, seed, amp):
    y, _ = np.mgrid[0:h, 0:w].astype(float)
    top = h * 0.36 + wave(w, 170, amp, seed) + wave(w, 9, 1.6, seed + 5)
    t = np.linspace(0, 1, w)
    top += (top[0] - top[-1]) * (t - 0.5)
    d = y - top[None, :]
    a = np.clip(d + 0.5, 0, 1)
    lip = np.clip(1 - d / 6, 0, 1) * 0.22
    g = grain(h, w, 0.045)
    v = np.clip(g * (0.82 + lip), 0, 1)
    return img(np.dstack([v, v, v, a]))


def rounded(im, r):
    k = 3
    m = Image.new("L", (im.width * k, im.height * k), 0)
    from PIL import ImageDraw

    ImageDraw.Draw(m).rounded_rectangle(
        (0, 0, m.width - 1, m.height - 1), r * k, fill=255
    )
    im = im.convert("RGBA")
    im.putalpha(m.resize(im.size, Image.LANCZOS))
    return im


def disc(im, d):
    """The moon alone, round: its painted shadow stays behind (the page casts its own)."""
    im = im.resize((d, d), Image.LANCZOS)
    y, x = np.mgrid[0:d, 0:d] - (d - 1) / 2
    a = np.asarray(im).astype(float) / 255
    a[..., 3] = np.clip(
        d / 2
        - 5
        + wave(720, 20, 0.7, 9)[
            (np.degrees(np.arctan2(y, x)) * 2 + 360).astype(int) % 720
        ]
        - np.hypot(x, y),
        0,
        1,
    )
    return img(a)


class Sheet:
    def __init__(self, name, size):
        self.name, self.size, self.items = name, size, []

    def add(self, key_, im):
        self.items.append((key_, im.convert("RGBA")))

    def pack(self, atlas, index):
        w, h = self.size
        sheet = Image.new("RGBA", self.size, (0, 0, 0, 0))
        gap, unit = 8, 8
        floor = np.zeros(w // unit, int)  # how far down each strip is taken
        for k, im in sorted(self.items, key=lambda t: -t[1].height):
            n = -(-(im.width + gap) // unit)
            tops = [floor[c : c + n].max() for c in range(len(floor) - n + 1)]
            c = int(np.argmin(tops))
            x, y = c * unit, int(tops[c])
            if y + im.height + gap > h:
                raise SystemExit(f"{self.name}: no room for {k}")
            sheet.paste(im, (x + 4, y + 4))
            atlas[k] = [index, x + 4, y + 4, im.width, im.height]
            floor[c : c + n] = y + im.height + gap
        print(self.name, "used", floor.max(), "of", h)
        # The paper's own colour runs on under the clear pixels: no dark rim in small sizes.
        a = np.asarray(sheet).astype(float)
        solid = a[..., 3] > 0
        idx = nd.distance_transform_edt(
            ~solid, return_distances=False, return_indices=True
        )
        a[..., :3] = a[..., :3][idx[0], idx[1]]
        sheet = Image.fromarray(a.astype("uint8"), "RGBA")
        sheet.save(OUT / "a" / f"{self.name}.webp", quality=86, method=6, exact=False)


props, cards = Sheet("props", (2048, 2048)), Sheet("cards", (2048, 2048))

SKIN = HERE.parents[2] / "frontend/assets/skins/shadow_paper"


def rope(w, h, turns):
    """A twisted cord lying along x: one strand over the other, round in the light."""
    y, x = np.mgrid[0:h, 0:w].astype(float)
    v = (y - (h - 1) / 2) / (h / 2)
    ph = (x / w * turns + v * 0.42) % 1
    strand = np.sin(np.pi * ph) ** 0.7
    edge = 0.9 + 0.1 * np.abs(np.sin(np.pi * ((x / w * turns) % 1)))
    a = np.clip((edge - np.abs(v)) * h / 2, 0, 1)
    shade = (0.5 + 0.55 * strand) * (1 - 0.45 * v**2) * grain(h, w, 0.06)
    rgb = np.clip(np.array([0.93, 0.80, 0.58])[None, None] * shade[..., None], 0, 1)
    return img(np.dstack([rgb, a]))


def coil(d, cord):
    """The rope wound flat, as it hangs from its nail."""
    y, x = np.mgrid[0:d, 0:d] - (d - 1) / 2
    r, t = np.hypot(x, y), np.arctan2(y, x) / (2 * np.pi)
    k = r / cord - t
    v = (k % 1 - 0.5) * 2
    along = (np.floor(k) + t) * 2 * np.pi * np.maximum(r, 4) / cord
    strand = np.sin(np.pi * ((along * 0.9 + v * 0.42) % 1)) ** 0.7
    shade = (0.5 + 0.55 * strand) * (1 - 0.6 * v**2) * grain(d, d, 0.06)
    a = np.clip(d / 2 - 2 - r, 0, 1)
    rgb = np.clip(np.array([0.93, 0.80, 0.58])[None, None] * shade[..., None], 0, 1)
    return img(np.dstack([rgb, a]))


def round_of(p):
    """A sign without the red rim its picture carries."""
    im = Image.open(p).convert("RGB")
    m = round(im.width * 0.045)
    return im.crop((m, m, im.width - m, im.height - m))


def skin(p):
    return Image.open(SKIN / p).convert("RGBA")


# The village: the houses the atmosphere loop drew, one kind of house in the game.
for k in ("broad", "low", "tall"):
    props.add("h_" + k, Image.open(HERE / f"art/village/house_{k}.png"))
for i in range(1, 4):
    props.add(f"l_{i}", Image.open(HERE / f"art/village/light_{i}.png"))
# The board: today's frame, stones, roof and posts; its blue paper with today's flecks.
props.add("frame", skin("end/frame.webp"))
props.add("cobbles", fit(skin("end/cobbles.webp"), w=760))
props.add("roof", skin("end/roof.webp"))
props.add("post", skin("end/post_l.webp"))
g = grain(560, 380, 0.045)
f = nd.gaussian_filter(rng.standard_normal((560, 380)), (0.9, 1.5))
f = np.clip(f / f.std() - 2.7, 0, 1) * 0.5
c = np.array([0.165, 0.18, 0.375])[None, None] * g[..., None]
c = c + f[..., None] * np.array([0.35, 0.36, 0.5])
props.add("board", Image.fromarray((np.clip(c, 0, 1) * 255).astype("uint8")))
props.add("rope", rope(160, 22, 8))
props.add("coil", coil(230, 13))

pr = pieces(key("props"), 3000)
top = sorted([p for p in pr if p[0] < 480], key=lambda p: p[1])
low = sorted([p for p in pr if p[0] >= 480], key=lambda p: p[1])
print("props", len(top), len(low))
props.add("tree0", img(top[0][2]))
props.add("tree1", img(top[1][2]))
props.add("lantern", fit(img(top[2][2]), h=330))
props.add("fence", fit(img(low[0][2]), w=360))
props.add("grass", fit(img(low[1][2]), w=260))

moon = Image.open(ART / "layers/night-village/moon.png").convert("RGBA")
ma = np.asarray(moon).astype(float) / 255
lab, n = nd.label(ma[..., 3] > 0.9)
b = nd.find_objects(lab)[int(np.argmax(nd.sum(lab > 0, lab, range(1, n + 1))))]
cards.add(
    "moon",
    disc(
        moon.crop((b[1].start - 1, b[0].start - 1, b[1].stop + 1, b[0].stop + 1)), 430
    ),
)
cards.add("sun", fit(Image.open(ART / "dawn/sun_warm.png").convert("RGBA"), h=300))
for i in (1, 2, 5):
    c = Image.open(ART / f"end/crow4-{i}.png").convert("RGBA")
    props.add(f"crow{i}", fit(c, w=130))
cl = (
    np.asarray(
        Image.open(ART / "layers/night-village/clouds_dark_bleed16.png").convert("RGBA")
    ).astype(float)
    / 255
)
for i, (_, _, p) in enumerate(
    sorted(pieces(cl, 2500), key=lambda p: -p[2].shape[1])[:2]
):
    q = p.copy()
    v = q[..., :3].mean(-1, keepdims=True)
    q[..., :3] = np.clip(v / v[q[..., 3] > 0.9].mean() * 0.82, 0, 1)
    props.add(f"cloud{i}", img(q))
for i in range(3):
    props.add(f"ridge{i}", ridge(1000, 150, 40 + i * 9, 13 + 5 * i))
props.add("slip", torn(420, 104, 3))
props.add("tag", torn(300, 72, 11, rough=1.5))
cards.add("note", torn(420, 300, 21))
g = np.clip(grain(256, 256, 0.05) * 0.86, 0, 1)
props.add("paper", Image.fromarray((np.dstack([g] * 3) * 255).astype("uint8")))

# The cards: the game's own portraits and backs, on bone paper.
ROLES = ["seer", "robber", "werewolf_snarl", "troublemaker", "insomniac", "villager"]
for r in ROLES:
    im = Image.open(ART / "roles" / f"{r}.jpg").convert("RGB")
    im = im if r == "seer" else fit(im, w=420)
    cards.add(r.split("_")[0], im)
back = fit(Image.open(ART / "card-backs/moon.jpg").convert("RGB"), w=520)
cards.add("back", rounded(back, 14))
cards.add("face", rounded(torn(420, 560, 31, edges=""), 14))
for r in ["minion", "hunter", "drunk", "mason", "tanner", "doppelganger"]:
    cards.add(r, fit(Image.open(ART / "roles" / f"{r}.jpg").convert("RGB"), w=188))
for s in [
    "hare",
    "key",
    "scythe",
    "bell",
    "crow",
    "thorn",
    "lantern",
    "broom",
    "kettle",
]:
    im = fit(round_of(ART / "tokens" / f"{s}.jpg"), h=200)
    props.add("t_" + s, rounded(im, 100))

atlas = {}
props.pack(atlas, 0)
cards.pack(atlas, 1)
(OUT / "atlas.js").write_text(
    "// Made by tool/pack.py: where each cut-out lies on its sheet [sheet, x, y, w, h].\n"
    f"const ATLAS = {json.dumps(atlas)};\n"
)
