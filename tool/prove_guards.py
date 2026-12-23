#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Whether the guards of hidden information and of the live data still bite: each recorded
break, a small realistic mistake, must make its own tests fail.

    just prove-guards                    every break this machine can run
    just prove-guards <name>...          only those
    just prove-guards --list             the breaks and the tests that must fail on each
    just prove-guards --runner backend,guardrails   only breaks of those kinds (or flutter)

GitHub runs them once a week ("Guards bite", .github/workflows/guards-weekly.yml), never on a
pull request; a red run opens an issue. A test that holds a game or app rule needs no break:
these are only what a leak or a lost table would cost.

Each break (tool/breaks_server.py, breaks_leaks.py, breaks_app.py, breaks_app_roles.py,
breaks_live.py) is put into a throwaway copy of the tree (never this checkout; with its
backend/.env, or the local login when it has none), its tests are run there, and the copy
is put back. A broken run prints its first error lines, then its last. It fails when:

- a break survives (its tests pass with the mistake in);
- a break no longer applies (the code it lands in moved: update it);
- a break's run is broken: it ended without a named test failing an assertion
  (tool/breaks_verdict.py: a crash or an import error proves nothing);
- a break cannot run on GitHub (no Flutter where Flutter breaks are asked for).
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
from breaks_live import LIVE  # noqa: E402
from breaks_server import SERVER  # noqa: E402
from breaks_verdict import first_errors  # noqa: E402

BREAKS: tuple[Break, ...] = SERVER + LIVE + APP
RUNNERS: tuple[str, ...] = ("backend", "guardrails", "flutter")
# what a copy needs beyond the tracked files to run the tests
EXTRAS = (
    "backend/.env",
    "frontend/.dart_tool/package_config.json",
    "frontend/.dart_tool/package_graph.json",
    "frontend/.dart_tool/version",
)
# never handed to a break: a test must not judge by the kind of run proving it, nor by
# this tool's own venv
OUTER = ("GITHUB_EVENT_NAME", "VIRTUAL_ENV")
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


def git(root: Path, *args: str) -> str:
    return subprocess.run(
        ["git", "-C", str(root), *args], capture_output=True, text=True, check=True
    ).stdout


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
    venv = VENV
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


def commands(m: Break, copy: Path) -> list[tuple[Path, list[str], str]]:
    """(folder, argv, the test file it runs) for each command of the break: a backend
    break's tests run in one, so its file is judged from the report."""
    runner = m.runner()
    if runner == "backend":
        ids = [t.removeprefix("backend/") for t in m.tests]
        argv = [python(), "-m", "pytest", *PYTEST, f"--junitxml={JUNIT}", *ids]
        return [(copy / "backend", argv, "")]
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
        return verdicts.backend(code, junit, list(m.killers()), m.expect)
    if runner == "guardrails":
        return verdicts.guardrails(code, output, killer)
    return verdicts.flutter(code, output, killer, m.expect)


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


def run_one(m: Break, copy: Path) -> dict:
    started = time.monotonic()
    saved: dict[Path, str] = {}
    result = {
        "name": m.name,
        "status": "survived",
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
    env = {k: v for k, v in os.environ.items() if k not in OUTER}
    env |= {"HEAVY_SLOT": "prove-guards", "PYTHONDONTWRITEBYTECODE": "1"}
    try:
        failed = resample(copy, env) if m.resample else None
        if failed:
            result.update(status="broken", why=failed)
        for folder, argv, killer in [] if failed else commands(m, copy):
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
            status, _, why = judge(m, done.returncode, output, killer, folder)
            result.update(tail=output)
            if status != "survived":
                result.update(status=status, why=why)
                break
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
    if status == "killed":
        return None
    if status == "survived":
        return (
            f"{m.name} SURVIVED: {', '.join(m.killers())} did not fail on it ({m.why})"
        )
    return f"{m.name}: {status}: {result.get('why', '')}"


def run_all(breaks, jobs: int) -> list[dict]:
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
                result = run_one(m, folder)
            finally:
                copies.put(folder)
            problem = verdict(m, result)
            mark = "ok" if problem is None else "FAIL"
            print(
                f"  {mark:4} {m.name:54} {result['status']:18} {result['seconds']:4} s",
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


def show_list(breaks) -> None:
    for m in breaks:
        print(f"{m.name:54} {', '.join(m.killers())}")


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
    for flag in sorted(flags - {"--list"}):
        print(
            f"prove-guards: unknown flag {flag}; the usage:\n{__doc__.split('\n\n')[1]}"
        )
        return 2
    if "--list" in flags:
        show_list(BREAKS)
        return 0
    unknown = [n for n in names if n not in {m.name for m in BREAKS}]
    if unknown:
        print(
            f"prove-guards: no break named {', '.join(unknown)} (`just prove-guards --list`)"
        )
        return 1
    chosen = [m for m in BREAKS if not names or m.name in names]
    chosen = [m for m in chosen if m.runner() in runners or (names and m.name in names)]
    problems = []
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
    print(
        f"prove-guards: {len(chosen)} run in {time.monotonic() - started:.0f} s;"
        f" {len(failed)} failing"
    )
    for problem in failed + problems:
        print(f"prove-guards: FAIL {problem}")
    return 1 if failed or problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
