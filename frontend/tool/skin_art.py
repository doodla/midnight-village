# /// script
# requires-python = ">=3.14"
# dependencies = [
#     "pillow==12.3.0",
# ]
# ///
"""Make Shadow paper's phone-sized art from the originals in docs/design/art/.

    uv run tool/skin_art.py

(`just skin-art`, from frontend/.) Writes
assets/skins/shadow_paper/{roles,tokens,scenes}/<name>.webp: each original
resized to the size the skin's ArtSet declares
(lib/design_system/skin/skins/shadow_paper.dart) and encoded as WebP (the card
backs, docs/design/art/card-backs/<name>.jpg, go to scenes/card_back_<name>.webp). The
output is deterministic: run it twice and the files do not change.

The night roles' faces (the talk's night order, NightRail) are square cuts of
their portraits around the face, assets/skins/shadow_paper/faces/<name>.webp,
so a disc a finger wide decodes a small picture, never a whole portrait.

The layered scenes (docs/design/art/layers/<scene>/*.png, full-canvas alpha
masters, see PROVENANCE.md there) become assets/skins/shadow_paper/layers/
<scene>/<layer>.webp, each cut to the box its paint covers, so a cloud holds a
cloud's pixels, not a whole picture. A master wider than its canvas (named
`<layer>_bleedNN.png`) carries mirrored paper outside it (so a layer that slides
sideways still reaches the picture's edge); its output is `<layer>.webp`. What the skin's
LayeredScene must declare for each file (its size and where its top left sits
on the scene's canvas, bleed counted) is printed, and checked by
test/design_system/skin/layered_scene_test.dart, which also draws the layers at
rest and compares them with the flat pictures they were cut from.
"""

from __future__ import annotations

import re
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
ART = ROOT / "docs" / "design" / "art"
OUT = ROOT / "frontend" / "assets" / "skins" / "shadow_paper"

# Sizes in pixels, as the ArtSet declares them.
ROLE = (576, 768)
TOKEN = (192, 192)
CARD_BACK = (600, 800)  # drawn at most 250 wide (S07): sharp at 2.4x
FACE = (96, 96)  # drawn at most 32 wide: sharp at 3x
QUALITY = 75
LAYER_QUALITY = 80
# The layered scenes' canvases (the flat picture each was cut from), in pixels.
CANVAS = {"night_village": (768, 1024), "dawn_gallows": (1024, 768)}
# A layer drawn smaller than its cut, about the cut's centre: the night's moon
# beside the dawn's sun (owner, 4 December 2026).
LAYER_SCALE = {("night_village", "moon"): 0.85}


def _jobs():
    """(source, folder, file name, size) for every picture."""
    for src in sorted((ART / "roles").glob("*.jpg")):
        yield src, "roles", src.stem, ROLE
    for src in sorted((ART / "tokens").glob("*.jpg")):
        yield src, "tokens", src.stem, TOKEN
    for src in sorted((ART / "scenes").glob("*.jpg")):
        name = src.stem.replace("-", "_")
        with Image.open(src) as im:
            size = im.size
        yield src, "scenes", name, size
    # The card backs, one drawn for a whole game (CardBack in
    # lib/design_system/skin/card_back.dart): scenes/card_back_<name>.webp.
    for src in sorted((ART / "card-backs").glob("*.jpg")):
        yield src, "scenes", f"card_back_{src.stem}", CARD_BACK


def _layer_jobs():
    """(source, scene folder, layer name) for every layer master."""
    for scene in sorted((ART / "layers").iterdir()):
        if not scene.is_dir():
            continue
        for src in sorted(scene.glob("*.png")):
            match = re.fullmatch(r"(.+)_bleed\d+", src.stem)
            yield src, scene.name.replace("-", "_"), match[1] if match else src.stem


# Each night role's face in its portrait (576x768): centre x, centre y, side.
FACES = {
    "doppelganger": (290, 330, 300),
    "werewolf_lunge": (370, 300, 320),
    "werewolf_snarl": (300, 430, 340),
    "werewolf_stare": (290, 340, 340),
    "minion": (296, 400, 300),
    "mason": (290, 305, 280),
    "seer": (290, 340, 290),
    "robber": (300, 320, 280),
    "troublemaker": (290, 300, 280),
    "drunk": (272, 300, 280),
    "insomniac": (284, 335, 280),
}


def _faces() -> None:
    folder = OUT / "faces"
    folder.mkdir(parents=True, exist_ok=True)
    for name, (x, y, side) in FACES.items():
        im = Image.open(ART / "roles" / f"{name}.jpg").convert("RGB")
        assert im.size == ROLE, name
        half = side // 2
        im = im.crop((x - half, y - half, x + half, y + half))
        im.resize(FACE, Image.LANCZOS).save(
            folder / f"{name}.webp", "WEBP", method=6, quality=QUALITY
        )
        print(f"faces/{name}.webp")


def _layers() -> None:
    for src, scene, name in _layer_jobs():
        im = Image.open(src)
        canvas = CANVAS[scene]
        if im.width < canvas[0] or im.height < canvas[1]:
            # A sprite (the sun): placed by its own centre, kept whole.
            path = OUT / "layers" / scene / f"{name}.webp"
            im.save(path, "WEBP", method=6, quality=LAYER_QUALITY, alpha_quality=100)
            print(f"layers/{scene}/{name}.webp  size {im.width}x{im.height}  sprite")
            continue
        # A master wider than the canvas carries mirrored paper outside it.
        extra = (im.width - canvas[0], im.height - canvas[1])
        assert min(extra) >= 0 and extra[0] % 2 == 0 and extra[1] % 2 == 0, src
        bleed = (extra[0] // 2, extra[1] // 2)
        if im.mode == "RGBA":
            # The box the layer paints in (alpha above 0), nothing around it.
            box = im.getchannel("A").getbbox()
        else:
            box = (0, 0, *im.size)
        assert box is not None, f"{src} is empty"
        im = im.crop(box)
        if scale := LAYER_SCALE.get((scene, name)):
            cut = im.size
            im = im.resize(
                (round(cut[0] * scale), round(cut[1] * scale)), Image.Resampling.LANCZOS
            )
            box = (
                box[0] + (cut[0] - im.width) // 2,
                box[1] + (cut[1] - im.height) // 2,
            )
        path = OUT / "layers" / scene / f"{name}.webp"
        path.parent.mkdir(parents=True, exist_ok=True)
        im.save(path, "WEBP", method=6, quality=LAYER_QUALITY, alpha_quality=100)
        # Where the cut's top left sits on the scene's canvas (the master's
        # bleed is paper outside the canvas).
        print(
            f"layers/{scene}/{name}.webp  size {im.width}x{im.height}"
            f"  anchor ({box[0] - bleed[0]}, {box[1] - bleed[1]})"
        )


# The end board's ornaments (docs/design/art/end/*.png, RGBA masters; PROVENANCE.md
# there) -> assets/skins/shadow_paper/end/<name>.webp. (master, output name, the
# width or (width, height) it is stored at, or None for the master's own size). The
# nine- and three-slice art (banner, frame, roof) keeps its own pixels, because the
# slices are declared in them (lib/design_system/skin/end_art.dart).
END = [
    ("banner", "banner", None),
    ("banner-red", "banner_red", None),
    ("frame4", "frame", None),
    ("roof4", "roof", None),
    ("post4-l", "post_l", None),
    ("post4-r", "post_r", None),
    ("lantern", "lantern", (264, 456)),
    ("crow4-1", "crow_1", 312),
    ("crow4-2", "crow_2", 312),
    ("crow4-3", "crow_3", 312),
    ("crow4-4", "crow_4", 312),
    ("crow4-5", "crow_5", 312),
    ("crow4-6", "crow_6", 312),
    ("cobbles", "cobbles", 1170),
    ("marks-1", "seal", (90, 90)),
    ("marks-4", "ribbon", (153, 193)),
    ("horn", "horn", (164, 216)),
]


def _end() -> None:
    folder = OUT / "end"
    folder.mkdir(parents=True, exist_ok=True)
    for master, name, size in END:
        im = Image.open(ART / "end" / f"{master}.png").convert("RGBA")
        if isinstance(size, int):
            if im.width > size:
                size = (size, round(im.height * size / im.width))
            else:
                size = None
        if size is not None and im.size != size:
            im = im.resize(size, Image.LANCZOS)
        im.save(
            folder / f"{name}.webp",
            "WEBP",
            method=6,
            quality=LAYER_QUALITY,
            alpha_quality=100,
        )
        print(f"end/{name}.webp  size {im.width}x{im.height}")


# The dawn's own pieces (docs/design/art/dawn/*.png; PROVENANCE.md there) ->
# assets/skins/shadow_paper/dawn/<name>.webp at the master's size: the sun is
# drawn up to a quarter of the 390 design pixels wide. (master, alpha kept,
# quality)
DAWN = [("sun_warm", True, LAYER_QUALITY)]


def _dawn() -> None:
    folder = OUT / "dawn"
    folder.mkdir(parents=True, exist_ok=True)
    for name, alpha, quality in DAWN:
        im = Image.open(ART / "dawn" / f"{name}.png")
        im = im.convert("RGBA" if alpha else "RGB")
        extra = {"alpha_quality": 100} if alpha else {}
        im.save(folder / f"{name}.webp", "WEBP", method=6, quality=quality, **extra)
        print(f"dawn/{name}.webp  size {im.width}x{im.height}")


# The settings' opener, drawn 36 wide: sharp at 3.5x. It lies on dark cobbles, so
# it is lighter than its master by this much (docs/design/art/settings/PROVENANCE.md).
COG = (126, 128)
COG_LIGHTER = 1.75


def _settings() -> None:
    folder = OUT / "settings"
    folder.mkdir(parents=True, exist_ok=True)
    im = Image.open(ART / "settings" / "cog.png").convert("RGBA")
    im = im.resize(COG, Image.LANCZOS)
    *paint, alpha = im.split()
    lighter = [band.point(lambda v: min(255, round(v * COG_LIGHTER))) for band in paint]
    im = Image.merge("RGBA", (*lighter, alpha))
    im.save(
        folder / "cog.webp", "WEBP", method=6, quality=LAYER_QUALITY, alpha_quality=100
    )
    print(f"settings/cog.webp  size {im.width}x{im.height}")


# The friends' houses (docs/design/art/village/, `just village-art`): a wall is
# drawn at most 118 wide, so a master (its wall 300) is kept as it is. A sign is the
# token's emblem alone, cut out in one dark paper, drawn at most 48 wide.
SIGN = 128
SIGN_INK = (17, 17, 40)


def _village() -> None:
    folder = OUT / "village"
    folder.mkdir(parents=True, exist_ok=True)
    pieces = [
        (src.stem, Image.open(src)) for src in sorted((ART / "village").glob("*.png"))
    ]
    for src in sorted((ART / "tokens").glob("*.jpg")):
        pieces.append((f"sign_{src.stem}", _sign(Image.open(src))))
    for name, im in pieces:
        im.save(
            folder / f"{name}.webp",
            "WEBP",
            method=6,
            quality=LAYER_QUALITY,
            alpha_quality=100 if not name.startswith("sign_") else 80,
        )
        print(f"village/{name}.webp  size {im.width}x{im.height}")


def _sign(token: Image.Image) -> Image.Image:
    """The bone emblem of [token], without its disc and ring, as one dark shape."""
    light = token.convert("L")
    ring = Image.new("L", light.size)
    edge = round(light.width * 0.1)
    far = light.width - edge
    ImageDraw.Draw(ring).ellipse((edge, edge, far, far), fill=255)
    shape = light.point(lambda v: max(0, min(255, round((v - 100) * 5.1))))
    shape = ImageChops.multiply(shape, ring)
    shape = shape.crop(shape.getbbox())
    shape.thumbnail((SIGN - 4, SIGN - 4), Image.LANCZOS)
    square = Image.new("L", (SIGN, SIGN))
    square.paste(shape, ((SIGN - shape.width) // 2, (SIGN - shape.height) // 2))
    sign = Image.new("RGBA", (SIGN, SIGN), (*SIGN_INK, 0))
    sign.putalpha(square)
    return sign


def main() -> None:
    _layers()
    _village()
    _end()
    _faces()
    _dawn()
    _settings()
    for src, folder, name, size in _jobs():
        im = Image.open(src).convert("RGB")
        if im.size != size:
            im = im.resize(size, Image.LANCZOS)
        path = OUT / folder / f"{name}.webp"
        path.parent.mkdir(parents=True, exist_ok=True)
        im.save(path, "WEBP", method=6, quality=QUALITY)
        print(f"{folder}/{name}.webp")


if __name__ == "__main__":
    main()
