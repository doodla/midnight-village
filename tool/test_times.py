#!/usr/bin/env python3
"""How long each Flutter test file took, slowest first, and the whole run.

    tool/test_times.py <report.jsonl> [--top N]    `flutter test --file-reporter json:<file>`

A file's time is from its loading starting to its last test ending: its compile and load
(the "load" column) and its tests. Files run side by side, so the files' times add up to more
than the run's wall time; both are printed. `just flutter-test-times` runs the suite and this.
"""

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def times(report: Path) -> tuple[dict[str, dict], float]:
    """({file: {"seconds", "load", "tests"}}, the run's wall seconds) from a json report."""
    paths: dict[int, str] = {}
    suite_of: dict[int, int] = {}
    loading: dict[int, bool] = {}
    start: dict[int, int] = {}
    end: dict[int, int] = {}
    load: dict[int, int] = {}
    tests: dict[int, int] = {}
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
            loading[test["id"]] = test["name"].startswith("loading ")
            began[test["id"]] = at
            start[suite] = min(start.get(suite, at), at)
        elif kind == "testDone":
            suite = suite_of.get(event["testID"])
            if suite is None:
                continue
            end[suite] = max(end.get(suite, at), at)
            if loading.get(event["testID"]):
                load[suite] = at - began[event["testID"]]
            elif not event.get("hidden"):
                tests[suite] = tests.get(suite, 0) + 1
    files = {}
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
        }
    return files, wall / 1000


def main(argv: list[str]) -> int:
    if not argv or argv[0].startswith("-"):
        print(__doc__.strip(), file=sys.stderr)
        return 2
    report = Path(argv[0])
    top = int(argv[argv.index("--top") + 1]) if "--top" in argv else 40
    if not report.is_file():
        print(f"test_times: no report at {report}", file=sys.stderr)
        return 1
    files, wall = times(report)
    ranked = sorted(files.items(), key=lambda kv: -kv[1]["seconds"])
    print(f"{'seconds':>8} {'load':>6} {'tests':>5}  file")
    for name, t in ranked[:top]:
        print(f"{t['seconds']:8.1f} {t['load']:6.1f} {t['tests']:5d}  {name}")
    total = sum(t["seconds"] for t in files.values())
    count = sum(t["tests"] for t in files.values())
    print(
        f"{len(files)} files, {count} tests: {total:.0f} s of file time, "
        f"{wall:.0f} s on the clock ({wall / 60:.1f} min)"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
