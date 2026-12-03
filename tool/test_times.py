#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
"""How long each Flutter test file took, slowest first, and the whole run; what failed first.

    tool/test_times.py <report.jsonl> [--top N]    `flutter test --file-reporter json:<file>`

A file's time is from its loading starting to its last test ending: its compile and load
(the "load" column) and its tests. Files run side by side, so the files' times add up to more
than the run's wall time; both are printed. A file that failed to load or has a failing test
is listed first, FAILED, whatever its time, and the exit code is 1: a time is never read off
a red run; a run in which no test ran exits 1 too. `just flutter-test-times` runs the suite and this.
"""

import json
import sys
from pathlib import Path
from typing import TypedDict

ROOT = Path(__file__).resolve().parents[1]


class FileTime(TypedDict):
    seconds: float
    load: float
    tests: int
    failed: int
    loaded: bool


def times(report: Path) -> tuple[dict[str, FileTime], float]:
    """({file: its time, load, tests, failed tests, whether it loaded}, the run's wall
    seconds) from a json report."""
    paths: dict[int, str] = {}
    suite_of: dict[int, int] = {}
    loading: dict[int, bool] = {}
    start: dict[int, int] = {}
    end: dict[int, int] = {}
    load: dict[int, int] = {}
    tests: dict[int, int] = {}
    failed: dict[int, int] = {}
    unloaded: set[int] = set()
    began: dict[int, int] = {}
    wall = 0
    for line in report.read_text().splitlines():
        try:
            event = json.loads(line)
        except json.JSONDecodeError:
            continue
        kind = event.get("type")
        at = event.get("time", 0)
        wall = max(wall, at)
        if kind == "suite":
            paths[event["suite"]["id"]] = event["suite"].get("path") or "?"
        elif kind == "testStart":
            test = event["test"]
            suite = test["suiteID"]
            suite_of[test["id"]] = suite
            # flutter's own load step: no url, named "loading <the file's path>"
            loading[test["id"]] = test.get("url") is None and test["name"] == (
                f"loading {paths.get(suite, '')}"
            )
            began[test["id"]] = at
            start[suite] = min(start.get(suite, at), at)
        elif kind == "testDone":
            suite = suite_of.get(event["testID"])
            if suite is None:
                continue
            end[suite] = max(end.get(suite, at), at)
            red = event.get("result") != "success" and not event.get("skipped")
            if loading.get(event["testID"]):
                load[suite] = at - began[event["testID"]]
                if red:
                    unloaded.add(suite)
            elif not event.get("hidden"):
                tests[suite] = tests.get(suite, 0) + 1
                if red:
                    failed[suite] = failed.get(suite, 0) + 1
    files: dict[str, FileTime] = {}
    for suite, path in paths.items():
        if suite not in start or suite not in end:
            continue
        try:
            name = str(Path(path).resolve().relative_to(ROOT))
        except ValueError:
            name = path
        files[name] = {
            "seconds": (end[suite] - start[suite]) / 1000,
            "load": load.get(suite, 0) / 1000,
            "tests": tests.get(suite, 0),
            "failed": failed.get(suite, 0),
            "loaded": suite not in unloaded,
        }
    return files, wall / 1000


def result(t: FileTime) -> str:
    """What became of the file: passed, FAILED (n of its tests) or FAILED to load."""
    if not t["loaded"]:
        return "FAILED to load"
    if t["failed"]:
        return f"FAILED {t['failed']}"
    return "passed"


def main(argv: list[str]) -> int:
    if not argv or argv[0].startswith("-"):
        print(__doc__.strip(), file=sys.stderr)
        return 2
    report = Path(argv[0])
    top = 40
    if "--top" in argv:
        value = argv[argv.index("--top") + 1 :][:1]
        if not value or not value[0].isdigit():
            print(
                "test_times: --top takes a number of files (--top 10)", file=sys.stderr
            )
            return 2
        top = int(value[0])
    if not report.is_file():
        print(f"test_times: no report at {report}", file=sys.stderr)
        return 1
    files, wall = times(report)
    red = {name for name, t in files.items() if result(t) != "passed"}
    ranked = sorted(files.items(), key=lambda kv: (kv[0] not in red, -kv[1]["seconds"]))
    shown = [kv for kv in ranked if kv[0] in red] + [
        kv for kv in ranked if kv[0] not in red
    ][: max(0, top - len(red))]
    print(f"{'seconds':>8} {'load':>6} {'tests':>5}  {'result':<15} file")
    for name, t in shown:
        print(
            f"{t['seconds']:8.1f} {t['load']:6.1f} {t['tests']:5d}  {result(t):<15} {name}"
        )
    total = sum(t["seconds"] for t in files.values())
    count = sum(t["tests"] for t in files.values())
    print(
        f"{len(files)} files, {count} tests: {total:.0f} s of file time, "
        f"{wall:.0f} s on the clock ({wall / 60:.1f} min)"
    )
    if red:
        print(f"test_times: {len(red)} files FAILED: these times are of a red run")
        return 1
    if not count:
        print(f"test_times: no test ran in {report}: there is no time to read")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
