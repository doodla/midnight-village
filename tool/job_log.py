"""What a run's log says while it grows and once it has failed (tool/job_run.py)."""

import re
from pathlib import Path

NAMED = re.compile(r"^(FAIL|ERROR):|^FAILED\b|\bFAILED \S|^\[E\]|✗")
FILE_LINE = re.compile(r"^[\w./-]+\.\w+:\d+")
FAILING = re.compile(r"FAILED|FAIL\b|Error|error:|Traceback|failed")
NOT_FAILING = re.compile(r"\b0 (errors?|failed|failures)\b|^heavy: |Warning\b")
# A line that says, while the step still runs, that something in it failed: a test named
# as failing (pytest, unittest, flutter's `[E]`), a model run that ended otherwise than
# recorded, a block of `just gate-full` that failed.
FAILING_NOW = re.compile(NAMED.pattern + r"|\[E\]\s*$|\bUNEXPECTED\b|^FAIL\s+\w")
# A line that says a piece of a step ended: piece-check's and the models' `== ...`, the
# `ok   <block>` and `FAIL <block>` of `just gate-full`.
PIECE = re.compile(r"^== |^(ok|FAIL)\s+\w")
PIECES = 30
ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")


def first_failure(text: str) -> str:
    """The line most likely to say what failed: a test named as failing, else a
    file:line, else a failing word, else the last line."""
    lines = [line.strip() for line in text.splitlines() if line.strip()]
    lines = [line for line in lines if not NOT_FAILING.search(line)]
    for pattern in (NAMED, FILE_LINE, FAILING):
        found = next((line for line in lines if pattern.search(line)), None)
        if found:
            return found[:200]
    return lines[-1][:200] if lines else "(it printed nothing)"


def clean(line: str) -> str:
    return ANSI.sub("", line).strip()


class Reader:
    """Reads a log as it grows: the lines added since the last read (a line still being
    written waits for its end; a progress line rewritten with \\r counts as its last)."""

    def __init__(self, log: Path):
        self.log, self.at, self.rest = log, 0, ""

    def lines(self) -> list[str]:
        try:
            with self.log.open("rb") as text:
                text.seek(self.at)
                new = text.read()
        except OSError:
            return []
        self.at += len(new)
        whole = (self.rest + new.decode(errors="replace")).split("\n")
        self.rest = whole.pop()
        return [clean(line.split("\r")[-1]) for line in whole if line.strip()]


def heard(step: dict, lines: list[str]) -> bool:
    """Takes in what a running step printed: its first failing line, the pieces that
    ended and its last line. True when the step's first failure was heard just now."""
    new = False
    for line in lines:
        if not line:
            continue
        step["last"] = line[:200]
        if PIECE.search(line):
            step["pieces"] = [*step.get("pieces", []), line[:200]][-PIECES:]
        if "failing" not in step and FAILING_NOW.search(line):
            step["failing"], new = line[:200], True
    return new
