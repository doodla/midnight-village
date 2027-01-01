"""The report over the last summaries: percentiles per leg, slowest screens, cold starts."""

from __future__ import annotations

from datetime import UTC, datetime
from types import SimpleNamespace

import pytest

from apps.observe import report
from apps.observe.summary import clean

from .summaries import summary

pytestmark = pytest.mark.unit

TAP = "talk tap main_button POST /api/onuw/games/·/ready/"


def row(body: dict, device: str = "android chrome", minute: int = 0):
    at = datetime(2026, 11, 27, 20, minute, tzinfo=UTC)
    return SimpleNamespace(
        body=body, device=device, commit=body["commit"], received_at=at
    )


def test_vote_transport_counts_keep_no_targets_or_ids() -> None:
    data = summary()
    data["vote_transport"] = {
        "pick": {"socket": 3, "target": 42},
        "lock": {"http": 1, "socket": 2, "accepted": 1, "fallback": 1},
        "player": {"socket": 23},
    }
    cleaned = clean(data)
    assert cleaned is not None
    kept, _ = cleaned
    assert kept["vote_transport"]["pick"] == {"socket": 3}
    assert set(kept["vote_transport"]) == {"pick", "lock"}
    result = report.build([row(kept), row(kept), row(summary())])
    assert result["vote_transport"]["by"]["lock"] == {
        "socket": 4,
        "accepted": 2,
        "fallback": 2,
        "http": 2,
    }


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


def _gaps(**over) -> dict:
    return {
        "pictures": 100,
        "ms": 2000.0,
        "late": 4,
        "over_50": 2,
        "over_100": 1,
        "worst": 120.0,
        "page": 1,
        "drawing": 3,
        "due": 120,
        "missed": 6,
        **over,
    }


def _moved(screens: dict, changes: dict | None = None) -> dict:
    return summary(pace={"screens": screens, "changes": changes or {}})


def test_gaps_between_pictures_add_up_per_screen_change_and_phone() -> None:
    still = summary()
    del still["pace"]
    got = report.build(
        [
            row(_moved({"talk": _gaps()}, {"dawn": _gaps(late=0, over_50=0)})),
            row(_moved({"talk": _gaps(pictures=300, ms=4000.0, worst=90.0, late=6)})),
            row(_moved({"talk": _gaps(missed=30)}), device="iphone safari"),
            row(still),
        ]
    )

    assert got["pace"]["screens"] == [
        {
            "screen": "talk",
            "device": "iphone safari",
            "smooth": 0.75,
            "per_second": 50.0,
            "pictures": 100,
            "late": 4,
            "over_50": 2,
            "over_100": 1,
            "page": 1,
            "drawing": 3,
            "due": 120,
            "missed": 30,
            "worst": 120.0,
        },
        {
            "screen": "talk",
            "device": "android chrome",
            "smooth": 0.95,
            "per_second": 66.7,
            "pictures": 400,
            "late": 10,
            "over_50": 4,
            "over_100": 2,
            "page": 2,
            "drawing": 6,
            "due": 240,
            "missed": 12,
            "worst": 120.0,
        },
    ]
    assert [c["change"] for c in got["pace"]["changes"]] == ["dawn"]
    assert got["by"][0]["pace"]["screens"][0]["pictures"] == 400
    assert got["by"][1]["pace"]["screens"][0]["pictures"] == 100


def test_a_movement_with_no_slot_due_has_no_smoothness() -> None:
    got = report.build([row(_moved({"talk": _gaps(due=0, missed=0)}))])

    assert got["pace"]["screens"][0]["smooth"] is None


def test_gaps_from_before_the_slots_were_counted_add_no_smoothness() -> None:
    first = _gaps()
    del first["due"], first["missed"]

    alone = report.build([row(_moved({"talk": first}))])["pace"]["screens"][0]
    both = report.build([row(_moved({"talk": g})) for g in (first, _gaps())])

    assert (alone["smooth"], alone["due"], alone["pictures"]) == (None, 0, 100)
    mixed = both["pace"]["screens"][0]
    assert (mixed["smooth"], mixed["due"], mixed["pictures"]) == (0.95, 120, 200)


def test_summaries_from_before_the_gaps_were_measured_have_none() -> None:
    old = summary()
    del old["pace"]

    got = report.build([row(old)])

    assert got["pace"] == {"screens": [], "changes": []}
    assert got["screens"]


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


def test_vote_windows_keep_both_transitions_in_each_end_summary() -> None:
    def game(end: str = "end_board") -> dict:
        data = summary()
        data["end"] = end
        data["screens"]["vote > end (none)"] = {"n": 1}
        return data

    entered_only = game()
    del entered_only["screens"]["vote > end (none)"]
    exited_only = game()
    del exited_only["screens"]["talk > vote (socket phase_change)"]
    repeated = game()
    repeated["screens"]["vote > end (none)"]["n"] = 2
    stopped = game()
    stopped["screens"]["vote > join (none)"] = {"n": 1}
    absent = game()
    del absent["frames"]["vote"]
    impossible = game()
    impossible["frames"]["vote"]["over_100"] = 90
    bodies = [
        game(),
        game("hidden"),
        entered_only,
        exited_only,
        repeated,
        stopped,
        absent,
        impossible,
        game(),
    ]
    got = report.build([row(body) for body in bodies])
    for part in (got, got["by"][0]):
        vote = next(s for s in part["screens"] if s["screen"] == "vote")
        assert (vote["frames"], vote["over_50"], vote["over_100"]) == (2800, 14, 0)
    assert got["by"][0]["vote_windows"] == {
        "with_frames": 8,
        "windows": 2,
        "frames": 800,
        "over_50": 4,
        "over_100": 0,
    }
