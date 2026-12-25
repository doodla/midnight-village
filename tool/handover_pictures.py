#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""The pictures of a hand-over (tool/handover.py): every screen state a change
reaches, drawn from this change and from main at a phone's two sizes, and the
contact sheets of the ones that changed (frontend/tool/handover_sheet.py).

- Nothing is drawn when the change touched nothing the pictures are drawn from
  (tool/drawn_from.py reads that from the drawing's own imports); the hand-over says so,
  and names the changed files players see that no state draws.
- Main's side is kept on this machine, one folder per key (tool/drawn_from.py's
  `main_key`, with the command that draws it), shared by every worktree:
  `MAIN_PICTURES_DIR`, default ~/.cache/midnight-village/main-pictures. Only states not
  kept yet are drawn from main; a state main has not is remembered as such, one that
  failed to draw is not. A run holds its key (a shared lock on `<key>.lock`); the newest
  KEEP keys stay (about 1.2 GB each for every state at both sizes) and prune skips a key
  another run holds. A killed run's `.drawing-<pid>` folder goes on the next run.
- This change's side is kept the same way, under a key of its own (`own_key`: the same
  files at its commit, and the tools that draw), so a new commit that touches nothing the
  pictures are drawn from draws none of them again. It never serves as main's side.
- Both sides are drawn from checkouts of their commits (tool/handover_checkouts.py), not
  the worktree; one edited meanwhile keeps nothing and fails the step.
- A part of this change's side that failed is drawn again on the next run.
- Each side is drawn by the Flutter its frontend/pubspec.yaml pins (tool/drawn_from.py's
  `flutter_for`), so a change that moves Flutter shows what the new one draws differently.
- The drawing runs WORKERS Flutter processes at once, the states split between them
  (as tool/guardrail_run.py runs test files), within the heavy queue's memory per job.

Measured on 3 Dec 2026 (4 cores, the 303 states #305 reached): one process draws a
state in about 1 s at 412x915 and 0.6 s at 360x640, after 12 s of starting; GitHub's
machine draws the same pixels (tool/handover.py's estimate is made from these).
"""

import contextlib
import fcntl
import hashlib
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
import handover_checkouts
import state_reach

ROOT = Path(__file__).resolve().parents[1]
SIZES = ((412, 915), (360, 640))
# A `flutter test` process holds about 1.6 GB (its compiler 0.85, the tester 0.5-0.65):
# two fit in the heavy queue's JOB_PEAK_MB, four would not.
WORKERS = 2
# Fewer states than this to a process and its start costs more than sharing saves.
MIN_SHARD = 20
KEEP = 2
KEEP_OWN = 3  # changes' own: several branches are built on one machine
OWN = "own-"
KEEP_SHEETS = 3  # commits whose sheets stay in one worktree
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


def drawn_files(base: str) -> set[str]:
    return drawn_from.closure(ROOT, "HEAD") | drawn_from.closure(ROOT, base)


def reached_states(changed: list[str], screens, base: str) -> tuple[list[str], str]:
    """(every catalogue state this change can reach, why: when that is all of them or
    none)."""
    files = drawn_files(base)
    drawn = [c for c in changed if drawn_from.is_drawn_from(c, files)]
    if not drawn:
        return [], (
            f"none of the {len(changed)} changed files is one the pictures are drawn"
            f" from (the {len(files)} Dart files look_test.dart loads, the assets, the"
            " pubspec, contract_samples/: tool/drawn_from.py)"
        )
    widgets = screens.state_widgets()
    every = next(
        (
            c
            for c in drawn
            if not c.startswith("frontend/lib/") and not state_reach.is_test_side(c)
        ),
        None,
    )
    if every:
        return sorted(widgets), f"{every} can change any state"
    states, why = screens.states_for(
        drawn,
        widgets,
        screens.owners(),
        screens.importers(),
        lambda names: screens.test_reach(names, widgets),
    )
    if states is None:
        return sorted(widgets), why
    if not states:
        lib = [c for c in drawn if c.startswith("frontend/lib/")]
        said = [
            f"{', '.join(lib)} reach no catalogue state (tool/piece_screens.py follows"
            " their importers to the widgets a state draws)"
            if lib
            else "",
            why,
        ]
        return [], "; ".join(x for x in said if x)
    return sorted(states), ""


def seen_not_drawn(changed: list[str], screens, base: str) -> list[str]:
    """The changed files players get (tool/drawn_from.py's SHIPPED) that no catalogue
    state draws: the app's shell, the web-only side of an import, the build."""
    files = drawn_files(base)
    widgets, owners, importers = (
        screens.state_widgets(),
        screens.owners(),
        screens.importers(),
    )
    out = []
    for path in changed:
        if not path.startswith(drawn_from.SHIPPED):
            continue
        if not drawn_from.is_drawn_from(path, files):
            out.append(path)
        elif path.startswith("frontend/lib/"):
            states, _ = screens.states_for([path], widgets, owners, importers)
            if states is not None and not states:
                out.append(path)
    return sorted(out)


def store() -> Path:
    return Path(
        os.environ.get("MAIN_PICTURES_DIR")
        or Path.home() / ".cache" / "midnight-village" / "main-pictures"
    )


def look_at(head: str) -> str:
    return git("show", f"{head or 'HEAD'}:{drawn_from.LOOK}").stdout


def main_key(base: str, head: str = "") -> str:
    how = " ".join(command(["<states>"], 0, 0, Path("<out>")))
    return drawn_from.main_key(ROOT, base, look_at(head), how)


def own_key(head: str) -> str:
    """This change's side at `head`. Main's key leaves the drawing tools out (main is drawn
    by this change's); a change to them must draw its own side again."""
    files = drawn_from.tree(ROOT, head)
    tools = " ".join(files.get(t, "") for t in drawn_from.TOOLS)
    key = main_key(head, head)
    return f"{OWN}{key}-{hashlib.sha256(tools.encode()).hexdigest()[:8]}"


@contextlib.contextmanager
def hold(key: Path):
    """A shared lock on `key` while this run uses it: prune never removes a key held. A
    lock taken on a file prune has just removed is taken again."""
    lock = key.parent / f"{key.name}.lock"
    while True:
        key.parent.mkdir(parents=True, exist_ok=True)
        fd = os.open(lock, os.O_RDWR | os.O_CREAT, 0o644)
        fcntl.flock(fd, fcntl.LOCK_SH)
        try:
            same = os.stat(lock).st_ino == os.fstat(fd).st_ino
        except FileNotFoundError:
            same = False
        if same:
            break
        os.close(fd)
    try:
        key.mkdir(parents=True, exist_ok=True)
        os.utime(key)
        yield
    finally:
        os.close(fd)


def alive(pid: int) -> bool:
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    return True


def clean_killed(folder: Path) -> None:
    for drawing in folder.glob(".drawing-*"):
        pid = drawing.name.removeprefix(".drawing-")
        if pid.isdigit() and int(pid) != os.getpid() and not alive(int(pid)):
            shutil.rmtree(drawing, ignore_errors=True)


def base_checkout(base: str, head: str) -> Path:
    """main, as this branch left it, drawn by this change's own drawing."""
    # `just look` edits its own, `base`
    held = handover_checkouts.checkout(ROOT, "handover-base", base)
    (held / drawn_from.LOOK).write_text(look_at(head))
    return held


def head_checkout(head: str) -> Path:
    return handover_checkouts.checkout(ROOT, "head", head)


def stop_if_touched(
    main: Path | None, base: str, ours: Path | None, head: str, drawings: list[Path]
) -> None:
    """Ends the run, nothing kept, when a checkout did not hold its commit to the end."""
    for held, commit, given in (
        (main, base, {drawn_from.LOOK: look_at(head)}),
        (ours, head, {}),
    ):
        if held and (why := handover_checkouts.no_longer(held, commit, given)):
            for drawing in drawings:
                shutil.rmtree(drawing, ignore_errors=True)
            raise SystemExit(why)


def clear_old_sheets(out: Path, now: Path) -> None:
    """The pictures of the newest KEEP_SHEETS commits stay (`now` is the newest); a
    hand-over whose own are gone draws them again. None stands outside a commit's folder."""
    older = [p for p in (out / "tips").glob("*") if p != now and any(p.glob("*.png"))]
    older.sort(key=lambda p: p.stat().st_mtime, reverse=True)
    for folder in [out, *older[KEEP_SHEETS - 1 :]]:
        for picture in folder.glob("*.png"):
            picture.unlink(missing_ok=True)


def command(
    states: list[str], width: int, height: int, out: Path, flutter: str = "flutter"
) -> list[str]:
    """How a state is drawn; main's key holds it, so another way of drawing is another key
    (`flutter`: which Flutter draws it, the key holds its revision on its own)."""
    return [
        flutter,
        "test",
        "test_screens/look_test.dart",
        "--reporter",
        "failures-only",
        "--dart-define=ENV=dev",
        f"--dart-define=LOOK_STATES={','.join(states)}",
        f"--dart-define=LOOK_WIDTH={width}",
        f"--dart-define=LOOK_HEIGHT={height}",
        f"--dart-define=LOOK_OUT={out}",
    ]


def draw(
    checkout: Path, states: list[str], width: int, height: int, out: Path, what: str
) -> bool:
    out.mkdir(parents=True, exist_ok=True)
    started = time.monotonic()
    # into a file, never a pipe: the test prints more than a pipe holds, and a
    # full pipe nobody reads stops the run for good
    log = out.parent / f"{out.name}-{states[0]}.log"
    done = subprocess.Popen(
        command(
            states,
            width,
            height,
            out,
            drawn_from.flutter_for(drawn_from.pin_in(checkout)),
        ),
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
    drawn = draw(checkout, states, width, height, out, what)
    if apart and drawn:
        (out / "drawn.ok").write_text("")
    return drawn


def draw_all(passes: list[tuple]) -> list[tuple[tuple, bool]]:
    """(each part, whether it drew)."""
    parts = shards(passes)
    with ThreadPoolExecutor(max_workers=max(1, WORKERS)) as pool:
        return list(zip(parts, pool.map(lambda s: draw_part(*s), parts), strict=True))


def kept(folder: Path, state: str) -> bool:
    return (folder / f"{state}.png").is_file() or (folder / f"{state}.none").is_file()


def keep_main(drawing: Path, folder: Path) -> None:
    """Moves what each part of main's drawing made into the store. A state main has not
    (a part lists the states it has) is remembered as such; one that failed, or a part
    that never started, keeps nothing."""
    for part in sorted(drawing.glob("part-*")):
        if not (part / "drawn.ok").is_file():
            continue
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


def filled(key: Path) -> bool:
    return any(key.glob("*/*.png"))


def link(source: Path, target: Path) -> None:
    try:
        os.link(source, target)
    except OSError:
        shutil.copyfile(source, target)


def prune(keep: Path) -> None:
    """The newest KEEP keys of main's (KEEP_OWN of changes' own, when `keep` is one) stay,
    by when a run last used them, one with no picture last; `keep`, and any key another
    hand-over holds (`hold`), always do."""
    own = keep.name.startswith(OWN)
    used = {}
    for p in store().iterdir():
        if p.is_dir() and p != keep and p.name.startswith(OWN) == own:
            try:
                used[p] = (filled(p), p.stat().st_mtime)
            except FileNotFoundError:  # another hand-over's prune just removed it
                continue
    keys = sorted(used, key=used.__getitem__, reverse=True)
    for old in keys[max(0, (KEEP_OWN if own else KEEP) - 1) :]:
        lock = old.parent / f"{old.name}.lock"
        fd = os.open(lock, os.O_RDWR | os.O_CREAT, 0o644)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            if os.stat(lock).st_ino != os.fstat(fd).st_ino:
                raise BlockingIOError  # another prune removed it, a new run may hold the next
        except BlockingIOError, FileNotFoundError:
            print(f"   kept {old.name}: another hand-over is using it", flush=True)
            os.close(fd)
            continue
        try:
            shutil.rmtree(old, ignore_errors=True)
            lock.unlink(missing_ok=True)
        finally:
            os.close(fd)


def seconds(states: list[str], base: str, head: str = "") -> int:
    """How long the drawing takes: the states of each side not kept yet (all of a
    side whose commit is not here yet)."""
    sides = []
    for key_of in (lambda: own_key(head), lambda: main_key(base, head)):
        try:
            sides.append(store() / key_of())
        # no such commit here; or its Flutter is not, which the drawing step says
        except subprocess.CalledProcessError, RuntimeError:
            sides.append(store() / "unknown")
    work = 0.0
    for width, height in SIZES:
        for side in sides:
            folder = side / f"{width}x{height}"
            if count := sum(not kept(folder, s) for s in states):
                work += START_SECONDS + STATE_SECONDS[width] * count
    sheets = SHEET_SECONDS * len(states) * len(SIZES)
    return round(work / (SPEEDUP if WORKERS > 1 else 1) + sheets)


def pictures(states: list[str], base: str, out: Path, head: str) -> dict:
    """Draws `states` from this change, and from main those not kept yet, at each size;
    then the sheets. {"changed": [...], "missing": [...], "sheets": [...], "new": [...]}

    This change's side is kept for this commit once every part of it drew, so a run that
    is stopped part way (a shell that ends a command after ten minutes) does not draw it
    again. Main's key is held while in use, so another hand-over's prune never takes it;
    a state main has whose picture is not in the key is a failure, never "new"."""
    run = out / f"run-{head[:12]}"
    for other in out.glob("run*"):
        if other != run:
            subprocess.run(["rm", "-rf", str(other)])
    key, own = store() / main_key(base, head), store() / own_key(head)
    with hold(key), hold(own):
        shots, lost = draw_beside_main(states, base, run, key, own, head)
        for held in (key, own):
            if filled(held):  # a run that drew nothing costs no other its pictures
                prune(held)
    for state, size in lost:
        print(
            f"{key / size / state}.png: main has {state} but its picture is not kept."
            " Fix: run `just handover` again (it is drawn from main again)",
            file=sys.stderr,
        )
    gone = [s for s, _ in lost]
    shots["new"] = [s for s in shots["new"] if s not in gone]
    shots["missing"] = list(dict.fromkeys([*shots["missing"], *gone]))
    return shots


def take_own(own: Path, after: Path, size: str, states: list[str]) -> list[str]:
    """Puts this change's pictures that are kept into `after`; the states still to draw."""
    after.with_name("after.drawn").unlink(missing_ok=True)
    shutil.rmtree(after, ignore_errors=True)
    after.mkdir(parents=True)
    left = []
    for state in states:
        png = own / size / f"{state}.png"
        if not png.is_file():
            left.append(state)
            continue
        for source in (png, png.with_suffix(".words")):
            if source.is_file():
                link(source, after / source.name)
    return left


def keep_own(own: Path, after: Path, size: str, states: list[str]) -> None:
    """Keeps what was just drawn: the words first, the picture (what `take_own` asks for)
    whole and last."""
    (own / size).mkdir(parents=True, exist_ok=True)
    for state in states:
        for kind in ("words", "png"):
            source = after / f"{state}.{kind}"
            part = own / size / f".{state}.{kind}.{os.getpid()}"
            if source.is_file():
                part.unlink(missing_ok=True)
                link(source, part)
                os.replace(part, own / size / source.name)


def draw_beside_main(
    states: list[str], base: str, run: Path, key: Path, own: Path, head: str
) -> tuple[dict, list[tuple[str, str]]]:
    """The sheets, and (state, size) for each state main has but whose picture is not
    in the key."""
    # each side's Flutter found before anything is drawn: one missing says how to get it
    drawn_from.flutter_for(drawn_from.pin_at(ROOT, head))
    drawn_from.flutter_for(drawn_from.pin_at(ROOT, base))
    passes, mains, kept_count = [], [], 0
    fresh: dict[str, list[str]] = {}
    for width, height in SIZES:
        size = f"{width}x{height}"
        done = run / size / "after.drawn"
        if done.is_file() and done.read_text() == ",".join(states):
            print(f"   this change at {size}: drawn on this commit already", flush=True)
        else:
            dest, what = run / size / "after", f"this change at {size}"
            fresh[size] = take_own(own, dest, size, states)
            if fresh[size]:
                passes.append((None, fresh[size], width, height, dest, what, False))
        folder = key / size
        folder.mkdir(parents=True, exist_ok=True)
        clean_killed(folder)
        missing = [s for s in states if not kept(folder, s)]
        kept_count += len(states) - len(missing)
        if missing:
            drawing = folder / f".drawing-{os.getpid()}"
            mains.append((drawing, folder))
            what = f"main at {size}"
            passes.append((None, missing, width, height, drawing, what, True))
    print(
        f"== {len(states)} states at {len(SIZES)} sizes: main's side kept for"
        f" {kept_count} of {len(states) * len(SIZES)} ({key}), this change's all but"
        f" {sum(map(len, fresh.values()))}; drawing the rest, {WORKERS} at once",
        flush=True,
    )
    # (a pass whose parts have folders of their own is main's)
    main = base_checkout(base, head) if mains else None
    ours = head_checkout(head) if len(passes) > len(mains) else None
    passes = [(main if p[6] else ours, *p[1:]) for p in passes]
    drew = draw_all(passes)
    stop_if_touched(main, base, ours, head, [drawing for drawing, _ in mains])
    for drawing, folder in mains:
        keep_main(drawing, folder)
    lost = []
    for width, height in SIZES:
        size = f"{width}x{height}"
        (run / size).mkdir(parents=True, exist_ok=True)
        whole = all(ok for part, ok in drew if not part[6] and part[2] == width)
        if size in fresh and whole:
            (run / size / "after.drawn").write_text(",".join(states))
            keep_own(own, run / size / "after", size, fresh[size])
        before = run / size / "before"
        shutil.rmtree(before, ignore_errors=True)
        before.mkdir(parents=True)
        for state in states:
            for kind in ("png", "words"):
                source = key / size / f"{state}.{kind}"
                if source.is_file():
                    link(source, before / source.name)
            if not kept(key / size, state):
                lost.append((state, size))
    # a folder for each commit: a file that names these sheets never shows another's
    tip = run.parent / "tips" / head[:12]
    clear_old_sheets(run.parent, tip)
    return sheets(run, tip, states), lost


def sheets(run: Path, out: Path, states: list[str]) -> dict:
    made = subprocess.run(
        [
            "uv",
            "run",
            "--quiet",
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
