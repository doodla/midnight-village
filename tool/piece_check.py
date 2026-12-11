#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Check only what this change touches: seconds to a couple of minutes.

While building a piece you do not need the whole suite on every round: GitHub
runs it all on the pull request. This runs the fast checks, and only the test
files that can see a file you changed.

For the app, which tests is worked out, not listed: a test file can see a change
when it, or anything it imports (followed all the way down), is one of the changed
files. The ones nearest the changed code, and one import further, are run, with
every test file you edited (`--far`, and `just handover`: all that can see it).
So there is no table of "this test covers that file" to keep.

Steps run cheapest first (`GUESSES`) and it stops at the first failure; a step that passed
is kept while nothing it can see changes (tool/piece_kept.py). For a helper
(tool/jobs.py's `foreground_reason` says when) the fast steps run now, and the rest as one
job that returns at once: `just heavy --ask` answers in pieces.

- Backend: `just check`, then every backend test in parallel (a few minutes;
  choosing among them does not pay, see `plan`); the migration tests when a
  migration changed; the viewers' privacy games (`just test-privacy-wide`, which a plain
  run leaves out) when the change can reach what a seat is told (`reaches_privacy`).
- Frontend: analyze and format, then `flutter test` on the affected test files;
  the generated-code check when a file with generated parts changed.
- Guardrails: when .claude/, tool/, a justfile or a workflow changed.
- The tap/hold check on the real game (`just tap-hold`): when a hold primitive, a
  part's file or the check changed (`tool/tap_hold/parts.py`, `reached_by`).
- A frontend change this cannot map (pubspec, an asset, test settings) runs all
  the frontend tests, and says why.

- Screens: only the catalogue states that draw what changed, strict at 360 and
  390 (tool/piece_screens.py works out which from each state's widget tree).

usage: tool/piece_check.py [--list] [--far] [--no-screens] [--both-widths] [--again]
                           [--base <ref>]
  --list   print what would run, run nothing
  --again  run every step, also those kept: a step that passed is skipped while nothing
           it can see has changed since (tool/piece_kept.py)
  --far    every frontend test that can see the change, however far away
  --no-screens    render no screens (a change to logic only)
  --both-widths   render at 360 and 390 however many states it is (by default more
                  than 60 states are rendered at 390 only)
  --base   what the change is measured against (default: where this branch
           left the branch it is built on, tool/change_base.py)
"""

import os
import re
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import foreground  # noqa: E402
import heavy  # noqa: E402
import job_run  # noqa: E402
import jobs  # noqa: E402
import piece_kept  # noqa: E402
import pub_flag  # noqa: E402
from change_base import base_ref, change_base, fetch  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parent / "tap_hold"))
import parts as tap_hold_parts  # noqa: E402
from breaks_kit import PROMISES  # noqa: E402

DART_DIRECTIVE = re.compile(r"""^\s*(?:import|export|part)\s+['"]([^'"]+)['"]""", re.M)
GENERATED_PART = re.compile(r"""^\s*part\s+['"][^'"]+\.(?:g|freezed)\.dart['"]""", re.M)
# A change to one of these can alter any test of its side: run them all.
FRONTEND_ALL = (
    "frontend/pubspec.yaml",
    "frontend/pubspec.lock",
    "frontend/assets/",
    "frontend/dart_test.yaml",
    "frontend/analysis_options.yaml",
)
# The tiers a plain backend run leaves out (backend/tests/tiers.py) run when a change can
# weaken hidden information (the promise's paths, by which a change reaches the leak
# breaks) or is what every backend test runs through.
PRIVACY_REACH = (
    *PROMISES["hidden-information"][1],
    "backend/pyproject.toml",
    "backend/uv.lock",
)


def reaches_privacy(path: str) -> bool:
    shared = (
        path.startswith("backend/tests/") and "/" not in path[len("backend/tests/") :]
    )
    return shared or path.startswith(PRIVACY_REACH)


# How many changed files are listed, and how many is "did this just merge main?".
SHOWN_CHANGES = 12
MANY_CHANGES = 60
# A change under one of these can change what a screen looks like.
SCREEN_INPUTS = (
    "frontend/lib/",
    "frontend/assets/",
    "frontend/test_screens/",
    "frontend/test/helpers/",
)
GUARDRAIL_PATHS = (
    ".claude/",
    "tool/",
    "justfile",
    "backend/justfile",
    "frontend/justfile",
    ".github/",
)


def git(*args: str) -> str:
    return subprocess.run(
        ["git", "-C", str(ROOT), *args], capture_output=True, text=True, check=True
    ).stdout


def changed_files(base: str | None) -> list[str]:
    """Paths that differ from the base (committed, staged or not, and new files)."""
    if base is None:
        fetch(ROOT, base_ref(ROOT), fresh=True)
        base = change_base(ROOT) or "HEAD"
    names = set(git("diff", "--name-only", "--no-renames", base).splitlines())
    names |= set(git("ls-files", "--others", "--exclude-standard").splitlines())
    return sorted(n for n in names if n)


# ---- which files a file imports ------------------------------------------------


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


def distance(start: Path, imports, targets: set[Path], cache: dict) -> int | None:
    """How many imports lie between `start` and the nearest of `targets` (0: it is
    one of them), or None when it cannot see any."""
    frontier, seen, steps = {start}, {start}, 0
    while frontier:
        if frontier & targets:
            return steps
        following = set()
        for here in frontier:
            if here not in cache:
                cache[here] = imports(here)
            following |= cache[here] - seen
        seen |= following
        frontier, steps = following, steps + 1
    return None


# ---- the plan -------------------------------------------------------------------


def frontend_tests(
    changed: list[str], everything: bool = False
) -> tuple[list[str], str]:
    top = ROOT / "frontend"
    mine = [c for c in changed if c.startswith("frontend/")]
    for name in mine:
        if name.startswith(FRONTEND_ALL):
            return [], f"{name} can change any test"
    package = "midnight_village"
    match = re.search(r"^name:\s*(\S+)", (top / "pubspec.yaml").read_text(), re.M)
    if match:
        package = match.group(1)
    # The reach is measured from changed code: an edited test runs, but does not
    # pull the cutoff in to its own distance (0) and drop the tests 2 imports away.
    targets = {
        (ROOT / c).resolve()
        for c in mine
        if c.endswith(".dart") and not c.endswith("_test.dart")
    }
    edited = {(ROOT / c).resolve() for c in mine if c.endswith("_test.dart")}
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

    how_far: dict[str, int] = {}
    own: set[str] = set()
    for test in sorted((top / "test").rglob("*_test.dart")):
        test = test.resolve()
        name = str(test.relative_to(top.resolve()))
        if test in edited or (samples and builds_a_payload(test)):
            own.add(name)
        steps = distance(test, resolved_imports, targets, cache) if targets else None
        if steps is None and samples and sees_samples(test):
            steps = 0
        if steps is not None:
            how_far[name] = steps
    if not how_far or everything:
        return sorted(own | set(how_far)), ""
    # The tests nearest the change and one step further: a central file is seen by
    # half the suite through the app's router, and those far tests say little
    # about this change. The hand-over runs them all (`everything`), GitHub too.
    nearest = min(how_far.values())
    near = {n for n, steps in how_far.items() if steps <= nearest + 1}
    return sorted(own | near), ""


# The harness's own tests and runner: a change to them is proved by running them.
HARNESS_PATHS = ("frontend/test_e2e/", "frontend/tool/run_harness.sh")


def plan(
    changed: list[str],
    everything: bool = False,
    screens: bool = True,
    both_widths: bool = False,
) -> list[tuple[str, str, list[str]]]:
    """[(what it is, folder to run in, command)] for this change."""
    steps: list[tuple[str, str, list[str]]] = []
    backend = [c for c in changed if c.startswith("backend/")]
    frontend = [c for c in changed if c.startswith("frontend/")]
    samples = any(c.startswith("contract_samples/") for c in changed)

    steps.append(
        ("checks (lint, format, types, links, file sizes)", ".", ["just", "check"])
    )
    if backend or samples:
        # Not selected: the backend's modules all lead to each other, and a test
        # that goes through a URL imports no view. The whole suite in parallel is
        # quick enough, and cannot miss.
        steps.append(
            ("all backend tests, in parallel", "backend", ["just", "test-fast"])
        )
        if any(reaches_privacy(c) for c in changed):
            steps.append(
                ("the privacy cases", "backend", ["just", "test-privacy-wide"])
            )
        if any("/migrations/" in c for c in backend):
            steps.append(
                ("the migration tests", "backend", ["just", "test-migrations"])
            )
    if frontend or samples:
        if frontend:
            steps.append(("analyze", "frontend", ["just", "analyze"]))
            steps.append(("format", "frontend", ["just", "flutter-format-check"]))
        tests, why_all = frontend_tests(changed, everything)
        if why_all:
            steps.append(
                (
                    f"all frontend tests ({why_all})",
                    "frontend",
                    ["just", "flutter-test"],
                )
            )
        elif tests:
            steps.append(
                (
                    f"{len(tests)} frontend test files {'that can see' if everything else 'nearest'} the change",
                    "frontend",
                    [
                        "flutter",
                        "test",
                        "--dart-define=ENV=dev",
                        "--exclude-tags",
                        "e2e",
                        # only failures: a passing run is one line, not a
                        # progress line per test
                        "--reporter",
                        "failures-only",
                        # packages already fetched: no second `pub get` and its
                        # "packages have newer versions" lines
                        *pub_flag.no_pub_flags(),
                        *tests,
                    ],
                )
            )
        drawn = [
            c
            for c in frontend
            if c.startswith(SCREEN_INPUTS) or c in ("frontend/pubspec.yaml",)
        ]
        if drawn and screens:
            # which states is worked out when the step runs (tool/piece_screens.py)
            steps.append(
                (
                    "the screen states this change can reach, strict"
                    + (
                        " at 360 and 390"
                        if both_widths
                        else " (one width when it is many)"
                    ),
                    ".",
                    [
                        sys.executable,
                        "tool/piece_screens.py",
                        *(["--both-widths"] if both_widths else []),
                        *drawn,
                    ],
                )
            )
        generated = [
            c
            for c in frontend
            if c.endswith(".dart")
            and (ROOT / c).is_file()
            and GENERATED_PART.search((ROOT / c).read_text(errors="ignore"))
        ]
        if generated:
            steps.append(
                ("generated code is up to date", "frontend", ["just", "gen-check"])
            )
    if any(c.startswith(GUARDRAIL_PATHS) or c == "justfile" for c in changed):
        steps.append(("guardrail tests", ".", ["just", "test-guardrails"]))
    # What the server sends changed (a recorded sample), or the harness itself: the
    # real app against the real server is the only test that reads both sides at
    # once, and its own exact comparisons are not reached by any import.
    if samples or any(c.startswith(HARNESS_PATHS) for c in changed):
        steps.append(("the end-to-end harness", ".", ["just", "test-harness"]))
    if tap_hold_parts.reached_by(changed):
        steps.append(("the tap/hold check on the real game", ".", ["just", "tap-hold"]))
    return steps


# ---- the run ---------------------------------------------------------------------

# What a step takes on a builder's machine, in seconds, by the words its name
# starts with or holds (the medians of 37 hand-overs and 39 piece-checks, 22-29 Nov
# 2026): a guess to plan by, said before anything runs, and the order steps run in.
GUESSES = (
    ("the end-to-end harness", 220),
    ("the tap/hold check", 650),
    ("checks", 15),
    ("all backend tests", 210),
    ("the migration tests", 15),
    ("the privacy cases", 160),
    ("analyze", 10),
    ("format", 5),
    ("all frontend tests", 500),
    ("the screen states", 210),
    ("generated code", 20),
    ("guardrail tests", 50),
)
# A selected frontend run: the build, then each file.
FRONTEND_START, FRONTEND_FILE = 25, 6
# A step that prints nothing says it is alive this often.
HEARTBEAT = 30


def guess(what: str, command: list[str]) -> int:
    if "frontend test files" in what:
        files = sum(1 for part in command if part.endswith("_test.dart"))
        return FRONTEND_START + FRONTEND_FILE * files
    return next((seconds for words, seconds in GUESSES if what.startswith(words)), 60)


def is_fast(command: list[str]) -> bool:
    """A step that only reads and lints, outside the heavy queue: seconds, never a wait for
    a slot. `just handover` runs these while the builder waits, the rest in the background."""
    light = command[:1] == ["just"] and len(command) > 1 and command[1] in heavy.LIGHT
    return light and not command[1].startswith("test")


def ordered(
    steps: list[tuple[str, str, list[str]]],
) -> list[tuple[str, str, list[str]]]:
    """Cheapest first: a run that stops at its first failure stops as early as it can."""
    return sorted(steps, key=lambda step: guess(step[0], step[2]))


def minutes(seconds: float) -> str:
    return f"{seconds:.0f} s" if seconds < 90 else f"{seconds / 60:.0f} min"


def run_aloud(command: list[str], folder: Path, what: str, started: float) -> int:
    """Runs a step; while it runs, a line every HEARTBEAT seconds says it is alive
    (a passing test run prints nothing for minutes, and silence looks like a hang). A heavy
    step waits its turn in the queue (tool/heavy.py), saying where it stands."""
    process = subprocess.Popen(heavy.wrap(command, what), cwd=folder)
    while True:
        try:
            return process.wait(timeout=HEARTBEAT)
        except subprocess.TimeoutExpired:
            print(
                f"   ... still running after {time.monotonic() - started:.0f} s: {what}",
                flush=True,
            )


def run_until_failure(steps, kept) -> list[tuple[bool, str, float]]:
    """Runs the steps in order and stops at the first that fails: (ok, what, seconds).
    A step that passed on what it can see is kept (tool/piece_kept.py)."""
    results = []
    for number, (what, folder, command) in enumerate(steps, 1):
        if (token := kept.now(number, what, folder, command)) is None:
            continue
        print(f"\n== {number}/{len(steps)} {what}", flush=True)
        started = time.monotonic()
        ok = run_aloud(command, ROOT / folder, what, started) == 0
        kept.after(token, ok)
        took = time.monotonic() - started
        results.append((ok, what, took))
        print(f"== {'ok' if ok else 'FAILED'} in {took:.0f} s: {what}", flush=True)
        if not ok:
            break
    return results


def in_pieces(steps, kept) -> int:
    """For a helper: the fast steps now (they only read and lint: seconds), cheapest first,
    stopping at the first failure and never past tool/foreground.py's bound; the rest as
    one job (tool/jobs.py), and back at once with its name."""
    began = time.monotonic()
    fast = [s for s in steps if is_fast(s[2])]
    slow = [s for s in steps if not is_fast(s[2])]
    logs = jobs.jobs_dir() / "piece-check-now" / ROOT.name
    for number, (what, folder, command) in enumerate(fast, 1):
        if (token := kept.now(number, what, folder, command)) is None:
            continue
        print(f"\n== {number}/{len(fast)} now: {what}", flush=True)
        step = {"what": what, "command": command}
        log = job_run.log_of(logs, number, step)
        started = time.monotonic()
        until = foreground.deadline(began)
        ok = job_run.run_step(step, log, until, aloud=True, cwd=ROOT / folder)
        if ok is None:
            slow = fast[number - 1 :] + slow
            print(f"== the bound came first: {what} and the rest go to the job")
            break
        kept.after(token, bool(ok))
        took = time.monotonic() - started
        print(f"== {'ok' if ok else 'FAILED'} in {took:.0f} s: {what}", flush=True)
        if not ok:
            text = log.read_text(errors="replace")
            print(f"   {job_run.first_failure(text)}\n   (all of it: {log})")
            print(f"not run   {len(steps) - number} steps: fix this first")
            return 1
    rows = [
        (what, ROOT / folder, command, {"kept_as": token})
        for number, (what, folder, command) in enumerate(slow, len(fast) + 1)
        if (token := kept.now(number, what, folder, command)) is not None
    ]
    print(for_the_description(), end="")
    if not rows:
        print(
            "\nThis is the fast check: GitHub runs the whole suite on the pull request."
        )
        return 0
    path, how = jobs.create("piece-check", rows, ROOT, queue=True)
    print(f"\npiece-check: the {len(rows)} slow steps run as one job, cheapest first.")
    print(jobs.started_text(path, how))
    return 0


def for_the_description() -> str:
    """The lines the pull request's description must carry for this change (a
    guard file edited, words added): said here, where every builder looks before
    pushing, because only GitHub can read the description and it fails without
    them. Empty when nothing is needed."""
    said = subprocess.run(
        ["just", "guard-edits"], cwd=ROOT, capture_output=True, text=True
    ).stdout
    if "needs" not in said:
        return ""
    return (
        "\nFOR THE PULL REQUEST (GitHub fails the change without these lines in its"
        " description):\n" + said
    )


def main(argv: list[str]) -> int:
    base = argv[argv.index("--base") + 1] if "--base" in argv else None
    changed = changed_files(base)
    if not changed:
        print(f"piece-check: nothing changed against {base or base_ref(ROOT)}.")
        return 0
    steps = ordered(
        plan(
            changed,
            everything="--far" in argv,
            screens="--no-screens" not in argv,
            both_widths="--both-widths" in argv,
        )
    )
    # The plan first, always: what was seen and what will run, before any of it.
    print(
        f"piece-check: {len(changed)} changed files against {base or base_ref(ROOT)}:"
    )
    for name in changed[:SHOWN_CHANGES]:
        print(f"    {name}")
    if len(changed) > SHOWN_CHANGES:
        print(f"    ... and {len(changed) - SHOWN_CHANGES} more")
    if len(changed) > MANY_CHANGES:
        onto = base_ref(ROOT)
        print(
            f"  ({len(changed)} is a lot for one piece: if this branch just merged {onto},"
            f" run `git fetch origin {onto.split('/', 1)[1]}` and try again; this compares"
            f" with where the branch left {onto}.)"
        )
    guesses = [guess(what, command) for what, _, command in steps]
    print(f"piece-check: {len(steps)} steps, about {minutes(sum(guesses))} in all:")
    for number, ((what, _, _), seconds) in enumerate(
        zip(steps, guesses, strict=False), 1
    ):
        print(f"  {number}. {what}  (about {minutes(seconds)})")
    if any("screen states" in what for what, _, _ in steps):
        print("  (--no-screens leaves the screens to GitHub.)")
    if "--list" in argv:
        for what, folder, command in steps:
            shown = " ".join(command)
            print(
                f"  {what}\n    ({folder}) {shown[:300]}{' ...' if len(shown) > 300 else ''}"
            )
        return 0
    kept = piece_kept.Kept(ROOT, again="--again" in argv)
    if not jobs.foreground_reason(os.environ, argv):
        return in_pieces(steps, kept)
    results = run_until_failure(steps, kept)
    print()
    for ok, what, took in results:
        print(f"{'ok  ' if ok else 'FAIL'} {took:5.0f} s  {what}")
    for what, _, _ in steps[len(results) :]:
        print(f"not run   {what} (an earlier step failed: fix it first)")
    print(for_the_description(), end="")
    if all(ok for ok, _, _ in results):
        print(
            "\nThis is the fast check: GitHub runs the whole suite on the pull request."
        )
        return 0
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
