"""How a guardrail test waits for something to happen: until it happens, however busy the
machine is. A wait fails early only when what it waits on is known dead (`alive` says
no), never because a clock ran out. BOUND, the same for every wait, only ends a test that
hangs; a process wait (`.wait`, `.communicate`, `subprocess.run`) takes `timeout=BOUND`.
A process that must be dead is asked for with `gone`.

A bound sized to a quiet machine fails a busy one, and says nothing of why: a wait that
knows what it waits on says "it ended" at once instead.
"""

import time
from pathlib import Path

BOUND = 300.0
POLL = 0.05


def gone(pid: int) -> bool:
    """Dead: no process, or a zombie (a container's first process may never reap). Read
    once: between two looks it can be reaped."""
    try:
        stat = Path(f"/proc/{pid}/stat").read_text()
    except OSError:
        return True
    return stat.rsplit(")", 1)[1].split()[0] == "Z"


def until(condition, what: str, alive=None) -> None:
    """Returns once `condition()` holds. Fails at once if `alive()` says what would make
    it hold has ended without it, else after BOUND seconds."""
    end = time.monotonic() + BOUND
    while not condition():
        if alive is not None and not alive():
            if condition():
                return
            raise AssertionError(f"never happened: {what} (what it waited on ended)")
        if time.monotonic() > end:
            raise AssertionError(f"never happened in {BOUND:.0f} s: {what}")
        time.sleep(POLL)
