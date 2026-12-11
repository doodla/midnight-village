"""Where `just handover <file>` may write (tool/handover.py): a new file, or an earlier
hand-over file. Never a file git tracks, never any other file that is already there: the
hand-over replaces the whole file, so a source file named by mistake would be lost.
"""

import subprocess
from pathlib import Path

HEADING = "# Hand-over: "


def is_handover(text: str) -> bool:
    """An earlier hand-over file: tool/handover_file.py's first line (bold) and heading."""
    lines = text.splitlines()
    return bool(
        lines
        and lines[0].startswith("**")
        and any(line.startswith(HEADING) for line in lines[1:6])
    )


def tracked(path: Path) -> bool:
    """Whether git tracks `path` (in whatever repository holds it)."""
    where = path.parent
    while not where.is_dir() and where != where.parent:
        where = where.parent
    done = subprocess.run(
        ["git", "-C", str(where), "ls-files", "--error-unmatch", "--", str(path)],
        capture_output=True,
    )
    return done.returncode == 0


def refusal(path: Path) -> str | None:
    """Why `path` is no place for the hand-over, or None when it is."""
    target = path.resolve()
    if tracked(target):
        return f"{path} is tracked by git, and the hand-over would write over it"
    if target.is_dir():
        return f"{path} is a folder"
    if target.exists():
        try:
            earlier = is_handover(target.read_text(errors="replace"))
        except OSError:
            earlier = False
        if not earlier:
            return f"{path} is not an earlier hand-over file, and would be written over"
    return None


def refused_line(why: str) -> str:
    return (
        f"handover: refused: {why}. Nothing was changed. Fix: name a new file in your"
        " scratchpad, e.g. `just handover <scratchpad>/handover.md`."
    )
