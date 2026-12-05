"""The report says which build and which renderer each number came from: the totals as
they were, plus ``by``, one group per (build, renderer, phone) seen in the window."""

from __future__ import annotations

from datetime import UTC, datetime
from types import SimpleNamespace

import pytest

from apps.observe import report

from .summaries import summary

pytestmark = pytest.mark.unit

TAP = "talk tap main_button POST /api/onuw/games/·/ready/"
OLD_KEYS = (
    "summaries at_game_end first last commits devices taps screens changes uncaused "
    "requests cold"
).split()


def made(
    commit: str,
    renderer: str | None,
    seed: int = 7,
    device: str = "android chrome",
    hour: int = 0,
    **env: object,
):
    """A row of the given build and renderer (None: an older build, which sent none)."""
    body = summary(seed=seed, commit=commit)
    body["env"].pop("renderer")
    if renderer:
        body["env"]["renderer"] = renderer
    body["env"].update(env)
    at = datetime(2026, 12, 1, hour, tzinfo=UTC)
    return SimpleNamespace(body=body, device=device, commit=commit, received_at=at)


def test_the_totals_of_a_mixed_window_are_what_they_were_before_the_split() -> None:
    """Totals never read ``env``: the same summaries with no ``env`` at all give the
    same old keys, and so does the report as it was before the split."""
    rows = [
        made("bbbbbbb2", "skwasm", seed=4, hour=5),
        made("bbbbbbb2", "skwasm", seed=3, hour=4),
        made("bbbbbbb2", "canvaskit", seed=2, hour=3),
        made("aaaaaaa1", "canvaskit", seed=1, hour=2, device="iphone safari"),
        made("aaaaaaa1", None, seed=5, hour=1),
    ]
    bare = [SimpleNamespace(**{**vars(r), "body": {**r.body, "env": {}}}) for r in rows]

    got = report.build(rows)

    assert {k: got[k] for k in OLD_KEYS} == {k: report.build(bare)[k] for k in OLD_KEYS}
    assert got["summaries"] == 5
    assert got["commits"] == {"bbbbbbb": 3, "aaaaaaa": 2}


def test_two_builds_and_two_renderers_give_four_groups_with_their_own_numbers() -> None:
    rows = [
        made("bbbbbbb2", "skwasm", seed=1, hour=5),
        made("bbbbbbb2", "skwasm", seed=2, hour=4),
        made("bbbbbbb2", "canvaskit", seed=3, hour=3),
        made("aaaaaaa1", "skwasm", seed=4, hour=2),
        made("aaaaaaa1", "canvaskit", seed=5, hour=1),
        made("aaaaaaa1", "canvaskit", seed=6, hour=0),
    ]
    rows[1].body["end"] = "hidden"

    got = report.build(rows)

    assert [
        (g["commit"], g["renderer"], g["summaries"], g["at_game_end"])
        for g in got["by"]
    ] == [
        ("bbbbbbb", "skwasm", 2, 1),
        ("bbbbbbb", "canvaskit", 1, 1),
        ("aaaaaaa", "skwasm", 1, 1),
        ("aaaaaaa", "canvaskit", 2, 2),
    ]
    assert got["groups"] == 4
    assert got["groups_left_out"] == 0
    first = got["by"][0]
    assert first["device"] == "android chrome"
    assert first["first"] == "2026-12-01T04:00:00Z"
    assert first["last"] == "2026-12-01T05:00:00Z"
    talk = next(s for s in first["screens"] if s["screen"] == "talk")
    assert (talk["frames"], talk["over_50"], talk["over_100"]) == (1800, 24, 6)
    tap = next(t for t in first["taps"] if t["kind"] == TAP)
    assert tap["taps"] == 12
    assert first["requests"][0]["n"] == 12
    assert first["cold"]["db_wake"] == 2
    assert first["changes"][0]["n"] == 2
    other = got["by"][1]
    talk = next(s for s in other["screens"] if s["screen"] == "talk")
    assert talk["frames"] == 900
    assert sum(g["summaries"] for g in got["by"]) == got["summaries"]


def test_the_same_build_and_renderer_on_two_phones_are_two_groups() -> None:
    got = report.build(
        [
            made("aaaaaaa1", "skwasm", hour=2, device="iphone safari"),
            made("aaaaaaa1", "skwasm", hour=1),
        ]
    )

    assert [g["device"] for g in got["by"]] == ["iphone safari", "android chrome"]


def test_a_summary_with_no_renderer_is_unknown() -> None:
    got = report.build([made("aaaaaaa1", None), made("aaaaaaa1", "skwasm", hour=1)])

    assert [g["renderer"] for g in got["by"]] == ["unknown", "skwasm"]


def test_a_summary_from_no_build_is_a_question_mark() -> None:
    got = report.build([made("", "skwasm")])

    assert got["by"][0]["commit"] == "?"


def test_the_group_that_sent_last_comes_first() -> None:
    rows = [
        made("aaaaaaa1", "skwasm", hour=9),
        made("bbbbbbb2", "skwasm", hour=8),
        made("aaaaaaa1", "skwasm", hour=1),
    ]

    got = report.build(rows)

    assert [g["commit"] for g in got["by"]] == ["aaaaaaa", "bbbbbbb"]
    assert got["by"][0]["first"] == "2026-12-01T01:00:00Z"
    assert got["by"][0]["last"] == "2026-12-01T09:00:00Z"


def test_more_groups_than_the_cap_says_how_many_were_left_out() -> None:
    rows = [made(f"{n:07x}", "skwasm", hour=n) for n in range(10, 0, -1)]

    got = report.build(rows, groups=3)

    assert [g["commit"] for g in got["by"]] == ["000000a", "0000009", "0000008"]
    assert got["groups"] == 10
    assert got["groups_left_out"] == 7
    assert got["summaries"] == 10


def test_a_group_holds_at_most_a_handful_of_rows_per_part() -> None:
    row = made("aaaaaaa1", "skwasm")
    row.body["taps"] = {
        f"talk tap main_button GET /api/{n}": {"n": 1, "screen": [1.0]}
        for n in range(report.MOST_GROUP_ROWS + 5)
    }

    got = report.build([row])

    assert len(got["by"][0]["taps"]) == report.MOST_GROUP_ROWS


def test_isolated_is_part_of_the_group() -> None:
    rows = [
        made("aaaaaaa1", "skwasm", hour=4, isolated=True),
        made("aaaaaaa1", "skwasm", hour=3, isolated=False),
        made("aaaaaaa1", "skwasm", hour=2),
        made("aaaaaaa1", "skwasm", hour=1, isolated=True),
    ]

    got = report.build(rows)

    assert [(g["summaries"], g.get("isolated")) for g in got["by"]] == [
        (2, True),
        (1, False),
        (1, None),
    ]
    assert "isolated" not in got["by"][2]


def test_a_fallback_is_part_of_the_group() -> None:
    rows = [
        made("aaaaaaa1", "canvaskit", hour=3, fallback="wasm_start_failed"),
        made("aaaaaaa1", "canvaskit", hour=2),
        made("aaaaaaa1", "canvaskit", hour=1, fallback="wasm_start_failed"),
        made("aaaaaaa1", "canvaskit", hour=0, fallback="other"),
    ]

    got = report.build(rows)

    assert [(g["summaries"], g.get("fallback")) for g in got["by"]] == [
        (2, "wasm_start_failed"),
        (2, None),
    ]
    assert "fallback" not in got["by"][1]


def test_an_empty_window_has_no_groups() -> None:
    got = report.build([])

    assert got["by"] == []
    assert got["groups"] == 0
    assert got["groups_left_out"] == 0
    assert got["stalls"] == {
        "measured": 0,
        "with_any": 0,
        "tasks": 0,
        "frames": 0,
        "worst": None,
    }
    assert got["restarts"] == {"died": 0, "reloaded": 0, "discarded": 0}


def test_a_group_shows_at_most_three_of_its_latest_cold_starts() -> None:
    row = made("aaaaaaa1", "skwasm")
    row.body["cold"] = row.body["cold"] * 5

    got = report.build([row])

    assert got["by"][0]["cold"]["db_wake"] == 5
    assert len(got["by"][0]["cold"]["latest"]) == 3
    assert len(got["cold"]["latest"]) == 5


def _stalled(hour: int, stalls: object = None, restart: str | None = None, **kw):
    row = made("aaaaaaa1", "skwasm", hour=hour, **kw)
    del row.body["stalls"]
    if stalls is not None:
        row.body["stalls"] = stalls
    if restart:
        row.body["restart"] = restart
    return row


def test_stalls_and_restarts_are_counted_per_group_and_split_no_group() -> None:
    rows = [
        _stalled(6, {"tasks": 2, "frames": 1, "worst": 4200.0}, "died"),
        _stalled(5, {"frames": 3, "worst": 1500.0}),
        _stalled(4, {"tasks": 0, "frames": 0, "worst": 0.0}, "reloaded"),
        _stalled(3, None, "died"),
        _stalled(2),
        _stalled(1, {"tasks": 1, "frames": 0, "worst": 1100.0}, device="iphone safari"),
    ]

    got = report.build(rows)

    assert [g["summaries"] for g in got["by"]] == [5, 1]
    assert got["by"][0]["stalls"] == {
        "measured": 3,
        "with_any": 2,
        "tasks": 2,
        "frames": 4,
        "worst": 4200.0,
    }
    assert got["by"][0]["restarts"] == {"died": 2, "reloaded": 1, "discarded": 0}
    assert got["by"][1]["stalls"]["with_any"] == 1
    assert got["by"][1]["restarts"] == {"died": 0, "reloaded": 0, "discarded": 0}
    assert got["stalls"] == {
        "measured": 4,
        "with_any": 3,
        "tasks": 3,
        "frames": 4,
        "worst": 4200.0,
    }
    assert got["restarts"]["died"] == 2
