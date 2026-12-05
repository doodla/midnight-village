# /// script
# requires-python = ">=3.14"
# dependencies = [
#     "pillow==12.3.0",
# ]
# ///
"""The contact sheets of a hand-over (tool/handover.py): main | this change | changed.

    uv run --with pillow python tool/handover_sheet.py <run> <out> <state>...

Reads <run>/<width>x<height>/after/<state>.png and .../before/<state>.png for
each size drawn. For every state whose pixels differ from main at some size (or
that main does not have), writes

    <out>/<state>-<width>x<height>.png   the three panels at full size
    <out>/sheet-<n>.png                  those rows, a few to a page, scaled to read

and prints, as JSON, which states changed, which are new, which could not be
drawn, and the sheets. A state identical to main at every size is listed by the
hand-over and not drawn on a sheet: a reviewer opens the changes, not forty
panels of nothing.

Each page is made as its rows are drawn, and a full-size row is let go once it is
scaled: a few pictures are in memory at a time, however many states changed (a row at
412x915 is about 44 MB; holding all of 293 states took over 13 GB).
"""

import json
import sys
from pathlib import Path

from PIL import Image

from look_compare import BG, GAP, changed, labelled

# A page is read whole by a reviewer: rows to a page, and its width in pixels.
ROWS_A_PAGE = 3
PAGE_WIDTH = 2400


def page(rows: list[Image.Image], target: Path) -> str:
    """One sheet of rows already scaled to read, one under another."""
    sheet = Image.new(
        "RGB",
        (max(r.width for r in rows), sum(r.height for r in rows) + GAP * len(rows)),
        BG,
    )
    y = 0
    for row in rows:
        sheet.paste(row, (0, y))
        y += row.height + GAP
    sheet.save(target)
    return str(target)


def main(argv: list[str]) -> int:
    run, out, states = Path(argv[1]), Path(argv[2]), argv[3:]
    out.mkdir(parents=True, exist_ok=True)
    for stale in [*out.glob("sheet-*.png"), *out.glob("*-*x*.png")]:
        stale.unlink()
    sizes = sorted(p.name for p in run.iterdir() if p.is_dir())
    page_rows: list[Image.Image] = []
    sheets: list[str] = []
    moved, new, missing = [], [], []
    for state in states:
        for size in sizes:
            after_file = run / size / "after" / f"{state}.png"
            before_file = run / size / "before" / f"{state}.png"
            if not after_file.is_file():
                if state not in missing:
                    missing.append(state)
                continue
            if (
                before_file.is_file()
                and before_file.read_bytes() == after_file.read_bytes()
            ):
                continue
            after = Image.open(after_file).convert("RGB")
            if before_file.is_file():
                before = Image.open(before_file).convert("RGB")
                diff, count = changed(before, after)
                if not count:
                    continue
                panels = [
                    (f"{state}  {size}  main", before),
                    ("this change", after),
                    (f"{count} pixels changed", diff),
                ]
                if state not in moved:
                    moved.append(state)
            else:
                panels = [(f"{state}  {size}  new (main has no such state)", after)]
                if state not in new:
                    new.append(state)
            row = labelled(panels)
            row.save(out / f"{state}-{size}.png")
            scale = min(1.0, PAGE_WIDTH / row.width)
            page_rows.append(
                row.resize(
                    (int(row.width * scale), int(row.height * scale)), Image.LANCZOS
                )
            )
            del row, panels
            if len(page_rows) == ROWS_A_PAGE:
                sheets.append(page(page_rows, out / f"sheet-{len(sheets) + 1}.png"))
                page_rows = []
    if page_rows:
        sheets.append(page(page_rows, out / f"sheet-{len(sheets) + 1}.png"))
    # the states that show more words at once than main does (the first size drawn)
    wordier = []
    for state in states:
        now, was = (
            run / sizes[0] / side / f"{state}.words" for side in ("after", "before")
        )
        if (
            now.is_file()
            and was.is_file()
            and int(now.read_text()) > int(was.read_text())
        ):
            wordier.append([state, int(was.read_text()), int(now.read_text())])
    print(
        json.dumps(
            {
                "changed": moved,
                "new": new,
                "missing": missing,
                "sheets": sheets,
                "wordier": wordier,
            }
        )
    )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
