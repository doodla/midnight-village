#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""`--no-pub` for a quiet `flutter test`, only when the packages are really fetched.

    tool/pub_flag.py        prints `--no-pub`, or nothing

`flutter test` runs `pub get` first and prints a page of package lines. That is skipped
only when frontend/.dart_tool/package_config.json exists and the last `pub get` is newer
than both pubspec.yaml and pubspec.lock; otherwise flutter resolves, as before. (A `pub get`
that finds nothing new leaves package_config.json as it was but stamps .dart_tool/version,
so the later of the two is the time of the last `pub get`.) One answer for
frontend/justfile, tool/piece_check.py and tool/handover.py.
"""

from pathlib import Path

FRONTEND = Path(__file__).resolve().parents[1] / "frontend"


def no_pub_flags() -> list[str]:
    fetched = FRONTEND / ".dart_tool/package_config.json"
    if not fetched.exists():
        return []
    stamp = max(
        p.stat().st_mtime for p in (fetched, fetched.with_name("version")) if p.exists()
    )
    for name in ("pubspec.yaml", "pubspec.lock"):
        source = FRONTEND / name
        if source.exists() and source.stat().st_mtime > stamp:
            return []
    return ["--no-pub"]


if __name__ == "__main__":
    print(" ".join(no_pub_flags()))
