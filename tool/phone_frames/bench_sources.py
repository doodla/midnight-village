"""Keep the program and measuring code fixed between games in one comparison."""

import hashlib
import subprocess
from pathlib import Path

APP = (
    "frontend/lib",
    "frontend/web",
    "frontend/web_worker",
    "frontend/assets",
    "frontend/vercel.json",
    "frontend/pubspec.*",
    "backend",
    "justfile",
    ":(exclude)backend/.venv",
)
RUNNER = ("tool/phone_frames", "tool/chrome_bench")


def _revision(root, paths, clean=False):
    def git(*args):
        return subprocess.run(
            ["git", *args], cwd=root, stdout=subprocess.PIPE, check=True
        ).stdout

    tip = git("rev-parse", "HEAD").strip().decode()
    changed = git("diff", "--name-only", "--no-renames", "-z", "HEAD", "--", *paths)
    added = git("ls-files", "--others", "--exclude-standard", "-z", "--", *paths)
    if clean and (changed or added):
        raise SystemExit(f"[speed-verdict] Cached checkout has changes in {root}")
    digest = hashlib.sha256(tip.encode())
    for name in sorted((changed + added).split(b"\0")):
        if name:
            file = root / name.decode(errors="surrogateescape")
            digest.update(name + b"\0")
            digest.update(
                hashlib.sha256(file.read_bytes()).digest()
                if file.is_file()
                else b"deleted"
            )
    return tip, digest.digest()


def freeze(root: Path, sides):
    def read():
        runner = _revision(root, RUNNER)
        builds = []
        for side in sides:
            tip, digest = _revision(side.place, APP, clean=side.place != root)
            if tip != side.sha:
                raise SystemExit(f"[speed-verdict] Checkout moved in {side.place}")
            builds.append(digest)
        return runner, builds

    sides = list(sides)
    start = read()

    def check():
        if read() != start:
            raise SystemExit(
                "[speed-verdict] Sources changed during measurement. Results cannot be combined."
            )

    return check
