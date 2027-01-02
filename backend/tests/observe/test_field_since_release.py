"""Did a release make it worse for real phones (``tool/field_since_release.py``)? Read from
reports this server builds, so a change to the report that would blind it fails here."""

from __future__ import annotations

import importlib.util
import itertools
import math
import random
import subprocess
import sys
from datetime import UTC, datetime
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

HOUR = datetime(2026, 12, 20, 12, tzinfo=UTC)
READY = "POST /api/onuw/games/·/ready/"
TAP = "talk tap main_button"
KIND = "android chrome, skwasm (own thread)"
RELEASED = ["ccc", "bbb", "aaa"]
since = field_report.field_since_release


def phones(build: str, n: int = 10, slow: float = 1, **over: Any) -> list[Any]:
    """``n`` summaries of a build, all kept with one hour, as the server does."""
    rows = []
    for i in range(n):
        rng = random.Random(f"{build}{i}")  # noqa: S311 (seeded, not cryptographic)
        times = [round(rng.uniform(90, 400) * slow, 1) for _ in range(12)]
        body = summary(seed=i) | {
            "env": {"renderer": "skwasm", "isolated": True},
            "requests": {READY: {"n": 12, "round": times}},
            "taps": {TAP: {"n": 12, "total": times}},
            "frames": {
                "talk": {"frames": 900, "over_50": 2, "over_100": 2, "worst": 150.0}
            },
            "stalls": {"tasks": 0, "frames": 0},
            "failed": {},
        }
        row = {"commit": build, "device": "android chrome", "received_at": HOUR}
        rows.append(SimpleNamespace(**row, body=body | over))
    return rows


def said(*rows: list[Any], groups: int = 12) -> str:
    merged = report.build(itertools.chain(*rows), groups=groups)
    return "\n".join(since.lines(merged, released=lambda: RELEASED))


def test_a_release_that_changed_nothing_has_nothing_that_stands_out() -> None:
    assert (
        f"{KIND}: nothing stands out in 2 taps and requests, 1 screens; 0 had too few "
        "(10 summaries beside 10 of aaa)"
    ) in said(phones("bbb"), phones("aaa"))


WORSE = [
    ({"slow": 3}, [f"{READY}: median ", f"{TAP}: median "]),
    (
        {"frames": {"talk": {"frames": 900, "over_50": 30, "over_100": 30}}},
        ["talk: frames over 100 ms 0.2%, now 3.3%"],
    ),
    (
        {"stalls": {"tasks": 1, "frames": 0, "worst": 2000.0}},
        ["froze for a second or more: 0 of 10, now 10 of 10"],
    ),
]


@pytest.mark.parametrize(("over", "words"), WORSE)
def test_a_release_that_made_it_worse_says_what(
    over: dict[str, Any], words: list[str]
) -> None:
    printed = said(phones("bbb", **over), phones("aaa"))
    assert "look at (10 summaries beside 10 of aaa)" in printed
    for word in words:
        assert word in printed
    assert "look at" not in said(phones("bbb"), phones("aaa", **over)), "better"


@pytest.mark.parametrize(
    "over",
    [
        {"slow": 1.8},
        {"frames": {"talk": {"frames": 900, "over_50": 5, "over_100": 5}}},
    ],
)
def test_a_small_difference_is_not_named(over: dict[str, Any]) -> None:
    assert "look at" not in said(phones("bbb", **over), phones("aaa"))


@pytest.mark.parametrize(("more", "named"), [(3, False), (4, True)])
def test_failed_requests_are_named_when_many_more_summaries_had_one(
    more: int, named: bool
) -> None:
    failed: dict[str, Any] = {"failed": {READY: {"no_answer": 50}}}
    new = phones("bbb", n=9 - more) + phones("bbb", n=1 + more, **failed)
    printed = said(new, phones("aaa", n=9) + phones("aaa", n=1, **failed))
    words = "a request failed: in 1 of 10 summaries, now in 5 of 10 (one evening's bad wifi can do this)\n"
    assert (words in printed + "\n") is named
    first = said(phones("bbb", **failed), phones("aaa"))
    assert (
        "now in 10 of 10 (one evening's bad wifi can do this) (unless the build before did not count them)"
        in first
    )


def test_twice_as_slow_and_still_quick_is_not_named() -> None:
    quick: dict[str, Any] = {
        "requests": {},
        "taps": {TAP: {"n": 12, "total": [20.0] * 12}},
    }
    slower: dict[str, Any] = {
        "requests": {},
        "taps": {TAP: {"n": 12, "total": [60.0] * 12}},
    }
    printed = said(phones("bbb", **slower), phones("aaa", **quick))
    assert "nothing stands out in 1 taps and requests" in printed


def test_a_screen_seen_for_a_moment_is_not_compared() -> None:
    brief: dict[str, Any] = {
        "frames": {"talk": {"frames": 50, "over_50": 20, "over_100": 20}}
    }
    printed = said(phones("bbb", **brief), phones("aaa"))
    assert "0 screens; 1 had too few" in printed


def test_four_more_of_ten_that_froze_are_named_and_three_are_not() -> None:
    froze: dict[str, Any] = {"stalls": {"tasks": 1, "frames": 0, "worst": 2000.0}}
    for more, named in ((3, False), (4, True)):
        new = phones("bbb", n=9 - more) + phones("bbb", n=1 + more, **froze)
        old = phones("aaa", n=9) + phones("aaa", n=1, **froze)
        assert ("froze for a second" in said(new, old)) is named, more


def test_a_few_summaries_are_too_few_however_slow() -> None:
    for new, old in ((9, 10), (10, 9)):
        printed = said(phones("bbb", n=new, slow=9), phones("aaa", n=old))
        assert "too few to tell" in printed


def test_nothing_is_called_fine_when_no_tap_or_request_was_timed_enough() -> None:
    few: dict[str, Any] = {
        "requests": {READY: {"n": 3, "round": [9000.0] * 3}},
        "taps": {TAP: {"n": 3, "total": [9000.0] * 3}},
    }
    printed = said(phones("bbb", **few), phones("aaa"))
    assert "too few to tell" in printed
    assert "nothing stands out" not in printed


@pytest.mark.parametrize(
    "other",
    [
        {"device": "ios safari"},
        {"env": {"renderer": "canvaskit", "isolated": True}},
        {"env": {"renderer": "skwasm", "isolated": False}},
        {
            "env": {
                "renderer": "skwasm",
                "isolated": True,
                "fallback": "wasm_start_failed",
            }
        },
    ],
)
def test_another_kind_of_phone_is_never_the_one_before(other: dict[str, Any]) -> None:
    old = phones("aaa")
    for row in old:
        row.device = other.get("device", row.device)
        row.body["env"] = other.get("env", row.body["env"])
    assert f"{KIND}: no build before it" in said(phones("bbb", slow=9), old)


def test_which_build_is_newer_is_never_told_by_which_was_heard_last() -> None:
    builds = (phones("ccc", slow=3), phones("bbb"), phones("aaa", slow=3))
    for heard in itertools.permutations(builds):
        printed = said(*heard)
        assert "Since the newest release (build ccc)" in printed
        assert "look at (10 summaries beside 10 of bbb)" in printed


def test_a_build_git_does_not_know_is_not_guessed_about() -> None:
    printed = said(phones("bbb"), phones("fff"))
    assert "cannot say, git's main here does not hold fff" in printed


def test_the_order_is_mains_own_and_a_clone_without_it_says_so(tmp_path: Path) -> None:
    def git(*args: str, at: Path = tmp_path / "far") -> str:
        who = ["-c", "user.name=t", "-c", "user.email=t@example.test"]
        done = subprocess.run(  # noqa: S603
            ["git", *who, *args],  # noqa: S607
            cwd=at,
            capture_output=True,
            text=True,
            check=True,
        )
        return done.stdout.strip()

    (tmp_path / "far").mkdir()
    git("init", "-q", "-b", "main")
    shas = []
    for n in range(3):
        git("commit", "-q", "--allow-empty", "-m", str(n))
        shas.append(git("rev-parse", "HEAD"))
    far = f"file://{tmp_path / 'far'}"
    git("clone", "-q", far, "whole", at=tmp_path)
    git("clone", "-q", "--depth=1", far, "cut", at=tmp_path)
    assert since.released(tmp_path / "whole") == shas[::-1]
    assert since.released(tmp_path / "cut") == shas[-1:], "older ones: cannot say"
    with patch.dict("os.environ", {"PATH": ""}):
        assert since.released(tmp_path / "whole") == []


def test_a_newest_build_whose_group_is_left_out_is_still_the_newest() -> None:
    printed = said(phones("bbb"), phones("aaa"), phones("ccc"), groups=2)
    assert "release (build ccc)" in printed
    assert "not among the groups read (--groups 12)" in printed


def test_groups_left_out_are_not_called_missing() -> None:
    printed = said(phones("ccc"), phones("bbb"), phones("aaa"), groups=2)
    assert "10 of bbb" in printed
    other = phones("bbb")
    for row in other:
        row.device = "ios safari"
    printed = said(phones("ccc"), other, phones("aaa"), groups=2)
    assert "no build before it shown (--groups 12)" in printed


def test_one_build_alone_says_nothing() -> None:
    assert said(phones("aaa")) == ""


def test_unchanged_releases_seldom_read_as_slower() -> None:
    """Ten phones of 8 times each and 8 kinds of tap; phones differ by e^0.5."""
    rng = random.Random(12)  # noqa: S311 (seeded, not cryptographic)

    def kind() -> dict[str, Any]:
        times = []
        for _ in range(10):
            phone = rng.gauss(0, 0.5)
            times += [250 * math.exp(phone + rng.gauss(0, 0.6)) for _ in range(8)]
        return {"kind": "", "legs": {"total": report.spread(times)}}

    def build() -> dict[str, Any]:
        taps = [kind() | {"kind": f"tap {k}"} for k in range(8)]
        return {"taps": taps, "requests": [], "screens": [], "summaries": 10}

    named = sum(bool(since.compare(build(), build())[1]) for _ in range(400))
    assert named / 400 < 0.05, f"{named} of 400 unchanged releases were named"
