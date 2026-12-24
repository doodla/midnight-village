# /// script
# requires-python = ">=3.14"
# dependencies = [
#     "numpy==2.5.3",
#     "pillow==12.3.0",
# ]
# ///
"""Cut the friends' houses (docs/design/art/village/) out of the raw picture.

    uv run tool/village_art.py

(`just village-art`, from frontend/.) Reads raw/houses.webp, three house fronts on
green, and writes house_low.png, house_tall.png, house_broad.png (each with its window
dark) and light_1.png to light_5.png, the lit glass that lies over any of them, and ember.png, a dropped phone's. Then `just skin-art`
makes the phone's files. Deterministic. PROVENANCE.md there says why each step is done.
"""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ART = Path(__file__).resolve().parents[2] / "docs" / "design" / "art" / "village"

# Every house is brought to one wall width; the eaves reach past it on both sides.
WALL, EAVE = 300, 40
WIDTH = WALL + 2 * EAVE
# The window, one for the whole street, and how far over the foot it stands.
FRAME = (184, 178)
SILL = 11
OUTER = [(2, 5), (181, 1), (183, 176), (4, 175)]
GLASS = [(18, 20), (166, 17), (167, 160), (19, 161)]
BAR = [(16, 51), (168, 48), (168, 56), (16, 59)]
# The lit glass is three flat papers: brown at the pane's edge, amber, and the
# brightest behind the sign. About a third less bright than the one amber button, so
# ten windows are never ten buttons.
EDGE, AMBER, LAMP = (122, 66, 26), (182, 108, 36), (218, 148, 58)
# A dropped phone's light: one low piece behind the sign, dark glass round it.
EMBER = (146, 84, 34)
EMBER_CUT = [
    (33, 74),
    (52, 41),
    (104, 36),
    (143, 52),
    (152, 98),
    (141, 146),
    (96, 157),
    (46, 150),
]
# Five lights, so a street is not one window ten times: how far the amber is cut in
# from the pane (left, top, right), and the lamp's middle and half width.
LIGHTS = [
    ((13, 12, 10), (92, 116), 47),
    ((8, 22, 17), (84, 112), 43),
    ((19, 10, 9), (101, 118), 45),
    ((11, 26, 12), (95, 122), 50),
    ((16, 16, 19), (88, 108), 41),
]


@dataclass(frozen=True)
class House:
    name: str
    box: tuple[int, int, int, int]  # in the raw picture
    wall: tuple[int, int]  # the wall's left and right there
    patch: int  # the raw window is papered over from here (over the foot)
    eave: tuple[int, int]  # the eave over the foot, at the wall's left and right
    roof_from: int  # above this the roof is pressed flatter,
    press: float  # to this share of its height


HOUSES = [
    House("low", (87, 290, 473, 876), (119, 450), 230, (212, 241), 218, 0.44),
    House("tall", (543, 152, 988, 876), (587, 957), 206, (212, 230), 218, 0.44),
    House("broad", (1020, 366, 1484, 877), (1055, 1440), 190, (191, 197), 191, 0.56),
]


def _paper(patch: np.ndarray, width: int, height: int) -> np.ndarray:
    """A patch of paper mirrored out to width x height."""
    p = np.concatenate([patch, patch[:, ::-1]], 1)
    p = np.concatenate([p, p[::-1]], 0)
    tiles = (height // p.shape[0] + 1, width // p.shape[1] + 1, 1)
    return np.tile(p, tiles)[:height, :width].astype(float)


def _grain(patch: np.ndarray) -> np.ndarray:
    paper = _paper(patch, *FRAME)
    return paper - paper.mean((0, 1))


def _cut(points: list[tuple[int, int]]) -> np.ndarray:
    """The polygon as a mask of the window's size, 0 to 1."""
    big = Image.new("L", (FRAME[0] * 4, FRAME[1] * 4))
    ImageDraw.Draw(big).polygon([(x * 4, y * 4) for x, y in points], fill=255)
    return np.array(big.resize(FRAME, Image.Resampling.LANCZOS)) / 255


def _soft(mask: np.ndarray, radius: float) -> np.ndarray:
    image = Image.fromarray((mask * 255).astype("uint8"))
    return np.array(image.filter(ImageFilter.GaussianBlur(radius))) / 255


def _shift(mask: np.ndarray, right: int, down: int) -> np.ndarray:
    return np.roll(np.roll(mask, down, 0), right, 1)


def _picture(values: np.ndarray) -> Image.Image:
    return Image.fromarray(values.clip(0, 255).astype("uint8"))


def _keyed(raw: Image.Image) -> np.ndarray:
    """The raw picture off its green and graded to the game's indigo, RGBA."""
    a = np.array(raw).astype(float)
    green = a[..., 1] - np.maximum(a[..., 0], a[..., 2])
    alpha = _picture(np.clip(1 - (green - 18) / 60, 0, 1) * 255)
    alpha = np.array(alpha.filter(ImageFilter.MinFilter(3)))
    a[..., 1] = np.minimum(a[..., 1], np.maximum(a[..., 0], a[..., 2]))
    hsv = np.array(_picture(a).convert("HSV")).astype(float)
    blue = (hsv[..., 0] > 135) & (hsv[..., 0] < 190)
    hsv[..., 0] += np.where(blue, 5.5, 0)
    hsv[..., 1] *= np.where(blue, 0.8, 1)
    graded = Image.fromarray(hsv.clip(0, 255).astype("uint8"), "HSV").convert("RGB")
    lifted = 255 * (np.array(graded) / 255) ** 0.9
    return np.dstack([lifted, alpha]).astype("uint8")


def _house(sheet: np.ndarray, house: House, inset: np.ndarray, glass: np.ndarray):
    left, top, right, bottom = house.box
    scale = WALL / (house.wall[1] - house.wall[0])
    pad = int(EAVE / scale)
    start, wide = house.wall[0] - pad, house.wall[1] - house.wall[0] + 2 * pad
    cut = np.zeros((bottom - top + 1, wide, 4), "uint8")
    begin, end = max(left, start), min(right + 1, start + wide)
    cut[:, begin - start : end - start] = sheet[top : bottom + 1, begin:end]
    image = Image.fromarray(cut).resize(
        (WIDTH, round(cut.shape[0] * scale)), Image.Resampling.LANCZOS
    )
    foot = image.height - 6
    a = np.array(image)
    wall_paper = a[foot - 120 : foot - 10, EAVE + 8 : EAVE + 50, :3]

    # The raw window, papered over with the wall's own paper.
    mid = WIDTH // 2
    plain = Image.fromarray(_paper(wall_paper, 172, 212).astype("uint8"))
    mask = Image.new("L", plain.size)
    ImageDraw.Draw(mask).rectangle((0, 232 - house.patch, 172, 212), fill=255)
    image.paste(
        plain.convert("RGBA"),
        (mid - 86, foot - 232),
        mask.filter(ImageFilter.GaussianBlur(2)),
    )

    # Two rows of five stand on a small phone: a lower wall, a flatter roof.
    foot -= 14
    a = np.array(image)[:foot]
    roof = Image.fromarray(a[: foot - house.roof_from])
    roof = roof.resize(
        (WIDTH, round(roof.height * house.press)), Image.Resampling.LANCZOS
    )
    a = np.concatenate([np.array(roof), a[foot - house.roof_from :]]).astype(float)
    height = a.shape[0]

    # The wall darker than the roof, and its right side darker still, so ten
    # houses wall to wall stay ten.
    x, y = np.meshgrid(np.arange(WIDTH), np.arange(height))
    along = np.clip((x - EAVE) / WALL, 0, 1)
    eave = house.eave[0] + (house.eave[1] - house.eave[0]) * along
    wall = y > height - eave
    a[..., :3] *= np.where(wall, 0.74, 1.17)[..., None]
    a[..., :3] *= np.where(wall & (x > WIDTH - EAVE - 9), 0.62, 1)[..., None]

    # The window: a cut frame, its shadow on the wall, dark glass set back in it.
    wide, tall = FRAME
    ox, oy = mid - wide // 2, height - tall - SILL
    outer = _cut(OUTER)
    shadow = np.zeros((height, WIDTH))
    shadow[oy + 6 : oy + 6 + tall, ox + 4 : ox + 4 + wide] = outer
    a[..., :3] *= 1 - 0.62 * _soft(shadow, 1.6)[..., None]
    grain = _grain(wall_paper)
    upper = np.clip(outer - _shift(outer, 1, 2), 0, 1) * (np.arange(tall) < 8)[:, None]
    edge = upper + np.clip(outer - _shift(outer, 1, 0), 0, 1)
    frame = (
        np.array([58, 50, 76]) + grain * 1.1 + edge[..., None] * np.array([70, 64, 70])
    )
    pane = (np.array([27, 30, 58]) + grain * 0.7) * (1 - 0.55 * inset[..., None])
    lip = np.clip(glass - _shift(glass, -1, -2), 0, 1)[..., None] * np.array(
        [40, 36, 44]
    )
    window = frame * (1 - glass[..., None]) + pane * glass[..., None] + lip
    place = a[oy : oy + tall, ox : ox + wide, :3]
    place[:] = place * (1 - outer[..., None]) + window * outer[..., None]
    return _picture(a)


def _light(paper, glass, inset, inner, middle, half) -> Image.Image:
    left, top, right = inner
    amber = _cut(
        [
            (18 + left, 24 + top),
            (62, 18 + top),
            (166 - right, 21 + top),
            (169 - right, 104),
            (162 - right, 162),
            (24 + left, 162),
            (17 + left, 96),
        ]
    )
    x, y = middle
    lamp = _cut(
        [
            (x - half, y - 18),
            (x - half // 2, y - 46),
            (x + half // 3, y - 49),
            (x + half - 6, y - 26),
            (x + half, y + 14),
            (x + half // 2, y + 40),
            (x - half // 3, y + 43),
            (x - half + 5, y + 20),
        ]
    )
    colour = np.array(EDGE) * np.ones((*glass.shape, 1))
    for cut, tone in ((amber, AMBER), (lamp, LAMP)):
        colour = colour * (1 - cut[..., None]) + np.array(tone) * cut[..., None]
    colour = (colour + paper * 0.7) * (1 - 0.3 * inset[..., None])
    return _picture(np.dstack([colour, glass * 255]))


# The far street: the same village seen from its roofs, on the sky's stage (390 x 844
# points, two pixels each; `SkyStage`). The hill is new paper; the roofs are the dawn
# gallows' own, laid where the stage lays them, with the ragged ridge that cutting the
# gallows off left behind cut clean, and their two lit windows dark.
STAGE = (780, 1688)
ROOF_TOP = 876  # the stage's rows from here on are roofs.png
HILL = (850, 240)  # hill.png's first row on the stage, and its height
BLEED = 12
LAID = (-434.5, 1.1)  # `SkyStage._roofsLeft`, `_roofsScale`

LEFT = [(-9, 904), (118, 907), (250, 915), (345, 951)]
MIDDLE = [(322, 903), (476, 927), (560, 950), (642, 983)]
RIGHT = [(655, 972), (790, 983)]
Points = list[tuple[int, int]]


def _area(points: Points, blur: float = 0) -> np.ndarray:
    """The polygon as a mask of the whole stage; none reaches under row 1280."""
    big = Image.new("L", (STAGE[0] * 4, 1600))
    ImageDraw.Draw(big).polygon([(x * 4, (y - 880) * 4) for x, y in points], fill=255)
    small = big.resize((STAGE[0], 400), Image.Resampling.LANCZOS)
    if blur:
        small = small.filter(ImageFilter.GaussianBlur(blur))
    mask = np.zeros(STAGE[::-1])
    mask[880:1280] = np.array(small) / 255
    return mask


def _band(ridge: Points, deep: int) -> Points:
    return [(x, y - 6) for x, y in ridge] + [(x, y + deep) for x, y in ridge[::-1]]


def _roofs() -> Image.Image:
    left, scale = LAID
    stage = Image.new("RGBA", STAGE)
    for name in ("roofs_mid", "roofs_near"):
        layer = Image.open(
            ART.parent / "layers" / "dawn-gallows" / f"{name}_bleed12.png"
        ).convert("RGBA")
        # Read back from the stage's pixels into the layer's.
        to_layer = 1 / (2 * scale)
        shift = (BLEED - left / scale, BLEED)
        stage.alpha_composite(
            layer.transform(
                STAGE,
                Image.Transform.AFFINE,
                (to_layer, 0, shift[0], 0, to_layer, shift[1]),
                Image.Resampling.BICUBIC,
            )
        )
    a = np.array(stage).astype(float)
    out, old = a[..., :3], a[..., 3] / 255
    rows = np.arange(STAGE[1])[:, None]

    left_roof = _area([*LEFT, (345, 1010), (-9, 1010)])
    middle_roof = _area([*MIDDLE, (600, 1050), (365, 968), (337, 948)])
    right_roof = _area([*RIGHT, (790, 1010), (700, 1100), (642, 985)])
    whole = np.maximum.reduce(
        [
            _area([*LEFT, (420, 985), (420, 1270), (-9, 1270)]),
            _area([*MIDDLE, (660, 1270), (345, 1270), (338, 950)]),
            _area([(642, 985), *RIGHT, (790, 1270), (630, 1270)]),
        ]
    )
    # What the old cut left (a pole, two chimneys, a step) goes under roof paper.
    for spots, sample, within in (
        (
            [
                _band(LEFT, 16),
                [(155, 900), (275, 905), (275, 955), (155, 942)],
                [(80, 890), (112, 890), (112, 924), (80, 924)],
                [(-5, 898), (14, 898), (14, 938), (-5, 938)],
                [(300, 915), (338, 925), (340, 950), (300, 945)],
            ],
            (120, 962, 200, 1010),
            left_roof * (1 - middle_roof),
        ),
        (
            [_band(MIDDLE, 14), [(318, 898), (334, 898), (344, 950), (333, 950)]],
            (395, 945, 465, 990),
            middle_roof,
        ),
        (
            [
                _band(RIGHT, 14),
                [(640, 950), (700, 962), (700, 1040), (664, 1040), (645, 992)],
            ],
            (712, 1000, 772, 1050),
            right_roof,
        ),
    ):
        x0, y0, x1, y1 = sample
        paper = _paper(a[y0:y1, x0:x1, :3], *STAGE)
        mask = np.maximum.reduce([_area(spot, 2.2) for spot in spots])
        mask = np.where(old < 0.98, 1, mask) * (within > 0.5)
        out = out * (1 - mask[..., None]) + paper * mask[..., None]

    # Each ridge its cut edge, and the middle roof its shadow on the left one.
    notch = _area([(300, 895), (338, 895), (338, 950), (300, 950)])
    cast = np.clip(_shift(middle_roof, -6, 5) - middle_roof, 0, 1) * left_roof * notch
    out *= 1 - 0.55 * cast[..., None]
    for roof, ridge, front in (
        (left_roof, LEFT, 1 - middle_roof),
        (middle_roof, MIDDLE, 1),
        (right_roof, RIGHT, 1 - middle_roof),
    ):
        edge = np.clip(roof - _shift(roof, 0, 2), 0, 1) * _area(_band(ridge, 8)) * front
        out += edge[..., None] * np.array([24.7, 23.9, 28.6])

    # The two old lights, dark like the friends' windows.
    light, warm = out.mean(-1), out[..., 0] > out[..., 2] + 4
    for x0, y0, x1, y1 in ((0, 1114, 60, 1212), (609, 1069, 660, 1138)):
        place = (slice(y0, y1), slice(x0, x1))
        window, lit, level = out[place], warm[place], light[place]
        near = Image.fromarray((lit * 255).astype("uint8")).filter(
            ImageFilter.MaxFilter(9)
        )
        frame = (
            np.array([0.62, 0.6, 0.92]) * np.minimum(level * 0.5 + 16, 60)[..., None]
        )
        window[lit] = frame[lit]
        window[(level < 30) & (np.array(near) > 0)] = (21.6, 24, 46.4)
    alpha = np.where(rows < 1000, whole, old)
    return _picture(np.dstack([out, alpha * 255])).crop((0, ROOF_TOP, *STAGE))


def _hill(house: Image.Image) -> Image.Image:
    """The hill the far street stands on, its top torn; `SkyStage` knows its line."""
    first, tall = HILL
    x = np.arange(STAGE[0])
    tear = np.cumsum(np.random.default_rng(3).normal(0, 0.28, x.size))
    tear -= np.convolve(tear, np.ones(41) / 41, "same")
    line = 2 * (441 - 7 * np.cos((x / 2 - 215) / 390 * 3.1) + (x / 2 - 195) * 0.02)
    line = line + tear * 1.2 - first
    rows = np.arange(tall)[:, None]
    paper = _paper(np.array(house.convert("RGB"))[60:140, 120:250], STAGE[0], tall)
    paper = (paper - paper.mean((0, 1))) * 0.8 + np.array([36, 39, 64])
    # The cut edge catches the light, as the roofs' does; a step of shade under it.
    under = rows - line
    paper = paper + ((under >= 0) & (under < 2.6))[..., None] * 58
    paper = paper - ((under >= 2.6) & (under < 7))[..., None] * 11
    return _picture(np.dstack([paper, np.clip(rows - line, 0, 1) * 255]))


def main() -> None:
    raw = Image.open(ART / "raw" / "houses.webp").convert("RGB")
    glass = _cut(GLASS) * (1 - _cut(BAR))
    # The frame's shadow on the glass: the light comes from the upper left.
    inset = _soft(_shift(1 - glass, 5, 7), 1.2) * glass

    paper = _grain(np.array(raw)[700:790, 234:266])
    for number, (inner, middle, half) in enumerate(LIGHTS, 1):
        _light(paper, glass, inset, inner, middle, half).save(
            ART / f"light_{number}.png"
        )

    ember = (np.array(EMBER) + paper * 0.7) * (1 - 0.3 * inset[..., None])
    ember = np.dstack([ember, glass * _cut(EMBER_CUT) * 255])
    _picture(ember).save(ART / "ember.png")

    sheet = _keyed(raw)
    for house in HOUSES:
        image = _house(sheet, house, inset, glass)
        image.save(ART / f"house_{house.name}.png")
        print(f"house_{house.name}.png  {image.width}x{image.height}")
        if house.name == "tall":
            _hill(image).save(ART / "hill.png")
    _roofs().save(ART / "roofs.png")


if __name__ == "__main__":
    main()
