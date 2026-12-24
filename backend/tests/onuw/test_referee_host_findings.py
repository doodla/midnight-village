"""The smallest repeats of what ``test_referee_host`` found. Each FAILS while its fault is there."""

import random

import pytest

from tests.onuw import test_referee_host as big
from tests.onuw.test_referee_host import make_table  # noqa: F401

pytestmark = [pytest.mark.integration, pytest.mark.uses_timers]


def table(make_table, period):  # noqa: F811
    t = make_table(random.Random("minimal"), 0)  # noqa: S311
    host, m = t.model.owner, t.model
    r = t.http(
        host,
        "patch",
        "core:lobby-detail",
        {"settings": {"host_handover_seconds": period}},
    )
    assert r.status_code == 200, r.data
    t.period = m.period = period
    t.check = lambda what: None  # judged below, by hand
    t.open(host, "lobby")
    guests = [t.person(), t.person()]
    for g in guests:
        assert t.http(g, "post", "core:lobby-join", {}).status_code == 200
        m.join(g, t.now)
        t.open(g, "lobby")
    return t, host, guests


def deal(t, host):
    r = t.http(host, "post", "onuw:game-start", {})
    assert r.status_code == 201, r.data
    t.game = str(r.data["game_id"])
    t.model.deal(t.game, t.now)


def finish(t, host):
    for _ in range(12):
        phase = big.Game.objects.get(id=t.game).phase
        if phase == "results":
            break
        route = {
            "night": "wave-advance",
            "discussion": "end-discussion",
            "voting": "reveal-votes",
        }[phase]
        r = t.http(
            host,
            "post",
            f"onuw:{route}",
            {"stage": big.current_stage(t.game)},
            code=False,
            game_id=t.game,
        )
        assert r.status_code == 200, r.data
    assert t.http(host, "post", "onuw:lobby-play-again", {}).status_code == 200


def socks(t, uid, scope):
    return [
        s for s in t.model.socks if s.uid == uid and s.scope == scope and s.end is None
    ]


def first_handover(t, host, most):
    """Seconds until the effective host is somebody else, or None."""
    began = t.now
    while t.now - began < most:
        if t.lobby().effective_host_id != host:
            return t.now - began
        t.advance(1.0)
    return None


def test_a_deal_does_not_cost_the_host_the_role(make_table):  # noqa: F811
    t, host, guests = table(make_table, 60)
    deal(t, host)
    for uid in (host, *guests):
        t.open(uid, t.game)
        t.close(socks(t, uid, "lobby")[0])
    t.advance(120)  # the last lobby socket is now two minutes old; the game's is open
    old = t.game
    finish(t, host)
    assert t.lobby().effective_host_id == host
    deal(t, host)
    assert socks(t, host, old)
    t.open(guests[0], t.game)
    after = first_handover(t, host, 200)
    assert after is None or after >= 55, (
        f"the host dealt, and lost the role {after:.1f} s later; the setting is 60 s"
    )


@pytest.mark.parametrize("old, new", [(120, 20), (600, 60), (0, 20)])
def test_a_changed_period_counts_at_once(make_table, old, new):  # noqa: F811
    t, host, _guests = table(make_table, old)
    t.close(socks(t, host, "lobby")[0])
    t.advance(5)
    r = t.http(
        host, "patch", "core:lobby-detail", {"settings": {"host_handover_seconds": new}}
    )
    assert r.status_code == 200, r.data
    after = first_handover(t, host, 900)
    assert after is not None and after < new + 5, (
        f"set from {old} to {new} s; handed over after {after}"
    )
