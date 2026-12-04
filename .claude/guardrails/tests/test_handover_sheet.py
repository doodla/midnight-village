"""The hand-over's contact sheets (frontend/tool/handover_sheet.py) hold a few pictures in
memory at a time, however many states changed: a change that reaches every state (293 at
two sizes, 586 pairs) once held every full-size row until the pages were made, about
70 MB a state, and the machine's memory limit killed it at 10.7 and 13.6 GB.

Peak memory is the process's own peak resident set (`resource.getrusage(...).ru_maxrss`),
read in the process that draws the sheets: Pillow keeps its pixels in C memory that
tracemalloc never sees, and the resident set is what the memory limit counts. A watcher
in the same process stops it the moment it passes the ceiling, so a run that would hold
every picture fails in seconds instead of taking the machine.

The pictures are full size: the sizes tool/handover_pictures.py draws, at the device
pixel ratio frontend/test_screens/look_test.dart draws them at. By default STATES states
at both sizes; `SHEET_STATES=293` measures the real case (586 pairs, about four minutes):
3 Dec 2026, before 13.6 GB when killed (a straight line from 10, 20 and 40 states gives
about 21 GB), after under the same ceiling as STATES.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import json
import math
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
from by_path import load  # noqa: E402

SHEET = REPO / "frontend" / "tool" / "handover_sheet.py"
LOOK = REPO / "frontend" / "test_screens" / "look_test.dart"
STATES = int(os.environ.get("SHEET_STATES", "8"))
CEILING_MB = 320

PICTURES = """
import os, sys
from pathlib import Path
from PIL import Image, ImageDraw

run, ratio, count = Path(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3])
for size in sys.argv[4:]:
    width, height = (int(n) * ratio for n in size.split("x"))
    for side, shade in (("before", 40), ("after", 200)):
        (run / size / side).mkdir(parents=True)
        picture = Image.new("RGBA", (width, height), (30, 30, 40, 255))
        ImageDraw.Draw(picture).rectangle((90, 90, 600, 400), fill=(shade, 90, 90, 255))
        first = run / size / side / "s000.png"
        picture.save(first)
        for n in range(1, count):
            os.link(first, run / size / side / f"s{n:03}.png")
"""

MEASURED = """
import contextlib, io, json, os, resource, sys, threading, time
sys.path.insert(0, sys.argv[1])
sheet_file, run, out, ceiling_mb, *states = sys.argv[2:]
ceiling_kb = int(ceiling_mb) * 1024

def resident_kb():
    with open("/proc/self/status") as status:
        for line in status:
            if line.startswith("VmRSS:"):
                return int(line.split()[1])
    return 0

def watch():
    while True:
        now = resident_kb()
        if now > ceiling_kb:
            print(json.dumps({"stopped_at_mb": now // 1024}), file=sys.__stdout__, flush=True)
            os._exit(3)
        time.sleep(0.02)

threading.Thread(target=watch, daemon=True).start()
import importlib.util
spec = importlib.util.spec_from_file_location("handover_sheet", sheet_file)
sheet = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sheet)
with contextlib.redirect_stdout(io.StringIO()) as said:
    sheet.main(["", run, out, *states])
made = json.loads(said.getvalue())
made["peak_mb"] = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss // 1024
print(json.dumps(made))
"""


def read(pattern: str, file: Path) -> str:
    found = re.search(pattern, file.read_text(), re.M)
    if found is None:
        raise AssertionError(f"{file}: no line matches {pattern!r}; update this test")
    return found[1]


def pillow() -> str:
    """The Pillow the sheet script names in its own header."""
    return read(r'"(pillow[^"]*)"', SHEET)


def ratio() -> int:
    return int(read(r"'LOOK_RATIO', defaultValue: (\d+)", LOOK))


def sizes() -> list[str]:
    return [f"{w}x{h}" for w, h in load(REPO / "tool" / "handover_pictures.py").SIZES]


def python(script: Path, *args: str) -> subprocess.CompletedProcess:
    uv = ["uv", "run", "--quiet", "--no-project", "--with", pillow(), "python"]
    return subprocess.run(
        [*uv, str(script), *args],
        capture_output=True,
        text=True,
        timeout=1800,
    )


@unittest.skipUnless(shutil.which("uv") and Path("/proc").is_dir(), "uv, /proc")
class FewPicturesAtOnce(unittest.TestCase):
    def test_the_sheets_of_many_full_size_pairs_stay_under_the_ceiling(self):
        with tempfile.TemporaryDirectory() as top:
            top = Path(top)
            (top / "pictures.py").write_text(PICTURES)
            (top / "measured.py").write_text(MEASURED)
            run, out = top / "run", top / "out"
            made = python(
                top / "pictures.py", str(run), str(ratio()), str(STATES), *sizes()
            )
            made.check_returncode()
            states = [f"s{n:03}" for n in range(STATES)]
            drawn = python(
                top / "measured.py",
                str(SHEET.parent),
                str(SHEET),
                str(run),
                str(out),
                str(CEILING_MB),
                *states,
            )
            said = json.loads(drawn.stdout.splitlines()[-1]) if drawn.stdout else {}
            pairs = STATES * len(sizes())
            self.assertNotIn(
                "stopped_at_mb",
                said,
                f"{SHEET.relative_to(REPO)}: the sheets of {pairs} full-size pairs passed"
                f" {CEILING_MB} MB resident (stopped at {said.get('stopped_at_mb')} MB):"
                " they hold more than a page of pictures at once. Fix: make each page as"
                " its rows are drawn and keep no full-size row past its own page",
            )
            self.assertEqual(drawn.returncode, 0, drawn.stderr[-1500:])
            self.assertLess(said["peak_mb"], CEILING_MB)
            self.assertEqual(said["changed"], states)
            rows = int(read(r"^ROWS_A_PAGE = (\d+)", SHEET))
            self.assertEqual(len(said["sheets"]), math.ceil(pairs / rows))
            self.assertEqual(len(list(out.glob("s*-*x*.png"))), pairs)
            print(
                f"\n{pairs} full-size pairs: peak {said['peak_mb']} MB resident",
                file=sys.stderr,
            )


if __name__ == "__main__":
    unittest.main()
