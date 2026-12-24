"""Did a release make it worse for real phones (``tool/field_since_release.py``)? Read from
reports this server builds, so a change to the report that would blind it fails here."""

from __future__ import annotations

import importlib.util
import itertools
import random
import sys
from datetime import UTC, datetime, timedelta
from pathlib import Path
from types import SimpleNamespace
from typing import Any
from unittest.mock import patch

import pytest

from apps.observe import report

from .summaries import summary

TOOL = Path(__file__).resolve().parents[3] / "tool"
with patch.object(sys, "path", [str(TOOL), *sys.path]):
    spec = importlib.util.spec_from_file_location("fr", TOOL / "field_report.py")
    assert spec and spec.loader
    field_report = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(field_report)

NOON = datetime(2026, 12, 20, 12, tzinfo=UTC)
READY = "POST /api/onuw/games/·/ready/"


def phones(build: str, day: int, n: int = 6, slow: float = 1, **over: Any) -> list[Any]:
    """``n`` summaries of a build, a game a minute, newest first."""
    rows = []
    for i in range(n):
        rng = random.Random(f"{build}{i}")  # noqa: S311 (seeded, not cryptographic)
        body = summary(seed=i)
        body["requests"] = {
            READY: {"n": 12, "round": [rng.uniform(90, 400) * slow for _ in range(12)]}
        }
        body["taps"] = {}
        body["frames"] = {
            "talk": {"frames": 900, "over_50": 9, "over_100": 2, "worst": 150.0}
        }
        body["stalls"] = {"tasks": 0, "frames": 0}
        rows.append(
            SimpleNamespace(
                commit=build,
                device="android chrome",
                body=body | over,
                received_at=NOON + timedelta(days=day, minutes=-i),
            )
        )
    return rows


def said(*rows: list[Any]) -> str:
    merged = sorted(itertools.chain(*rows), key=lambda r: r.received_at, reverse=True)
    return field_report.text(report.build(merged, groups=12))


def test_a_release_that_changed_nothing_is_no_worse() -> None:
    assert "no worse in 3 things compared" in said(phones("bbb", 1), phones("aaa", 0))


@pytest.mark.parametrize(
    ("over", "words"),
    [
        ({"slow": 3}, f"{READY}: slowest tenth "),
        (
            {"frames": {"talk": {"frames": 900, "over_100": 30}}},
            "talk: frames over 100 ms 0.2%, now 3.3%",
        ),
        (
            {"stalls": {"tasks": 1, "frames": 0, "worst": 2000.0}},
            "froze for a second or more: 0 of 6, now 6 of 6",
        ),
    ],
)
def test_a_release_that_made_it_worse_says_what(
    over: dict[str, Any], words: str
) -> None:
    printed = said(phones("bbb", 1, **over), phones("aaa", 0))
    assert "WORSE" in printed
    assert words in printed
    assert "WORSE" not in said(phones("bbb", 1), phones("aaa", 0, **over)), "better"


def test_a_few_phones_are_too_few_however_slow() -> None:
    for new, old in ((4, 6), (6, 4)):
        printed = said(phones("bbb", 1, n=new, slow=9), phones("aaa", 0, n=old))
        assert "too few phones to tell" in printed
        assert "WORSE" not in printed


def test_another_kind_of_phone_is_never_the_one_before() -> None:
    other = phones("aaa", 0)
    for row in other:
        row.device = "ios safari"
    assert "no build before it" in said(phones("bbb", 1, slow=9), other)


def test_an_old_tab_heard_last_is_not_the_newest_release() -> None:
    old = phones("aaa", 0) + phones("aaa", 2, n=1)
    assert "Since the newest release (build bbb)" in said(phones("bbb", 1), old)


def test_one_build_alone_says_nothing() -> None:
    assert "Since the newest" not in said(phones("aaa", 0))
