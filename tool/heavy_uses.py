"""What two heavy jobs at once contend for, and so what the queue keeps apart
(tool/heavy.py asks `uses` for each job as it joins the line)."""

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
FLUTTER = re.compile(
    r"(^|/)(flutter|dart)$|(run_harness|tap_hold/run|phone_timing/run|phone_frames/run"
    r"|web_smoke/run|web_smoke/try_it_run|check_release_has_no_debug|web_build_cached)\.sh$"
    r"|(piece_screens|play_through|handover_pictures)\.py$"
)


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


def uses(command: list[str], cwd: Path) -> list[str]:
    """What a job holds that no job beside it may hold: its worktree's Flutter build
    folders, when it runs in frontend/, runs flutter or dart, or a tool or recipe that does."""
    root = toplevel(cwd)
    words = [w for w in command[:4] if not w.startswith("-")]
    recipe = command[:1] == ["just"] and len(command) > 1
    if (
        Path(cwd).resolve().is_relative_to(root / "frontend")
        or any(FLUTTER.search(w) for w in words)
        or (recipe and command[1] in frontend_recipes(root))
    ):
        return [f"the Flutter build folders of {root}"]
    return []
