#!/usr/bin/env python3
"""`just play-through`: one bot game filmed at the owner's phone width, for a reader.

Plays phone-frames' game (run.sh: its own backend, the release web build, Chrome, the
slowed phone) with `--film`: every frame kept, a still at each rest, the strips drawn.
Everything goes in frontend/build/play-through/<commit>/ (`-changed` after it when the
tree has changes the commit has not): `film.jsonl`, `frames/`, `strip-*.png`,
`moments.json`, and phone-frames' own numbers (`pf.json`), which a film does not judge.

It takes one slot of the heavy queue (the recipe), not every one: pictures do not need
a quiet machine the way speed numbers do. A web build is reused when the one kept was
made for a backend port that is free now (the build names its server's port).

Exit 0 when every moment was filmed, 3 when one was lost (named; the film up to it is
kept and drawn), 2 when the game could not be played or the table is unknown.

usage: tool/phone_frames/play_through.py [--table four] [--moments a,b] [--slow-at a,b]
       [--games 1-3]
"""

import argparse
import os
import shutil
import socket
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
import script  # noqa: E402


def options():
    a = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    a.add_argument("--table", default="four", help=f"one of {', '.join(script.TABLES)}")
    a.add_argument("--moments", default="", help="play to these (parts of names, a,b)")
    a.add_argument("--slow-at", default="", help="film these on the slowed clock")
    a.add_argument("--games", type=int, default=1, help="games to play (1 to 3)")
    return a


def git(*args):
    done = subprocess.run(
        ["git", "-C", str(ROOT), *args], capture_output=True, text=True
    )
    return done.stdout.strip()


def folder():
    """frontend/build/play-through/<commit>[-changed]/, emptied."""
    name = git("rev-parse", "--short=12", "HEAD")
    if git("status", "--porcelain", "--", "frontend", "tool"):
        name += "-changed"
    out = ROOT / "frontend" / "build" / "play-through" / name
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    return out


def free(port):
    with socket.socket() as s:
        try:
            s.bind(("127.0.0.1", port))
        except OSError:
            return False
    return True


def kept_port():
    """The backend port the kept web build was made for, when it is free now."""
    stamp = ROOT / "frontend" / "build" / "phone_frames" / "web" / ".phone_frames"
    try:
        port = int(stamp.read_text().strip().split("-")[2])
    except (OSError, IndexError, ValueError):
        return None
    return port if free(port) else None


def command(args, out):
    cmd = [str(HERE / "run.sh"), "--games", str(args.games), "--film", str(out)]
    cmd += ["--table", args.table]
    cmd += ["--out", str(out / "pf.json")]
    if args.moments:
        cmd += ["--moments", args.moments]
    if args.slow_at:
        cmd += ["--slow-at", args.slow_at]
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
    out = folder()
    env = None
    port = kept_port()
    if port:
        env = {**os.environ, "PHONE_FRAMES_PORT": str(port)}
    code = subprocess.call(command(args, out), cwd=ROOT, env=env)
    if code == 3:
        print(
            f"[play-through] a moment was lost (named above); the film up to it: {out}"
        )
    elif code == 0:
        print(f"[play-through] filmed: {out} (strip-*.png, moments.json)")
    return code


if __name__ == "__main__":
    sys.exit(main())
