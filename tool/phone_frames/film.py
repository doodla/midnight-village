"""The film of a game: every frame the measured pass receives, kept and numbered.

`--film <folder>` (phone_frames.py) keeps, for the whole measured pass:
- `frames/00001.jpg`, ...: one number per kept frame, in the order they came, for the
  whole game (both legs);
- `film.jsonl`: one line per kept frame: `n`, `file`, `t` (the page's time, ms),
  `ms` (since its moment began), `moment` (its name), `kind` (`still`: the screen at
  rest; `motion`: a screencast frame of a moment that moves), `slowed` (shot under the
  slowed clock, `--slow-at`), `count` (how many frames it stands for) and, on a still
  of a timed screen, `clock` (where its stage clock reads, in CSS px: clock_box.CLOCK);
- `moments.json` (written by `index`): each moment in order with its frames and the
  strip pages it is on, and the moment the run lost, if it lost one.

Near-identical frames collapse: a frame that differs from the one kept before it, in
the same moment, by less than SAME of the screen is not kept again; the kept one's
`count` grows (01's blinking caret sends a frame about every 0.5 s while the page is
open). Pillow is imported only here and when a frame comes: the rest of the tool runs
without it.
"""

import io
import json
import os
import time
from typing import Any

# A pixel differs when it moved by more than THRESHOLD of 255 (JPEG noise stays under
# it); a frame is the same as the one before when less than SAME of it differs (the
# share `page_probe.changes` counts as no change at all).
THRESHOLD = 24
SAME = 0.002


def grey(jpeg):
    from PIL import Image

    return Image.open(io.BytesIO(jpeg)).convert("L")


def differing(a, b, threshold=THRESHOLD):
    """The share of grey picture `a` that differs from `b` (resized to it)."""
    from PIL import ImageChops

    if a.size != b.size:
        b = b.resize(a.size)
    hist = ImageChops.difference(a, b).point(lambda v: 255 if v > threshold else 0)
    return hist.histogram()[255] / max(1, a.size[0] * a.size[1])


class Film:
    def __init__(self, folder, clock=time.time):
        self.folder = folder
        os.makedirs(os.path.join(folder, "frames"), exist_ok=True)
        self.lines = open(os.path.join(folder, "film.jsonl"), "w")
        self.clock = clock
        self.n = 0
        self.moment: dict[str, Any] | None = None
        self.moments = []
        # (its line, its grey picture): kept, its line not yet written
        self.last: tuple[dict[str, Any], Any] | None = None

    def begin(self, name, kind, slowed=False, clock=None) -> dict[str, Any]:
        """The moment the next frames belong to (`kind`: still or motion; `clock`:
        the box of the stage clock's reading on a still, in CSS px, or None)."""
        self._write()
        self.moment = {
            "name": name,
            "kind": kind,
            "slowed": slowed,
            "clock": clock,
            "began": self.clock(),
            "frames": [],
        }
        self.moments.append(self.moment)
        return self.moment

    def again(self):
        """A step of a driven film (driven.py) in which the app drew nothing."""
        if self.last:
            self.last[0]["count"] += 1

    def frame(self, jpeg, page_ms, kind, ms=None):
        """`ms`: a driven film's (driven.py), on the app's clock since the moment began:
        every step is kept, its `count` the steps it stood for."""
        moment = self.moment or self.begin("before the first moment", kind)
        picture = grey(jpeg)
        last = self.last
        if (
            ms is None
            and last
            and last[0]["moment"] == moment["name"]
            and last[0]["kind"] == kind
            and differing(picture, last[1]) < SAME
        ):
            last[0]["count"] += 1
            return
        self._write()
        self.n += 1
        name = f"frames/{self.n:05d}.jpg"
        with open(os.path.join(self.folder, name), "wb") as f:
            f.write(jpeg)
        line = {
            "n": self.n,
            "file": name,
            "t": round(page_ms),
            "ms": round((self.clock() - moment["began"]) * 1000 if ms is None else ms),
            "moment": moment["name"],
            "kind": kind,
            "slowed": moment["slowed"],
            "count": 1,
        }
        if moment.get("clock"):
            line["clock"] = moment["clock"]
        moment["frames"].append(self.n)
        self.last = (line, picture)

    def _write(self):
        if self.last:
            self.lines.write(json.dumps(self.last[0]) + "\n")
            self.lines.flush()
            self.last = None

    def close(self):
        self._write()
        self.lines.close()

    def index(self, lost, pages):
        """`moments.json`: the moments in order, each with its frames and its strip
        pages (`pages`: {moment name: [file]}), and the moment lost (or None)."""
        out = {
            "lost": lost,
            "frames": self.n,
            "moments": [
                {
                    "name": m["name"],
                    "kind": m["kind"],
                    "slowed": m["slowed"],
                    "frames": m["frames"],
                    "pages": pages.get(m["name"], []),
                }
                for m in self.moments
            ],
        }
        with open(os.path.join(self.folder, "moments.json"), "w") as f:
            json.dump(out, f, indent=1)
        return out


def read(folder):
    """A film's frames, grouped by moment in the order they came: [(name, [line])]."""
    groups = []
    with open(os.path.join(folder, "film.jsonl")) as f:
        for raw in f:
            line = json.loads(raw)
            if not groups or groups[-1][0] != line["moment"]:
                groups.append((line["moment"], []))
            groups[-1][1].append(line)
    return groups
