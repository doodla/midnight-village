"""A film's strips: the game a row per moment, for a reader (a person or a model).

`draw(folder)` reads a film (film.py) and writes `strip-001.png`, ...: each page one
moment's row, its frames in the order they came (a rest's still; a moving moment's
burst), each with its number, the milliseconds since its moment began and how many
near-identical frames it stands for. A frame shot on the slowed clock is framed in red
and says so. A moment with more frames than a row holds goes on over the next pages.
`shown` ({moment: (its frames, main's)}, beside.drawn) draws only those of a moment.

Pages are at most LONG px on their long side (what a model reads without shrinking it)
and each phone at least PHONE px wide (its 12-point words stay legible), so a page
holds one row of COLUMNS phones.

`draw(folder, beside=other)` lays the same moment of a second film (main's, `just
play-through`'s later pieces) beside each row: each film then gets half the columns,
this one on the left. Without one, one film takes every column. A still beside a still
fills its empty column with the parts where the two differ once lined up (lined_up.py:
a board moved by a few px is not a difference, a plate over a name is), the same parts
on both sides, at one scale up to ZOOM times the phone beside them, as many to a row as
fit: a name a pixel covers is read there. When they are too many to enlarge, the one
box where the two differ pixel by pixel (differing_box) is drawn instead.

    uv run tool/phone_frames/strip.py <film folder> [<film beside it>]
"""

import math
import os
import sys

import lined_up
from film import THRESHOLD, read

LONG = 1568
PHONE = 390
GAP = 2
SEAM = 4  # between this film's half and the other's
HEAD = 30  # the moment's name above its row
FOOT = 24  # a frame's number and time under it
COLUMNS = (LONG + GAP) // (PHONE + GAP)
ZOOM = 4  # the most a still's differing parts are enlarged, times the phone beside
MARGIN = 10  # px of screen kept around it
APART = 8  # px between two enlarged parts


def phone_height(size):
    """A frame of `size` (w, h) at PHONE px wide."""
    return round(PHONE * size[1] / size[0])


def page_size(size, two):
    """(width, height) of a page whose frames are `size` (w, h) as captured."""
    seam = SEAM - GAP if two else 0
    width = COLUMNS * PHONE + (COLUMNS - 1) * GAP + seam
    height = HEAD + phone_height(size) + FOOT
    if max(width, height) > LONG:
        raise ValueError(
            f"a {size[0]}x{size[1]} frame at {PHONE} px wide makes a {width}x{height}"
            f" page, over {LONG} px"
        )
    return width, height


def rows(mine, theirs=None):
    """The pages of one moment: [[(film, index into its frames, column)]]. `mine` and
    `theirs`: how many frames each film has for it (theirs None: one film)."""
    if theirs is None:
        per = COLUMNS
        sides = [(0, mine, 0)]
    else:
        per = COLUMNS // 2
        sides = [(0, mine, 0), (1, theirs, per)]
    count = max(1, *(math.ceil(n / per) for _, n, _ in sides))
    pages = []
    for p in range(count):
        page = []
        for film, n, first in sides:
            for i in range(p * per, min(n, (p + 1) * per)):
                page.append((film, i, first + i - p * per))
        pages.append(page)
    return pages


def x_of(column, two):
    """The left edge of a column on a page."""
    seam = (SEAM - GAP) if two and column >= COLUMNS // 2 else 0
    return column * (PHONE + GAP) + seam


def moments(mine, theirs=None):
    """[(name, my lines, their lines or None)] in my film's order, then the moments
    only theirs has."""
    order = [(name, lines, None) for name, lines in mine]
    if theirs is None:
        return order
    by_name = dict(theirs)
    out = [(name, lines, by_name.get(name, [])) for name, lines, _ in order]
    seen = {name for name, _ in mine}
    out += [(name, [], lines) for name, lines in theirs if name not in seen]
    return out


def label(line):
    text = f"#{line['n']}  +{line['ms']} ms"
    if line.get("count", 1) > 1:
        text += f"  x{line['count']}"
    if line["kind"] == "still":
        text += "  at rest"
    if line.get("slowed"):
        text += "  SLOWED"
    return text


def differing_box(a, b, boxes=(), margin=MARGIN):
    """Where two stills of a phone's size differ (a pixel moved by more than THRESHOLD),
    with `margin` around it; their stage clocks' boxes (`boxes`) left out; None when
    nothing differs."""
    from PIL import ImageChops, ImageDraw

    a, b = a.convert("L"), b.convert("L")
    for picture in (a, b):
        draw = ImageDraw.Draw(picture)
        for c in boxes:
            draw.rectangle(
                [c["x"] - 2, c["y"] - 2, c["x"] + c["w"] + 2, c["y"] + c["h"] + 2],
                fill=0,
            )
    found = (
        ImageChops.difference(a, b)
        .point(lambda v: 255 if v > THRESHOLD else 0)
        .getbbox()
    )
    if not found:
        return None
    left, top, right, bottom = found
    return (
        max(0, left - margin),
        max(0, top - margin),
        min(a.size[0], right + margin),
        min(a.size[1], bottom + margin),
    )


def shelves(sizes, scale):
    """Where parts of `sizes` (w, h) go at `scale`, left to right in rows a column
    wide: ([(x, y)], the height used); None when one is wider than the column."""
    places, x, y, row = [], 0, 0, 0
    for w, h in sizes:
        w, h = round(w * scale), round(h * scale)
        if w > PHONE:
            return None
        if x and x + w > PHONE:
            x, y, row = 0, y + row + APART, 0
        places.append((x, y))
        x, row = x + w + APART, max(row, h)
    return places, y + row


def enlarged(a, b, found, tall):
    """Both stills' parts (`found`: [(box in a, box in b)]) in a column each, at the one
    scale that holds them all, at most ZOOM times the phone beside: ([two columns],
    times the phone); None when that is no larger than the phone itself."""
    from PIL import Image

    plain = PHONE / a.size[0]
    sizes = [(x[2] - x[0], x[3] - x[1]) for x, _ in found]
    times = ZOOM
    while times > 1.2:
        laid = shelves(sizes, times * plain)
        if laid and laid[1] <= tall:
            break
        times = round(times - 0.05, 2)
    else:
        return None
    columns = []
    for picture, side in ((a, 0), (b, 1)):
        column = Image.new("RGB", (PHONE, tall), (24, 22, 30))
        for (x, y), boxes, (w, h) in zip(laid[0], found, sizes, strict=False):
            part = picture.crop(boxes[side])
            column.paste(
                part.resize((round(w * times * plain), round(h * times * plain))),
                (x, y),
            )
        columns.append(column)
    return columns, times


def still_parts(a, b, clocks, tall):
    """The columns beside two stills that differ, and times the phone; None when they
    do not differ or nothing can be enlarged."""
    box = differing_box(a, b, clocks)
    if not box:
        return None
    found = lined_up.parts(a, b, clocks)
    made = enlarged(a, b, found, tall) if found else None
    return made or enlarged(a, b, [(box, box)], tall)


def _font(size):
    from PIL import ImageFont

    try:
        return ImageFont.load_default(size=size)
    except TypeError:
        return ImageFont.load_default()


def draw(folder, beside=None, out=None, shown=None):
    """Write the pages; {moment name: [page file]}."""
    from PIL import Image, ImageDraw

    out = out or folder
    mine = read(folder)
    theirs = read(beside) if beside else None
    two = theirs is not None
    first = next((line for _, lines in mine for line in lines), None)
    if first is None:
        return {}
    with Image.open(os.path.join(folder, first["file"])) as im:
        size = im.size
    width, height = page_size(size, two)
    tall = phone_height(size)
    head, foot = _font(18), _font(15)
    folders = [folder, beside] if beside else [folder]
    shown = shown or {}
    pages, number = {}, 0
    for name, my_lines, their_lines in moments(mine, theirs):
        cut = ""
        if name in shown:
            keep, total = shown[name], (len(my_lines), len(their_lines or []))
            my_lines = [x for x in my_lines if x["n"] in keep[0]]
            their_lines = [x for x in their_lines or [] if x["n"] in keep[1]]
            cut = f"  {len(my_lines)} of {total[0]}, main {len(their_lines)} of {total[1]}"
        films = [my_lines, their_lines]
        layout = rows(len(my_lines), len(their_lines) if two else None)
        for p, cells in enumerate(layout, 1):
            number += 1
            page = Image.new("RGB", (width, height), (24, 22, 30))
            d = ImageDraw.Draw(page)
            more = f"  ({p} of {len(layout)})" if len(layout) > 1 else ""
            d.text((6, 5), name + more + cut, fill=(255, 255, 255), font=head)
            if two:
                d.text(
                    (x_of(COLUMNS // 2, two) + 6, 5),
                    "main",
                    fill=(170, 200, 255),
                    font=head,
                )
                seam = x_of(COLUMNS // 2, two) - SEAM // 2 - 1
                d.rectangle((seam, 0, seam + 1, height), fill=(170, 200, 255))
            for film, i, column in cells:
                line = films[film][i]
                x = x_of(column, two)
                with Image.open(os.path.join(folders[film], line["file"])) as im:
                    page.paste(im.convert("RGB").resize((PHONE, tall)), (x, HEAD))
                colour = (255, 220, 120)
                if line.get("slowed"):
                    colour = (255, 90, 90)
                    d.rectangle(
                        (x, HEAD, x + PHONE - 1, HEAD + tall - 1),
                        outline=colour,
                        width=4,
                    )
                d.text((x + 4, HEAD + tall + 3), label(line), fill=colour, font=foot)
            if two and p == 1 and len(my_lines) == len(their_lines) == 1:
                still = [films[f][0] for f in (0, 1)]
                if all(x["kind"] == "still" for x in still):
                    pictures = []
                    for f, line in enumerate(still):
                        with Image.open(os.path.join(folders[f], line["file"])) as im:
                            pictures.append(im.convert("RGB"))
                    clocks = [x["clock"] for x in still if x.get("clock")]
                    made = still_parts(*pictures, clocks, tall)
                    for f, column in enumerate(made[0] if made else []):
                        x = x_of(1 + f * (COLUMNS // 2), two)
                        page.paste(column, (x, HEAD))
                        said = f"where they differ, x{made[1]:.1f}"
                        d.text(
                            (x + 4, HEAD + tall + 3),
                            said,
                            fill=(170, 200, 255),
                            font=foot,
                        )
            file = f"strip-{number:03d}.png"
            page.save(os.path.join(out, file))
            pages.setdefault(name, []).append(file)
    return pages


def film_it(film, lost):
    """The film's last line, its strips and its index (moments.json)."""
    film.close()
    pages = draw(film.folder)
    index = film.index(lost, pages)
    print(
        f"[phone-frames] film: {index['frames']} frames, {len(index['moments'])}"
        f" moments, {sum(len(v) for v in pages.values())} strip pages in {film.folder}"
    )


if __name__ == "__main__":
    got = draw(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else None)
    print(f"{sum(len(v) for v in got.values())} pages in {sys.argv[1]}")
