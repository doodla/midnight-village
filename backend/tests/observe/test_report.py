"""The report over the last summaries: percentiles per leg, slowest screens, cold starts."""

from __future__ import annotations

from datetime import UTC, datetime
from types import SimpleNamespace

import pytest

from apps.observe import report

from .summaries import summary

pytestmark = pytest.mark.unit

TAP = "talk tap main_button POST /api/onuw/games/·/ready/"


def row(body: dict, device: str = "android chrome", minute: int = 0):
    at = datetime(2026, 11, 27, 20, minute, tzinfo=UTC)
    return SimpleNamespace(
        body=body, device=device, commit=body["commit"], received_at=at
    )


def test_the_nearest_rank_percentile() -> None:
    values = [float(v) for v in range(1, 11)]
    assert report.percentile(values, 50) == 5.0
    assert report.percentile(values, 90) == 9.0
    assert report.percentile([], 50) is None


def test_values_from_several_games_merge_by_kind_and_device() -> None:
    one = summary(seed=1)
    two = summary(seed=2)
    one["taps"][TAP]["screen"] = [10.0, 20.0, 30.0]
    two["taps"][TAP]["screen"] = [40.0, 50.0, 60.0, 70.0, 80.0, 90.0, 100.0]

    got = report.build([row(two, minute=5), row(one), row(summary(), "iphone safari")])

    android = next(
        t for t in got["taps"] if t["kind"] == TAP and t["device"] == "android chrome"
    )
    assert android["taps"] == 12
    assert android["legs"]["screen"] == {
        "p50": 50.0,
        "p90": 90.0,
        "worst": 100.0,
        "values": 10,
    }
    assert {t["device"] for t in got["taps"] if t["kind"] == TAP} == {
        "android chrome",
        "iphone safari",
    }
    assert got["first"] < got["last"]


def test_the_screen_with_the_most_long_frames_comes_first() -> None:
    got = report.build([row(summary()), row(summary(seed=3))])

    assert [s["screen"] for s in got["screens"]] == ["end", "talk", "vote"]
    assert got["screens"][0]["over_100"] == 8
    assert got["screens"][0]["worst"] == 240.0


def test_cold_starts_are_counted_with_the_latest_ones_listed() -> None:
    warm = summary(cold=[])
    got = report.build([row(summary()), row(warm), row(summary(seed=4))])

    assert got["cold"]["db_wake"] == 2
    assert got["cold"]["boot"] == 0
    assert got["cold"]["summaries_with_any"] == 2
    assert got["cold"]["latest"][0]["gap_s"] == 412.0


def test_no_summaries_is_an_empty_report() -> None:
    got = report.build([])

    assert got["summaries"] == 0
    assert got["taps"] == []
    assert got["first"] is None


def _older(seed: int = 7) -> dict:
    """A summary from a build before the cause's bound: any last input was the cause."""
    body = summary(seed=seed)
    del body["cause_within_ms"]
    body["screens"] = {
        "nightBoard > yourCard (socket game_started)": {
            "n": 6,
            "first": [139305.0, 398093.0],
            "content": [139305.0, 398093.0],
        }
    }
    return body


def test_frames_and_screen_changes_are_per_phone() -> None:
    got = report.build([row(summary()), row(summary(seed=3), "iphone safari")])

    assert {(s["screen"], s["device"]) for s in got["screens"]} >= {
        ("end", "android chrome"),
        ("end", "iphone safari"),
    }
    assert sorted(c["device"] for c in got["changes"]) == [
        "android chrome",
        "iphone safari",
    ]


def test_a_change_with_no_recent_cause_or_from_an_older_build_is_counted_not_timed() -> (
    None
):
    """The 29 Nov report showed "nightBoard > yourCard (socket game_started)" at
    139305 ms: the last socket message, 139 s before. Now it is a count."""
    got = report.build([row(summary()), row(_older(), "iphone safari")])

    timed = [c["change"] for c in got["changes"]]
    assert timed == ["talk > vote (socket phase_change)"]
    assert {(u["change"], u["device"], u["why"], u["n"]) for u in got["uncaused"]} == {
        ("nightBoard > yourCard (none)", "android chrome", "none", 2),
        (
            "nightBoard > yourCard (socket game_started)",
            "iphone safari",
            "older build",
            6,
        ),
    }
    assert all("first" not in u for u in got["uncaused"])


def test_taps_that_started_nothing_are_summed() -> None:
    got = report.build([row(summary()), row(summary(seed=2))])

    other = next(t for t in got["taps"] if t["kind"] == "table tap other")
    assert (other["taps"], other["idle"]) == (10, 6)


def test_a_lost_line_is_counted_once_per_summary_and_apart_per_phone() -> None:
    def dropped(n: int, device: str) -> SimpleNamespace:
        # a guest's first game opens three on a line that never broke
        return row(summary(socket={"events": 9, "opened": 3, "dropped": n}), device)

    old = row(summary(), "iphone safari")
    del old.body["socket"]

    got = report.build(
        [
            dropped(1, "android chrome"),
            old,
            *(dropped(n, "iphone safari") for n in (0, 0, 1, 40)),
        ]
    )

    assert got["line"] == [
        {"device": "iphone safari", "summaries": 4, "lost": 2},
        {"device": "android chrome", "summaries": 1, "lost": 1},
    ]


def test_each_opening_counts_once_and_a_build_that_sent_no_times_none() -> None:
    def opened(first: int | None, **env: object) -> SimpleNamespace:
        body = summary()
        body["env"] |= {"first_frame_ms": first, "main_bundle_ms": 900} | env
        return row(body)

    same_page = [opened(2000), opened(2000), opened(2000)]
    no_picture = opened(0, engine_ms=None)
    del no_picture.body["env"]["first_frame_ms"]
    got = report.build([*same_page, opened(4000), no_picture])

    opening = got["by"][0]["opening"]
    assert opening["openings"] == 3
    assert opening["first_frame_ms"] == {
        "p50": 2000,
        "p90": 4000,
        "worst": 4000,
        "values": 2,
    }
    assert opening["main_bundle_ms"]["values"] == 3
    assert opening["engine_ms"]["values"] == 2

    other = opened(2000)
    other.commit = "0ther"
    iphone = opened(2000)
    iphone.device = "iphone safari"
    phones = report.build([*same_page, other, iphone])["opening"]
    assert [(p["device"], p["openings"]) for p in phones] == [
        ("android chrome", 2),
        ("iphone safari", 1),
    ]

    silent = row(summary(env={"renderer": "canvaskit"}))
    assert report.build([silent])["by"][0]["opening"] == {"openings": 0}


def test_taps_lost_are_told_per_phone_and_step() -> None:
    lost = {"vote": {"lost": 2, "landed": 1}}
    got = report.build(
        [
            row(summary(lost_taps=lost), "iphone safari"),
            row(summary(lost_taps={}), "iphone safari"),
            row(summary(lost_taps=lost | {"ack": {"lost": 1}}), "iphone safari"),
            row(summary(lost_taps={}), "android firefox"),
            row(summary(lost_taps={"choose": {"lost": 1, "landed": 1}})),
        ]
    )

    assert got["lost_taps_by_phone"] == [
        {
            "device": "iphone safari",
            "summaries": 3,
            "summaries_with_any": 2,
            "by": {
                "vote": {"lost": 4, "landed": 2},
                "ack": {"lost": 1, "landed": 0},
            },
        },
        {
            "device": "android chrome",
            "summaries": 1,
            "summaries_with_any": 1,
            "by": {"choose": {"lost": 1, "landed": 1}},
        },
    ]
