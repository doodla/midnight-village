"""Seeded tables whose phones come, go, die, leave and rejoin: the host after every step against
``referee_host_model``. HOST_SEED / HOST_RUNS / HOST_STEPS choose them."""

import json
import logging
import os
import random
import time
from contextlib import contextmanager
from datetime import datetime, timedelta
from typing import Any
from unittest.mock import patch

from django.db import transaction
from django.db.models import DateTimeField, F
from django.urls import reverse
from django.utils import timezone

import pytest
from rest_framework.test import APIClient

from apps.core import practice as core_practice
from apps.core import timers
from apps.core.consumers import LobbyConsumer
from apps.core.models import Lobby, LobbyMember, LobbySocket, ScheduledTimer, User
from apps.onuw import groups  # noqa: F401
from apps.onuw.consumers import GameConsumer
from apps.onuw.models import Game, PlayerRole, SocketPresence
from tests.onuw.referee_host_model import HostModel, RuleError
from tests.onuw.stages import current_stage

pytestmark = [pytest.mark.integration, pytest.mark.uses_timers]
FIRST = int(os.environ.get("HOST_SEED", "1"))
RUNS = int(os.environ.get("HOST_RUNS", "10"))
STEPS = int(os.environ.get("HOST_STEPS", "60"))
TIMED = [
    Lobby,
    LobbyMember,
    LobbySocket,
    ScheduledTimer,
    Game,
    PlayerRole,
    SocketPresence,
]
FIELDS = {
    m: [f.name for f in m._meta.fields if isinstance(f, DateTimeField)] for m in TIMED
}
STATS = {}


def older(value, dt):
    """Every moment written inside a JSON value, moved back."""
    if isinstance(value, dict):
        return {k: older(v, dt) for k, v in value.items()}
    if isinstance(value, list):
        return [older(v, dt) for v in value]
    if isinstance(value, str) and len(value) > 18 and value[4] == "-":
        return (datetime.fromisoformat(value) - timedelta(seconds=dt)).isoformat()
    return value


def raw(cls, name):
    made = cls.__dict__[name]
    return getattr(made, "func", made)


class Loud(logging.Handler):
    def __init__(self):
        super().__init__(logging.ERROR)
        self.said = []

    def emit(self, record):
        self.said.append(self.format(record))


class Table:
    def __init__(self, capture, rng, seed):
        self.capture, self.rng, self.seed = capture, rng, seed
        self.moved, self.began = (
            0.0,
            time.time(),
        )  # the tables' clock: what was skipped and what really passed
        self.events, self.log = [], []
        self.users, self.live, self.stray = {}, {}, []
        self.made = 0
        self.client = APIClient()
        self.loud = Loud()
        self.period = rng.choice([60, 60, 60, 20, 90, 5, 200])
        self.practices = rng.random() < 0.4
        owner = self.person()
        self.settings = {
            "deck": "auto", "deck_chip": rng.choice(["simple", "classic", "chaos"]),
            "card_look_seconds": rng.choice([0, 30, 90]),
            "night_wave_seconds": rng.choice([30, 60, 120]),
            "discussion_seconds": rng.choice([60, 180, 600]),
            "voting_seconds": rng.choice([60, 120, 300]),
            "host_handover_seconds": self.period,
        }  # fmt: skip
        if rng.random() < 0.3:
            del self.settings["host_handover_seconds"]
            self.period = 60
        r = self.http(
            owner,
            "post",
            "core:lobby-list",
            {"game_type": "onuw", "settings": self.settings},
            code=None,
        )
        assert r.status_code == 201, r.data
        self.code = r.data["code"]
        self.pk = Lobby.objects.get(code=self.code).pk
        self.model = HostModel(owner, self.period, 0.0)
        self.game = None
        self.rev = 0
        self.waited = 0

    # -- plumbing
    @contextmanager
    def committed(self):
        layer = type(
            "L", (), {"group_send": lambda _s, g, e: self.events.append((g, e))}
        )()
        with (
            patch("apps.core.effects.get_channel_layer", return_value=layer),
            patch("apps.core.effects.async_to_sync", side_effect=lambda f: f),
            self.capture(execute=True),
        ):
            yield

    def person(self):
        self.made += 1
        u = User.objects.create_user(
            username=f"h{self.seed}-{self.made}",
            display_name=f"H{self.made}",
            is_guest=True,
        )
        self.users[u.id] = u
        return u.id

    def http(self, who, method, route, body=None, *, code=True, **kw):
        if code:
            kw["code"] = self.code
        self.client.force_authenticate(user=self.users[who])
        with self.committed():
            return getattr(self.client, method)(
                reverse(route, kwargs=kw), body, format="json"
            )

    def note(self, text):
        self.log.append(f"{self.now:7.1f} {text}")

    def lobby(self):
        return Lobby.objects.filter(pk=self.pk).first()

    # -- time
    @property
    def now(self):
        return self.moved + time.time() - self.began

    def shift(self, dt):
        self.moved += dt
        back = timedelta(seconds=dt)
        for m, names in FIELDS.items():
            m.objects.update(**{n: F(n) - back for n in names})
        for pr in PlayerRole.objects.exclude(asked={}):
            PlayerRole.objects.filter(pk=pr.pk).update(asked=older(pr.asked, dt))

    def advance(self, seconds):
        end = self.now + seconds
        guard = 0
        while True:
            guard += 1
            assert guard < 5000, "timers go round and round"
            nxt = ScheduledTimer.objects.order_by("due_at", "id").first()
            due = (nxt.due_at - timezone.now()).total_seconds() if nxt else 1e9
            beat = (
                min((s.next for s in self.model.socks if s.end is None), default=1e9)
                - self.now
            )
            step = max(0.0, min(due, beat, end - self.now))
            if step > 0:
                self.shift(step)
            if min(due, beat) > step + 1e-6:
                break
            if beat <= due:
                s = min(
                    (s for s in self.model.socks if s.end is None), key=lambda s: s.next
                )
                s.next += 15.0
                with self.committed():
                    cls = type(s.consumer)
                    came = s.consumer._beat_work()
                    if cls is GameConsumer and came:
                        self.report(s.consumer)
                s.seen = self.now
                self.check(f"beat of {s.uid} on {s.scope}")
            elif nxt:
                with self.committed():
                    timers.fire(nxt.key, nxt.token)
                self.check(f"timer {nxt.key}")

    def report(self, c):
        from apps.onuw import services

        services.report_game_presence(c.game_id, c.user_id, True)

    # -- sockets
    def open(self, uid, scope):
        lobby = scope == "lobby"
        c: Any = LobbyConsumer() if lobby else GameConsumer()
        c.scope = {
            "user": self.users[uid],
            "query_string": b"",
            "url_route": {"kwargs": {}},
        }
        self.made += 1
        c.channel_name = f"ch.{self.seed}.{self.made}"
        if lobby:
            c.lobby_code = self.code
            if not raw(LobbyConsumer, "_check_lobby_membership")(c, self.code, uid):
                return
        else:
            c.game_id, c.user_id = scope, uid
            if not raw(GameConsumer, "_is_player")(c, scope, uid):
                return
        with self.committed():
            if lobby:
                raw(LobbyConsumer, "_count_connection")(c, True)
            else:
                raw(GameConsumer, "_register_presence")(c)
        s = self.model.open(uid, scope, self.now)
        s.consumer, s.next = c, self.now + 15.0
        self.note(f"{uid} opens {scope}")
        self.check(f"{uid} opens {scope}")

    def close(self, s):
        with self.committed():
            if s.scope == "lobby":
                raw(LobbyConsumer, "_count_connection")(s.consumer, False)
            else:
                raw(GameConsumer, "_unregister_presence")(s.consumer)
        self.model.close(s, self.now)
        self.note(f"{s.uid} closes {s.scope}")
        self.check(f"{s.uid} closes {s.scope}")

    # -- the judge
    def check(self, what):
        m = self.model
        lobby = self.lobby()
        told = [(g, e) for g, e in self.events if e["type"] == "host.changed"]
        self.events.clear()
        assert not self.loud.said, self.say(what, self.loud.said[0])
        if lobby is None:
            assert m.members == [], self.say(what, "the table is gone")
            return
        groups_ = [f"lobby_{self.code}"] + ([f"game_{m.game}"] if m.game else [])
        by = {g: [e for gg, e in told if gg == g] for g in groups_}
        assert {g for g, _ in told} <= set(groups_), self.say(
            what, f"told elsewhere: {told}"
        )
        assert all(by[g] == by[groups_[0]] for g in groups_), self.say(
            what, f"groups told differently: {told}"
        )
        for e in by[groups_[0]]:
            assert e["rev"] > self.rev, self.say(
                what, f"rev did not rise: {e} after {self.rev}"
            )
            self.rev = e["rev"]
            assert e["rev"] <= lobby.rev
            assert e["host_name"] == self.users[e["host_id"]].display_name, self.say(
                what, str(e)
            )
            assert e["reason"] in ("handover", "returned", "transferred")
            got = (e["host_id"], e["original_host_id"], e["reason"])
            STATS[e["reason"]] = STATS.get(e["reason"], 0) + 1
            if m.told:
                want = m.told.pop(0)
                assert got == want, self.say(what, f"told {got}, the rules say {want}")
                continue
            assert e["reason"] == "handover", self.say(
                what, f"told {got} for no reason"
            )
            assert e["original_host_id"] == m.owner, self.say(what, str(got))
            try:
                m.handed(e["host_id"], self.now, what)
            except RuleError as wrong:
                raise AssertionError(self.say(what, str(wrong))) from None
            self.note(f"-> {e['host_id']} takes over")
        assert not m.told, self.say(what, f"never told: {m.told}")
        got = (lobby.host_id, lobby.acting_host_id)
        assert got == (m.owner, m.acting), self.say(
            what, f"owner, acting {got}, the rules say {(m.owner, m.acting)}"
        )
        late = m.overdue(self.now)
        assert late is None, self.say(what, f"NOT PASSED ON: {late}")

    def say(self, what, why):
        lines = "\n".join(self.log[-45:])
        return f"seed {self.seed} at {self.now:.1f} [{what}]: {why}\n{lines}"

    BUTTONS = (
        ("patch", "core:lobby-detail", {"settings": {"deck_chip": "simple"}}, "lobby"),
        ("post", "core:lobby-practice", {"on": True}, "lobby"),
        ("post", "onuw:game-start", {}, "lobby"),
        ("post", "onuw:lobby-play-again", {}, "lobby"),
        ("post", "onuw:wave-advance", None, "game"),
        ("post", "onuw:end-discussion", None, "game"),
        ("post", "onuw:reveal-votes", None, "game"),
    )

    def buttons(self):
        """Everybody tries every host-only action (each undone): one person may, the rest get 403."""
        host = self.model.host()
        everyone = [
            *[m for m in self.model.members if m not in self.model.practice],
            *self.stray,
        ]
        if self.game:
            stage = current_stage(self.game)
        for method, route, body, kind in self.BUTTONS:
            if kind == "game" and not self.game:
                continue
            for who in everyone:
                kw = {"code": self.code} if kind == "lobby" else {"game_id": self.game}
                self.client.force_authenticate(user=self.users[who])
                with transaction.atomic():
                    r = getattr(self.client, method)(
                        reverse(route, kwargs=kw),
                        {"stage": stage} if body is None else body,
                        format="json",
                    )
                    transaction.set_rollback(True)
                self.count(f"{route}:{r.status_code}")
                assert (r.status_code != 403) == (who == host), self.say(
                    "buttons",
                    f"{who} {method} {route}: {r.status_code} {getattr(r, 'data', '')}; the host is {host}",
                )
        for who in self.rng.sample(self.model.members, 1):
            if who in self.model.practice:
                continue
            body = self.http(who, "get", "core:lobby-detail").data
            assert body["host"]["id"] == host, self.say("read", str(body["host"]))
            assert body["original_host_id"] == self.model.owner
            assert body["is_acting_host"] is (self.model.acting is not None)
            self.check("a read")

    def count(self, key):
        STATS[key] = STATS.get(key, 0) + 1

    # -- what people do
    def step(self):
        rng, m = self.rng, self.model
        lobby = self.lobby()
        people = [u for u in m.members if u not in m.practice]
        open_ = [s for s in m.socks if s.end is None]
        kinds = {
            "wait": 6, "long": 3, "open": 8, "close": 6, "die": 4, "leave": 1.2, "join": 3,
            "hostgone": 3, "ownerback": 1.5, "press": 4, "all gone": 0.4, "play": 2, "practice": 0.6 if self.practices else 0,
            "period": 0.5, "read": 1,
        }  # fmt: skip
        kind = rng.choices(list(kinds), list(kinds.values()))[0]
        scopes = ["lobby"] + ([self.game] * 2 if self.game else [])
        if kind == "wait":
            self.advance(rng.uniform(0.5, 25))
        elif kind == "long":
            self.advance(rng.uniform(25, self.period * 1.5 + 60))
        elif kind == "open":
            old = [g for g in self.live if g != self.game]
            scope = (
                rng.choice(old) if old and rng.random() < 0.1 else rng.choice(scopes)
            )
            pool = people + (self.stray if scope != "lobby" else [])
            self.open(rng.choice(pool), scope)
        elif kind == "close" and open_:
            self.close(rng.choice(open_))
        elif kind == "die" and open_:
            s = rng.choice(open_)
            m.die(s, self.now)
            self.note(f"{s.uid} dies on {s.scope}")
        elif kind in ("hostgone", "all gone"):
            who = {m.host()} if kind == "hostgone" else set(people)
            quiet = rng.random() < 0.5
            for s in [s for s in open_ if s.uid in who]:
                if quiet:
                    m.die(s, self.now)
                    self.note(f"{s.uid} dies on {s.scope}")
                else:
                    self.close(s)
        elif kind == "ownerback":
            self.open(m.owner, rng.choice(scopes))
        elif kind == "leave":
            who = rng.choice([*people, m.host()])
            if len(people) == 1 and rng.random() < 0.9:
                return
            r = self.http(who, "post", "core:lobby-leave")
            if lobby.status == "in_game" and who == m.owner:
                assert r.status_code == 409, r.data
                self.check("the owner may not leave a game")
                return
            assert r.status_code == 200, self.say("leave", str(r.data))
            after = self.lobby()
            self.stray.append(who)
            self.note(f"{who} leaves")
            if (
                m.leave(
                    who,
                    self.now,
                    (after.host_id, after.acting_host_id) if after else None,
                )
                == "deleted"
            ):
                m.members = []
                assert after is None, self.say(
                    "leave", "the last person left and the table is still there"
                )
                self.count("deleted")
            self.check(f"{who} leaves")
            if self.rng.random() < 0.6:
                for s in [
                    s
                    for s in m.socks
                    if s.uid == who and s.scope == "lobby" and s.end is None
                ]:
                    self.close(s)
        elif kind == "join" and lobby.status == "waiting" and len(m.members) < 9:
            who = (
                self.stray.pop(rng.randrange(len(self.stray)))
                if self.stray and rng.random() < 0.6
                else self.person()
            )
            r = self.http(who, "post", "core:lobby-join", {})
            assert r.status_code == 200, self.say("join", str(r.data))
            m.join(who, self.now)
            self.note(f"{who} joins")
            self.check(f"{who} joins")
            if rng.random() < 0.85:
                self.open(who, "lobby")
        elif kind == "practice" and lobby.status == "waiting":
            r = self.http(
                m.host(),
                "post",
                "core:lobby-practice",
                {"count": rng.randint(0, min(3, 10 - len(people)))},
            )
            assert r.status_code == 200, self.say("practice", str(r.data))
            now = {
                x.user_id for x in LobbyMember.objects.filter(lobby_id=self.pk).select_related("user")
                if core_practice.USERNAME_PREFIX in x.user.username
            }  # fmt: skip
            for x in m.practice - now:
                m.members.remove(x)
            for x in now - m.practice:
                m.members.append(x)
            m.practice = now
            self.note(f"practice players {len(now)}")
            self.check("practice")
        elif kind == "period" and lobby.status == "waiting":
            self.period = rng.choice([0, 20, 60, 120])
            r = self.http(
                m.host(),
                "patch",
                "core:lobby-detail",
                {"settings": {"host_handover_seconds": self.period}},
            )
            assert r.status_code == 200, self.say("period", str(r.data))
            m.period = self.period
            m.wait = {}
            self.note(f"period {self.period}")
            self.check(f"period {self.period}")
        elif kind == "press":
            self.press(lobby)
        elif kind == "play" and self.game:
            self.player_acts()
        elif kind == "read" and self.game:
            who = rng.choice(people + self.stray)
            r = self.http(who, "get", "onuw:game-me", code=False, game_id=self.game)
            assert r.status_code in (200, 403), r.data
            self.check("reads /me/")

    def press(self, lobby):
        """The host's button of this moment, by whoever is host."""
        m, rng = self.model, self.rng
        host = m.host()
        if lobby.status == "waiting":
            while len(m.members) < 3:
                who = self.person()
                assert self.http(who, "post", "core:lobby-join", {}).status_code == 200
                m.join(who, self.now)
                self.check("joins")
                self.open(who, "lobby")
            if len(m.members) > 10:
                return
            host = m.host()
            r = self.http(host, "post", "onuw:game-start", {})
            assert r.status_code == 201, self.say("start", str(r.data))
            self.game = str(r.data["game_id"])
            self.live[self.game] = True
            m.deal(self.game, self.now)
            self.note(f"{host} deals {self.game[:6]}")
            self.count("deals")
            self.check("the deal")
            for uid in [u for u in m.members if u not in m.practice]:
                if rng.random() < 0.85 and any(
                    s.uid == uid and s.end is None for s in m.socks
                ):
                    self.open(uid, self.game)
                if rng.random() < 0.8:
                    for s in [
                        s
                        for s in m.socks
                        if s.uid == uid and s.scope != self.game and s.end is None
                    ]:
                        self.close(s)
            return
        stage = current_stage(self.game)
        phase = Game.objects.get(id=self.game).phase
        if phase == "results":
            r = self.http(host, "post", "onuw:lobby-play-again", {})
            assert r.status_code == 200, self.say("again", str(r.data))
            self.note(f"{host} play again")
            self.check("play again")
            return
        route = {
            "night": "wave-advance",
            "discussion": "end-discussion",
            "voting": "reveal-votes",
        }[phase]
        r = self.http(
            host,
            "post",
            f"onuw:{route}",
            {"stage": stage},
            code=False,
            game_id=self.game,
        )
        assert r.status_code == 200, self.say(route, f"{r.status_code} {r.data}")
        self.count(route)
        self.note(f"{host} {route}")
        self.check(route)

    def player_acts(self):
        game = Game.objects.get(id=self.game)
        uid = self.rng.choice(list(game.player_roles.values_list("user_id", flat=True)))
        if uid not in self.users or game.phase == "results":
            return
        stage = current_stage(self.game)
        if game.phase == "voting":
            others = [
                x
                for x in game.player_roles.values_list("user_id", flat=True)
                if x != uid
            ]
            self.http(uid, "post", "onuw:vote", {"target_player_id": self.rng.choice(others), "lock": True, "stage": stage},
                      code=False, game_id=self.game)  # fmt: skip
        else:
            self.http(
                uid,
                "post",
                "onuw:ready",
                {"ready": True, "stage": stage},
                code=False,
                game_id=self.game,
            )
        self.check(f"{uid} plays")


@pytest.fixture
def make_table(db, django_capture_on_commit_callbacks):
    def token_of(key):
        return (
            ScheduledTimer.objects.filter(key=key)
            .values_list("token", flat=True)
            .first()
        )

    tables = []
    with (
        patch("apps.core.timers._arm"),
        patch("apps.core.timers._live_token", side_effect=token_of),
        patch("apps.core.timers.release_connections"),
    ):

        def make(rng, seed):
            t = Table(django_capture_on_commit_callbacks, rng, seed)
            logging.getLogger("apps").addHandler(t.loud)
            tables.append(t)
            return t

        yield make
    for t in tables:
        logging.getLogger("apps").removeHandler(t.loud)


@pytest.mark.timeout(0)
@pytest.mark.parametrize("seed", range(FIRST, FIRST + RUNS))
def test_the_host_goes_by_the_rules(make_table, seed):
    rng = random.Random(f"host{seed}")  # noqa: S311
    t = make_table(rng, seed)
    t.check("the start")
    if rng.random() < 0.9:
        t.open(t.model.owner, "lobby")
    for _ in range(rng.randint(2, 5)):
        who = t.person()
        assert t.http(who, "post", "core:lobby-join", {}).status_code == 200
        t.model.join(who, t.now)
        t.check("joins")
        if rng.random() < 0.95:
            t.open(who, "lobby")
    before = None
    for k in range(STEPS):
        t.step()
        if not t.model.members:
            break
        if t.model.host() != before or k % 7 == 0:
            before = t.model.host()
            t.buttons()
    for k, v in t.model.ways.items():
        STATS[f"order:{k}"] = STATS.get(f"order:{k}", 0) + v
    if os.environ.get("HOST_LOG"):
        print("\n".join(t.log))  # noqa: T201
    out = os.environ.get("HOST_STATS")
    if out:
        with open(f"{out}.{os.getpid()}", "w") as f:
            json.dump(STATS, f)
