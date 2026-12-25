"""The live headers say nothing about other players' hidden play: ``Server-Timing``,
and ``Server-Now``, the time the request arrived.

The rule: nothing in an answer, body or header, may vary with game state the caller
cannot see. The host's answers are compared under two games that differ only in
what the Doppelganger (another seat) did in window 1: she copies the Seer and looks
at a card, or she copies a Villager and does nothing. With the header's detail on,
the host's "move on" in window 1 makes one more round trip in the first game (her
follow-up is written), so the counts would tell; live (detail off) every answer the
host gets must carry the same header but for the rounded time.

``Server-Now`` is held to the same two games with a clock that every query moves on:
the first game's longer work ends later, and the header must not say so.
"""

from __future__ import annotations

import re
from typing import Any

from django.db import connection
from django.test import override_settings

import pytest

from apps.core import server_timing
from apps.core.models import ScheduledTimer
from tests.contract.recorder import START, Recording, Table, recording

pytestmark = [pytest.mark.django_db, pytest.mark.uses_timers]

NAMES = ["Ana", "Ben", "Cleo", "Dev", "Esme"]
DEALT = {
    "Ana": "Villager",
    "Ben": "Doppelganger",
    "Cleo": "Seer",
    "Dev": "Werewolf",
    "Esme": "Robber",
}
CENTRE = ["Villager", "Troublemaker", "Insomniac"]
ME = "/onuw/games/{game_id}/me/"
ACTION = "/onuw/games/{game_id}/action/"
ADVANCE = "/onuw/games/{game_id}/advance-wave/"
READY = "/onuw/games/{game_id}/ready/"
VOTE = "/onuw/games/{game_id}/vote/"


class HostsHeaders(Table):
    """A table that keeps every header the host (Ana) is answered with."""

    seen: list[tuple[str, str]]
    chooses: list[tuple[str, str]]

    def request(self, method: str, who: str, path: str, *args: Any, **kw: Any):
        status, body = super().request(method, who, path, *args, **kw)
        header = self.last_response["Server-Timing"]
        if who == "Ana":
            self.seen.append((f"{method} {path}", header))
        if path == ACTION:
            self.chooses.append((who, header))
        return status, body


class SlowWork(HostsHeaders):
    """The clock is held when a request arrives, each query of its work takes
    ``QUERY_SECONDS`` on it, and the next request arrives at a time of its own."""

    QUERY_SECONDS = 0.3
    told: list[tuple[str, str]]  # the host's requests and their Server-Now
    ended: list[float]  # how long after the arrival each one's work ended

    def request(self, method: str, who: str, path: str, *args: Any, **kw: Any):
        arrived = self.clock.now

        def slow(execute: Any, *query: Any) -> Any:
            if server_timing.waited() is not None:  # the server's work, not the test's
                self.clock.advance(self.QUERY_SECONDS)
            return execute(*query)

        with connection.execute_wrapper(slow):
            status, body = super().request(method, who, path, *args, **kw)
        if who == "Ana":
            self.told.append((f"{method} {path}", self.last_response["Server-Now"]))
            self.ended.append((self.clock.now - arrived).total_seconds())
        self.clock.now = arrived
        return status, body


def _choose(t: Table, who: str, picks: list[dict[str, Any]]) -> None:
    t.call("POST", who, ACTION, {"action_type": "choose", "picks": picks})


def _player(t: Table, name: str) -> dict[str, Any]:
    return {"player_id": t.pid(name)}


def _game[T: HostsHeaders](run: Recording, copies: str, table: type[T]) -> T:
    """One game; the Doppelganger copies ``copies``'s card. The table, played."""
    t = table(
        run.recorder,
        run.clock,
        run.layer,
        run.capture_on_commit,
        run.game_ids,
        next(run.codes),
    )
    t.seen = []
    t.chooses = []
    if isinstance(t, SlowWork):
        t.told, t.ended = [], []
    for name in NAMES:
        t.guest(name)
    t.call("POST", "Ana", "/lobbies/", {"game_type": "onuw", "defaults": "v2"})
    for name in NAMES[1:]:
        t.clock.advance(30)
        t.call("POST", name, "/lobbies/{code}/join/")
    deck: dict[str, int] = {}
    for role in [*DEALT.values(), *CENTRE]:
        deck[role] = deck.get(role, 0) + 1
    t.call(
        "PATCH",
        "Ana",
        "/lobbies/{code}/",
        {"settings": {"deck": "custom", "roles": deck}},
    )
    t.clock.advance(30)
    t.start(DEALT, CENTRE)
    for name in NAMES:
        t.connect(name)
    for name in NAMES:  # the host is not the last to look
        t.call("POST", name, READY, {"ready": True})

    # Window 1: only the Doppelganger acts; the host moves the night on.
    t.call("GET", "Ana", ME)
    _choose(t, "Ben", [_player(t, copies)])
    if copies == "Cleo":  # as the Seer she also looks at a card
        _choose(t, "Ben", [_player(t, "Dev")])
    t.call("GET", "Ana", ME)
    t.call("POST", "Ana", ADVANCE)

    # Window 2: every phone with a choice chooses; the host moves it on too.
    t.call("GET", "Ana", ME)
    _choose(t, "Ana", [])
    _choose(t, "Cleo", [_player(t, "Dev")])
    _choose(t, "Esme", [_player(t, "Dev")])
    _choose(t, "Dev", [{"center_index": 0}])
    if ScheduledTimer.objects.filter(key=f"{t.game_id}:wave:2").exists():
        t.call("POST", "Ana", ADVANCE)

    # The talk and the vote.
    t.call("GET", "Ana", ME)
    for name in NAMES:
        t.call("POST", name, READY, {"ready": True})
    t.call("GET", "Ana", ME)
    for index, name in enumerate(NAMES):
        target = t.pid(NAMES[(index + 1) % len(NAMES)])
        t.call("POST", name, VOTE, {"target_player_id": target, "lock": True})
    t.call("GET", "Ana", "/onuw/games/{game_id}/results/")
    return t


def _host_headers(run: Recording, copies: str) -> list[tuple[str, str]]:
    t = _game(run, copies, HostsHeaders)
    _CHOOSES[copies] = t.chooses
    return t.seen


# Every choose's header of the last game played per copy: (who sent it, header).
_CHOOSES: dict[str, list[tuple[str, str]]] = {}


def _without_times(seen: list[tuple[str, str]]) -> list[tuple[str, str]]:
    return [(what, re.sub(r"dur=[0-9.]+", "dur=?", header)) for what, header in seen]


def _played(capture: Any, *, detail: bool) -> tuple[list, list]:
    with override_settings(SERVER_TIMING_DETAIL=detail), recording(capture) as run:
        return _host_headers(run, "Cleo"), _host_headers(run, "Ana")


def test_the_hosts_live_headers_are_the_same_whatever_the_doppelganger_did(
    django_capture_on_commit_callbacks: Any,
) -> None:
    looked, idle = _played(django_capture_on_commit_callbacks, detail=False)

    assert _without_times(looked) == _without_times(idle)
    for _, header in looked + idle:
        assert "desc=" not in header
        total = float(header.rsplit("total;dur=", 1)[1])
        assert total % 50 == 0


def test_a_result_given_at_the_choose_does_not_show_in_the_live_header(
    django_capture_on_commit_callbacks: Any,
) -> None:
    """The Seer and the Robber are answered with what they learned at once; the
    Villager's and the Werewolf's chooses learn nothing. Live, every window-2
    choose carries the same header but for the rounded time, whatever it gave."""
    _played(django_capture_on_commit_callbacks, detail=False)

    window_two = [
        (who, re.sub(r"dur=[0-9.]+", "dur=?", header))
        for who, header in _CHOOSES["Cleo"]
        if who != "Ben"  # the Doppelganger's window-1 chooses
    ]
    assert {who for who, _ in window_two} == {"Ana", "Cleo", "Esme", "Dev"}
    assert len({header for _, header in window_two}) == 1


def test_with_detail_the_hosts_move_on_would_tell_what_she_did(
    django_capture_on_commit_callbacks: Any,
) -> None:
    """The case above is a real one: the counts the live header leaves out differ."""
    looked, idle = _played(django_capture_on_commit_callbacks, detail=True)

    assert [what for what, _ in looked] == [what for what, _ in idle]
    assert _without_times(looked) != _without_times(idle)


def test_the_time_told_is_the_arrival_whatever_the_work_then_took(
    django_capture_on_commit_callbacks: Any,
) -> None:
    with recording(django_capture_on_commit_callbacks) as run:
        looked = _game(run, "Cleo", SlowWork)
        run.clock.now = START
        idle = _game(run, "Ana", SlowWork)

    assert looked.ended != idle.ended  # the case is a real one: her play costs time
    assert looked.told == idle.told
