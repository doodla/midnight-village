#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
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
it with, the command that draws it, and the Flutter that draws it: a merge to main that
touched none of them keeps the key.

Each side is drawn with the Flutter its own frontend/pubspec.yaml pins (`environment:
flutter`): the one on PATH when it is that version, else `$FLUTTER_SDKS/<version>`
(default /opt/flutter-sdks, where tool/flutter_sdk.sh puts it). So a change that moves
Flutter shows on its sheets what the new Flutter draws differently.

    tool/drawn_from.py [<commit>]    the files, then the key
"""

import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
# The one reader of the Flutter pin, beside this tool whatever repository it reads.
READER = Path(__file__).resolve().parents[1] / "frontend" / "tool" / "flutter_pin.sh"
# The Flutter a container runs where nothing is pinned (tool/bootstrap_container.sh).
DEFAULT_FLUTTER = Path("/opt/flutter/bin/flutter")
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
    "tool/handover_checkouts.py",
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
# {executable: (version, revisions)}, filled when asked: `flutter --version` takes a second.
FLUTTER: dict[str, tuple[str, str]] = {}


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


def flutter_info(flutter: str = "flutter") -> tuple[str, str]:
    """(its version, its framework and engine revisions)."""
    if flutter not in FLUTTER:
        done = subprocess.run(
            [flutter, "--version", "--machine"], capture_output=True, text=True
        )
        try:
            info = json.loads(done.stdout[done.stdout.find("{") :])
            FLUTTER[flutter] = (
                info.get("frameworkVersion", ""),
                f"{info['frameworkRevision']} {info['engineRevision']}",
            )
        except ValueError, KeyError:
            FLUTTER[flutter] = ("", done.stdout.strip())
    return FLUTTER[flutter]


def flutter_version(flutter: str = "flutter") -> str:
    return flutter_info(flutter)[1]


def pinned(pubspec: str) -> str | None:
    """The Flutter version a pubspec's text pins, read by frontend/tool/flutter_pin.sh (the
    one reader); None when it pins none (a commit from before the pin). A pin the reader
    refuses raises: drawing it with some other Flutter would hide the fault."""
    done = subprocess.run(
        ["bash", str(READER), "-"],
        input=pubspec,
        capture_output=True,
        text=True,
    )
    if done.returncode == 0:
        return done.stdout.strip()
    if "found: ''" in done.stderr:
        return None
    raise RuntimeError(done.stderr.strip())


def pin_in(checkout: Path) -> str | None:
    """The Flutter version a checkout's frontend/pubspec.yaml pins, or None."""
    pubspec = checkout / FRONTEND / "pubspec.yaml"
    return pinned(pubspec.read_text()) if pubspec.is_file() else None


def pin_at(root: Path, commit: str) -> str | None:
    done = subprocess.run(
        ["git", "-C", str(root), "show", f"{commit}:{FRONTEND}/pubspec.yaml"],
        capture_output=True,
        text=True,
    )
    return pinned(done.stdout) if done.returncode == 0 else None


def flutter_for(pin: str | None) -> str:
    """The flutter that draws a checkout pinned to `pin`: the one on PATH when it is that
    version (or nothing is pinned), else the one in FLUTTER_SDKS. Raises, naming the
    command that installs it, when there is none."""
    if pin is None:
        # an unpinned side (a main from before the pin) runs the container's default;
        # `flutter` itself would run whichever pin the current folder sits under
        return str(DEFAULT_FLUTTER) if DEFAULT_FLUTTER.is_file() else "flutter"
    if flutter_info()[0] == pin:
        return "flutter"
    sdks = Path(os.environ.get("FLUTTER_SDKS") or "/opt/flutter-sdks")
    other = sdks / pin / "bin" / "flutter"
    if other.is_file():
        return str(other)
    raise RuntimeError(
        f"this side is pinned to Flutter {pin}, and neither `flutter` on PATH"
        f" ({flutter_info()[0] or 'unknown'}) nor {other} is it."
        f" Install it: tool/flutter_sdk.sh {pin}"
    )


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
    digest.update(flutter_version(flutter_for(pin_at(root, commit))).encode())
    return digest.hexdigest()[:16]


if __name__ == "__main__":
    commit = sys.argv[1] if len(sys.argv) > 1 else "HEAD"
    found = closure(ROOT, commit)
    for name in sorted(found):
        print(name)
    look = (ROOT / LOOK).read_text()
    print(f"{len(found)} Dart files; main's key: {main_key(ROOT, commit, look)}")
