"""A failing test is named the moment it fails (tests/says_failures.py), so a job asked
for the suite (tool/jobs.py) reports it before the run ends, not only in the summary.
Every run ends with the shuffle's seed, so a red run can be played again."""

import os
import re
import subprocess
import sys
from pathlib import Path
from types import SimpleNamespace

import pytest

from tests import says_failures

BACKEND = Path(__file__).resolve().parents[1]


class Terminal:
    def __init__(self):
        self.lines = []

    def write_line(self, line):
        self.lines.append(line)


def report(outcome, when="call", nodeid="tests/onuw/test_x.py::test_vote"):
    return SimpleNamespace(
        failed=outcome == "failed", when=when, nodeid=nodeid, outcome=outcome
    )


def test_a_failure_is_named_at_once_and_a_pass_says_nothing():
    terminal = Terminal()
    says_failures.say(report("passed"), terminal)
    says_failures.say(report("failed"), terminal)
    says_failures.say(
        report("failed", when="setup", nodeid="tests/a.py::test_b"), terminal
    )
    assert terminal.lines == [
        "FAILED tests/onuw/test_x.py::test_vote",
        "ERROR tests/a.py::test_b (in its setup)",
    ]


def test_without_a_terminal_it_says_nothing_and_does_not_fail():
    says_failures.say(report("failed"), None)


@pytest.mark.parametrize("workers", [(), ("-n", "2")], ids=["plain", "workers"])
def test_every_run_ends_with_the_seed_that_replays_it(workers):
    env = {
        name: value
        for name, value in os.environ.items()
        if not name.startswith(("PYTEST_", "COV_CORE_"))
    }
    run = subprocess.run(  # noqa: S603 (this interpreter, pytest as `just test` runs it)
        [
            *(sys.executable, "-m", "pytest", "--no-cov", "-p", "no:cacheprovider"),
            *workers,
            "tests/test_says_failures.py::test_without_a_terminal_it_says_nothing_and"
            "_does_not_fail",
        ],
        cwd=BACKEND,
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )
    said = run.stdout + run.stderr
    assert run.returncode == 0, said
    seeds = re.findall(r"--randomly-seed=\d+", said)
    assert len(seeds) == 1, (
        "a shuffled run printed no --randomly-seed=N, or more than one: it cannot be"
        f" replayed. Fix: tests/says_failures.py pytest_terminal_summary\n{said}"
    )
