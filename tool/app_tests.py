"""Which of the app's tests a change runs here, for `just piece-check` and the hand-over.

It is worked out, not listed: a test file can see a change when it, or anything it imports
(followed all the way down), is one of the changed files. Each changed file runs the tests
nearest to it and the test of its own name, and every test file you edited runs. GitHub
runs the far ones, and the sweeps (`sweeps`: a test that goes over the screens or several
phones, minutes a file).
"""

import re
from pathlib import Path
from typing import NamedTuple

DART_DIRECTIVE = re.compile(r"""^\s*(?:import|export|part)\s+['"]([^'"]+)['"]""", re.M)
GENERATED_PART = re.compile(r"""^\s*part\s+['"][^'"]+\.(?:g|freezed)\.dart['"]""", re.M)
# What makes a test a sweep (`sweeps`): its own name (`PART` too), the shared sweep or the catalogue of
# every screen among its imports, or this many different phones in its text. A phone is
# told from a card or a canvas by its shape.
SWEEP_IMPORT = re.compile(
    r"""^import\s+'[^']*(?:screen_sweep|sweep_run|screen_catalogue)\.dart'""", re.M
)
SIZE = re.compile(r"\bSize\(\s*([\d.]+),\s*([\d.]+),?\s*\)")
SWEPT_PHONES = 3
# One part of a test cut into files because it is long (its cases are in `X_run.dart`).
PART = re.compile(r"_\d+of\d+_test\.dart$")
# How many names a line of `left_out` holds.
SHOWN_LEFT = 6
# The harness's own tests and runner: a change to them is proved by running them.
HARNESS_PATHS = ("frontend/test_e2e/", "frontend/tool/run_harness.sh")


def dart_imports(path: Path, lib: Path, package: str) -> set[Path]:
    """Files this Dart file imports, exports or holds as parts."""
    try:
        text = path.read_text()
    except UnicodeDecodeError, OSError:
        return set()
    found = set()
    for target in DART_DIRECTIVE.findall(text):
        if target.startswith(f"package:{package}/"):
            candidate = lib / target.split("/", 1)[1]
        elif ":" in target:
            continue  # the SDK or another package
        else:
            candidate = (path.parent / target).resolve()
        if candidate.is_file():
            found.add(candidate)
    return found


def distances(start: Path, imports, targets: set[Path], cache: dict) -> dict[Path, int]:
    """How many imports lie between `start` and each of `targets` it can see (0: it is
    that one)."""
    frontier, seen, steps, found = {start}, {start}, 0, {}
    while frontier and len(found) < len(targets):
        found |= dict.fromkeys(frontier & targets, steps)
        following = set()
        for here in frontier:
            if here not in cache:
                cache[here] = imports(here)
            following |= cache[here] - seen
        seen |= following
        frontier, steps = following, steps + 1
    return found


def is_phone(width: float, height: float) -> bool:
    return 320 <= width <= 430 and 1.6 <= height / width <= 2.3


def sweeps(test: Path) -> bool:
    """A test that goes over the screens or several phones, or a part of one: 46 of the app's
    291 test files, and most of their time (24 Dec 2026). GitHub runs them all."""
    try:
        text = test.read_text()
    except UnicodeDecodeError, OSError:
        return False
    sizes = {(float(w), float(h)) for w, h in SIZE.findall(text)}
    return (
        test.name.endswith("_sweep_test.dart")
        or bool(PART.search(test.name))
        or bool(SWEEP_IMPORT.search(text))
        or sum(is_phone(*size) for size in sizes) >= SWEPT_PHONES
    )


class Choice(NamedTuple):
    """The app's tests for a change: test files from frontend/, changed files from the root."""

    tests: list[str]  # run here
    nearest: dict[str, list[str]]  # each changed file a test sees: the tests it runs
    left: list[str]  # the sweeps that see the change and are not run, nearest first
    unseen: list[str]  # the changed files no test here is run for


def choose(root: Path, changed: list[str]) -> Choice:
    top = root / "frontend"
    mine = [c for c in changed if c.startswith("frontend/")]
    package = "midnight_village"
    match = re.search(r"^name:\s*(\S+)", (top / "pubspec.yaml").read_text(), re.M)
    if match:
        package = match.group(1)
    # The reach is measured from changed code: an edited test runs, but does not stand
    # in for the tests of the code.
    targets = {
        (root / c).resolve()
        for c in mine
        if c.endswith(".dart") and not c.endswith("_test.dart")
    }
    edited = {(root / c).resolve() for c in mine if c.endswith("_test.dart")}
    samples = any(c.startswith("contract_samples/") for c in changed)
    cache: dict = {}
    reads_samples: dict[Path, bool] = {}

    def imports(path: Path) -> set[Path]:
        return dart_imports(path, top / "lib", package)

    def sees_samples(test: Path) -> bool:
        """A test (or a helper it imports) that reads the recorded samples."""
        stack, seen = [test], set()
        while stack:
            here = stack.pop()
            if here in seen or (top / "lib") in here.parents:
                continue
            seen.add(here)
            if here not in reads_samples:
                try:
                    reads_samples[here] = "contract_samples" in here.read_text()
                except UnicodeDecodeError, OSError:
                    reads_samples[here] = False
            if reads_samples[here]:
                return True
            if here not in cache:
                cache[here] = imports(here)
            stack.extend(cache[here])
        return False

    def resolved_imports(path: Path) -> set[Path]:
        return {p.resolve() for p in imports(path)}

    stems = {
        Path(c).stem
        for c in changed
        if c.startswith("contract_samples/") and c.endswith(".json")
    }
    names_a_stem = (
        re.compile(rf"""['"/]({"|".join(map(re.escape, stems))})(\.json)?['"]""")
        if stems
        else None
    )
    contract = (top / "test" / "helpers" / "contract").resolve()

    def builds_a_payload(test: Path) -> bool:
        """A test that builds its game from a changed sample, however far its
        imports sit from the change: it imports a contract helper itself, or it
        reads samples and names a changed one."""
        if any(contract in p.parents for p in resolved_imports(test)):
            return True
        if names_a_stem is None or not sees_samples(test):
            return False
        try:
            return bool(names_a_stem.search(test.read_text()))
        except UnicodeDecodeError, OSError:
            return False

    every = {test.resolve() for test in (top / "test").rglob("*_test.dart")}
    swept = {test for test in every if sweeps(test)}
    picked = every & edited
    left: dict[Path, int] = {}
    seen_by: dict[Path, dict[Path, int]] = {}
    for test in every:
        found = distances(test, resolved_imports, targets, cache)
        for target, steps in found.items():
            seen_by.setdefault(target, {})[test] = steps
        fed = samples and (builds_a_payload(test) or (not found and sees_samples(test)))
        if test in swept and (found or fed):
            left[test] = 0 if fed else min(found.values())
        elif fed:
            picked.add(test)
    # Each changed file's nearest tests: a central file is seen by half the suite through
    # the app's router, and those far tests say little about this change. A sweep stands
    # in only where nothing else sees the file, or as the test of the file's own name.
    nearest: dict[Path, set[Path]] = {}
    for target, tests in seen_by.items():
        quick = {t: steps for t, steps in tests.items() if t not in swept} or tests
        ring = min(quick.values())
        own = {t for t in tests if t.name == f"{target.stem}_test.dart"}
        nearest[target] = {t for t, steps in quick.items() if steps == ring} | own
        picked |= nearest[target]

    def named(tests) -> list[str]:
        return [str(t.relative_to(top.resolve())) for t in tests]

    return Choice(
        tests=sorted(named(picked)),
        nearest={
            str(target.relative_to(root.resolve())): sorted(named(tests))
            for target, tests in nearest.items()
        },
        left=named(sorted(left.keys() - picked, key=lambda t: (left[t], t))),
        unseen=[
            c
            for c in sorted(mine)
            if (root / c).resolve() not in picked | nearest.keys()
            and not c.endswith(".md")
            and not c.startswith((*HARNESS_PATHS, "frontend/justfile"))
            # deleted code: analyze names whatever still imports it
            and ((root / c).is_file() or not c.endswith(".dart"))
        ],
    )


def left_out(root: Path, changed: list[str]) -> list[str]:
    """What the plan does not run for this change, a short line each: the changed files
    no app test here sees, and the sweeps left to GitHub."""
    if not any(c.startswith(("frontend/", "contract_samples/")) for c in changed):
        return []
    choice = choose(root, changed)

    def few(names: list[str]) -> str:
        more = len(names) - SHOWN_LEFT
        return ", ".join(names[:SHOWN_LEFT]) + (f" and {more} more" if more > 0 else "")

    lines = []
    if choice.unseen:
        files = [c.removeprefix("frontend/") for c in choice.unseen]
        lines.append(f"no app test here sees ({len(files)}): {few(files)}")
    if choice.left:
        tests = [Path(t).stem for t in choice.left]
        lines.append(f"sweeps left to GitHub ({len(tests)}): {few(tests)}")
    return lines
