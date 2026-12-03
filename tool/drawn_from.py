#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
"""What the hand-over's pictures are drawn from (tool/handover_pictures.py), read from the
drawing itself, never from a folder's name:

- every Dart file `frontend/test_screens/look_test.dart` and the test config Flutter loads
  beside it import, export or hold as a part, followed to the end (package and relative
  paths, both sides of a conditional import);
- what a drawing reads while it runs: the bundled assets and fonts (`frontend/assets/`, the
  pubspec), the recorded server payloads every fixture is built from (`contract_samples/`),
  and the test settings (`frontend/dart_test.yaml`);
- the tools that draw and compare (a change to them is worth seeing on a sheet).

A change that touches none of these draws nothing. Main's side is kept under a key made of
exactly these files at main's commit (their git ids), the look_test.dart this change draws
it with, the command that draws it, and the Flutter version: a merge to main that touched
none of them keeps the key.

    tool/drawn_from.py [<commit>]    the files, then the key
"""

import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FRONTEND = "frontend"
ENTRIES = (
    "frontend/test_screens/look_test.dart",
    "frontend/test_screens/flutter_test_config.dart",
)
LOOK = ENTRIES[0]
READ_WHILE_DRAWING = (
    "frontend/assets/",
    "contract_samples/",
    "frontend/pubspec.yaml",
    "frontend/pubspec.lock",
    "frontend/dart_test.yaml",
)
TOOLS = (
    "tool/handover_pictures.py",
    "tool/drawn_from.py",
    "frontend/tool/handover_sheet.py",
    "frontend/tool/look_compare.py",
)
# What players get: the app, its web page and how it is built. A changed one the drawing
# never loads is named by the hand-over as seen by players but not drawable.
SHIPPED = (
    "frontend/lib/",
    "frontend/web/",
    "frontend/assets/",
    "frontend/pubspec.yaml",
    "frontend/pubspec.lock",
    "frontend/tool/vercel_build.sh",
    "frontend/vercel.json",
    "frontend/android/",
)
DIRECTIVE = re.compile(r"^\s*(?:import|export|part)\b([^;]*);", re.M)
QUOTED = re.compile(r"""['"]([^'"]+)['"]""")
# None until asked: `flutter --version` takes a second.
FLUTTER: str | None = None


def tree(root: Path, commit: str) -> dict[str, str]:
    """{path: git object id} of every file in `commit`."""
    out = subprocess.run(
        ["git", "-C", str(root), "ls-tree", "-r", "--full-tree", commit],
        capture_output=True,
        text=True,
        check=True,
    ).stdout
    files = {}
    for line in out.splitlines():
        meta, _, path = line.partition("\t")
        files[path] = meta.split()[2]
    return files


def blobs(root: Path, ids: list[str]) -> list[str]:
    done = subprocess.run(
        ["git", "-C", str(root), "cat-file", "--batch"],
        input="".join(f"{i}\n" for i in ids).encode(),
        capture_output=True,
        check=True,
    ).stdout
    texts, at = [], 0
    for _ in ids:
        header_end = done.index(b"\n", at)
        size = int(done[at:header_end].split()[2])
        start = header_end + 1
        texts.append(done[start : start + size].decode("utf-8", "replace"))
        at = start + size + 1
    return texts


def package_name(pubspec: str) -> str:
    found = re.search(r"^name:\s*(\S+)", pubspec, re.M)
    return found.group(1) if found else "midnight_village"


def targets(path: str, text: str, package: str) -> list[str]:
    """The repo paths a Dart file's directives name (other packages and dart: skipped)."""
    out = []
    folder = Path(path).parent
    for directive in DIRECTIVE.findall(text):
        for uri in QUOTED.findall(directive):
            if uri.startswith(f"package:{package}/"):
                out.append(f"{FRONTEND}/lib/{uri.split('/', 1)[1]}")
            elif ":" not in uri:
                parts: list[str] = []
                for piece in (folder / uri).parts:
                    if piece == "..":
                        parts.pop()
                    elif piece != ".":
                        parts.append(piece)
                out.append("/".join(parts))
    return out


def closure(root: Path, commit: str) -> set[str]:
    """Every Dart file of `commit` the drawing loads."""
    files = tree(root, commit)
    pubspec = files.get(f"{FRONTEND}/pubspec.yaml")
    package = package_name(blobs(root, [pubspec])[0] if pubspec else "")
    seen = {e for e in ENTRIES if e in files}
    frontier = sorted(seen)
    while frontier:
        texts = blobs(root, [files[p] for p in frontier])
        following = []
        for path, text in zip(frontier, texts, strict=True):
            for target in targets(path, text, package):
                if target in files and target not in seen:
                    seen.add(target)
                    following.append(target)
        frontier = following
    return seen


def is_drawn_from(path: str, files: set[str]) -> bool:
    return path in files or path in TOOLS or path.startswith(READ_WHILE_DRAWING)


def flutter_version() -> str:
    global FLUTTER
    if FLUTTER is None:
        done = subprocess.run(
            ["flutter", "--version", "--machine"], capture_output=True, text=True
        )
        try:
            info = json.loads(done.stdout[done.stdout.find("{") :])
            FLUTTER = f"{info['frameworkRevision']} {info['engineRevision']}"
        except (ValueError, KeyError):
            FLUTTER = done.stdout.strip()
    return FLUTTER


def main_key(root: Path, commit: str, look: str, how: str = "") -> str:
    """Main's pictures at `commit`, drawn with `look` (this change's look_test.dart) by
    the command `how`."""
    files = tree(root, commit)
    dart = closure(root, commit)
    digest = hashlib.sha256()
    for path in sorted(files):
        if path != LOOK and path not in TOOLS and is_drawn_from(path, dart):
            digest.update(f"{path} {files[path]}\n".encode())
    digest.update(look.encode())
    digest.update(how.encode())
    digest.update(flutter_version().encode())
    return digest.hexdigest()[:16]


if __name__ == "__main__":
    commit = sys.argv[1] if len(sys.argv) > 1 else "HEAD"
    found = closure(ROOT, commit)
    for name in sorted(found):
        print(name)
    look = (ROOT / LOOK).read_text()
    print(f"{len(found)} Dart files; main's key: {main_key(ROOT, commit, look)}")
