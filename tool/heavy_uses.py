"""What two heavy jobs at once contend for, and so what the queue keeps apart
(tool/heavy.py asks `uses` for each job as it joins the line, and `clash` for two), and
which jobs have the machine alone whoever starts them (`whole_machine`)."""

import re
import subprocess
from pathlib import Path

# What two jobs at once contend for, measured on 29 Nov 2026 (4 cores, 15 GB):
# - CPU, always: beside two others a job takes 1.7 to 2.3 times as long (the queue's
#   history: breaks 117 s alone, 268 s crowded; frontend tests 505 s, 835 s; screens 147 s,
#   283 s). Three slots still end three jobs sooner than one at a time: SLOTS holds it.
# - One worktree's Flutter build folders (frontend/build, .dart_tool): two flutter tests
#   there at once both passed, but `just screens` empties build/screens first, a web
#   build rewrites build/web and `just gen` the code the others compile, so such jobs of
#   one worktree are kept apart (`uses`); those of two worktrees are not.
# - Not contended, so not kept apart: the database (two pytest runs in one worktree at
#   once both passed, 10 s alone, 11-12 s together: each run builds its own,
#   backend/config/test_database.py), ports (each server a run starts takes a free one),
#   the headless browser (each run launches its own Chrome) and the Flutter SDK's
#   startup lock (seen in 3 of 6 runs at once, held for seconds).
# - A plain `flutter test` only reads what the others write, so such runs of one worktree
#   share its folders; one that writes a report, coverage or goldens holds them.
FLUTTER = re.compile(
    r"(^|/)(flutter|dart)$|(run_harness|tap_hold/run|phone_timing/run|phone_frames/run"
    r"|web_smoke/run|check_release_has_no_debug|web_build_cached)\.sh$"
    r"|(piece_screens|play_through|handover_pictures)\.py$"
)

# Whole runs of tap-hold on 24 Dec 2026: beside other heavy jobs 2 of 5 missed a hold on
# 06, alone 0 of 3. Alone to keep one thing still; why a hold is missed is not known.
ALONE = {"tap-hold"}


def whole_machine(command: list[str]) -> bool:
    return command[:1] == ["just"] and not ALONE.isdisjoint(command[1:2])


def toplevel(cwd: Path) -> Path:
    done = subprocess.run(
        ["git", "-C", str(cwd), "rev-parse", "--show-toplevel"],
        capture_output=True,
        text=True,
    )
    return Path(done.stdout.strip() or cwd).resolve()


def frontend_recipes(root: Path) -> set[str]:
    try:
        text = (root / "frontend" / "justfile").read_text()
    except OSError:
        return set()
    return set(re.findall(r"(?m)^@?([a-z][\w-]*)(?:\s[^:\n]*)?:(?!=)", text))


SHARED = "shared: "
WRITES = ("--update-goldens", "--coverage", "--file-reporter", "--merge-coverage")


def plain_test(command: list[str]) -> bool:
    return (
        len(command) > 1
        and Path(command[0]).name == "flutter"
        and command[1] == "test"
        and not any(w.split("=")[0] in WRITES for w in command)
    )


def uses(command: list[str], cwd: Path) -> list[str]:
    """What a job holds that no job beside it may hold: its worktree's Flutter build
    folders, when it runs in frontend/, runs flutter or dart, or a tool or recipe that does.
    A plain `flutter test` shares them (`SHARED`)."""
    root = toplevel(cwd)
    words = [w for w in command[:4] if not w.startswith("-")]
    recipe = command[:1] == ["just"] and len(command) > 1
    if (
        Path(cwd).resolve().is_relative_to(root / "frontend")
        or any(FLUTTER.search(w) for w in words)
        or (recipe and command[1] in frontend_recipes(root))
    ):
        shared = SHARED if plain_test(command) else ""
        return [f"{shared}the Flutter build folders of {root}"]
    return []


def clash(mine, theirs) -> bool:
    """Two jobs' uses keep them apart when one holds a thing the other holds or shares."""

    def held(given) -> set[str]:
        return {u for u in given if not u.startswith(SHARED)}

    def every(given) -> set[str]:
        return {u.removeprefix(SHARED) for u in given}

    return bool(held(mine) & every(theirs) or held(theirs) & every(mine))
