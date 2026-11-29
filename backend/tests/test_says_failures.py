"""A failing test is named the moment it fails (tests/says_failures.py), so a job asked
for the suite (tool/jobs.py) reports it before the run ends, not only in the summary."""

from types import SimpleNamespace

from tests import says_failures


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
