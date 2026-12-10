#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""A guard counts only if a recorded deliberate break proves it bites.

    just prove-guards                    every break this machine can run
    just prove-guards <name>...          only those
    just prove-guards --list             the breaks, their promises and their killers
    just prove-guards --reached          only the breaks this change reaches (Break.reach:
                                         GitHub; every one at night. `just handover`
                                         and `just piece-check` run none: run this
                                         when you edit a break list or a guard)
    just prove-guards --runner backend,guardrails,cmd   only breaks of those kinds
                                         (GitHub: "Backend Checks"; flutter: "Analyze and Format")
    just prove-guards --description      no break runs: only whether the list of breaks grew or lost
                                         one the description does not name ("PR description")
    just prove-guards --redundant [guard file]...   run EVERY killer of each break, not the
                                         first, and list per guard file whether every break it
                                         kills another guard kills too. It lists; it never
                                         deletes. Naming guard files runs only the breaks they
                                         kill (their verdict is whole); naming none runs all (80 breaks: 470 s on 2 jobs, 29 Nov 2026).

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
- a break cannot run on GitHub (no Flutter where Flutter breaks are asked for).

A list that grew where it may only shrink, without the description saying why, is judged by
`--description` alone (tool/breaks_rules.py), so editing a description reruns no break.
"""

from __future__ import annotations

import os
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
from breaks_kit import Break, NoLongerApplies, apply_edit  # noqa: E402
from breaks_rules import (  # noqa: E402
    description_rule,
    git,
    guard_files,
    judge_description,
    list_problems,
    lists_at,
    proved,
    unproved,
    was_guard_on,
)
from breaks_server import SERVER  # noqa: E402
from breaks_tools import NOT_YET_PROVED, TOOLS  # noqa: E402
from breaks_verdict import first_errors  # noqa: E402
from change_base import change_base, last_parent  # noqa: E402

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
    "-p",
    "randomly",
    "--randomly-dont-reorganize",
    "--randomly-seed=1",
]
FLUTTER = ["--dart-define=ENV=dev", "--reporter", "failures-only"]
JUNIT = "prove-guards-junit.xml"
VENV = ROOT / "backend/.venv/bin/python"
READY: set[Path] = set()
TAIL = 12


def changed_files(base: str, root: Path = ROOT) -> list[str] | None:
    """What the change touched; with nothing of its own (a push to main), what its last
    commit changed; None when that commit's parent cannot be fetched (unknown, never empty)."""
    tracked = git(root, "diff", "--name-only", "--no-renames", base).split()
    loose = git(root, "ls-files", "--others", "--exclude-standard").split()
    if not (tracked or loose):
        if (parent := last_parent(root)) is None:
            return None
        tracked = git(
            root, "diff", "--name-only", "--no-renames", parent, "HEAD"
        ).split()
    return sorted(set(tracked + loose))


def reached(breaks, changed: list[str]):
    """The breaks whose own files or tier's paths the change touches (Break.reach)."""
    return [
        m
        for m in breaks
        if any(c in m.files() or c.startswith(m.reach()) for c in changed)
    ]


def reached_now(breaks, base: str | None, env, root: Path = ROOT) -> list[Break]:
    """`--reached`: a nightly run, a run by hand or an unknown change runs them all."""
    if env.get("GITHUB_EVENT_NAME") in ("schedule", "workflow_dispatch"):
        base = None
    changed = None if base is None else changed_files(base, root)
    return list(breaks) if changed is None else reached(breaks, changed)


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


def ready(venv: Path) -> bool:
    try:
        done = subprocess.run([venv, "-c", "import pytest"], capture_output=True)
    except OSError:
        return False
    return done.returncode == 0


def python() -> str:
    """The backend's interpreter (a copy has none: it runs the outer's), synced while it
    cannot import pytest: missing, or half made by a sync that failed. A failed sync stops."""
    venv = Path(os.environ.get("PROVE_GUARDS_PYTHON") or VENV)
    if venv not in READY and not ready(venv):
        backend = venv.parents[2]
        argv = ["uv", "sync", "-q", "--frozen"]
        done = subprocess.run(argv, cwd=backend, capture_output=True, text=True)
        if done.returncode or not ready(venv):
            said = first_errors(done.stderr + done.stdout, 1) or [
                "it cannot import pytest"
            ]
            sys.exit(
                f"prove-guards: `uv sync --frozen` in {backend} failed ({said[0]}); the breaks"
                " cannot run. Fix: run it there and mend what it says"
            )
    READY.add(venv)
    return str(venv)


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
    defaults = {"HEAVY_SLOT": "prove-guards", "PROVE_GUARDS_PYTHON": str(VENV)}
    env = defaults | {k: v for k, v in os.environ.items() if k not in OUTER} | own
    env["PYTHONDONTWRITEBYTECODE"] = "1"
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


def run_all(breaks, jobs: int, every: bool = False) -> list[dict]:
    copies: Queue = Queue()
    scratch = Path(tempfile.mkdtemp(prefix="prove-guards-"))
    try:
        for number in range(min(jobs, len(breaks))):
            folder = scratch / str(number)
            make_copy(folder)
            copies.put(folder)
        if any(m.runner() == "backend" for m in breaks):
            python()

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
    """What stops a run before any break: the list's own faults. The description is only said
    here, never failed: editing it reruns no heavy check. `--description` judges it."""
    problems = list_problems(BREAKS, guard_files(), NOT_YET_PROVED, was_guard_on(base))
    fails, says = description_rule(lists_now(), lists_at(base), {})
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
    for flag in sorted(flags - {"--list", "--redundant", "--reached", "--description"}):
        print(
            f"prove-guards: unknown flag {flag}; the usage:\n{__doc__.split('\n\n')[1]}"
        )
        return 2
    base = change_base(ROOT)
    if "--description" in flags:
        return judge_description(lists_now(), lists_at(base), os.environ)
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
        chosen = reached_now(chosen, base, os.environ)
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
