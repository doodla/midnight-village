"""The numbers of the app's own socket, read from its source, so a test about both ends
of a line follows the app."""

from __future__ import annotations

import re
from pathlib import Path

APP_SOCKET = (
    Path(__file__).resolve().parents[2]
    / "frontend/lib/core/websocket/reconnecting_websocket.dart"
)


def in_the_app(pattern: str) -> float:
    """The one number ``pattern`` finds in the app's socket."""
    found = set(re.findall(pattern, APP_SOCKET.read_text()))
    assert len(found) == 1, f"{pattern!r} finds {found or 'nothing'} in {APP_SOCKET}"
    return float(found.pop())


def silent_beats_before_it_drops() -> float:
    return in_the_app(r"_beatEvery! \* ([\d.]+)")


def first_backoff_seconds() -> float:
    return in_the_app(r"\binitialBackoff = const Duration\(seconds: (\d+)\)")
