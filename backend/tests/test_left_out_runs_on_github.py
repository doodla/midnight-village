# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""Every test a plain run of the suite leaves out is run by a required GitHub check.

A tier (tests/tiers.py) leaves its tests out of a plain run, for speed, so that it can
never leave them out of the wall: what a plain run deselects is read from pytest's own
collection, and what GitHub runs from the workflows and the ruleset (tool/github_checks.py)
down to each pytest command of a backend recipe a required check runs (`just --dry-run`),
collected as written. A job dropped from "Backend Checks", a recipe that stops naming the
marker, a test marked into a tier no job runs: each fails here.
"""

from __future__ import annotations

import json
import shlex
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

import github_checks

BACKEND = Path(__file__).resolve().parents[1]
ROOT = BACKEND.parent
NOT_RUN = {"skip", "skipif", "xfail"}
LEFT, RUNS = "LEFT ", "RUNS "
# what changes how a command runs, not what it collects
RUN_ONLY = {"-n": 1, "--dist": 1, "--junitxml": 1, "--no-cov": 0, "-q": 0, "-x": 0}


def pytest_deselected(items: list[pytest.Item]) -> None:
    for item in items:
        sys.stdout.write(LEFT + item.nodeid + "\n")


def pytest_collection_finish(session: pytest.Session) -> None:
    for item in session.items:
        if not {mark.name for mark in item.iter_markers()} & NOT_RUN:
            sys.stdout.write(RUNS + item.nodeid + "\n")


def _collect(args: list[str]) -> subprocess.Popen[str]:
    return subprocess.Popen(  # noqa: S603 (this interpreter, pytest on the suite)
        [
            *(sys.executable, "-m", "pytest", "--collect-only", "-q"),
            *("-o", "addopts=", "-p", "no:randomly", "-p", "no:cacheprovider"),
            *("-p", "tests.test_left_out_runs_on_github", *args),
        ],
        cwd=BACKEND,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )


def _lines(run: subprocess.Popen[str], says: str) -> set[str]:
    out, err = run.communicate()
    assert run.returncode == 0, f"the collection failed:\n{out}{err}"
    return {
        line.removeprefix(says) for line in out.splitlines() if line.startswith(says)
    }


def _collected_args(words: list[str]) -> list[str]:
    """A pytest command's own arguments, without those that only change how it runs."""
    kept, skip = [], 0
    for word in words:
        if skip:
            skip -= 1
            continue
        name = word.split("=", 1)[0]
        if name in RUN_ONLY:
            skip = RUN_ONLY[name] if "=" not in word else 0
            continue
        kept.append(word)
    return kept


def _just(*args: str) -> str:
    just = shutil.which("just")
    assert just, "no `just` on PATH: GitHub's recipes cannot be read"
    done = subprocess.run(  # noqa: S603 (just, on the backend's own justfile)
        [just, "--justfile", str(BACKEND / "justfile"), *args],
        cwd=BACKEND,
        capture_output=True,
        text=True,
        check=True,
    )
    return done.stdout + done.stderr


def github_pytest_runs() -> list[list[str]]:
    """Each pytest command of a backend recipe a required GitHub check runs."""
    backend = set(json.loads(_just("--dump", "--dump-format", "json"))["recipes"])
    runs = []
    for check in github_checks.required_checks(ROOT):
        for name, args in check.recipes:
            if name not in backend:
                continue
            for line in _just("--dry-run", name, *args).splitlines():
                words = shlex.split(line)
                if "pytest" in words:
                    rest = words[words.index("pytest") + 1 :]
                    runs.append(_collected_args(rest))
    return runs


def test_every_test_a_plain_run_leaves_out_is_run_by_a_required_github_check() -> None:
    plain = _collect([])
    runs = [_collect(args) for args in github_pytest_runs()]
    left = _lines(plain, LEFT)
    ran = set().union(*(_lines(run, RUNS) for run in runs))
    missing = sorted(left - ran)
    assert not missing, (
        f"{len(missing)} tests a plain run leaves out are run by no required GitHub check"
        f" (tests/tiers.py: a tier's recipe runs in a job of backend-tests.yml that"
        f" 'Backend Checks' needs): {missing[:5]}"
    )
