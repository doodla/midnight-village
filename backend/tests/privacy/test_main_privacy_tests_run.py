# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""Every privacy test main ran still runs (main_privacy_tests.txt, copied from main).

A wider privacy test may replace an old one only once it is proven to catch what the old
one caught, so no change takes one away quietly: each listed node id must still be
collected, without a skip or an expected failure. The list is read by pytest's own
collection, in a process of its own (this module is its plugin), so a case dropped from
a generated list fails here as surely as a deleted file.
"""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

import pytest

HERE = Path(__file__).resolve().parent
BACKEND = HERE.parents[1]
LISTED = HERE / "main_privacy_tests.txt"
NOT_RUN = {"skip", "skipif", "xfail"}
SAYS = "RUNS "


def pytest_collection_finish(session: pytest.Session) -> None:
    """As the plugin of the inner collection: each item that will run."""
    for item in session.items:
        if not {mark.name for mark in item.iter_markers()} & NOT_RUN:
            sys.stdout.write(SAYS + item.nodeid + "\n")


def _listed() -> list[str]:
    lines = LISTED.read_text().splitlines()
    return [line for line in lines if line and not line.startswith("#")]


def _running(files: list[str]) -> set[str]:
    done = subprocess.run(  # noqa: S603 (this interpreter, pytest on listed files)
        [
            *(sys.executable, "-m", "pytest", "--collect-only", "-q"),
            *("-o", "addopts=", "-p", "no:randomly", "-p", "no:cacheprovider"),
            *("-p", "tests.privacy.test_main_privacy_tests_run", *files),
        ],
        cwd=BACKEND,
        capture_output=True,
        text=True,
        check=False,
    )
    running = {
        line.removeprefix(SAYS)
        for line in done.stdout.splitlines()
        if line.startswith(SAYS)
    }
    assert running, f"the collection ran nothing:\n{done.stdout}{done.stderr}"
    return running


def test_every_privacy_test_main_ran_still_runs() -> None:
    listed = _listed()
    files = sorted({node.split("::")[0] for node in listed})
    missing = sorted(set(listed) - _running(files))
    assert not missing, (
        f"{len(missing)} privacy tests main ran no longer run (issue #317 says how one"
        f" may go): {missing}"
    )
