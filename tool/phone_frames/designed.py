"""The clips of `just play-through --driven`: main beside the change, as designed.

One film for each moment both sides kept (driven.py: a picture every 1/60 s of the app's
own clock): once at its own speed, then four times slower, both from the first picture
the moment drew. The words under it stay in the picture wherever the clip goes: it says
nothing about speed on a phone.
"""

import re
import shutil
import subprocess
import tempfile
from pathlib import Path

import film

FPS = 60
SLOWER = 4
REST = 0.5  # s the last picture stands once nothing moves
SAYS = "As designed. Says nothing about speed on a phone."
FONT = (
    Path(__file__).resolve().parents[2]
    / "frontend/assets/fonts/figtree/Figtree-SemiBold.ttf"
)
GAP, HEAD, FOOT = 16, 44, 40
NIGHT, PAPER, AMBER = (15, 16, 48), (243, 236, 217), (228, 161, 58)


def steps(lines):
    """A moment's pictures as one file for each 1/60 s, from its first."""
    if not lines:
        return []
    start, out = lines[0]["ms"], []
    for line in lines:
        at = round((line["ms"] - start) * FPS / 1000)
        out += out[-1:] * (at - len(out))  # steps the app drew nothing in
        out[at:] = [line["file"]]
    return out


def moving(folder, files):
    """`files` up to the last that still differs from the end, and a short rest."""
    if not files:
        return files
    end, cache = film.grey((folder / files[-1]).read_bytes()), {}
    last = 0
    for i, name in enumerate(files):
        if name not in cache:
            picture = film.grey((folder / name).read_bytes())
            cache[name] = film.differing(picture, end) >= film.SAME
        if cache[name]:
            last = i
    return files[: last + 1 + round(REST * FPS)]


def plan(left, right):
    """The clip's pictures: [(left file, right file, words)], a side that is done
    standing on its last."""
    n = max(len(left), len(right))
    pair = [
        (left[min(i, len(left) - 1)], right[min(i, len(right) - 1)]) for i in range(n)
    ]
    slow = [p for p in pair for _ in range(SLOWER)]
    return [(*p, "its own speed") for p in pair] + [
        (*p, f"{SLOWER} times slower") for p in slow
    ]


def clip(out, main, change, shown):
    from PIL import Image, ImageDraw, ImageFont

    font, small = (ImageFont.truetype(str(FONT), s) for s in (24, 18))
    cache = {}

    def picture(folder, name):
        if (folder, name) not in cache:
            cache[folder, name] = Image.open(folder / name).convert("RGB")
        return cache[folder, name]

    with tempfile.TemporaryDirectory() as tmp:
        drawn = {}
        for i, (a, b, words) in enumerate(shown):
            to = Path(tmp) / f"{i:05d}.jpg"
            if (a, b, words) in drawn:
                to.hardlink_to(drawn[a, b, words])
                continue
            left, right = picture(main, a), picture(change, b)
            w, h = left.size
            page = Image.new("RGB", (2 * w + 3 * GAP, HEAD + h + FOOT), NIGHT)
            pen = ImageDraw.Draw(page)
            pen.text((GAP, 8), "Main", PAPER, font)
            pen.text((w + 2 * GAP, 8), "This change", PAPER, font)
            pen.text((page.width - GAP, 12), words, AMBER, small, anchor="ra")
            pen.text((GAP, HEAD + h + 9), SAYS, AMBER, small)
            page.paste(left, (GAP, HEAD))
            page.paste(right, (w + 2 * GAP, HEAD))
            page.save(to, quality=92)
            drawn[a, b, words] = to
        subprocess.run(
            [
                *("ffmpeg", "-y", "-loglevel", "error", "-framerate", str(FPS)),
                *("-i", f"{tmp}/%05d.jpg", "-vf", "pad=ceil(iw/2)*2:ceil(ih/2)*2"),
                *("-pix_fmt", "yuv420p", "-crf", "20", "-movflags", "+faststart"),
                str(out),
            ],
            check=True,
        )


def write(out, change, main, asked):
    """A clip in `out` for each moment `asked` names that both films hold: [path]."""
    if not shutil.which("ffmpeg"):
        print("[play-through] no ffmpeg here: the pictures are kept, no clip is made")
        return []
    sides, made = [dict(film.read(folder)) for folder in (main, change)], []
    for name in sides[1]:
        wanted = any(part.strip() in name for part in asked.split(","))
        lines = [side.get(name, []) for side in sides]
        if not wanted or not all(lines) or lines[1][0]["kind"] != "motion":
            continue
        files = [
            moving(folder, steps(side))
            for folder, side in zip((main, change), lines, strict=True)
        ]
        to = out / f"designed-{re.sub(r'[^a-z0-9]+', '-', name.lower()).strip('-')}.mp4"
        clip(to, main, change, plan(*files))
        print(f"[play-through] {name}, as designed: {to}")
        made.append(to)
    return made
