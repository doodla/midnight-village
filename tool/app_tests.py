"""Which of the app's tests a change runs here, for `just piece-check` and the hand-over.

It is worked out, not listed: a test file can see a change when it, or anything it imports
(followed all the way down), is one of the changed files. Each changed file runs the tests
nearest to it and the test of its own name, and every test file you edited runs. A test
that reads a file of the other side by its path runs when that file changed: an app test
by `choose`, a server test by `server_tests`. A change of the server runs the tests nearest
to it (`server_near`). A test that reads the whole app
(`reads_the_app`) runs for every change of its code. GitHub runs the far ones, and the
sweeps (`sweeps`: a test that goes over the screens or several phones, minutes a file).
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


# A file named in quotes, and what a Dart string fills in (`'${d.path}/urls.py'`).
QUOTED = re.compile(r"""['"]([^'"\n]+)['"]""")
FILLED = re.compile(r"\$\{[^}]*\}|\$\w+")


def quoted(file: Path) -> list[str]:
    try:
        return QUOTED.findall(file.read_text())
    except UnicodeDecodeError, OSError:
        return []


def reads(file: Path, changed: list[str]) -> bool:
    """Whether this Dart file names one of `changed` (paths from the root) in quotes: its
    whole path, or the end of it from a folder down. What is filled in within a name counts
    as anything; a path with no whole name in it is not one."""
    for said in quoted(file):
        path = FILLED.sub("*", said).removeprefix("../").lstrip("*")
        names = [n for n in path.split("/") if n and "*" not in n]
        if "/" not in path or not names or not re.search(r"\.\w+$", path):
            continue
        end = "[^/]*".join(map(re.escape, path.lstrip("/").split("*")))
        if any(re.search(rf"(?:^|/){end}$", c) for c in changed):
            return True
    return False


def builds(pieces: set[str], path: str) -> bool:
    """Whether a Python file's pieces make up this path: `"docs/x.md"`, or
    `ROOT / "docs" / "x.md"`."""
    return path in pieces or any(
        path[:at] in pieces and builds(pieces, path[at + 1 :])
        for at, letter in enumerate(path)
        if letter == "/"
    )


def server_tests(root: Path, changed: list[str]) -> list[str]:
    """The server's tests, from backend/, that read a changed file outside backend/,
    themselves or by a helper they import."""
    others = [c for c in changed if not c.startswith("backend/")]
    files = sorted((root / "backend" / "tests").rglob("*.py")) if others else []
    pieces = {f: {q.strip("/") for q in quoted(f)} for f in files}
    found = {f for f in files if any(builds(pieces[f], c) for c in others)}
    more = {f for f in found if not f.name.startswith("test_")}
    while more:
        names = "|".join(re.escape(f.stem) for f in more)
        imports = re.compile(rf"^\s*(?:from|import)\s.*\b(?:{names})\b", re.M)
        more = {f for f in files if f not in found and imports.search(f.read_text())}
        found = found | more
        more = {f for f in more if not f.name.startswith("test_")}
    return [
        str(f.relative_to(root / "backend"))
        for f in sorted(found)
        if f.name.startswith("test_")
    ]


# The two tests that watch the whole server from outside: what it sends, and what each
# request costs (40 s together).
WATCH_THE_SERVER = (
    "tests/contract/test_contract_samples.py",
    "tests/perf/test_tap_query_budget.py",
)
SERVER_CODE = ("backend/apps/", "backend/config/")
# The sweep that no payload holds a secret, and the games of tests/privacy that take a
# minute: for any change of the game's code, as all of it can change what a seat is told.
NO_LEAK = "tests/onuw/test_payloads_no_leak.py"
PRIVACY = ("backend/apps/core/", "backend/apps/onuw/", "backend/tests/privacy/")
# A module that more test files import than this is near to none of them.
NEAR_TO = 5
# Named by its file it would run 95 long games (backend/tests/tiers.py): GitHub's own job.
LONG_TIER = "@pytest.mark.privacy_wide"


def runs_all(changed: list[str]) -> bool:
    """GitHub's jobs changed: a job emptied there would be green, so nothing of the
    server's is left to it."""
    return any(c.startswith(".github/") for c in changed)


def server_near(root: Path, changed: list[str]) -> list[str]:
    """The server's tests, from backend/, for a change of the server: each test file it
    edits, the tests of a changed module's name or that import it, the quick privacy tests
    when the game's code changed (`PRIVACY`), and the two that watch the whole. A
    helper many tests share (conftest.py) adds none: GitHub runs them all."""
    if not any(c.startswith(("backend/", "contract_samples/")) for c in changed):
        return []
    backend = root / "backend"
    texts = {f: f.read_text() for f in (backend / "tests").rglob("test_*.py")}
    found = {f for f in texts if str(f.relative_to(root)) in changed}
    for name in changed:
        path = Path(name)
        if not name.startswith(SERVER_CODE) or path.suffix != ".py":
            continue
        *package, module = path.with_suffix("").parts[1:]
        inside = re.escape(".".join(package))
        # a settings module is named in words, never imported
        named = rf"|\b{inside}\.{module}\b" if inside == r"config\.settings" else ""
        imports = re.compile(
            rf"^\s*(?:(?:from|import) {inside}\.{module}\b"
            rf"|from {inside} import (?:\([^)]*|[^(\n]*)\b{module}\b)" + named,
            re.M,
        )
        near = {f for f, text in texts.items() if imports.search(text)}
        found |= near if len(near) <= NEAR_TO else set()
        found |= {f for f in texts if f.stem.startswith(f"test_{module}")}
    if any(c.startswith(PRIVACY) and "/migrations/" not in c for c in changed):
        found |= set((backend / "tests" / "privacy").glob("test_*.py")) & set(texts)
        found |= {backend / NO_LEAK} & set(texts)
    found = {f for f in found if LONG_TIER not in texts[f]}
    watch = {backend / name for name in WATCH_THE_SERVER} & set(texts)
    return sorted(str(f.relative_to(backend)) for f in found | watch)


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


def reads_the_app(test: Path) -> bool:
    """A test that lists the app's files and holds each to a rule: it sees every change of
    the app, whatever it imports (about 25 files, a minute in all)."""
    try:
        return bool(re.search(r"lib_scan\.dart'|\blistSync\(", test.read_text()))
    except UnicodeDecodeError, OSError:
        return False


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
    others = [
        c for c in changed if not c.startswith(("frontend/", "contract_samples/"))
    ]
    cache: dict = {}
    reads_samples: dict[Path, bool] = {}
    reads_others: dict[Path, bool] = {}

    def imports(path: Path) -> set[Path]:
        return dart_imports(path, top / "lib", package)

    def any_reads(test: Path, known: dict[Path, bool], says) -> bool:
        """Whether `says` holds for a test or a helper it imports; `known` remembers."""
        stack, seen = [test], set()
        while stack:
            here = stack.pop()
            if here in seen or (top / "lib") in here.parents:
                continue
            seen.add(here)
            if here not in known:
                known[here] = says(here)
            if known[here]:
                return True
            if here not in cache:
                cache[here] = imports(here)
            stack.extend(cache[here])
        return False

    def judges_samples(test: Path) -> bool:
        """It goes through the samples' folder itself, not through one it names."""
        said = [q for q in quoted(test) if "contract_samples" in q]
        return any(not q.endswith((".json", ".dart")) for q in said)

    def names_samples(file: Path) -> bool:
        try:
            return "contract_samples" in file.read_text()
        except UnicodeDecodeError, OSError:
            return False

    def sees_samples(test: Path) -> bool:
        return any_reads(test, reads_samples, names_samples)

    def sees_others(test: Path) -> bool:
        """A test that reads a changed file outside the app and the samples."""
        return any_reads(test, reads_others, lambda file: reads(file, others))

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

    def builds_a_payload(test: Path) -> bool:
        """A test of a changed sample: it goes through all of them, or it reads samples
        and names a changed one. The helper that reads them is shared by half the suite,
        which GitHub runs."""
        if judges_samples(test):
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
    if any(re.match(r"frontend/lib/.*\.dart$", c) for c in mine):
        picked |= {test for test in every if reads_the_app(test)}
    left: dict[Path, int] = {}
    seen_by: dict[Path, dict[Path, int]] = {}
    for test in every:
        found = distances(test, resolved_imports, targets, cache)
        for target, steps in found.items():
            seen_by.setdefault(target, {})[test] = steps
        fed = samples and builds_a_payload(test)
        fed = fed or (bool(others) and sees_others(test))
        if fed and test not in swept:
            picked.add(test)
        elif fed or (samples and sees_samples(test)):
            left[test] = 0
        elif test in swept and found:
            left[test] = min(found.values())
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
    no app test here sees, and the tests left to GitHub."""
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
        lines.append(f"app tests left to GitHub ({len(tests)}): {few(tests)}")
    near = [] if runs_all(changed) else server_near(root, changed)
    if near:
        every = sum(1 for _ in (root / "backend" / "tests").rglob("test_*.py"))
        lines.append(
            f"server tests: `just piece-check` runs the nearest {len(near)} of {every}"
            " files here; GitHub runs all, and the privacy games"
        )
    return lines
