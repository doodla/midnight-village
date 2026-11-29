"""How long a tool may keep a helper waiting in the foreground: one number, here.

A helper's prompt cache lives five minutes. After a longer wait its next step re-reads its
whole conversation at full price (`just handover` alone cost 22.8M tokens in one week of
such waits). So a tool that makes a helper wait hands the helper an answer within
FOREGROUND_SECONDS and carries on without it: `just handover` runs its slow steps in the
background (tool/handover_run.py) and `just handover --wait` answers in pieces this long.
The half minute under five is for the helper's own step around the call.
"""

import time

FOREGROUND_SECONDS = 270


def deadline(started: float) -> float:
    """The monotonic time by which a foreground stretch begun at `started` must end."""
    return started + FOREGROUND_SECONDS


def left(started: float) -> float:
    """Seconds still allowed in the foreground stretch begun at `started` (never below 0)."""
    return max(0.0, deadline(started) - time.monotonic())
