#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = ["pillow==12.3.0"]
# ///
"""`just play-through [<branch>]`: one bot game filmed at the owner's phone width, beside main's.

The branch (this checkout's commit when none is named) is played merged with main, and
main's own film is made once per main commit and kept (base_film.py); the strips put the
two side by side and READ-ME-FIRST.md says which moments differ (beside.py). Each film
plays phone-frames' game (run.sh: its own backend, the release web build, Chrome, the
slowed phone) with `--film`: every frame kept, a still at each rest, the strips drawn.
Everything goes in frontend/build/play-through/<branch>/: `READ-ME-FIRST.md`,
`changed.json`, `rules.md` (the rules the play-tester judges by), the strips (`strip-*.png`), and the change's film in `change/`
(`film.jsonl`, `frames/`, `moments.json`, and phone-frames' own numbers, `pf.json`,
which a film does not judge).

It takes one slot of the heavy queue (the recipe), not every one: pictures do not need
a quiet machine the way speed numbers do. Each worktree keeps its web build (its
server's port is the worktree's own, and the build names it).

Exit 0 when every moment was filmed (or the change reaches nothing a player sees), 3
when one was lost (named; the film up to it is kept and drawn), 2 when the game could
not be played, the merge with main has conflicts, or the table is unknown.

`--intent` is what the change is meant to change, as its pull request says it (the
words, or a file holding them): the read-me quotes it under "Meant to change", and the
play-tester judges what it names against the screen's spec, not against main. A still
that differs and that it does not name by its screen (`night Seer`) makes the verdict
"unexplained" (play_verdict.py).

usage: tool/phone_frames/play_through.py [<branch>] [--always] [--table four]
       [--moments a,b] [--slow-at a,b | --driven] [--games 1-3] [--intent <file or words>]
"""

import argparse
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
import base_film  # noqa: E402
import script  # noqa: E402


def options():
    a = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    a.add_argument("ref", nargs="?", default="", help="the branch (default: HEAD)")
    a.add_argument(
        "--always",
        action="store_true",
        help="play even when nothing a player sees changed",
    )
    a.add_argument("--table", default="four", help=f"one of {', '.join(script.TABLES)}")
    a.add_argument("--moments", default="", help="play to these (parts of names, a,b)")
    a.add_argument("--slow-at", default="", help="film these on the slowed clock")
    a.add_argument(
        "--driven",
        action="store_true",
        help="film --moments as designed: every 1/60 s of the app's clock, a clip each"
        " (designed.py); says nothing about speed",
    )
    a.add_argument("--games", type=int, default=1, help="games to play (1 to 3)")
    a.add_argument(
        "--intent",
        default="",
        help="what the change is meant to change (words or a file)",
    )
    return a


def intent(said):
    """The intent's words: a file's text when `said` names one, else `said`."""
    path = Path(said)
    if said and "\n" not in said and path.is_file():
        return path.read_text()
    return said


def command(args, out):
    cmd = [str(HERE / "run.sh"), "--games", str(args.games), "--film", str(out)]
    cmd += ["--table", args.table]
    cmd += ["--out", str(out / "pf.json")]
    if args.moments:
        cmd += ["--moments", args.moments]
    if args.slow_at:
        cmd += ["--slow-at", args.slow_at]
    if args.driven:
        cmd += [
            "--driven",
            "--cpu",
            "1",
        ]  # its clock waits: a slowed phone shows no more
    return cmd


def main(argv=None):
    args = options().parse_args(argv)
    if args.table not in script.TABLES:
        print(
            f"[play-through] no table {args.table!r}. The tables: "
            + "; ".join(f"{k} ({v})" for k, v in script.TABLES.items()),
            file=sys.stderr,
        )
        return 2
    if args.driven and (args.slow_at or not args.moments):
        print(
            "[play-through] --driven films the moments --moments names, without --slow-at",
            file=sys.stderr,
        )
        return 2
    args.intent = intent(args.intent)
    return base_film.run(args, command)


if __name__ == "__main__":
    sys.exit(main())
