"""Where two stills differ once lined up: the parts a reader reads enlarged (strip.py).

A change that moves a board by a few px makes the whole board differ pixel by pixel,
while what a player sees differs in one small place (a plate over a name). So each spot
of one still is matched against the other still moved by up to REACH px each way, both
ways round; a spot differs only when no move makes it match (more than LEVEL of the
square of WINDOW px around it still differs). The search runs at 1/HALF size. Spots
closer than JOIN px are one part, MARGIN px of screen kept around it; each comes with
the same part in the other still: its box moved by the move that matches it best.
"""

from film import THRESHOLD

HALF = 2
REACH = (8, 24)  # px a part may have moved: across, down
WINDOW = 9
LEVEL = 0.25
JOIN = 16
MARGIN = 10


def blanked(picture, boxes):
    """`picture` grey, with each stage clock's box (CSS px) painted out."""
    from PIL import ImageDraw

    out = picture.convert("L")
    draw = ImageDraw.Draw(out)
    for c in boxes:
        draw.rectangle(
            [c["x"] - 2, c["y"] - 2, c["x"] + c["w"] + 2, c["y"] + c["h"] + 2], fill=0
        )
    return out


def residue(a, b):
    """A mask over `a`: the spots no move of `b` within REACH matches."""
    from PIL import ImageChops, ImageFilter

    best = None
    across, down = (r // HALF for r in REACH)
    radius = WINDOW // HALF // 2
    for dy in range(-down, down + 1):
        for dx in range(-across, across + 1):
            moved = ImageChops.offset(b, dx, dy)
            off = ImageChops.difference(a, moved).point(
                lambda v: 255 if v > THRESHOLD else 0
            )
            off = off.filter(ImageFilter.BoxBlur(radius))
            best = off if best is None else ImageChops.darker(best, off)
    if best is None:
        raise ValueError("REACH tries no move at all")
    return best.point(lambda v: 255 if v > LEVEL * 255 else 0)


def groups(mask, join):
    """[(box, how many spots)] of `mask`'s spots, those `join` px or closer as one."""
    from PIL import ImageFilter

    cell = max(1, join // 2)
    grown = mask.filter(ImageFilter.MaxFilter(2 * (join // 2) + 1))
    w, h = -(-mask.size[0] // cell), -(-mask.size[1] // cell)
    on = set()
    for y in range(h):
        for x in range(w):
            box = (x * cell, y * cell, (x + 1) * cell, (y + 1) * cell)
            if grown.crop(box).getbbox():
                on.add((x, y))
    out = []
    while on:
        todo = [on.pop()]
        cells = []
        while todo:
            x, y = todo.pop()
            cells.append((x, y))
            for near in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                if near in on:
                    on.remove(near)
                    todo.append(near)
        xs, ys = [c[0] for c in cells], [c[1] for c in cells]
        outer = (
            min(xs) * cell,
            min(ys) * cell,
            (max(xs) + 1) * cell,
            (max(ys) + 1) * cell,
        )
        found = mask.crop(outer).getbbox()
        if not found:
            continue
        box = (
            outer[0] + found[0],
            outer[1] + found[1],
            outer[0] + found[2],
            outer[1] + found[3],
        )
        out.append((box, mask.crop(box).histogram()[255]))
    return out


def best_move(a, b, box):
    """The move (dx, dy) within REACH that makes `b` match `a` most inside `box`."""
    from PIL import ImageChops

    part = a.crop(box)
    scores = []
    for dy in range(-REACH[1], REACH[1] + 1):
        for dx in range(-REACH[0], REACH[0] + 1):
            other = b.crop(moved(box, -dx, -dy, b.size))
            off = ImageChops.difference(part, other).point(
                lambda v: 255 if v > THRESHOLD else 0
            )
            scores.append((off.histogram()[255], abs(dx) + abs(dy), dx, dy))
    _, _, dx, dy = min(scores)
    return dx, dy


def moved(box, dx, dy, size):
    """`box` moved by (dx, dy), kept whole inside a picture of `size`."""
    w, h = box[2] - box[0], box[3] - box[1]
    left = min(max(0, box[0] + dx), size[0] - w)
    top = min(max(0, box[1] + dy), size[1] - h)
    return (left, top, left + w, top + h)


def parts(a, b, boxes=()):
    """[(box in a, box in b)] in full px, top first; [] when nothing differs once the
    two are lined up."""
    a, b = blanked(a, boxes), blanked(b, boxes)
    small = [x.resize((x.size[0] // HALF, x.size[1] // HALF)) for x in (a, b)]
    from PIL import ImageChops

    mask = ImageChops.lighter(residue(*small), residue(*reversed(small)))
    found = groups(mask, JOIN // HALF)
    out = []
    for box, _ in sorted(found, key=lambda g: (g[0][1], g[0][0])):
        full = (
            max(0, box[0] * HALF - MARGIN),
            max(0, box[1] * HALF - MARGIN),
            min(a.size[0], box[2] * HALF + MARGIN),
            min(a.size[1], box[3] * HALF + MARGIN),
        )
        dx, dy = best_move(a, b, full)
        out.append((full, moved(full, -dx, -dy, b.size)))
    return out
