"""What is kept of a phone's summary: only times, counts and words from closed lists.

Hidden information: a kept summary can only hold what ``summary.clean`` names, and every
label only words of ``vocabulary.py`` (the app's screens, controls and socket events,
and this server's own routes with ids as ``·``). So a mistake on the phone, or a caller
making things up, cannot store a player's name, a role, a join code or an id.
"""

from __future__ import annotations

import json
from pathlib import Path

import pytest

from apps.observe import vocabulary
from apps.observe.summary import MOST_ENTRIES, MOST_STALLS, MOST_VALUES, clean, device

from .summaries import AGENT, summary

pytestmark = pytest.mark.django_db  # the routes are read from the urlconf

TAP = "talk tap main_button POST /api/onuw/games/·/ready/"
SAMPLES = Path(__file__).resolve().parents[3] / "contract_samples"


def _cleaned(sent: dict) -> tuple[dict, str]:
    got = clean(sent)
    assert got is not None
    return got


def _kept(sent: dict) -> dict:
    return _cleaned(sent)[0]


@pytest.mark.parametrize(
    "bad",
    [
        {"frames": 4},
        {"frames": 4, "over_50": 0},
        {"frames": 4, "over_100": 0},
        {"frames": 0, "over_50": 0, "over_100": 0},
        {"frames": 4.5, "over_50": 2, "over_100": 1},
        {"frames": True, "over_50": 0, "over_100": 0},
        {"frames": 4, "over_50": False, "over_100": 0},
        {"frames": 4, "over_50": 1.5, "over_100": 0},
        {"frames": 4, "over_50": 2, "over_100": "0"},
        {"frames": 4, "over_50": 5, "over_100": 1},
        {"frames": 4, "over_50": 2, "over_100": 3},
        {"frames": 4, "over_50": 1, "over_100": -1},
    ],
)
def test_only_measured_frame_counts_survive(bad: dict) -> None:
    fast = {"frames": 4, "over_50": 0, "over_100": 0}
    kept = _kept(summary(frames={"vote": bad, "talk": fast}))
    assert kept["frames"] == {"talk": fast}


GAPS = {
    "pictures": 100,
    "ms": 2000.0,
    "late": 4,
    "over_50": 2,
    "over_100": 1,
    "worst": 120.0,
    "page": 4,
    "drawing": 4,
    "due": 120,
    "missed": 24,
}


@pytest.mark.parametrize(
    "bad",
    [
        {"late": 101},
        {"over_50": 5},
        {"over_100": 3},
        {"page": 5},
        {"drawing": 5},
        {"pictures": 0, "late": 0, "over_50": 0, "over_100": 0},
        {"pictures": 10**9},
        {"late": 4.0},
        {"over_100": True},
        {"page": -1},
        {"drawing": "1"},
        {"ms": 0},
        {"ms": 100.0},
        {"ms": float("nan")},
        {"worst": None},
        {"worst": 99.9},
        {"over_100": 0, "worst": 49.9},
        {"over_100": 0, "over_50": 0, "worst": 24.9},
        {"ms": 12006.0},
        {"missed": 121},
        {"missed": 19},
        {"due": 0},
    ],
)
def test_gaps_between_pictures_that_cannot_be_true_are_dropped(bad: dict) -> None:
    for part, name in (("screens", "vote"), ("changes", "vote_opens")):
        sent = {"talk" if part == "screens" else "dawn": GAPS, name: {**GAPS, **bad}}
        kept = _kept(summary(pace={part: sent}))["pace"]
        assert list(kept) == [part]
        assert name not in kept[part]
        assert len(kept[part]) == 1


@pytest.mark.parametrize(
    "true",
    [
        {"pictures": 7, "ms": 840.3, "due": 50, "missed": 43},
        {"missed": 20},
        {"due": 0, "missed": 0},
        {"worst": 100.0},
        {"over_100": 0, "worst": 50.0},
        {"late": 0, "over_50": 0, "over_100": 0, "page": 0, "drawing": 0, "worst": 25},
    ],
)
def test_gaps_at_the_edge_of_what_can_be_true_are_kept(true: dict) -> None:
    sent = {**GAPS, **true}

    assert _kept(summary(pace={"screens": {"talk": sent}}))["pace"]["screens"] == {
        "talk": sent
    }


def test_a_phone_from_before_the_slots_or_before_the_gaps_is_still_kept() -> None:
    first = {name: n for name, n in GAPS.items() if name not in ("due", "missed")}
    part = {"screens": {"talk": first}, "changes": {"dawn": first, "vote_opens": GAPS}}
    before = summary()
    del before["pace"]
    rest, _ = _cleaned(before)

    assert "pace" not in rest
    assert rest["taps"]
    assert _kept(summary(pace=part)) == {**rest, "pace": part}


@pytest.mark.parametrize("missing", sorted(GAPS))
def test_gaps_with_a_number_missing_are_dropped(missing: str) -> None:
    gaps = {name: n for name, n in GAPS.items() if name != missing}

    assert "pace" not in _kept(summary(pace={"screens": {"talk": gaps}}))


@pytest.mark.parametrize(
    "name", ["Ana", "Werewolf", "K7QX9P", "werewolf_wakes", "dawn "]
)
def test_a_made_up_screen_or_change_has_no_gaps(name: str) -> None:
    kept = _kept(
        summary(
            pace={
                "screens": {"talk": {**GAPS, "player": name}, name: GAPS},
                "changes": {"dawn": GAPS, name: GAPS},
                name: {"talk": GAPS},
            }
        )
    )

    assert kept["pace"] == {"screens": {"talk": GAPS}, "changes": {"dawn": GAPS}}


@pytest.mark.parametrize("bad", [None, [], "pace", 3, {}, {"screens": []}])
def test_gaps_that_are_not_a_map_are_dropped_and_the_summary_kept(bad: object) -> None:
    kept = _kept(summary(pace=bad))

    assert "pace" not in kept
    assert kept["taps"]


def test_no_name_of_a_change_says_a_card() -> None:
    roles = {role.lower() for role in vocabulary.ROLES}

    assert not [c for c in vocabulary.CHANGES if roles & set(c.split("_"))]


def test_a_summary_as_the_app_sends_it_is_kept_whole_but_the_browser_name() -> None:
    sent = summary()
    kept, kind = _cleaned(sent)

    expected = json.loads(json.dumps(sent))
    del expected["env"]["agent"]
    assert kept == expected
    assert kind == "android chrome"


def test_the_apps_own_summary_is_kept_with_nothing_dropped() -> None:
    """The summary the app's own test builds from a real tap (written by
    ``frontend/test/core/perf/field_summary_test.dart``): the two sides agree on
    every word, or something the phone measures would be dropped unseen."""
    sent = json.loads((SAMPLES / "app" / "field_summary.json").read_text())
    kept, kind = _cleaned(sent)

    expected = json.loads(json.dumps(sent))
    del expected["env"]["agent"]
    assert kept == expected
    assert kind == "android chrome"


@pytest.mark.parametrize(
    "label",
    [
        "talk tap main_button POST /api/lobbies/K7QX9P/join/",
        "talk tap main_button POST /api/lobbies/k7qx9p/join/",
        "talk tap main_button GET /api/ana/",
        "night_board tap card",
        "nightBoard tap Ana",
        "Ana tap card",
        "talk tap main_button POST /api/onuw/games/·/ready/x",
        "talk tap main_button FETCH /api/me/table/",
        "a" * 121,
    ],
)
def test_a_label_with_a_word_from_outside_the_lists_is_dropped(label: str) -> None:
    sent = summary()
    sent["taps"][label] = {"n": 1, "screen": [20.0]}

    assert label not in _kept(sent)["taps"]


@pytest.mark.parametrize(
    "path",
    [
        "GET /api/lobbies/K7QX9P/",
        "GET /api/onuw/games/3f2a9c1e/me/",
        "GET /api/onuw/games/·/me/?name=Ana",
        "GET /api/nothing/here/",
        "GET /admin/",
    ],
)
def test_a_path_that_is_not_one_of_the_servers_routes_is_dropped(path: str) -> None:
    sent = summary()
    sent["requests"][path] = {"n": 1, "round": [20.0]}
    sent["cold"].append({"kind": "boot", "path": path, "round": 2000.0})

    kept = _kept(sent)

    assert path not in kept["requests"]
    assert all(c["path"] != path for c in kept["cold"])


@pytest.mark.parametrize(
    "change",
    [
        "talk > vote (socket Ana)",
        "talk > Ana (tap)",
        "talk > vote (because)",
    ],
)
def test_a_screen_change_with_an_unknown_screen_or_cause_is_dropped(
    change: str,
) -> None:
    sent = summary()
    sent["screens"][change] = {"n": 1, "first": [20.0]}

    assert change not in _kept(sent)["screens"]


def test_the_lists_hold_the_words_the_server_sends_on_its_sockets() -> None:
    """Every event type in the recorded socket samples is a cause a phone may name."""
    types = set()
    for sample in (SAMPLES / "ws").rglob("*.json"):
        body = json.loads(sample.read_text())
        body = body.get("body", body) if isinstance(body, dict) else body
        if isinstance(body, dict) and isinstance(body.get("type"), str):
            types.add(body["type"])
    assert types, "the scan found the socket samples"
    assert types <= vocabulary.SOCKET_EVENTS


@pytest.mark.parametrize("secret", ["Ana", "Werewolf", "K7QX9P", "3f2a9c1e-5b"])
def test_a_key_that_is_not_named_is_dropped_wherever_it_is(secret: str) -> None:
    sent = summary()
    sent["player"] = secret
    sent["env"]["name"] = secret
    sent["env"]["gpu"] = secret
    sent["env"]["screen"] = secret
    sent["taps"][TAP]["role"] = secret
    sent["frames"]["talk"]["card"] = secret
    sent["cold"][0]["code"] = secret

    assert secret not in json.dumps(_kept(sent))


@pytest.mark.parametrize(
    "bad", [-1, float("inf"), float("nan"), 3_600_001, 10**400, True, "12"]
)
def test_a_number_that_is_not_a_time_is_dropped(bad: object) -> None:
    sent = summary()
    sent["taps"][TAP]["screen"] = [12.0, bad, 30.0]
    sent["env"]["cores"] = bad

    kept = _kept(sent)

    assert kept["taps"][TAP]["screen"] == [12.0, 30.0]
    assert "cores" not in kept["env"]


def test_lists_and_maps_are_capped() -> None:
    sent = summary()
    sent["taps"] = {
        f"{screen} tap {control}": {"n": 1, "screen": [float(v) for v in range(50)]}
        for screen in sorted(vocabulary.SCREENS)
        for control in sorted(vocabulary.CONTROLS)
    }

    kept = _kept(sent)

    assert len(kept["taps"]) == MOST_ENTRIES
    assert all(len(e["screen"]) == MOST_VALUES for e in kept["taps"].values())


def test_of_the_phone_only_its_kind_and_coarse_numbers_are_kept() -> None:
    kept, kind = _cleaned(summary())

    assert set(kept["env"]) <= {
        "pixel_ratio",
        "cores",
        "memory_gb",
        "first_frame_ms",
        "main_bundle_ms",
        "engine_ms",
        "renderer",
        "isolated",
        "fallback",
    }
    assert AGENT not in json.dumps(kept)
    assert kind == "android chrome"


@pytest.mark.parametrize(
    "sent",
    [None, [], "summary", {"v": 2}, {"v": 1}, {"v": 1, "taps": {}, "requests": {}}],
)
def test_what_is_not_a_summary_is_refused(sent: object) -> None:
    assert clean(sent) is None


def test_a_commit_that_is_not_one_is_left_blank_and_an_unknown_end_is_hidden() -> None:
    kept = _kept(summary(commit="local build", end="vote"))

    assert kept["commit"] == ""
    assert kept["end"] == "hidden"


@pytest.mark.parametrize(
    ("agent", "kind"),
    [
        (AGENT, "android chrome"),
        (
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 "
            "(KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1",
            "iphone safari",
        ),
        (
            "Mozilla/5.0 (X11; Linux x86_64; rv:133.0) Gecko Firefox/133.0",
            "linux firefox",
        ),
        ("", "other other"),
    ],
)
def test_the_device_is_a_kind_of_phone_and_browser(agent: str, kind: str) -> None:
    assert device(agent) == kind


def test_a_summary_from_an_older_build_is_still_kept_without_the_new_keys() -> None:
    sent = summary()
    del sent["cause_within_ms"]
    del sent["taps"]["table tap other"]["idle"]

    kept = _kept(sent)

    assert "cause_within_ms" not in kept
    assert "idle" not in kept["taps"]["table tap other"]


def test_more_taps_that_started_nothing_than_taps_is_cut_to_the_taps() -> None:
    sent = summary()
    sent["taps"]["table tap other"]["idle"] = 99

    assert _kept(sent)["taps"]["table tap other"]["idle"] == 5


def _with_env(**more: object) -> dict:
    return summary(env={**summary()["env"], **more})


def test_isolated_is_kept_when_sent() -> None:
    env = _kept(_with_env(isolated=True))["env"]

    assert env["isolated"] is True
    assert _kept(_with_env(isolated=False))["env"]["isolated"] is False


def test_isolated_is_absent_when_not_sent() -> None:
    assert "isolated" not in _kept(summary())["env"]


def test_the_one_fallback_word_is_kept_when_sent_and_absent_when_not() -> None:
    assert _kept(_with_env(fallback="wasm_start_failed"))["env"]["fallback"] == (
        "wasm_start_failed"
    )
    assert "fallback" not in _kept(summary())["env"]


@pytest.mark.parametrize(
    "bad", ["WASM_START_FAILED", "wasm_start_failed ", "/join/ABCD", "", 1, True, None]
)
def test_any_other_fallback_is_dropped_and_the_summary_kept(bad: object) -> None:
    kept = _kept(_with_env(fallback=bad))

    assert "fallback" not in kept["env"]
    assert kept["taps"]


@pytest.mark.parametrize("name", ["path_kind", "path", "opened_from"])
def test_no_field_naming_the_link_a_page_was_opened_from_lands(name: str) -> None:
    kept = _kept(_with_env(**{name: "/join/ABCD"}))

    assert name not in kept["env"]
    assert "/join" not in json.dumps(kept)
    assert kept["taps"]


@pytest.mark.parametrize("bad", ["true", 1, 0, None, "yes", [True]])
def test_isolated_that_is_not_a_boolean_is_dropped(bad: object) -> None:
    assert "isolated" not in _kept(_with_env(isolated=bad))["env"]


def test_stalls_and_a_restart_are_kept_when_sent() -> None:
    kept = _kept(
        summary(stalls={"tasks": 2, "frames": 5, "worst": 4200.5}, restart="died")
    )

    assert kept["stalls"] == {"tasks": 2, "frames": 5, "worst": 4200.5}
    assert kept["restart"] == "died"


def test_a_summary_without_stalls_or_a_restart_has_neither() -> None:
    sent = summary()
    del sent["stalls"]
    kept = _kept(sent)

    assert "stalls" not in kept
    assert "restart" not in kept


def test_stalls_from_a_browser_without_long_tasks_keep_frames_and_worst() -> None:
    assert _kept(summary(stalls={"frames": 0, "worst": 0}))["stalls"] == {
        "frames": 0,
        "worst": 0.0,
    }


@pytest.mark.parametrize(
    "bad",
    [-1, 2.5, True, "3", None, float("nan"), float("inf"), MOST_STALLS + 1, [1]],
)
def test_a_stall_count_that_is_not_a_whole_number_in_bounds_is_dropped(
    bad: object,
) -> None:
    kept = _kept(summary(stalls={"tasks": bad, "frames": 3, "worst": 1500}))

    assert kept["stalls"] == {"frames": 3, "worst": 1500.0}
    assert kept["taps"]


def test_a_whole_number_sent_as_a_float_is_a_count() -> None:
    assert _kept(summary(stalls={"tasks": 3.0}))["stalls"] == {"tasks": 3}


def test_the_most_stalls_counted_is_kept() -> None:
    sent = {"tasks": MOST_STALLS, "frames": MOST_STALLS, "worst": 3_600_000}

    assert _kept(summary(stalls=sent))["stalls"] == {**sent, "worst": 3_600_000.0}


@pytest.mark.parametrize("bad", [-1, 3_600_001, "4200", True, float("nan"), None])
def test_a_worst_stall_that_is_not_a_time_is_dropped(bad: object) -> None:
    kept = _kept(summary(stalls={"tasks": 1, "frames": 1, "worst": bad}))

    assert kept["stalls"] == {"tasks": 1, "frames": 1}


@pytest.mark.parametrize("bad", [[], "stalls", 3, None, {}, {"worst": "x"}])
def test_stalls_that_are_not_an_object_of_numbers_are_dropped_and_the_summary_kept(
    bad: object,
) -> None:
    kept = _kept(summary(stalls=bad))

    assert "stalls" not in kept
    assert kept["taps"]


@pytest.mark.parametrize("secret", ["Ana", "K7QX9P"])
def test_no_other_key_lands_inside_stalls(secret: str) -> None:
    kept = _kept(summary(stalls={"frames": 1, "screen": secret, secret: 1}))

    assert kept["stalls"] == {"frames": 1}
    assert secret not in json.dumps(kept)


@pytest.mark.parametrize("word", ["died", "reloaded", "discarded"])
def test_each_restart_word_is_kept(word: str) -> None:
    assert _kept(summary(restart=word))["restart"] == word


@pytest.mark.parametrize(
    "bad", ["DIED", "died ", "crashed", "/join/ABCD", "", 1, True, None, ["died"]]
)
def test_any_other_restart_is_dropped_and_the_summary_kept(bad: object) -> None:
    kept = _kept(summary(restart=bad))

    assert "restart" not in kept
    assert kept["taps"]


@pytest.mark.parametrize(
    "commit", ["a" * 41, "faf62a1c" * 5 + "x", "faf62a1\n", "faf62a1 Ana"]
)
def test_a_commit_with_more_than_a_commit_in_it_is_left_blank(commit: str) -> None:
    assert _kept(summary(commit=commit))["commit"] == ""


def test_a_full_commit_is_kept() -> None:
    assert _kept(summary(commit="b" * 40))["commit"] == "b" * 40
