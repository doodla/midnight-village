"""`just field-report` (`tool/field_report.py`) against this server: it sends the
owner's key from its own environment, prints every part of the report, and says the
report is closed when it has no key or the wrong one."""

from __future__ import annotations

import importlib.util
import json
from datetime import UTC, datetime
from pathlib import Path
from types import SimpleNamespace

from django.test import override_settings

import pytest

from apps.observe import report

from .summaries import summary

ROOT = Path(__file__).resolve().parents[3]
spec = importlib.util.spec_from_file_location(
    "field_report", ROOT / "tool" / "field_report.py"
)
assert spec and spec.loader
field_report = importlib.util.module_from_spec(spec)
spec.loader.exec_module(field_report)

SAMPLE = ROOT / "contract_samples" / "http" / "observe" / "report.json"
KEY = "the-owners-key"


def test_the_recorded_report_prints_every_part() -> None:
    sample = json.loads(SAMPLE.read_text())
    report = sample.get("body", sample)

    printed = field_report.text(report)

    assert printed.startswith("Field report: 1 summary (1 at a game's end")
    assert "talk tap main_button POST /api/onuw/games/·/ready/ [android chrome] x6" in (
        printed
    )
    assert "summaries by device class" in printed
    assert "Taps start at lift, holds at press" in printed
    assert "Neither verifies a vote appeared on screen" in printed
    assert "Screens by device class, most long frames first" in printed
    assert "end [android chrome]: 300, 9, 4, 240 ms" in printed
    assert "table tap other [android chrome] x5 (3 started nothing)" in printed
    assert "No recent cause x2, counted, not timed:" in printed
    assert "1 database waking, in 1 of 1 summary" in printed
    assert "412 s after the phone's last request" in printed
    assert "froze for a second or more: 1 summary of 1 measured, worst 1.4 s" in printed
    assert "build faf62a1 · canvaskit · android chrome: 1 summary" in printed


def test_movement_says_how_smooth_then_the_hitches_and_their_side() -> None:
    printed = field_report.text(report.build([made_row("aaaaaaa", "skwasm", 1, 0)]))

    talk = (
        "95.0% smooth (42 missed; 800 pictures / 840 due), 57.1 a second; "
        "late 20, 5, 1, 180 ms; page 6, drawing 12"
    )
    assert f"  talk [android chrome]: {talk}" in printed
    opens = "80.0% smooth (12 missed; 50 pictures / 60 due), 50.0 a second; late 8"
    assert f"  change vote_opens [android chrome]: {opens}" in printed
    assert f"\n    talk: {talk}" in printed, "and under its build"
    assert "Low smooth with pictures near due means uneven drawing times" in printed


def test_a_report_with_no_movement_measured_says_nothing_of_it() -> None:
    row = made_row("aaaaaaa", "skwasm", 1, 0)
    del row.body["pace"]
    from_an_older_server = report.build([row])
    del from_an_older_server["pace"]

    assert "Movement" not in field_report.text(report.build([row]))
    assert "Movement" not in field_report.text(from_an_older_server)


def test_the_29_nov_report_shows_no_minutes_long_change_and_no_timed_idle_tap() -> None:
    """The owner's 29 Nov report printed "nightBoard > yourCard (socket game_started)
    x6: 139305/398093" and "table tap other [android chrome] x18: 822/3132": an older
    build's change is counted apart, and a tap that started nothing has no time."""
    old = summary()
    del old["cause_within_ms"]
    old["screens"] = {
        "nightBoard > yourCard (socket game_started)": {
            "n": 6,
            "first": [139305.0, 398093.0],
            "content": [139305.0, 398093.0],
        }
    }
    new = summary(seed=2)
    new["taps"]["table tap other"] = {"n": 18, "idle": 18, "heard": [2.0, 3.0]}
    rows = [
        SimpleNamespace(
            body=body,
            device=device,
            commit=body["commit"],
            received_at=datetime(2026, 11, 29, 10, tzinfo=UTC),
        )
        for body, device in ((new, "android chrome"), (old, "iphone safari"))
    ]

    printed = field_report.text(report.build(rows))

    timed = printed.split("Screen changes, slowest first")[1].split("Requests")[0]
    assert "139305" not in printed
    assert "From older builds (any last input taken as the cause) x6" in timed
    assert "nightBoard > yourCard (socket game_started) [iphone safari] x6" in timed
    assert (
        "table tap other [android chrome] x18 (18 started nothing): - - - - - -"
        in printed
    )


def test_no_summaries_says_so() -> None:
    assert "no summaries yet" in field_report.text({"summaries": 0})
    assert "no summaries match (only commit abc)" in field_report.text(
        {"summaries": 0, "filter": {"commit": "abc"}}
    )


def made_row(commit: str, renderer: str, day: int, hour: int, **env: object):
    body = summary(commit=commit)
    body["env"]["renderer"] = renderer
    body["env"].update(env)
    return SimpleNamespace(
        body=body,
        device="android chrome",
        commit=commit,
        received_at=datetime(2026, 12, day, hour, tzinfo=UTC),
    )


def test_each_group_has_a_line_saying_its_build_renderer_phone_and_time() -> None:
    rows = [
        made_row("14ac810aa", "skwasm", 4, 2, isolated=True),
        made_row("14ac810aa", "skwasm", 4, 1, isolated=True),
        made_row("14ac810aa", "skwasm", 4, 1, isolated=False),
        made_row("8279a87bb", "canvaskit", 4, 1),
        made_row("8279a87bb", "canvaskit", 3, 23),
    ]
    rows[1].body["end"] = "hidden"

    printed = field_report.text(report.build(rows, groups=5))

    assert (
        "build 14ac810 · skwasm (own thread) · android chrome: 2 summaries "
        "(1 at game end), 4 Dec 01h to 02h (UTC)"
    ) in printed
    assert (
        "build 14ac810 · skwasm (same thread) · android chrome: 1 summary "
        "(1 at game end), 4 Dec 01h (UTC)"
    ) in printed
    assert (
        "build 8279a87 · canvaskit · android chrome: "
        "2 summaries (2 at game end), 3 Dec 23h to 4 Dec 01h (UTC)"
    ) in printed
    group = printed.split("build 14ac810 · skwasm (own thread)")[1].split("build ")[0]
    assert "talk tap main_button POST /api/onuw/games/·/ready/ x12" in group
    assert "talk: 1800, 24, 6, 180 ms" in group
    assert printed.index("Field report:") < printed.index("build 14ac810")


def test_a_group_that_fell_back_says_so_in_plain_words() -> None:
    rows = [
        made_row("14ac810aa", "canvaskit", 4, 2, fallback="wasm_start_failed"),
        made_row("14ac810aa", "canvaskit", 4, 1),
    ]

    printed = field_report.text(report.build(rows))

    assert (
        "build 14ac810 · canvaskit · WebAssembly did not start · android chrome: "
        "1 summary (1 at game end), 4 Dec 02h (UTC)"
    ) in printed
    assert "build 14ac810 · canvaskit · android chrome: 1 summary" in printed


def test_groups_left_out_are_counted_in_the_text() -> None:
    rows = [made_row(f"{n:07x}", "skwasm", 4, n) for n in range(5, 0, -1)]

    printed = field_report.text(report.build(rows, groups=2))

    assert printed.count("\nbuild ") == 2
    assert "3 more groups left out (5 in all)" in printed


def test_stalls_and_restarts_are_said_in_plain_words_at_the_top_and_per_group() -> None:
    rows = [
        made_row("14ac810aa", "skwasm", 4, 4, isolated=True),
        made_row("14ac810aa", "skwasm", 4, 3, isolated=True),
        made_row("14ac810aa", "skwasm", 4, 2, isolated=True),
        made_row("8279a87bb", "canvaskit", 4, 1),
    ]
    rows[0].body["stalls"] = {"tasks": 3, "frames": 1, "worst": 4200.0}
    rows[0].body["restart"] = "died"
    rows[1].body["stalls"] = {"tasks": 0, "frames": 0, "worst": 0.0}
    rows[1].body["restart"] = "reloaded"
    rows[2].body["restart"] = "discarded"
    del rows[2].body["stalls"]
    rows[3].body["stalls"] = {"frames": 1, "worst": 1100.0}

    printed = field_report.text(report.build(rows))

    top = printed.split("\nTaps,")[0]
    assert (
        "  froze for a second or more: 2 summaries of 3 measured, worst 4.2 s "
        "(2 frames, 3 tasks)"
    ) in top
    assert "  came back after the page died: 1" in top
    assert "  came back after the page was reloaded: 1" in top
    assert "  came back after the browser dropped the page: 1" in top
    own = printed.split("build 14ac810 · skwasm (own thread)")[1].split("build ")[0]
    assert (
        "  froze for a second or more: 1 summary of 2 measured, worst 4.2 s "
        "(1 frame, 3 tasks)"
    ) in own
    assert "  came back after the page died: 1" in own
    other = printed.split("build 8279a87 · canvaskit")[1]
    assert "froze for a second or more: 1 summary of 1 measured, worst 1.1 s" in other
    assert "came back" not in other.split("  Taps")[0]


def test_a_report_with_no_stalls_measured_says_nothing_of_them() -> None:
    row = made_row("14ac810aa", "skwasm", 4, 1)
    del row.body["stalls"]

    printed = field_report.text(report.build([row]))

    assert "froze" not in printed
    assert "came back" not in printed


def test_zero_freezes_in_measured_summaries() -> None:
    row = made_row("14ac810aa", "skwasm", 4, 1)
    row.body["stalls"] = {"tasks": 0, "frames": 0, "worst": 0.0}

    printed = field_report.text(report.build([row]))

    assert "froze for a second or more: 0 summaries of 1 measured\n" in printed


def test_a_filtered_report_says_what_it_was_filtered_to() -> None:
    built = {**report.build([made_row("14ac810aa", "skwasm", 4, 1)])}
    built["filter"] = {"commit": "14ac", "renderer": "skwasm"}

    assert "(only commit 14ac, renderer skwasm)" in field_report.text(built)


def test_an_older_server_cannot_silently_ignore_the_summary_end(capsys, monkeypatch):
    monkeypatch.setenv("FIELD_REPORT_KEY", KEY)
    monkeypatch.setattr(field_report, "fetch", lambda *_: {"filter": {}})

    assert field_report.main(["--end", "end_board", "--json"]) == 2
    captured = capsys.readouterr()
    assert not captured.out
    assert "did not apply --end" in captured.err


@pytest.mark.integration
@pytest.mark.django_db(transaction=True)
@override_settings(FIELD_REPORT_KEY=KEY)
def test_it_reads_a_real_server_with_the_owners_key(
    live_server, capsys, monkeypatch
) -> None:
    from rest_framework.test import APIClient

    APIClient().post(
        "/api/observe/summary/", json.dumps(summary()), content_type="text/plain"
    )

    monkeypatch.setenv("FIELD_REPORT_KEY", KEY)
    assert field_report.main(["--api", live_server.url, "--last", "5"]) == 0
    assert "Field report: 1 summary" in capsys.readouterr().out
    assert field_report.main(["--api", live_server.url, "--json"]) == 0
    assert json.loads(capsys.readouterr().out)["summaries"] == 1

    assert field_report.main(["--api", live_server.url, "--json"]) == 0
    assert json.loads(capsys.readouterr().out)["by"][0]["renderer"] == "canvaskit"
    assert field_report.main(["--api", live_server.url, "--renderer", "skwasm"]) == 0
    assert "no summaries match (only renderer skwasm)" in capsys.readouterr().out
    assert field_report.main(["--api", live_server.url, "--end", "hidden"]) == 0
    assert "no summaries match (only end hidden)" in capsys.readouterr().out
    assert field_report.main(["--api", live_server.url, "--commit", "faf6"]) == 0
    printed = capsys.readouterr().out
    assert "build faf62a1 · canvaskit · android chrome" in printed
    assert field_report.main(["--api", live_server.url, "--groups", "1"]) == 0
    capsys.readouterr()

    monkeypatch.setenv("FIELD_REPORT_KEY", "a-guess")
    assert field_report.main(["--api", live_server.url]) == 2
    assert "the report is closed" in capsys.readouterr().err
    monkeypatch.delenv("FIELD_REPORT_KEY")
    assert field_report.main(["--api", live_server.url]) == 2
