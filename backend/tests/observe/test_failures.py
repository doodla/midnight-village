"""Requests that failed and taps that were lost: kept as counts, merged, printed.

Hidden information: a vote is counted as lost, never whose or for whom."""

from __future__ import annotations

import importlib.util
from pathlib import Path
from types import SimpleNamespace
from typing import Any

from django.utils import timezone

import pytest

from apps.observe import report
from apps.observe.summary import MOST_FAILED, clean
from apps.observe.vocabulary import LOST_TAPS

from .summaries import summary

pytestmark = pytest.mark.django_db  # the routes are read from the urlconf

VOTE = "POST /api/onuw/games/·/vote/"
SCRIPT = Path(__file__).resolve().parents[3] / "tool" / "field_report.py"


def _kept(**over: Any) -> dict[str, Any]:
    got = clean(summary(**over))
    assert got is not None
    return got[0]


def _row(body: dict[str, Any]) -> SimpleNamespace:
    return SimpleNamespace(
        body=body,
        commit=body["commit"],
        device="android chrome",
        received_at=timezone.now(),
    )


def test_a_label_or_a_count_from_outside_the_lists_is_dropped() -> None:
    kept = _kept(
        failed={
            VOTE: {"no_answer": 1, "target": 7, "server_error": "Ana"},
            "POST /api/lobbies/K7QX9P/join/": {"no_answer": 1},
            f"{VOTE}\n": {"no_answer": 1},
        },
        lost_taps={
            "vote": {"lost": 1, "for": 7},
            "vote for Ana": {"lost": 1},
            "Seer": {"lost": 1},
        },
    )

    assert kept["failed"] == {VOTE: {"no_answer": 1}}
    assert kept["lost_taps"] == {"vote": {"lost": 1}}


@pytest.mark.parametrize("bad", [None, [], "vote", {"vote": 3}, {"vote": {"lost": -1}}])
def test_what_is_not_counts_is_left_out_and_the_summary_kept(bad: object) -> None:
    kept = _kept(failed=bad, lost_taps=bad)

    assert "failed" not in kept
    assert "lost_taps" not in kept


def test_a_count_is_capped() -> None:
    kept = _kept(lost_taps={"vote": {"lost": 9_999_999}})
    # over an hour's worth of ms is no number at all; under it, the cap
    assert "lost_taps" not in kept
    kept = _kept(lost_taps={"vote": {"lost": MOST_FAILED + 5}})
    assert kept["lost_taps"] == {"vote": {"lost": MOST_FAILED}}


def test_missed_holds_are_one_whole_number_and_anything_else_is_dropped() -> None:
    assert _kept(missed_holds=2)["missed_holds"] == 2
    assert _kept(missed_holds=MOST_FAILED)["missed_holds"] == MOST_FAILED
    assert "missed_holds" not in _kept()
    bad: list[Any] = [0, -1, 1.5, True, "2", None, [2], {"yourCard": 2}]
    bad += [MOST_FAILED + 1, float("nan"), 10**400]
    for value in bad:
        assert "missed_holds" not in _kept(missed_holds=value), value


def test_the_report_adds_up_missed_holds_and_says_them_only_when_there_were_any() -> (
    None
):
    quiet = _row(_kept(commit="ad12008"))
    built = report.build(
        [_row(_kept(missed_holds=2)), _row(_kept(missed_holds=1)), quiet]
    )

    assert built["missed_holds"] == 3
    assert {g["commit"]: g["missed_holds"] for g in built["by"]} == {
        "faf62a1": 3,
        "ad12008": 0,
    }
    tool = _tool()
    assert "  holds that never showed the card: 3" in tool.trouble(built)
    for none in (report.build([quiet]), {}):
        assert not any("holds" in line for line in tool.trouble(none))


def test_the_report_adds_them_up_the_most_first_and_per_build() -> None:
    quiet = _kept(commit="ad12008", failed={}, lost_taps={})
    built = report.build([_row(_kept()), _row(_kept()), _row(quiet)])

    assert built["failed"] == {
        "summaries_with_any": 2,
        "by": {
            VOTE: {"no_answer": 4, "server_error": 2},
            "GET /api/onuw/games/·/me/": {"no_answer": 2, "server_error": 0},
        },
    }
    assert built["lost_taps"] == {
        "summaries_with_any": 2,
        "by": {"vote": {"lost": 4, "landed": 2}, "ready": {"lost": 2, "landed": 0}},
    }
    assert list(built["failed"]["by"]) == [VOTE, "GET /api/onuw/games/·/me/"]
    for part in ("failed", "lost_taps"):
        groups = {g["commit"]: g[part] for g in built["by"]}
        assert groups["faf62a1"] == built[part]
        assert groups["ad12008"] == {"summaries_with_any": 0, "by": {}}


def _tool() -> Any:
    spec = importlib.util.spec_from_file_location("field_report", SCRIPT)
    assert spec and spec.loader
    tool = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(tool)
    return tool


def test_the_printed_report_says_them_in_plain_words() -> None:
    tool = _tool()
    lost = {"vote": {"lost": 2, "landed": 1}, "choose": {"lost": 1}}
    lines = tool.trouble(report.build([_row(_kept(lost_taps=lost))]))

    assert set(tool.TAPS) == LOST_TAPS
    assert "  votes lost: 2, landed later 1, never seen to land 1" in lines
    assert "  night actions lost: 1, landed later 0, never seen to land 1" in lines
    assert f"  failed, {VOTE}: no answer 2, server error 1" in lines
    assert not any("lost" in x for x in tool.trouble({}))
