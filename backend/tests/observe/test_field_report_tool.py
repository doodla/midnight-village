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

    assert printed.startswith("Field report: 1 summaries (1 at a game's end")
    assert "talk tap main_button POST /api/onuw/games/·/ready/ [android chrome] x6" in (
        printed
    )
    assert "Screens per phone, most long frames first" in printed
    assert "end [android chrome]: 300, 9, 4, 240 ms" in printed
    assert "table tap other [android chrome] x5 (3 started nothing)" in printed
    assert "No recent cause x2, counted, not timed:" in printed
    assert "1 database waking, in 1 of 1 summaries" in printed
    assert "412 s after the phone's last request" in printed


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
    assert "Field report: 1 summaries" in capsys.readouterr().out
    assert field_report.main(["--api", live_server.url, "--json"]) == 0
    assert json.loads(capsys.readouterr().out)["summaries"] == 1

    monkeypatch.setenv("FIELD_REPORT_KEY", "a-guess")
    assert field_report.main(["--api", live_server.url]) == 2
    assert "the report is closed" in capsys.readouterr().err
    monkeypatch.delenv("FIELD_REPORT_KEY")
    assert field_report.main(["--api", live_server.url]) == 2
