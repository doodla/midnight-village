#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Which Flutter test files each of GitHub's "Widget Tests" parts runs: whole files, dealt.

    tool/test_parts.py files <part> <of>              the part's files, longest first
    tool/test_parts.py ran <part> <of> <report.jsonl> fails unless each of them reported
    tool/test_parts.py times <log...>                 writes TIMES from every part's green log
                                                      (gh api .../actions/jobs/<id>/logs)

`flutter test --total-shards` cuts inside each file, so every part compiled every file, one
after another, and that was most of its time. Here a file goes whole to one part. The parts
are dealt from the files on disk, so a new file is in one without being listed anywhere;
TIMES (the slow files' measured seconds) only balances them, and a stale one costs time,
never a test. A file longer than a part should be is cut into files (`sweep_1of6_test.dart`).
"""

import json
import re
import sys
from pathlib import Path

import test_times

FRONTEND = Path(__file__).resolve().parents[1] / "frontend"
TIMES = FRONTEND / "test" / "part_times.json"
CORES = 4  # of GitHub's machine
COMPILE = 2.3  # seconds a file, one at a time (measured 24 Dec 2026)
USUAL = 3.0  # seconds of tests in a file TIMES does not name
SLOW = 10.0  # a file is named in TIMES from here


# A whole file of golden tests: `--exclude-tags golden` never even loads it.
ALL_GOLDEN = "@Tags(['golden'])"


def on_disk(frontend: Path = FRONTEND) -> list[str]:
    """Every file `flutter test --exclude-tags golden` finds by itself, from `frontend/`."""
    found = (frontend / "test").rglob("*_test.dart")
    return sorted(
        f.relative_to(frontend).as_posix()
        for f in found
        if ALL_GOLDEN not in f.read_text().splitlines()
    )


def deal(files: list[str], times: dict[str, float], of: int) -> list[list[str]]:
    """The files in `of` parts: the longest first, each to the part that ends soonest."""

    def seconds(file: str) -> float:
        return times.get(file, USUAL) + COMPILE

    parts: list[list[str]] = [[] for _ in range(of)]

    def ends(part: list[str], file: str) -> tuple[float, float]:
        work = sum(map(seconds, part)) + seconds(file)
        return max(work / CORES, (len(part) + 1) * COMPILE), work

    for file in sorted(files, key=lambda f: (-seconds(f), f)):
        min(parts, key=lambda part: ends(part, file)).append(file)
    return parts


def part_files(part: int, of: int) -> list[str]:
    if not 1 <= part <= of:
        sys.exit(f"test_parts: there is no part {part} of {of}")
    return deal(on_disk(), json.loads(TIMES.read_text()), of)[part - 1]


def golden(file: str, frontend: Path = FRONTEND) -> bool:
    """Whether it has golden tests: "Golden Tests" runs those, so none may be left here."""
    return "'golden'" in (frontend / file).read_text()


def unreported(files: list[str], report: Path, frontend: Path = FRONTEND) -> list[str]:
    """The files whose tests are not in the report: never loaded, or no test ended."""
    ran, _ = test_times.times(report)
    loaded = {f: t["tests"] for f, t in ran.items() if t["loaded"]}
    return [
        f
        for f in files
        if not loaded.get(f"frontend/{f}", 0)
        and not (f"frontend/{f}" in loaded and golden(f, frontend))
    ]


def ran_line(part: int, of: int, files: int, slow: dict[str, int]) -> str:
    """The last line of a green part: its log is all GitHub keeps of the run."""
    return (
        f"part {part} of {of}: all {files} of its files ran;"
        f" seconds of the slow ones: {json.dumps(slow)}"
    )


RAN = re.compile(
    r"part (\d+) of (\d+): all \d+ of its files ran; seconds of the slow ones: (\{.*\})"
)


def slow_files(logs: list[str]) -> dict[str, int]:
    """Every part's slow files, the longest first, from one whole green run's logs."""
    found = [line for log in logs for line in RAN.findall(log)]
    parts = sorted(int(part) for part, _, _ in found)
    if not found or any([*range(1, int(of) + 1)] != parts for _, of, _ in found):
        sys.exit(f"test_parts: not every part's green log, once each: parts {parts}")
    slow = {f: s for _, _, files in found for f, s in json.loads(files).items()}
    return dict(sorted(slow.items(), key=lambda item: (-item[1], item[0])))


def main(argv: list[str]) -> int:
    match argv:
        case ["files", part, of]:
            print("\n".join(part_files(int(part), int(of))))
        case ["ran", part, of, report]:
            files = part_files(int(part), int(of))
            missing = unreported(files, Path(report))
            for f in missing:
                print(
                    f"frontend/{f}: given to part {part} of {of}, and no test of it ran."
                    " Fix: `just flutter-test` that file and read what it says."
                )
            if missing:
                return 1
            times = test_times.times(Path(report))[0]
            own = {f: times[f"frontend/{f}"] for f in files}
            slow = {f: round(t["seconds"] - t["load"]) for f, t in own.items()}
            slow = {f: s for f, s in slow.items() if s >= SLOW}
            print(ran_line(int(part), int(of), len(files), slow))
        case ["times", _, *_]:
            slow = slow_files([Path(log).read_text() for log in argv[1:]])
            TIMES.write_text(json.dumps(slow, indent=2) + "\n")
            print(f"{TIMES}: {len(slow)} files of {SLOW:.0f} s or more")
        case _:
            print((__doc__ or "").strip(), file=sys.stderr)
            return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
