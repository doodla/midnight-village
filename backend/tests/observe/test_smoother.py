"""Is it smoother since a version (``tool/field_smoother.py``)? Read from what this server
answers (``smooth.py``), so a change on either side that would blind it fails here."""

from __future__ import annotations

import random
from typing import Any

from django.test import override_settings
from django.utils import timezone

import pytest
from rest_framework.test import APIClient

from apps.observe import smooth
from apps.observe.models import FieldSummary

from .summaries import summary
from .test_field_since_release import field_report

smoother = field_report.field_smoother
RELEASED = ["c" * 40, "b" * 40, "a" * 40]
KEY = "the-owners-key"


def lines(late: list[dict[str, Any]], version: str = "bbbbbbb") -> list[str]:
    return smoother.lines(late, version, released=lambda: RELEASED)


def sent(build: str, device: str, **screens: tuple[int, int]) -> None:
    frames = {
        name: {"frames": frames, "over_50": late, "over_100": 0, "worst": 90.0}
        for name, (frames, late) in screens.items()
    }
    FieldSummary.objects.create(
        received_at=timezone.now(),
        commit=build * 40,
        device=device,
        body=summary(frames=frames),
    )


@pytest.mark.django_db
def test_each_report_gives_one_number_per_screen_and_a_glimpse_none() -> None:
    sent("a", "android chrome", talk=(1000, 80), vote=(99, 99))
    sent("a", "android chrome", talk=(100, 1))
    sent("b", "android chrome", talk=(200, 1))
    sent("a", "iphone safari", vote=(100, 6), end=(60, 0))
    old = summary()
    del old["frames"]
    FieldSummary.objects.create(
        received_at=timezone.now(), commit="a" * 40, device="x", body=old
    )

    assert smooth.late_frames() == [
        {
            "commit": "aaaaaaa",
            "device": "android chrome",
            "late": {"talk": [[10, 1], [80, 80]]},
        },
        {"commit": "aaaaaaa", "device": "iphone safari", "late": {"vote": [[60, 6]]}},
        {
            "commit": "bbbbbbb",
            "device": "android chrome",
            "late": {"talk": [[5, 1]]},
        },
    ]


@pytest.mark.django_db
@override_settings(FIELD_REPORT_KEY=KEY)
def test_it_reads_a_server_and_says_which_phone_and_screen_got_smoother() -> None:
    for i in range(12):
        sent("a", "android chrome", talk=(1000, 90 + i), vote=(1000, 20 + i))
        sent("c", "android chrome", talk=(1000, 30 + i), vote=(1000, 20 + i))
        sent("c", "iphone safari", talk=(1000, 5))
    client = APIClient()
    url = "/api/observe/report/?part=late_frames"
    assert client.get(url).status_code == 404, "the owner's only"

    answer = client.get(url, headers={"X-Field-Report-Key": KEY}).json()

    assert list(answer) == ["late_frames"]
    assert lines(answer["late_frames"])[1:] == [
        "  android chrome:",
        "    smoother: talk 96, now 36 (12 reports before, 12 since)",
        "    no clear change: vote",
        "  iphone safari: too few reports, 10 before and 10 since needed",
        "  A hint: other friends' phones, another evening, or one phone that sent many "
        "reports can do this too.",
        "  No clear change does not mean that nothing got better.",
    ]


def pairs(shares: list[int]) -> list[list[int]]:
    """Games of 1,000 frames: the share is the count."""
    return [[n, n] for n in shares]


def late(build: str, talk: list[int]) -> dict[str, Any]:
    by = {"talk": pairs(talk)}
    return {"commit": build * 7, "device": "android chrome", "late": by}


@pytest.mark.django_db
@pytest.mark.parametrize("quick", [(400, 1600), (1600, 400)])
def test_more_or_fewer_quick_frames_alone_change_nothing(
    quick: tuple[int, int],
) -> None:
    """A longer talk whose clock ticks on, or a clock that ticks less often: the same
    slow frames among more, or fewer, quick ones."""
    for build, frames in zip("ac", quick, strict=True):
        for i in range(20):
            sent(build, "android chrome", talk=(frames, 16 + i % 8), vote=(300, 9))

    assert lines(smooth.late_frames())[1:3] == [
        "  android chrome:",
        "    no clear change: talk; vote",
    ]


@pytest.mark.django_db
def test_a_heavy_screen_opened_less_often_makes_no_phone_smoother() -> None:
    for i in range(20):
        sent("a", "android chrome", deck=(300, 90 + i), talk=(400, 16 + i % 8))
        sent("c", "android chrome", talk=(400, 16 + i % 8))

    said = lines(smooth.late_frames())

    assert not any("smoother" in line for line in said[1:])
    assert said[2:4] == ["    no clear change: talk", "    too few: deck"]


@pytest.mark.parametrize("times", [2, 0.5])
def test_a_shorter_or_longer_game_alone_changes_nothing(times: float) -> None:
    before = [[60 + i, 60 + i] for i in range(20)]
    since = [[54 + i, round((60 + i) * times)] for i in range(20)]
    assert smoother.verdict(before, since) == "no clear change"


def test_the_version_itself_is_since_and_the_worse_is_said() -> None:
    said = lines([late("b", [90] * 10), late("c", [80] * 5), late("a", [10] * 10)])
    assert said[2] == "    worse: talk 10, now 90 (10 reports before, 15 since)"
    assert said[3].startswith("  A hint: "), "also when only a screen changed"


@pytest.mark.parametrize(
    ("before", "since", "said"),
    [
        ([50] * 10, [20] * 9, "too few"),
        ([50] * 9, [20] * 10, "too few"),
        ([50] * 10, [20] * 10, "smoother"),
        ([24] * 10, [20] * 10, "no clear change"),  # clear, and nothing to feel
        ([50] * 5 + [20] * 5, [48] * 4 + [19] * 6, "no clear change"),
        # one dreadful phone before does not make the rest smoother
        ([900] * 3 + [20] * 9, [20] * 12, "no clear change"),
    ],
)
def test_what_is_called_smoother(
    before: list[int], since: list[int], said: str
) -> None:
    assert smoother.verdict(pairs(before), pairs(since)) == said


def test_a_version_or_build_git_does_not_know_is_said_not_guessed() -> None:
    assert "does not hold it" in lines([], version="fffffff")[0]
    assert lines([])[1:] == ["  no reports yet"]
    said = lines([late("f", [90] * 20), late("a", [90] * 10), late("b", [1] * 10)])
    assert "(10 reports before, 10 since)" in said[2]
    assert said[-1] == "  Left out, not in git's main here: fffffff"


def test_the_same_friends_on_an_unchanged_game_seldom_read_as_a_change() -> None:
    """Five phones, unlike each other by e^0.6, four games each on both sides."""
    rng = random.Random(7)  # noqa: S311 (seeded, not cryptographic)
    wrong = 0
    for _ in range(400):
        phones = [40 * 2.7 ** rng.gauss(0, 0.6) for _ in range(5)]
        a, b = (
            [round(p * 2.7 ** rng.gauss(0, 0.4)) for p in phones for _ in range(4)]
            for _ in "ab"
        )
        wrong += smoother.verdict(pairs(a), pairs(b)) != "no clear change"
    assert wrong <= 4, wrong
