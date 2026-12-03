#!/usr/bin/env python3
"""The pictures of a hand-over (tool/handover.py): every screen state a change
reaches, drawn from this change and from main at a phone's two sizes, and the
contact sheets of the ones that changed (frontend/tool/handover_sheet.py).

- Nothing is drawn when the change touched nothing the pictures are drawn from
  (tool/drawn_from.py reads that from the drawing's own imports); the hand-over says so.
- Main's side is kept on this machine, one folder per key (tool/drawn_from.py's
  `main_key`), shared by every worktree: `MAIN_PICTURES_DIR`, default
  ~/.cache/midnight-village/main-pictures. Only states not kept yet are drawn from main;
  a state main has not is remembered as such. The newest KEEP keys stay (about 1.2 GB each
  for every state at both sizes).
- The drawing runs WORKERS Flutter processes at once, the states split between them
  (as tool/guardrail_run.py runs test files), within the heavy queue's memory per job.

Measured on 3 Dec 2026 (4 cores, the 303 states #305 reached): one process draws a
state in about 1 s at 412x915 and 0.6 s at 360x640, after 12 s of starting; GitHub's
machine draws the same pixels (tool/handover.py's estimate is made from these).
"""

import json
import math
import os
import shutil
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import drawn_from

ROOT = Path(__file__).resolve().parents[1]
SIZES = ((412, 915), (360, 640))
# A `flutter test` process holds about 1.6 GB (its compiler 0.85, the tester 0.5-0.65):
# two fit in the heavy queue's JOB_PEAK_MB, four would not.
WORKERS = 2
# Fewer states than this to a process and its start costs more than sharing saves.
MIN_SHARD = 20
KEEP = 2
START_SECONDS = 12
STATE_SECONDS = {412: 0.97, 360: 0.6}
# Two at once on a full machine (the queue's three slots busy) gained nothing; with free
# cores it gains up to twice: the estimate takes the middle.
SPEEDUP = 1.4
SHEET_SECONDS = 0.16


def git(*args: str, check: bool = True) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["git", "-C", str(ROOT), *args],
        capture_output=True,
        text=True,
        errors="replace",
        check=check,
    )


def reached_states(changed: list[str], screens, base: str) -> tuple[list[str], str]:
    """(every catalogue state this change can reach, why: when that is all of them or
    none)."""
    files = drawn_from.closure(ROOT, "HEAD") | drawn_from.closure(ROOT, base)
    drawn = [c for c in changed if drawn_from.is_drawn_from(c, files)]
    if not drawn:
        return [], (
            f"none of the {len(changed)} changed files is one the pictures are drawn"
            f" from (the {len(files)} Dart files look_test.dart loads, the assets, the"
            " pubspec, contract_samples/: tool/drawn_from.py)"
        )
    widgets = screens.state_widgets()
    every = next((c for c in drawn if not c.startswith("frontend/lib/")), None)
    if every:
        return sorted(widgets), f"{every} can change any state"
    states, why_all = screens.states_for(
        drawn, widgets, screens.owners(), screens.importers()
    )
    return (sorted(widgets) if states is None else sorted(states)), why_all


def store() -> Path:
    return Path(
        os.environ.get("MAIN_PICTURES_DIR")
        or Path.home() / ".cache" / "midnight-village" / "main-pictures"
    )


def main_key(base: str) -> str:
    look = (ROOT / drawn_from.LOOK).read_text()
    return drawn_from.main_key(ROOT, base, look)


def base_checkout(base: str) -> Path:
    """main, as this branch left it, checked out once and reused (as `just look`)."""
    held = ROOT / "frontend" / "build" / "look" / "base"
    at = subprocess.run(
        ["git", "-C", str(held), "rev-parse", "HEAD"], capture_output=True, text=True
    )
    if at.stdout.strip() != base:
        git("worktree", "remove", "--force", str(held), check=False)
        git("worktree", "prune", check=False)
        held.parent.mkdir(parents=True, exist_ok=True)
        git("worktree", "add", "-q", "--detach", str(held), base)
    look = drawn_from.LOOK
    (held / look).write_text((ROOT / look).read_text())
    return held


def draw(
    checkout: Path, states: list[str], width: int, height: int, out: Path, what: str
) -> bool:
    out.mkdir(parents=True, exist_ok=True)
    started = time.monotonic()
    # into a file, never a pipe: the test prints more than a pipe holds, and a
    # full pipe nobody reads stops the run for good
    log = out.parent / f"{out.name}-{states[0]}.log"
    done = subprocess.Popen(
        [
            "flutter",
            "test",
            "test_screens/look_test.dart",
            "--reporter",
            "failures-only",
            "--dart-define=ENV=dev",
            f"--dart-define=LOOK_STATES={','.join(states)}",
            f"--dart-define=LOOK_WIDTH={width}",
            f"--dart-define=LOOK_HEIGHT={height}",
            f"--dart-define=LOOK_OUT={out}",
        ],
        cwd=checkout / "frontend",
        stdout=log.open("w"),
        stderr=subprocess.STDOUT,
    )
    while True:
        try:
            done.wait(timeout=30)
            break
        except subprocess.TimeoutExpired:
            print(
                f"   ... still drawing after {time.monotonic() - started:.0f} s: {what}",
                flush=True,
            )
    if done.returncode != 0:
        print(log.read_text(errors="replace")[-1500:], file=sys.stderr)
    return done.returncode == 0


def shards(passes: list[tuple]) -> list[tuple]:
    """Each pass (checkout, states, width, height, out, what, a folder for each part)
    split so that WORKERS processes share the states about evenly; the largest first."""
    total = sum(len(p[1]) for p in passes)
    most = max(MIN_SHARD, math.ceil(total / max(1, WORKERS)))
    out = []
    for checkout, states, width, height, dest, what, apart in passes:
        parts = max(1, math.ceil(len(states) / most))
        size = math.ceil(len(states) / parts)
        for n in range(parts):
            part = states[n * size : (n + 1) * size]
            label = what if parts == 1 else f"{what}, part {n + 1} of {parts}"
            folder = dest / f"part-{n}" if apart else dest
            out.append((checkout, part, width, height, folder, label, apart))
    return sorted(out, key=lambda s: -len(s[1]))


def draw_part(checkout, states, width, height, out, what, apart) -> bool:
    if apart:
        out.mkdir(parents=True, exist_ok=True)
        (out / "asked.txt").write_text(",".join(states))
    return draw(checkout, states, width, height, out, what)


def draw_all(passes: list[tuple]) -> None:
    with ThreadPoolExecutor(max_workers=max(1, WORKERS)) as pool:
        list(pool.map(lambda s: draw_part(*s), shards(passes)))


def kept(folder: Path, state: str) -> bool:
    return (folder / f"{state}.png").is_file() or (folder / f"{state}.none").is_file()


def keep_main(drawing: Path, folder: Path) -> None:
    """Moves what each part of main's drawing made into the store. A state main has not
    (a part lists the states it has) is remembered as such; one that failed, or a part
    that never started, keeps nothing."""
    for part in sorted(drawing.glob("part-*")):
        try:
            asked = (part / "asked.txt").read_text().split(",")
            has = set((part / "states.txt").read_text().split())
        except OSError:
            continue
        for state in asked:
            png = part / f"{state}.png"
            if png.is_file():
                words = part / f"{state}.words"
                if words.is_file():
                    os.replace(words, folder / words.name)
                os.replace(png, folder / png.name)
            elif state not in has:
                (folder / f"{state}.none").write_text("")
    shutil.rmtree(drawing, ignore_errors=True)


def link(source: Path, target: Path) -> None:
    try:
        os.link(source, target)
    except OSError:
        shutil.copyfile(source, target)


def prune(keep: Path) -> None:
    """The newest KEEP keys stay; `keep`, the one in use, always does."""
    keys = sorted(
        (p for p in store().iterdir() if p.is_dir() and p != keep),
        key=lambda p: -p.stat().st_mtime,
    )
    for old in keys[max(0, KEEP - 1) :]:
        shutil.rmtree(old, ignore_errors=True)


def seconds(states: list[str], base: str) -> int:
    """How long the drawing takes: this change's side, and main's states not kept yet
    (all of them when main's commit is not here yet)."""
    try:
        key = store() / main_key(base)
    except subprocess.CalledProcessError:
        key = store() / "unknown"
    work = 0.0
    for width, height in SIZES:
        missing = [s for s in states if not kept(key / f"{width}x{height}", s)]
        for count in (len(states), len(missing)):
            if count:
                work += START_SECONDS + STATE_SECONDS[width] * count
    sheets = SHEET_SECONDS * len(states) * len(SIZES)
    return round(work / (SPEEDUP if WORKERS > 1 else 1) + sheets)


def pictures(states: list[str], base: str, out: Path, head: str = "") -> dict:
    """Draws `states` from this change, and from main those not kept yet, at each size;
    then the sheets. {"changed": [...], "missing": [...], "sheets": [...], "new": [...]}

    This change's side is kept for this commit once drawn, so a run that is stopped part
    way (a shell that ends a command after ten minutes) does not draw it again."""
    run = out / f"run-{head[:12] or 'now'}"
    for other in out.glob("run*"):
        if other != run:
            subprocess.run(["rm", "-rf", str(other)])
    key = store() / main_key(base)
    passes, mains, kept_count = [], [], 0
    for width, height in SIZES:
        size = f"{width}x{height}"
        done = run / size / "after.done"
        if done.is_file() and done.read_text() == ",".join(states):
            print(f"   this change at {size}: drawn on this commit already", flush=True)
        else:
            dest, what = run / size / "after", f"this change at {size}"
            passes.append((ROOT, states, width, height, dest, what, False))
        folder = key / size
        folder.mkdir(parents=True, exist_ok=True)
        missing = [s for s in states if not kept(folder, s)]
        kept_count += len(states) - len(missing)
        if missing:
            drawing = folder / f".drawing-{os.getpid()}"
            mains.append((drawing, folder))
            what = f"main at {size}"
            passes.append((None, missing, width, height, drawing, what, True))
    print(
        f"== {len(states)} states at {len(SIZES)} sizes: main's side kept for"
        f" {kept_count} of {len(states) * len(SIZES)} ({key}); drawing the rest,"
        f" {WORKERS} at once",
        flush=True,
    )
    if mains:
        held = base_checkout(base)
        passes = [(p[0] or held, *p[1:]) for p in passes]
    draw_all(passes)
    for drawing, folder in mains:
        keep_main(drawing, folder)
    for width, height in SIZES:
        size = f"{width}x{height}"
        (run / size).mkdir(parents=True, exist_ok=True)
        if any(p[0] == ROOT and p[2] == width for p in passes):
            (run / size / "after.done").write_text(",".join(states))
        before = run / size / "before"
        shutil.rmtree(before, ignore_errors=True)
        before.mkdir(parents=True)
        for state in states:
            for kind in ("png", "words"):
                source = key / size / f"{state}.{kind}"
                if source.is_file():
                    link(source, before / source.name)
    os.utime(key)
    prune(key)
    return sheets(run, out, states)


def sheets(run: Path, out: Path, states: list[str]) -> dict:
    made = subprocess.run(
        [
            "uv",
            "run",
            "--quiet",
            "--with",
            "pillow",
            "python",
            "tool/handover_sheet.py",
            str(run),
            str(out),
            *states,
        ],
        cwd=ROOT / "frontend",
        capture_output=True,
        text=True,
    )
    if made.returncode != 0:
        print(made.stderr[-1500:], file=sys.stderr)
        return {"changed": [], "missing": states, "sheets": [], "new": []}
    return json.loads(made.stdout)


def main(argv: list[str]) -> int:
    """`--json <file> <base> <head> <state>...`: the pictures, their result in the file
    (how tool/handover_run.py runs them, through the heavy queue); exit 1 when a state
    could not be drawn."""
    if len(argv) < 5 or argv[0] != "--json":
        print(
            "usage: tool/handover_pictures.py --json <file> <base> <head> <state>...",
            file=sys.stderr,
        )
        return 2
    out, base, head, states = Path(argv[1]), argv[2], argv[3], argv[4:]
    shots = pictures(states, base, ROOT / "frontend" / "build" / "handover", head)
    out.write_text(json.dumps(shots))
    return 1 if shots["missing"] else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
