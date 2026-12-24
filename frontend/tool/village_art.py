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


if __name__ == "__main__":
    main()
