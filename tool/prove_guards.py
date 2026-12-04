#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""A guard counts only if a recorded deliberate break proves it bites.

    just prove-guards                    every break this machine can run
    just prove-guards <name>...          only those
    just prove-guards --list             the breaks, their promises and their killers
    just prove-guards --reached          only the breaks whose promise this change touches
                                         (what `just handover` runs)
    just prove-guards --runner backend,guardrails,cmd   only breaks of those kinds
                                         (GitHub: "Backend Checks"; flutter: "Analyze and Format")
    just prove-guards --redundant [guard file]...   run EVERY killer of each break, not the
                                         first, and list per guard file whether every break it
                                         kills another guard kills too. It lists; it never
                                         deletes. Naming guard files runs only the breaks they
                                         kill (their verdict is whole); naming none runs all (80 breaks: 470 s on 2 jobs, 29 Nov 2026).
                                         A model's verdict is never a killer.

Each break (tool/breaks_server.py, breaks_tools.py, breaks_app.py) is a small realistic
mistake, the CLAUDE.md promise it breaks, and the focused tests that must FAIL on it. Each
is put into a throwaway copy of the tree (never this checkout; with its backend/.env, or the
local login when it has none), its tests are run there, and the copy is put back. A broken
run prints its first error lines, then its last. `just prove-guards` fails when:

- a break survives (its tests pass with the mistake in);
- a break no longer applies (the code it lands in moved: update it);
- a break's run is broken: it ended without a named killer test failing an assertion
  (tool/breaks_verdict.py: a crash, an import error or a command that cannot start
  proves nothing);
- a break marked `survives` is now killed (take the mark off);
- a break marked `proves_nothing` (a bogus one: it only stops the script) is not judged
  broken, so a kill that is not the promise's own assertion would be counted;
- a file marked `Guard file` kills no break, or every break naming it ran and none saw a
  test in it fail;
- the list grew where it may only shrink and the pull request's description does not say
  why (tool/breaks_rules.py; elsewhere that is only said), or a break cannot run on
  GitHub (no Flutter where Flutter breaks are asked for).

usage: tool/prove_guards.py [--list] [--reached] [--redundant] [--runner kinds] [--jobs n] [name...]
"""

from __future__ import annotations

import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from queue import Queue
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import breaks_verdict as verdicts  # noqa: E402
from breaks_app import APP  # noqa: E402
from breaks_kit import PROMISES, Break, NoLongerApplies, apply_edit  # noqa: E402
from breaks_rules import (  # noqa: E402
    description_rule,
    git,
    guard_files,
    list_problems,
    lists_at,
    reads,
    was_guard_on,
)
from breaks_server import SERVER  # noqa: E402
from breaks_tools import NOT_YET_PROVED, TOOLS  # noqa: E402
from change_base import change_base  # noqa: E402

BREAKS: tuple[Break, ...] = SERVER + TOOLS + APP
RUNNERS: tuple[str, ...] = ("backend", "guardrails", "cmd", "flutter")
# what a copy needs beyond the tracked files to run the tests
EXTRAS = (
    "backend/.env",
    "frontend/.dart_tool/package_config.json",
    "frontend/.dart_tool/package_graph.json",
    "frontend/.dart_tool/version",
)
# never handed to a break: its run is what its env says (PR_BODY: a pull request's,
# even on a push to main), never the kind of run proving it, nor this venv
OUTER = ("PR_BODY", "GITHUB_EVENT_NAME", "VIRTUAL_ENV")
PYTEST = [
    "-x",
    "-q",
    "--no-cov",
    "-p",
    "no:cacheprovider",
    "-o",
    "addopts=",
    "--nomigrations",
    "--strict-markers",
    # in the file's order with one seed for every run: a run stops at its first failure,
    # so a shuffle would make the verdict the dice's, not the tree's (#347)
    "-p",
    "randomly",
    "--randomly-dont-reorganize",
    "--randomly-seed=1",
]
FLUTTER = ["--dart-define=ENV=dev", "--reporter", "failures-only"]
JUNIT = "prove-guards-junit.xml"
TAIL = 12
STEP = (
    "the deliberate breaks this change reaches",
    ".",
    ["tool/prove_guards.py", "--reached"],
)


def changed_files(base: str) -> list[str]:
    tracked = git(ROOT, "diff", "--name-only", "--no-renames", base).split()
    loose = git(ROOT, "ls-files", "--others", "--exclude-standard").split()
    return sorted(set(tracked + loose))


def reached(breaks, changed: list[str]):
    """The breaks whose promise, files or killers the change touches."""
    out = []
    for m in breaks:
        paths = PROMISES[m.promise][1]
        if any(c in m.files() or c.startswith(paths) for c in changed):
            out.append(m)
    return out


def handover_steps(changed: list[str]) -> list[tuple[str, str, list[str]]]:
    """`just handover`'s step: the breaks of the promises the change touches."""
    return [STEP] if reached(BREAKS, changed) else []


def can_run(runner: str) -> bool:
    return runner != "flutter" or shutil.which("flutter") is not None


# ---- the copy and the run ----------------------------------------------------------


def make_copy(dest: Path, root: Path = ROOT) -> None:
    names = git(root, "ls-files", "-z", "--cached", "--others", "--exclude-standard")
    for name in [*filter(None, names.split("\0")), *EXTRAS]:
        source = root / name
        if source.is_file() and not source.is_symlink():
            target = dest / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, target)
    quiet: dict[str, Any] = {"capture_output": True, "check": True, "cwd": dest}
    subprocess.run(["bash", "tool/ensure_env.sh"], **quiet)
    subprocess.run(["git", "init", "-q"], **quiet)
    subprocess.run(["git", "add", "-A"], **quiet)
    subprocess.run(
        [
            "git",
            "-c",
            "user.name=prove-guards",
            "-c",
            "user.email=prove-guards@localhost",
            "commit",
            "-q",
            "--no-verify",
            "-m",
            "the tree as it stands",
        ],
        **quiet,
    )


def python() -> str:
    return str(ROOT / "backend" / ".venv" / "bin" / "python")


def commands(
    m: Break, copy: Path, every: bool = False
) -> list[tuple[Path, list[str], str]]:
    """(folder, argv, the killer file it runs) for each command of the break; `every`: a
    backend break's files each get a command of their own, so one kill hides no other."""
    runner = m.runner()
    if runner == "cmd":
        return [(copy, list(m.command), m.command[0])]
    if runner == "backend":
        groups: dict[str, list[str]] = {}
        for test in m.tests:
            groups.setdefault(test.split("::")[0] if every else "", []).append(test)
        out = []
        for killer, tests in groups.items():
            ids = [t.removeprefix("backend/") for t in tests]
            argv = [python(), "-m", "pytest", *PYTEST, f"--junitxml={JUNIT}", *ids]
            out.append((copy / "backend", argv, killer))
        return out
    out = []
    for test in m.tests:
        path, _, only = test.partition("::")
        if runner == "flutter":
            name = ["--plain-name", only] if only else []
            argv = ["flutter", "test", *FLUTTER, *name, path.removeprefix("frontend/")]
            out.append((copy / "frontend", argv, path))
            continue
        folder = str(Path(path).parent)
        argv = [
            sys.executable,
            "-m",
            "unittest",
            "discover",
            "-s",
            folder,
            "-t",
            folder,
            "-p",
            Path(path).name,
            *(["-k", only] if only else []),
        ]
        out.append((copy, argv, path))
    return out


def judge(m: Break, code: int, output: str, killer: str, folder: Path):
    runner = m.runner()
    if runner == "backend":
        report = folder / JUNIT
        junit = report.read_text() if report.is_file() else None
        report.unlink(missing_ok=True)
        killers = [killer] if killer else [k for k in m.killers() if k.endswith(".py")]
        return verdicts.backend(code, junit, killers, m.expect)
    if runner == "guardrails":
        return verdicts.guardrails(code, output, killer)
    if runner == "flutter":
        return verdicts.flutter(code, output, killer, m.expect)
    return verdicts.command(code, output, m.expect, killer)


def resample(copy: Path, env: dict) -> str | None:
    """Re-record the samples in the copy; why it failed, or None."""
    argv = [
        python(),
        "-m",
        "pytest",
        *PYTEST,
        "tests/contract/test_contract_samples.py",
    ]
    done = subprocess.run(
        argv,
        cwd=copy / "backend",
        capture_output=True,
        text=True,
        env={**env, "UPDATE_CONTRACT_SAMPLES": "1"},
    )
    if done.returncode == 0:
        return None
    return "re-recording the samples failed: " + " / ".join(
        first_errors(done.stdout + done.stderr)
    )


ERROR_LINE = re.compile(r"^(E {2,}\S|\w*(Error|Exception)\b|ERROR\b|error:|fatal:)")


def first_errors(output: str, count: int = 4) -> list[str]:
    """The first lines that say what went wrong (pytest's `E   `, an exception, `error:`),
    or the first lines when none does: the last lines are a summary of the stop, not why."""
    lines = [line.strip()[:200] for line in output.splitlines() if line.strip()]
    said = [line for line in lines if ERROR_LINE.match(line)]
    return (said or lines)[:count]


def run_one(m: Break, copy: Path, every: bool = False) -> dict:
    started = time.monotonic()
    saved: dict[Path, str] = {}
    result = {
        "name": m.name,
        "status": "survived",
        "failed": set(),
        "why": "",
        "tail": "",
    }
    try:
        for edit in m.edits:
            path = copy / edit.path
            if path not in saved:
                saved[path] = path.read_text()
            path.write_text(apply_edit(path.read_text(), edit))
    except NoLongerApplies as problem:
        for path, text in saved.items():
            path.write_text(text)
        return {
            **result,
            "status": "no longer applies",
            "seconds": 0,
            "why": f"break no longer applies: update it. {problem}",
        }
    own = dict(m.env)
    if "PR_BODY" in own:
        own.setdefault("GITHUB_EVENT_NAME", "pull_request")
    env = {k: v for k, v in os.environ.items() if k not in OUTER} | own
    env["PYTHONDONTWRITEBYTECODE"] = "1"
    env.setdefault("HEAVY_SLOT", "prove-guards")
    try:
        failed = resample(copy, env) if m.resample else None
        if failed:
            result.update(status="broken", why=failed)
        seen: set[str] = set()
        for folder, argv, killer in [] if failed else commands(m, copy, every):
            try:
                done = subprocess.run(
                    argv,
                    cwd=folder,
                    env=env,
                    capture_output=True,
                    text=True,
                    errors="replace",
                )
            except OSError as error:
                result.update(status="broken", why=f"cannot start {argv[0]}: {error}")
                break
            output = done.stdout + done.stderr
            status, files, why = judge(m, done.returncode, output, killer, folder)
            result.update(tail=output)
            seen |= files
            if status != "survived":
                result.update(status=status, failed=files, why=why)
                if not every:
                    break
        if every and seen:
            result.update(status="killed", failed=seen, why="")
    finally:
        for path, text in saved.items():
            path.write_text(text)
        if m.resample:
            subprocess.run(
                ["git", "checkout", "-q", "--", "contract_samples"], cwd=copy
            )
            subprocess.run(["git", "clean", "-fdq", "--", "contract_samples"], cwd=copy)
    tail = result["tail"].strip().splitlines()[-TAIL:]
    if result["status"] == "broken" and tail:
        tail = [*first_errors(result["tail"]), "...", *tail]
    tail = "\n".join(tail)
    return {**result, "tail": tail, "seconds": round(time.monotonic() - started)}


def verdict(m: Break, result: dict) -> str | None:
    status = result["status"]
    if m.proves_nothing:
        if status == "broken":
            return None
        return (
            f"{m.name} proves nothing ({m.why}), so it must come out broken, and came"
            f" out {status}: a kill that is not the promise's own assertion was counted"
            " (tool/breaks_verdict.py)"
        )
    if m.survives:
        if status == "killed":
            return f"{m.name} is killed now: take its `survives` mark off"
        return (
            None if status == "survived" else f"{m.name}: {status}: {result.get('why')}"
        )
    if status == "killed":
        return None
    if status == "survived":
        return (
            f"{m.name} SURVIVED: {', '.join(m.killers())} did not fail on it ({m.why})"
        )
    return f"{m.name}: {status}: {result.get('why', '')}"


def proved(breaks, results, root: Path = ROOT) -> set[str]:
    """The guard files a run saw bite: a killer test that failed, and the helper guards
    that test (or a conftest above it) imports."""
    by_name = {m.name: m for m in breaks}
    seen: set[str] = set()
    for result in results:
        m = by_name[result["name"]]
        if result["status"] != "killed" or m.survives or m.proves_nothing:
            continue
        seen |= result["failed"]
        for helper in m.guards:
            if (
                helper in result["failed"]
                or any(reads(root, f, helper) for f in result["failed"])
                or (m.command and helper == m.command[0] and result["failed"])
            ):
                seen.add(helper)
    return seen


def unproved(breaks, ran: set[str], seen: set[str], guards: set[str]) -> list[str]:
    """Guard files every break of which ran, and none of which saw it bite."""
    out = []
    biting = [m for m in breaks if not (m.survives or m.proves_nothing)]
    named = {k for m in biting for k in m.killers()}
    for guard in sorted(named & guards):
        naming = [m for m in biting if guard in m.killers()]
        if all(m.name in ran for m in naming) and guard not in seen:
            out.append(f"{guard}: its breaks ran and no test in it was seen to fail")
    return out


def run_all(breaks, jobs: int, every: bool = False) -> list[dict]:
    copies: Queue = Queue()
    scratch = Path(tempfile.mkdtemp(prefix="prove-guards-"))
    try:
        for number in range(min(jobs, len(breaks))):
            folder = scratch / str(number)
            make_copy(folder)
            copies.put(folder)

        def work(m: Break) -> dict:
            folder = copies.get()
            try:
                result = run_one(m, folder, every)
            finally:
                copies.put(folder)
            problem = verdict(m, result)
            mark = "ok" if problem is None else "FAIL"
            print(
                f"  {mark:4} {m.name:46} {result['status']:18} {result['seconds']:4} s",
                flush=True,
            )
            if problem:
                print("       " + problem)
                print(
                    "\n".join(
                        f"       | {line[:160]}" for line in result["tail"].splitlines()
                    )
                )
            return {**result, "problem": problem}

        with ThreadPoolExecutor(max_workers=max(1, jobs)) as pool:
            return list(pool.map(work, breaks))
    finally:
        shutil.rmtree(scratch, ignore_errors=True)


MODEL_VERDICTS = ("play-tester",)


def redundancy(
    killed: dict[str, set[str]],
) -> dict[str, tuple[str, dict[str, set[str]]]]:
    """Per guard file: its verdict and, for each break it kills, the other guards that kill it.

    `killed` maps a break to the guard files seen failing on it. A model's verdict (the
    play-tester's report) is never a killer: it is not deterministic."""
    by_guard: dict[str, dict[str, set[str]]] = {}
    for name, killers in killed.items():
        real = {k for k in killers if not k.startswith(MODEL_VERDICTS)}
        for guard in real:
            by_guard.setdefault(guard, {})[name] = real - {guard}
    out = {}
    for guard, rows in by_guard.items():
        sole = sorted(name for name, others in rows.items() if not others)
        shown = ", ".join(sole[:3]) + (
            f" and {len(sole) - 3} more" if len(sole) > 3 else ""
        )
        verdict = f"sole killer of {shown}" if sole else "redundant by breaks"
        out[guard] = (verdict, rows)
    return out


def redundant_report(table: dict[str, tuple[str, dict[str, set[str]]]]) -> list[str]:
    """The table: redundant guards first, each with its breaks and who else kills them."""
    lines = []
    for guard, (verdict, rows) in sorted(
        table.items(), key=lambda kv: (kv[1][0] != "redundant by breaks", kv[0])
    ):
        lines.append(f"{verdict}  {guard}  ({len(rows)} break(s))")
        if verdict == "redundant by breaks":
            lines += [
                f"    {name}: also {', '.join(sorted(others))}"
                for name, others in sorted(rows.items())
            ]
    return lines


def redundant(guards: list[str], runners: list[str], jobs: int) -> int:
    """`--redundant`: every killer of the breaks (of `guards`, or all), then the table."""
    biting = [m for m in BREAKS if not (m.survives or m.proves_nothing)]
    unknown = [g for g in guards if not any(g in m.killers() for m in biting)]
    if unknown:
        print(f"prove-guards: no break names {', '.join(unknown)} as a killer")
        return 1
    chosen = [
        m
        for m in biting
        if (not guards or set(guards) & set(m.killers())) and m.runner() in runners
    ]
    for m in [m for m in chosen if not can_run(m.runner())]:
        print(
            f"prove-guards: {m.name} skipped: no {m.runner()} here, the table is partial"
        )
    chosen = [m for m in chosen if can_run(m.runner())]
    started = time.monotonic()
    print(f"prove-guards --redundant: {len(chosen)} break(s), every killer of each")
    results = run_all(chosen, jobs, every=True)
    table = redundancy({r["name"]: r["failed"] for r in results})
    bad = [r["name"] for r in results if r["status"] != "killed"]
    print("\n".join(["", *redundant_report(table)]))
    print(
        f"prove-guards --redundant: {len(table)} guard file(s), {time.monotonic() - started:.0f} s."
        " Nothing was deleted. Guards that share a break are each redundant alone, not together."
    )
    if bad:
        print(f"prove-guards: not killed, so the table is partial: {', '.join(bad)}")
    return 1 if bad else 0


def show_list(breaks) -> None:
    for m in breaks:
        mark = f"  (survives: {m.survives})" if m.survives else ""
        print(f"{m.name:46} {m.promise:22} {', '.join(m.killers())}{mark}")


def lists_now() -> dict:
    return {
        "names": [m.name for m in BREAKS],
        "survives": [m.name for m in BREAKS if m.survives],
        "debt": sorted(NOT_YET_PROVED),
    }


def problems_before_running(base: str | None) -> list[str]:
    problems = list_problems(BREAKS, guard_files(), NOT_YET_PROVED, was_guard_on(base))
    fails, says = description_rule(lists_now(), lists_at(base), os.environ)
    for line in says:
        print(f"prove-guards: {line}")
    return problems + fails


def main(argv: list[str]) -> int:
    args = list(argv)

    def option(flag: str) -> str | None:
        if flag in args:
            value = args[args.index(flag) + 1]
            del args[args.index(flag) : args.index(flag) + 2]
            return value
        return None

    runners = (option("--runner") or ",".join(RUNNERS)).split(",")
    jobs = int(
        option("--jobs")
        or os.environ.get("PROVE_GUARDS_JOBS")
        or (os.cpu_count() if os.environ.get("CI") else 2)
        or 2
    )
    flags = {a for a in args if a.startswith("--")}
    names = [a for a in args if not a.startswith("--")]
    base = change_base(ROOT)
    problems = problems_before_running(base)
    for problem in problems:
        print(f"prove-guards: {problem}")
    if "--list" in flags:
        show_list(BREAKS)
        return 1 if problems else 0
    if "--redundant" in flags:
        return redundant(names, runners, jobs)
    unknown = [n for n in names if n not in {m.name for m in BREAKS}]
    if unknown:
        print(
            f"prove-guards: no break named {', '.join(unknown)} (`just prove-guards --list`)"
        )
        return 1
    chosen = [m for m in BREAKS if not names or m.name in names]
    if "--reached" in flags:
        chosen = reached(chosen, changed_files(base)) if base else chosen
    chosen = [m for m in chosen if m.runner() in runners or (names and m.name in names)]
    for m in [m for m in chosen if not can_run(m.runner())]:
        if os.environ.get("CI"):
            problems.append(
                f"{m.name}: no {m.runner()} on this machine, so it proves nothing"
            )
        else:
            print(
                f"prove-guards: {m.name} skipped: no {m.runner()} here (GitHub runs it)"
            )
    chosen = [m for m in chosen if can_run(m.runner())]
    started = time.monotonic()
    print(
        f"prove-guards: {len(chosen)} break(s), {jobs} at a time, each in a copy of the tree"
    )
    results = run_all(chosen, jobs) if chosen else []
    failed = [r["problem"] for r in results if r["problem"]]
    ran, seen = {r["name"] for r in results}, proved(chosen, results)
    failed += unproved(chosen, ran, seen, set(guard_files()))
    kept = [m.name for m in chosen if m.survives]
    print(
        f"prove-guards: {len(chosen)} run in {time.monotonic() - started:.0f} s;"
        f" {len(failed)} failing; known survivors: {', '.join(kept) or 'none'}"
    )
    for problem in failed + problems:
        print(f"prove-guards: FAIL {problem}")
    return 1 if failed or problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
