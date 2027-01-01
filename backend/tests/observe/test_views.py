"""The summaries come in as a beacon sends them; only the owner reads the report.

``navigator.sendBeacon`` sends ``text/plain`` with no account; the view keeps one row
per summary, refuses what is too large or not a summary, limits each address, and
clears what is older than 30 days or beyond the newest rows kept. The report answers
404 to anyone without the owner's key, and to everyone while no key is set.
"""

from __future__ import annotations

import json
from datetime import timedelta

from django.core.cache import cache
from django.db.models.functions import Now
from django.test import override_settings
from django.urls import reverse

import pytest
from rest_framework.test import APIClient
from rest_framework.throttling import SimpleRateThrottle

from apps.observe import storage, views
from apps.observe.models import FieldSummary
from config.settings import base

from .summaries import summary

pytestmark = [pytest.mark.integration, pytest.mark.django_db]

SUMMARY = "observe:summary"
REPORT = "observe:report"
KEY = "the-owners-key"


def beacon(body: object, address: str = "203.0.113.7") -> int:
    """POST as a beacon does: text/plain, no account."""
    text = body if isinstance(body, str | bytes) else json.dumps(body)
    return (
        APIClient()
        .post(reverse(SUMMARY), text, content_type="text/plain", REMOTE_ADDR=address)
        .status_code
    )


def read_report(key: str | None = KEY, address: str = "192.0.2.1", **params: object):
    headers = {} if key is None else {"HTTP_X_FIELD_REPORT_KEY": key}
    return APIClient().get(reverse(REPORT), params, REMOTE_ADDR=address, **headers)


def test_a_summary_sent_as_a_beacon_is_kept_with_the_kind_of_phone_only() -> None:
    assert beacon(summary()) == 204

    row = FieldSummary.objects.get()
    assert row.device == "android chrome"
    assert row.commit == "faf62a1c0ffee"
    assert row.body["taps"]
    assert "agent" not in row.body["env"]


def test_a_row_says_the_hour_it_came_in_no_finer() -> None:
    assert beacon(summary()) == 204

    at = FieldSummary.objects.get().received_at
    assert (at.minute, at.second, at.microsecond) == (0, 0, 0)


def test_a_signed_in_phone_sends_no_account_and_the_row_names_none() -> None:
    """The row has no user, table or game column at all."""
    names = {f.name for f in FieldSummary._meta.get_fields()}
    assert names == {"id", "received_at", "commit", "device", "body"}


@pytest.mark.parametrize("body", ["not json", "[]", {"v": 1}, b"\xff\xfe", b"[" * 8000])
def test_what_is_not_a_summary_is_refused_and_nothing_is_kept(body: object) -> None:
    assert beacon(body) == 400
    assert not FieldSummary.objects.exists()


def test_a_summary_larger_than_the_cap_is_refused() -> None:
    big = summary(env={"agent": "x" * (views.MOST_BYTES + 1)})

    assert beacon(big) == 413
    assert not FieldSummary.objects.exists()


def test_old_rows_and_rows_beyond_the_newest_go_in_one_clean_up(monkeypatch) -> None:
    """Aged by the database's own clock."""
    monkeypatch.setattr(storage, "KEEP_ROWS", 3)
    old = FieldSummary.objects.create(body=summary())
    FieldSummary.objects.filter(id=old.id).update(
        received_at=Now() - timedelta(days=31)
    )
    for seed in range(4):
        assert beacon(summary(seed=seed)) == 204

    assert not FieldSummary.objects.filter(id=old.id).exists()
    assert FieldSummary.objects.count() == 3


def test_one_address_is_limited_and_a_room_of_tables_is_not(monkeypatch) -> None:
    """Ten phones, each sending at the end of six games and twice when hidden:
    480 from one address in an evening pass; the next ones in that hour do not.
    The owner reading the report from the same address takes nothing from them."""
    rates = dict(base.REST_FRAMEWORK["DEFAULT_THROTTLE_RATES"])
    monkeypatch.setattr(SimpleRateThrottle, "THROTTLE_RATES", rates)
    monkeypatch.setattr(storage, "KEEP_ROWS", 10)
    cache.clear()
    try:
        with override_settings(FIELD_REPORT_KEY=KEY):
            for _ in range(30):
                assert read_report(address="203.0.113.7").status_code == 200
        assert {beacon(summary()) for _ in range(480)} == {204}
        for _ in range(120):
            beacon(summary())
        assert beacon(summary()) == 429
        assert beacon(summary(), address="198.51.100.2") == 204
    finally:
        cache.clear()


@pytest.mark.parametrize("key", [None, "", "a-guess", KEY + "x"])
def test_the_report_is_not_there_for_anyone_without_the_owners_key(key) -> None:
    assert beacon(summary()) == 204

    with override_settings(FIELD_REPORT_KEY=KEY):
        answer = read_report(key)

    assert answer.status_code == 404
    assert "taps" not in answer.content.decode()


def test_with_no_key_set_the_report_is_closed_to_everyone() -> None:
    assert beacon(summary()) == 204

    with override_settings(FIELD_REPORT_KEY=""):
        assert read_report("").status_code == 404
        assert read_report(KEY).status_code == 404


@override_settings(FIELD_REPORT_KEY=KEY)
def test_the_owners_report_merges_the_last_summaries_and_counts_them_as_such() -> None:
    for seed in range(3):
        assert beacon(summary(seed=seed)) == 204
    assert beacon(summary(end="hidden")) == 204

    got = read_report(last=3)

    assert got.status_code == 200
    report = got.json()
    assert report["summaries"] == 3
    assert report["at_game_end"] == 2
    assert report["devices"] == {"android chrome": 3}
    tap = report["taps"][0]
    assert tap["kind"].startswith("talk tap main_button POST")
    assert tap["taps"] == 18
    assert set(tap["legs"]) >= {"screen", "answer", "total"}
    assert report["cold"]["db_wake"] == 3


@override_settings(FIELD_REPORT_KEY=KEY)
def test_a_report_asked_for_a_number_that_is_not_one_is_refused() -> None:
    assert read_report(last="all").status_code == 400


def build_summary(commit: str, renderer: str | None, seed: int = 7, **env: object):
    sent = summary(seed=seed, commit=commit)
    sent["env"].pop("renderer")
    if renderer:
        sent["env"]["renderer"] = renderer
    sent["env"].update(env)
    return sent


@pytest.fixture
def two_builds_two_renderers() -> None:
    for commit, renderer in (
        ("aaaaaaa1c0ffee", None),
        ("aaaaaaa1c0ffee", "canvaskit"),
        ("bbbbbbb2c0ffee", "canvaskit"),
        ("bbbbbbb2c0ffee", "skwasm"),
        ("bbbbbbb2c0ffee", "skwasm"),
    ):
        assert beacon(build_summary(commit, renderer)) == 204


@override_settings(FIELD_REPORT_KEY=KEY)
def test_the_report_splits_the_window_per_build_and_renderer(
    two_builds_two_renderers,
) -> None:
    got = read_report().json()

    assert got["summaries"] == 5
    assert [(g["commit"], g["renderer"], g["summaries"]) for g in got["by"]] == [
        ("bbbbbbb", "skwasm", 2),
        ("bbbbbbb", "canvaskit", 1),
        ("aaaaaaa", "canvaskit", 1),
        ("aaaaaaa", "unknown", 1),
    ]
    assert got["filter"] == {}


@override_settings(FIELD_REPORT_KEY=KEY)
@pytest.mark.parametrize(
    ("params", "groups"),
    [
        ({"commit": "bbbb"}, [("bbbbbbb", "skwasm"), ("bbbbbbb", "canvaskit")]),
        ({"renderer": "skwasm"}, [("bbbbbbb", "skwasm")]),
        (
            {"renderer": "canvaskit"},
            [("bbbbbbb", "canvaskit"), ("aaaaaaa", "canvaskit")],
        ),
        ({"renderer": "unknown"}, [("aaaaaaa", "unknown")]),
        ({"commit": "aaaaaaa1", "renderer": "canvaskit"}, [("aaaaaaa", "canvaskit")]),
    ],
)
def test_commit_and_renderer_choose_the_summaries_before_the_report_merges_them(
    two_builds_two_renderers, params, groups
) -> None:
    got = read_report(**params).json()

    assert [(g["commit"], g["renderer"]) for g in got["by"]] == groups
    assert got["summaries"] == sum(g["summaries"] for g in got["by"])
    assert got["filter"] == params


@override_settings(FIELD_REPORT_KEY=KEY)
def test_end_filter_precedes_last_and_combines_with_the_build_and_renderer() -> None:
    for commit, renderer, end in (
        ("aaaaaaa", "skwasm", "end_board"),
        ("bbbbbbb", "skwasm", "end_board"),
        ("aaaaaaa", "canvaskit", "end_board"),
        ("aaaaaaa", "skwasm", "hidden"),
    ):
        assert beacon({**build_summary(commit, renderer), "end": end}) == 204

    filters = {"commit": "aaaaaaa", "renderer": "skwasm"}
    for end, ends in (("end_board", 1), ("hidden", 0)):
        got = read_report(**filters, end=end, last=1).json()
        assert got["filter"] == {**filters, "end": end}
        assert got["summaries"] == 1
        assert got["at_game_end"] == ends
        assert got["by"][0]["commit"] == filters["commit"]
        assert got["by"][0]["renderer"] == filters["renderer"]
    assert read_report(**filters).json()["summaries"] == 2


@override_settings(FIELD_REPORT_KEY=KEY)
def test_last_counts_the_summaries_of_that_build_only(two_builds_two_renderers) -> None:
    assert beacon(build_summary("bbbbbbb2c0ffee", "skwasm")) == 204
    assert beacon(build_summary("cccccc3c0ffee", "skwasm")) == 204

    got = read_report(commit="aaaaaaa", last=2).json()

    assert got["summaries"] == 2
    assert got["commits"] == {"aaaaaaa": 2}


@override_settings(FIELD_REPORT_KEY=KEY)
def test_the_groups_asked_for_are_the_most_that_come_back(
    two_builds_two_renderers,
) -> None:
    got = read_report(groups=2).json()

    assert len(got["by"]) == 2
    assert got["groups"] == 4
    assert got["groups_left_out"] == 2
    assert got["summaries"] == 5


@override_settings(FIELD_REPORT_KEY=KEY)
@pytest.mark.parametrize(
    "params",
    [
        {"renderer": "webgl"},
        {"end": "unknown"},
        {"commit": "not-hex"},
        {"commit": "g" * 7},
        {"commit": "a" * 41},
        {"commit": "faf62a1\n"},
        {"groups": "many"},
    ],
)
def test_a_filter_that_is_not_one_is_refused(params) -> None:
    assert read_report(**params).status_code == 400


@pytest.mark.parametrize(
    "params", [{"commit": "aaaaaaa"}, {"renderer": "skwasm"}, {"end": "hidden"}]
)
def test_a_filtered_report_is_as_closed_as_the_report(
    two_builds_two_renderers, params
) -> None:
    with override_settings(FIELD_REPORT_KEY=KEY):
        assert read_report("a-guess", **params).status_code == 404


@override_settings(FIELD_REPORT_KEY=KEY)
def test_isolated_is_kept_and_shown_when_sent() -> None:
    sent = build_summary("aaaaaaa1c0ffee", "skwasm", isolated=True)
    assert beacon(sent) == 204
    assert beacon(build_summary("aaaaaaa1c0ffee", "skwasm")) == 204

    stored = list(FieldSummary.objects.order_by("id"))
    got = read_report().json()

    assert stored[0].body["env"]["isolated"] is True
    assert "isolated" not in stored[1].body["env"]
    assert [g.get("isolated") for g in got["by"]] == [None, True]


@pytest.mark.parametrize("commit", ["c" * 41, "faf62a1c" * 5 + "-dirty"])
def test_a_commit_longer_than_a_commit_is_left_blank_not_a_server_error(
    commit: str,
) -> None:
    assert beacon(summary(commit=commit)) == 204

    assert FieldSummary.objects.get().commit == ""


@pytest.fixture
def thirteen_groups() -> None:
    for n in range(13):
        assert beacon(build_summary(f"{n:07x}c0ffee", "skwasm")) == 204


@override_settings(FIELD_REPORT_KEY=KEY)
def test_a_report_asked_for_no_number_of_groups_shows_six(thirteen_groups) -> None:
    got = read_report().json()

    assert len(got["by"]) == 6
    assert got["groups"] == 13
    assert got["groups_left_out"] == 7


@override_settings(FIELD_REPORT_KEY=KEY)
def test_a_report_asked_for_more_than_twelve_groups_shows_twelve(
    thirteen_groups,
) -> None:
    got = read_report(groups=99).json()

    assert len(got["by"]) == 12
    assert got["groups_left_out"] == 1


@override_settings(FIELD_REPORT_KEY=KEY)
def test_stalls_and_restarts_are_kept_and_counted_in_the_report() -> None:
    stalls = {"tasks": 2, "frames": 3, "worst": 4200.0}
    assert beacon(summary(stalls=stalls, restart="died")) == 204
    assert beacon(summary(stalls={"frames": 0, "worst": 0}, restart="nope")) == 204

    stored = list(FieldSummary.objects.order_by("id"))
    got = read_report().json()

    assert stored[0].body["stalls"] == stalls
    assert stored[0].body["restart"] == "died"
    assert "restart" not in stored[1].body
    assert got["stalls"] == {
        "measured": 2,
        "with_any": 1,
        "tasks": 2,
        "frames": 3,
        "worst": 4200.0,
    }
    assert got["restarts"] == {"died": 1, "reloaded": 0, "discarded": 0}
    assert got["by"][0]["stalls"] == got["stalls"]


@override_settings(FIELD_REPORT_KEY=KEY)
def test_a_fallback_is_kept_and_shown_when_sent_and_dropped_when_not_its_word() -> None:
    assert (
        beacon(
            build_summary("aaaaaaa1c0ffee", "canvaskit", fallback="wasm_start_failed")
        )
        == 204
    )
    assert (
        beacon(build_summary("aaaaaaa1c0ffee", "canvaskit", fallback="/next/")) == 204
    )

    stored = list(FieldSummary.objects.order_by("id"))
    got = read_report().json()

    assert stored[0].body["env"]["fallback"] == "wasm_start_failed"
    assert "fallback" not in stored[1].body["env"]
    assert [g.get("fallback") for g in got["by"]] == [None, "wasm_start_failed"]
