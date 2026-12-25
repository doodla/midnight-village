#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.12"
# dependencies = ["pillow"]
# ///
"""Cuts the paper pieces of the painted board into picture files.

    tool/board_papers.py [--only sign own] [--out FOLDER]

The app loads these and draws none of them itself. Each is the app's own torn paper with
its grain and its shadow, drawn by test_screens/board_pieces_test.dart; no image model.
Another paper is another line in PAPERS; what the board itself loads must also stand in
`PieceShape` (lib/design_system/board/board_pictures.dart), and the drawing fails where
the two differ. `--only` takes names, `cards` (every card back and the blank front) and
`glow` too. Without it everything is cut again.
"""

import argparse
import json
import pathlib
import subprocess
import tempfile

from PIL import Image

FRONTEND = pathlib.Path(__file__).resolve().parent.parent
BOARD = FRONTEND / "assets/skins/shadow_paper/board"

BONE = "E9E2D0"
YOURS = "E3A13A"
NAVY = "262B6E"
RED = "A3231F"
DUSK = "171942"

# The room for the shadow round a paper, in points, and its pixels to a point.
SIGN = {"margin": 8, "sharp": 2.4}
TITLE = {"margin": 8, "sharp": 2}

# name, width and height in points, paper, and which tear (any number: another edge)
PAPERS = [
    ("sign", 66, 30, BONE, 31, SIGN),
    ("sign", 100, 30, BONE, 32, SIGN),
    ("sign", 150, 30, BONE, 33, SIGN),
    ("sign", 210, 30, BONE, 34, SIGN),
    ("own", 66, 30, YOURS, 40, SIGN),
    ("title", 150, 54, BONE, 50, TITLE),
    ("title", 240, 54, BONE, 51, TITLE),
    ("title", 340, 54, BONE, 52, TITLE),
    # the pages before the game
    ("own", 150, 30, YOURS, 41, SIGN),
    ("bone", 200, 236, BONE, 60, TITLE),
    ("navy", 125, 236, NAVY, 61, TITLE),
    ("navy", 176, 180, NAVY, 62, TITLE),
    ("bone", 330, 74, BONE, 63, TITLE),
    ("own", 330, 74, YOURS, 64, TITLE),
    ("navy", 330, 74, NAVY, 65, TITLE),
    ("red", 330, 54, RED, 66, TITLE),
    ("navy", 350, 480, NAVY, 67, {"margin": 8, "sharp": 1.5}),
    ("navy", 84, 70, NAVY, 68, TITLE),
    ("dusk", 84, 54, DUSK, 69, TITLE),
    ("dusk", 106, 40, DUSK, 70, TITLE),
    ("bone", 106, 40, BONE, 71, TITLE),
    ("bone", 166, 56, BONE, 72, TITLE),
]


def main():
    names = {name for name, *_ in PAPERS} | {"cards", "glow"}
    parser = argparse.ArgumentParser()
    parser.add_argument("--only", nargs="+", choices=sorted(names), default=names)
    parser.add_argument("--out", type=pathlib.Path, default=BOARD)
    asked = parser.parse_args()
    papers = [
        {"name": name, "width": w, "height": h, "paper": paper, "tear": tear, **kind}
        for name, w, h, paper, tear, kind in PAPERS
    ]
    with tempfile.TemporaryDirectory() as folder:
        order = pathlib.Path(folder, "order.json")
        order.write_text(json.dumps({"only": sorted(asked.only), "papers": papers}))
        subprocess.run(
            [
                "flutter",
                "test",
                "--reporter=failures-only",
                f"--dart-define=PIECES={order}",
                "test_screens/board_pieces_test.dart",
            ],
            cwd=FRONTEND,
            check=True,
        )
        asked.out.mkdir(parents=True, exist_ok=True)
        for drawn in sorted(pathlib.Path(folder).glob("*.png")):
            file = asked.out / f"{drawn.stem}.webp"
            Image.open(drawn).save(file, quality=84, method=6)
            print(file)


if __name__ == "__main__":
    main()
