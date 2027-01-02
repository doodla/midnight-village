"""Where the app itself broke on a phone: kept as counts of closed words, merged, printed.

Hidden information: an error's text can hold a name or a card, so none is ever kept."""

from __future__ import annotations

import json
from typing import Any

import pytest

from apps.observe import report
from apps.observe.summary import MOST_FAILED, clean
from apps.observe.vocabulary import ERROR_WHAT, ERROR_WHERE

from .summaries import summary
from .test_failures import _kept, _row, _tool

pytestmark = pytest.mark.django_db  # the routes are read from the urlconf

BROKE = {"vote": {"widgets type": 3}, "talk": {"async state": 1}}


def test_only_the_closed_words_and_a_count_are_kept() -> None:
    kept = _kept(
        errors={
            "vote": {
                "widgets type": 2,
                "widgets type Ana": 1,
                "Seer type": 1,
                "widgets": 1,
                "widgets Null check operator used on Ana": 1,
                "async other": "Ana is the Seer",
            },
            "Ana": {"widgets type": 1},
            "K7QX9P": {"widgets type": 1},
            "talk": {"K7QX9P type": 1, "async request": 1},
            "end": {"rendering flutter": MOST_FAILED + 5},
        }
    )

    assert kept["errors"] == {
        "vote": {"widgets type": 2},
        "talk": {"async request": 1},
        "end": {"rendering flutter": MOST_FAILED},
    }
    said = json.dumps(kept)
    assert not any(word in said for word in ("Ana", "Seer", "K7QX9P", "Null"))


@pytest.mark.parametrize(
    "bad", [None, [], "vote", 3, {"vote": 3}, {"vote": {"widgets type": -1}}]
)
def test_what_is_not_errors_is_left_out_and_the_summary_kept(bad: object) -> None:
    assert "errors" not in _kept(errors=bad)


def test_a_phone_that_broke_before_any_tap_is_heard() -> None:
    nothing: dict[str, Any] = {"taps": {}, "requests": {}, "lost_taps": {}}
    got = clean(summary(**nothing, errors={"opening": {"widgets type": 1}}))

    assert got is not None
    assert got[0]["errors"] == {"opening": {"widgets type": 1}}
    assert clean(summary(**nothing, errors={"opening": {"Ana": 1}})) is None


def test_the_report_adds_them_up_the_most_first_and_per_build() -> None:
    older = _kept(commit="ad12008")
    del older["errors"]  # a phone from before they were sent
    built = report.build(
        [_row(_kept(errors=BROKE)), _row(_kept(errors=BROKE)), _row(older)]
    )

    assert built["errors"] == {
        "summaries_with_any": 2,
        "by": [
            {"screen": "vote", "kind": "widgets type", "n": 6},
            {"screen": "talk", "kind": "async state", "n": 2},
        ],
    }
    groups = {g["commit"]: g["errors"] for g in built["by"]}
    assert groups["faf62a1"] == built["errors"]
    assert groups["ad12008"] == {"summaries_with_any": 0, "by": []}


def test_a_long_list_is_cut_shorter_in_each_group_than_in_the_whole() -> None:
    kinds = [f"{w} {k}" for w in sorted(ERROR_WHERE) for k in sorted(ERROR_WHAT)]
    many = {
        "vote": dict.fromkeys(kinds[:16], 2),
        "talk": dict.fromkeys(kinds[:16], 1),
        "end": {"async type": 9},
    }
    built = report.build([_row(_kept(errors=many))])

    assert len(built["errors"]["by"]) == report.MOST_ROWS
    group = built["by"][0]["errors"]["by"]
    assert group == built["errors"]["by"][: report.MOST_GROUP_ROWS]
    assert group[0] == {"screen": "end", "kind": "async type", "n": 9}


def test_the_printed_report_says_them_before_anything_else() -> None:
    tool = _tool()
    built = report.build([_row(_kept(errors=BROKE))])

    assert tool.trouble(built)[:3] == [
        "  broke on vote: widgets type x3",
        "  broke on talk: async state x1",
        "  (in 1 summary of 1)",
    ]
    assert not any("broke" in x for x in tool.trouble({}))
