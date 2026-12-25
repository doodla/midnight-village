"""ROUGH, a trial: random tables played by phones that misbehave, every answer and event compared with
the contract's shapes and with what its reader may know. DREAM_MORE=1 adds two things of the network
and the server: another request gets in at the same moment, and messages that cannot be sent."""

import json
import os
import random
import re
from collections import Counter
from contextlib import contextmanager, nullcontext
from pathlib import Path
from unittest.mock import patch

from django.db.transaction import Atomic
from django.test import override_settings

import pytest

from apps.core import timers
from apps.core.consumers import LobbyConsumer
from apps.core.models import Lobby, LobbyMember, ScheduledTimer
from apps.onuw import repair
from apps.onuw.consumers import GameConsumer
from apps.onuw.engine.roles import ROLE_REGISTRY
from apps.onuw.groups import game_group, player_group
from apps.onuw.models import Game, Phase, PlayerRole
from apps.onuw.protocol import stage_name, stage_token
from tests.contract.recorder import RecordingLayer, Table, client_event, recording
from tests.onuw.test_referee_games import deal, random_picks

pytestmark = [pytest.mark.integration, pytest.mark.django_db, pytest.mark.uses_timers]
FIRST, GAMES = (
    int(os.environ.get("DREAM_SEED", "1")),
    int(os.environ.get("DREAM_GAMES", "40")),
)
MORE = os.environ.get("DREAM_MORE") == "1"
SAMPLES = Path(__file__).resolve().parents[3] / "contract_samples"
ROLE = re.compile(r"\b(" + "|".join(ROLE_REGISTRY) + r")\b", re.I)
GAME, LOBBY = "/onuw/games/{game_id}/", "/lobbies/{code}/"
STALE, BEAT = 40, 15
NULL_OK = ("vote_target_id",)  # gaps in the samples: nobody in them fails to vote


# -- shapes, learned from the committed samples ------------------------------------------------
def key_of(key):
    return (
        "#" if key.lstrip("-").isdigit() else "<role>" if key in ROLE_REGISTRY else key
    )


def learn(node, value):
    kind = type(value).__name__
    if isinstance(value, dict):
        keys = {key_of(k) for k in value}
        node["always"] = node["always"] & keys if "always" in node else keys
        for k, v in value.items():
            learn(
                node.setdefault("keys", {}).setdefault(key_of(k), {"types": set()}), v
            )
    if isinstance(value, list):
        for v in value:
            learn(node.setdefault("items", {"types": set()}), v)
    node["types"].add(kind)


def misfit(node, value, where="body"):
    if (value is None and node["types"]) or node["types"] <= {"NoneType"}:
        # rough: a sample that is only ever null, or never null, proves little about null
        return (
            None
            if "NoneType" in node["types"]
            or not node["types"]
            or where.endswith(NULL_OK)
            else f"{where} is null, no sample is"
        )
    if (kind := type(value).__name__) not in node["types"]:
        return f"{where} is {kind}, the samples have {sorted(node['types'])}"
    if where.endswith(
        (
            "revealed_info",
            "night_action_data",
            "night_actions_log[]",
            "night_timeline.steps[]",
        )
    ):
        return None  # one shape per role; the samples hold a few
    if isinstance(value, dict):
        keys = {key_of(k) for k in value}
        if missing := node.get("always", set()) - keys - {"#", "<role>"}:
            return f"{where} lacks {sorted(missing)}"
        for k, v in value.items():
            if where.endswith(("settings", "shapes[]")) and key_of(k) not in node.get(
                "keys", {}
            ):
                continue  # a table's settings hold only what was set
            if key_of(k) not in node.get("keys", {}):
                return f"{where} has {k}, which no sample has"
            if wrong := misfit(node["keys"][key_of(k)], v, f"{where}.{key_of(k)}"):
                return wrong
    if isinstance(value, list) and "items" in node:
        for v in value:
            if wrong := misfit(node["items"], v, f"{where}[]"):
                return wrong
    return None


def learned():
    shapes, codes = {}, set()
    for s in json.loads((SAMPLES / "index.json").read_text())["samples"]:
        body = json.loads((SAMPLES / f"{s['name']}.json").read_text())
        if s["kind"] == "ws":
            learn(shapes.setdefault((s["socket"], s["type"]), {"types": set()}), body)
        elif s["kind"] == "http" and s["status"] < 400:
            learn(shapes.setdefault((s["method"], s["path"]), {"types": set()}), body)
        elif s["kind"] == "http" and isinstance(body, dict):
            codes.add(body.get("code"))
    return shapes, codes


SHAPES, CODES = learned()


class Evening(Table):
    def set_up(self, seed):
        self.rng = random.Random(seed)  # noqa: S311 (seeded, not cryptographic)
        self.seed, self.story = seed, []
        self.heard, self.due, self.nested, self.bag, self.tap = 0, {}, False, [], 1000
        self.over = False
        dealt, center = deal(self.rng)
        self.dealt, self.center = (
            [c.capitalize() for c in dealt],
            [c.capitalize() for c in center],
        )
        self.names = [f"P{i}" for i in range(len(dealt))]
        return self

    def check(self, kind, ok, what):
        assert ok, (
            f"{kind}: {what}\n  seed {self.seed}, dealt {self.dealt} center {self.center}\n  "
            + "\n  ".join(self.story[-14:])
        )

    # -- every answer and every event ----------------------------------------------------------
    def request(
        self, method, who, path, body=None, *, debug=False, bearer=None, **fill
    ):
        ids = {"code": self.code, "game_id": self.game_id, **fill}
        client = (
            self.players[who].client
            if who
            else __import__("rest_framework.test").test.APIClient()
        )
        with (
            nullcontext() if self.nested else self._capture_on_commit(execute=True),
            override_settings(DEBUG=debug),
        ):
            response = getattr(client, method.lower())(
                "/api" + path.format(**ids), body, format="json"
            )
        status, answer = response.status_code, json.loads(response.content or b"null")
        self.story.append(
            f"{self.clock.now:%H:%M:%S} {who} {method} {path} {body if 'settings' not in (body or {}) else '..'} -> {status} {answer if status >= 400 else ''}"
        )
        self.check("CRASH", status < 500, f"{path} answered {status}")
        self.read(answer, who, (method, path), status, path.startswith("/onuw/games"))
        if not self.nested:
            self.after()
        return status, answer

    def read(self, body, who, name, status, in_game):
        text = json.dumps(body)
        for p in self.players.values():
            if name[1] not in ("/auth/guest/",):
                self.check(
                    "KNOWS",
                    p.user.username not in text,
                    f"{name} tells {who} the account id of {p.name}",
                )
        if status >= 400:
            self.check(
                "SHAPE",
                (isinstance(body.get("detail"), str) and body.get("code") in CODES)
                or all(isinstance(v, list) for v in body.values()),
                f"refusal {body}",
            )
            if in_game:
                self.check(
                    "KNOWS",
                    not ROLE.search(text),
                    f"{name}'s refusal names a role to {who}: {body}",
                )
            return
        self.check("SHAPE", name in SHAPES, f"no sample of {name}")
        wrong = misfit(SHAPES[name], body)
        self.check("SHAPE", wrong is None, f"{name} to {who}: {wrong}")
        me = (
            body.get("me")
            if name == ("game", "me")
            else body
            if name == ("GET", GAME + "me/")
            else None
        )
        if me is not None:
            self.check(
                "KNOWS", me["player_id"] == self.pid(who), f"{who} hears another's view"
            )
        if in_game and not self.over:
            rest = dict(me or body)
            if me is not None:
                seat = self.names.index(who)
                self.check(
                    "KNOWS",
                    rest.pop("your_role") == {"original_role": self.dealt[seat]},
                    f"{who}'s card: {me['your_role']}",
                )
                deck = {r["role"]: r["count"] for r in rest.pop("roles_in_game")}
                self.check(
                    "KNOWS", deck == Counter(self.dealt + self.center), "the deck"
                )
                rest.pop("night_results")  # judged by the referee's games
                prompt = rest.pop("action_prompt") or {}
                if prompt.get("role_acting_as") not in (None, self.dealt[seat]):
                    self.check(
                        "KNOWS",
                        self.dealt[seat] == "Doppelganger",
                        f"{who} is asked as {prompt}",
                    )
            if name[1] == GAME + "action/":
                (
                    rest.pop("result", None),
                    rest.pop("night_results", None),
                )  # what the chooser saw, judged by the referee's games
            found = ROLE.search(json.dumps(rest))
            self.check(
                "KNOWS", not found, f"{name} tells {who} {found and found.group()}"
            )

    def after(self):
        """The events since last time, as the phones hear them, and the timers set."""
        sent, self.heard = self.layer.sent[self.heard :], len(self.layer.sent)
        if self.game_id:
            self.over = (
                self.over or Game.objects.get(id=self.game_id).phase == Phase.RESULTS
            )
        for group, message in sent:
            own = [
                n
                for n in self.players
                if self.game_id and group == player_group(self.game_id, self.pid(n))
            ]
            lobby = group == f"lobby_{self.code}"
            if not (
                own or lobby or (self.game_id and group == game_group(self.game_id))
            ):
                continue
            who = own[0] if own else self.names[0]
            event = client_event(
                LobbyConsumer if lobby else GameConsumer, message, user_id=self.pid(who)
            )
            self.read(
                event,
                who,
                ("lobby" if lobby else "game", event["type"]),
                200,
                not lobby,
            )
        for row in ScheduledTimer.objects.all():
            self.due.setdefault(
                row.token, self.clock.now + (row.due_at - row.scheduled_at)
            )

    # -- what the table is, and what must not change it ------------------------------------------
    def state(self):
        skip = {"updated_at", "asked", "disconnected_at", "rev"}
        rows = [
            *Lobby.objects.order_by("id").values(),
            *LobbyMember.objects.order_by("id").values(),
            *Game.objects.order_by("created_at").values(),
            *PlayerRole.objects.order_by("id").values(),
        ]
        return [{k: v for k, v in row.items() if k not in skip} for row in rows]

    def unchanged(self, why, send):
        before = self.state()
        answer = send()
        now = self.state()
        self.check("NOTHING", len(now) == len(before), f"{why} added or took a row")
        for a, b in zip(before, now, strict=True):
            self.check(
                "NOTHING",
                a == b,
                f"{why} changed {[(k, a[k], b[k]) for k in a if a[k] != b.get(k)]}",
            )
        return answer

    def again(self, sent):
        method, who, path, body, fill = sent
        self.story.append("the same request arrives once more:")
        self.unchanged(
            f"a second copy of {who}'s {path}",
            lambda: self.request(method, who, path, body, **fill),
        )

    def send(self, who, path, body=None, *, method="POST", keep=True):
        """A phone sends something; the network may bring it twice, now or much later."""
        fill = {"game_id": self.game_id} if "{game_id}" in path else {}
        sent = (method, who, path, body, fill)
        if MORE and self.rng.random() < 0.2:
            got = self.at_once(sent)
        else:
            broken = MORE and self.rng.random() < 0.15
            with self.broken_messages() if broken else nullcontext():
                got = self.request(method, who, path, body, **fill)
        if got[0] >= 400:
            return got
        if self.rng.random() < 0.3:
            self.again(sent)
        if keep:
            self.bag.append(sent)
        if self.bag and self.rng.random() < 0.3:
            self.again(self.rng.choice(self.bag))
        return got

    @contextmanager
    def broken_messages(self):
        async def lost(*_):
            raise ConnectionError("no messages today")

        self.story.append("messages cannot be sent during:")
        with patch.object(RecordingLayer, "group_send", lost):
            yield

    def at_once(self, sent, other=None):
        """``other`` commits after this request was read and before its transaction begins."""
        method, who, path, body, fill = sent
        real, seen = Atomic.__enter__, []
        rows = [
            r
            for r in ScheduledTimer.objects.all()
            if ":grace" not in r.key and self.game_id and r.key.startswith(self.game_id)
        ]
        if other is None and rows and self.rng.random() < 0.6:
            row = self.rng.choice(rows)
            other = lambda: timers.fire(row.key, row.token, force=True)  # noqa: E731
            what = f"the timer {row.key.split(':', 1)[1]}"
        elif other is None:
            other, what = (
                (lambda: self.request(method, who, path, body, **fill)),
                "a copy of it",
            )
        else:
            what = "another request"

        def enter(atomic):
            if not seen:
                seen.append(None)
                self.nested = True
                try:
                    other()
                finally:
                    self.nested = False
                seen.append((self.stage(), self.state()))
            return real(atomic)

        before = self.stage()
        self.story.append(f"at the same moment, {what} gets in first:")
        with patch.object(Atomic, "__enter__", enter):
            got = self.request(method, who, path, body, **fill)
        if (
            len(seen) == 2
            and self.game_id
            and "{game_id}" in path
            and seen[1][0] != before
        ):
            self.check(
                "AT ONCE",
                self.state() == seen[1][1],
                f"{who}'s {path} moved the next stage: {before} -> {self.stage()}",
            )
        return got

    # -- time -----------------------------------------------------------------------------------
    def stage(self):
        game = Game.objects.filter(id=self.game_id).first() if self.game_id else None
        return stage_token(game) if game else None

    def passes(self, seconds):
        """Time passes, timers fire when due, sockets beat; stops when the stage moves."""
        from datetime import timedelta

        end, stage = self.clock.now + timedelta(seconds=seconds), self.stage()
        while self.clock.now < end and self.stage() == stage:
            live = {r.token: r for r in ScheduledTimer.objects.all()}
            token = min(live, key=lambda t: self.due[t], default=None)
            step = min(end, self.clock.now + timedelta(seconds=BEAT))
            if token and self.due[token] <= step:
                self.clock.now = max(self.clock.now, self.due[token])
                self.story.append(
                    f"{self.clock.now:%H:%M:%S} timer {live[token].key[-14:]}"
                )
                with self._capture_on_commit(execute=True):
                    timers.fire(live[token].key, token, force=True)
            else:
                self.clock.now = step
                with self._capture_on_commit(execute=True):
                    repair.repair_on_beat(self.game_id)
            self.after()

    # -- the evening ----------------------------------------------------------------------------
    def lobby(self):
        rng = self.rng
        for n in [*self.names, "Zed"]:
            self.guest(n)
        host = self.names[0]
        self.request("POST", host, "/lobbies/", {"game_type": "onuw", "defaults": "v2"})
        for i, n in enumerate([*self.names[1:], "Zed"]):
            if i < 2 and rng.random() < 0.3:
                self.unchanged(
                    "a deal that is refused",
                    lambda: self.request(
                        "POST", host, "/onuw/lobbies/{code}/start/", {}, debug=True
                    ),
                )
            if len(self.names) < 10 or n != "Zed":
                self.send(n, LOBBY + "join/", keep=False)
                self.check(
                    "TAKEN",
                    LobbyMember.objects.filter(
                        lobby__code=self.code, user_id=self.pid(n)
                    ).exists(),
                    f"{n} cannot join",
                )
        if len(self.names) < 10:
            self.send("Zed", LOBBY + "leave/", keep=False)
        lengths = {
            "night_wave_seconds": rng.choice([20, 30]),
            "night_min_window_seconds": rng.choice([5, 8]),
            "night_doppelganger_window_seconds": 10,
            "discussion_seconds": rng.choice([0, 60, 600]),
            "voting_seconds": rng.choice([0, 60, 600]),
            "disconnect_grace_seconds": rng.choice([0, 0, 10, 25]),
            "card_look_seconds": rng.choice([0, 30, 120]),
        }
        table = {"deck": "custom", "roles": dict(Counter(self.dealt + self.center))}
        got, _ = self.request("PATCH", host, LOBBY, {"settings": {**table, **lengths}})
        if got != 200:
            lengths["disconnect_grace_seconds"] = 25
            got, _ = self.request(
                "PATCH", host, LOBBY, {"settings": {**table, **lengths}}
            )
        self.check("TAKEN", got == 200, "the settings")
        self.grace = lengths["disconnect_grace_seconds"]

    def deal_cards(self):
        self.start(dict(zip(self.names, self.dealt, strict=True)), self.center)
        rng = self.rng
        self.phone = {
            n: rng.choice(["here"] * 8 + ["never", "read"]) for n in self.names
        }
        self.phone[rng.choice(self.names)] = "here"
        for n, how in self.phone.items():
            if how == "here":
                self.connect(n)
            if how != "never":
                self.me(n)
        self.after()

    def me(self, who):
        return self.request("GET", who, GAME + "me/")[1]

    def here(self):
        return [n for n in self.names if self.phone[n] == "here"]

    def come_and_go(self):
        rng = self.rng
        n = rng.choice(self.names)
        if self.phone[n] == "here" and len(self.here()) > 1 and rng.random() < 0.3:
            self.phone[n] = "away"
            self.story.append(f"{n} goes away")
            self.disconnect(n)
        elif self.phone[n] != "here" and rng.random() < 0.3:
            self.phone[n] = "here"
            self.story.append(f"{n} is here")
            self.connect(n)
            self.me(n)
        self.after()

    def part(self, who, name, dawdles):
        """One phone does its part of the stage. Returns whether it has done it."""
        rng, me = self.rng, self.me(who)
        if me["stage"] is None or self.stage() != me["stage"]:
            return True
        stage = me["stage"]
        if name in ("w1", "w2"):
            prompt = me["action_prompt"]
            mine = prompt and prompt["chooses_left"] and prompt["kind"] != "none"
            if not prompt or not (
                mine or (prompt["chooses_left"] and rng.random() < 0.3)
            ):
                return True
            if dawdles:
                return False
            role = (
                prompt["role_acting_as"] or self.dealt[self.names.index(who)]
            ).lower()
            seat = self.names.index(who)
            role = role if mine else rng.choice(["seer", "drunk", "robber"])
            picks = [
                {"player_id": self.pid(self.names[i])}
                if w == "p"
                else {"center_index": i}
                for w, i in random_picks(rng, role, seat, len(self.names))
            ]
            got, _ = self.send(
                who,
                GAME + "action/",
                {
                    "action_type": "choose",
                    "picks": picks,
                    "chosen": prompt["chosen"],
                    "stage": stage,
                },
            )
            self.check(
                "TAKEN",
                got == 200 or self.stage() != stage or MORE,
                f"{who}'s choose {got}",
            )
            return self.part(who, name, False) if mine else True
        if dawdles:
            return False
        if name in ("look", "talk"):
            taps = (
                [True] if name == "look" or rng.random() < 0.7 else [True, False, True]
            )
            bodies = [("ready/", {"ready": t}) for t in taps]
        else:
            others = [self.pid(n) for n in self.names if n != who] + [None]
            lean = rng.choice(others)
            bodies = [
                (
                    "vote/",
                    {
                        "target_player_id": rng.choice([lean, lean, *others]),
                        "lock": False,
                    },
                )
                for _ in range(rng.randint(0, 1))
            ]
            bodies += [
                (
                    "vote/",
                    {
                        "target_player_id": rng.choice(
                            [lean, lean, rng.choice(others)]
                        ),
                        "lock": True,
                    },
                )
                for _ in range(rng.randint(1, 3))
            ]
            if rng.random() < 0.15:  # anything a phone can send
                bad = rng.choice([self.pid(who), 987654])
                got = self.unchanged(
                    f"{who}'s vote for {bad}",
                    lambda: self.request(
                        "POST",
                        who,
                        GAME + "vote/",
                        {
                            "target_player_id": bad,
                            "lock": rng.random() < 0.5,
                            "stage": stage,
                        },
                    ),
                )
                self.check(
                    "TAKEN",
                    got[0] == 400,
                    f"a vote for {'oneself' if bad != 987654 else 'nobody here'} is answered {got[0]}",
                )
        late = None
        for i, (route, body) in enumerate(bodies):
            if self.stage() != stage:
                return True
            self.tap += 10
            body = {**body, "stage": stage, "asked": self.tap}
            if late is None and 0 < i < len(bodies) - 1 and rng.random() < 0.6:
                late = (
                    route,
                    body,
                )  # stuck on the way; the phone's next tap overtakes it
                continue
            got, answer = self.send(who, GAME + route, body)
            self.check(
                "TAKEN",
                got == 200 or self.stage() != stage or MORE,
                f"{who}'s {route} {got} {answer}",
            )
        if late:
            self.story.append("an older tap arrives after a newer one:")
            self.unchanged(
                "an older tap arriving late",
                lambda: self.request("POST", who, GAME + late[0], late[1]),
            )
        return True

    def one_stage(self):
        rng, game = self.rng, Game.objects.get(id=self.game_id)
        name, stage = stage_name(game), stage_token(game)
        reader = self.me(self.here()[0])
        untimed = reader["deadline"] is None
        undone = set()
        for n in rng.sample(self.names, len(self.names)):
            if self.stage() != stage:
                return
            self.come_and_go()
            if rng.random() < 0.3:
                self.passes(rng.randint(1, 4))
            if (
                self.stage() == stage
                and self.phone[n] == "here"
                and not self.part(n, name, not untimed and rng.random() < 0.1)
            ):
                undone.add(n)
        host = next((n for n in self.here() if self.me(n)["is_host"]), None)
        button = {
            "look": "advance-wave/",
            "w1": "advance-wave/",
            "w2": "advance-wave/",
            "talk": "end-discussion/",
            "vote": "reveal-votes/",
        }[name or ""]
        if host and self.stage() == stage and rng.random() < 0.3:
            got, _ = self.send(host, GAME + button, {"stage": stage})
            self.check("GOES ON", self.stage() != stage, f"the host's {button} {got}")
            return
        for (
            n
        ) in self.names:  # whoever came back, or missed their turn, does their part now
            if self.stage() == stage and self.phone[n] == "here" and n not in undone:
                self.part_if_needed(n, name)
        if self.stage() != stage:
            return
        deadline = self.me(self.here()[0])["deadline"]
        from datetime import datetime

        left = (
            None
            if deadline is None
            else (datetime.fromisoformat(deadline) - self.clock.now).total_seconds()
        )
        gone_by = STALE + 2 * BEAT + self.grace + STALE if self.grace else None
        away = len(self.here()) < len(self.names)
        waits = [
            w
            for w in (
                left,
                None if undone or name in ("w1", "w2") else gone_by if away else 0,
            )
            if w is not None
        ]
        self.check(
            "GOES ON",
            waits,
            f"{name} has no clock, no grace and somebody away: it waits for good",
        )
        self.passes(min(waits) + 3)
        self.check(
            "GOES ON",
            self.stage() != stage,
            f"{name} still open {min(waits) + 3:.0f} s after everyone here was done ({self.phone}, not done {undone}, grace {self.grace})",
        )

    def part_if_needed(self, n, name):
        me = self.me(n)
        if name in ("look", "talk") and me["ready"]:
            return
        if name == "vote" and me["my_vote"] and me["my_vote"]["locked"]:
            return
        self.part(n, name, False)

    def end(self):
        rng = self.rng
        for n in self.names:
            self.request("GET", n, GAME + "results/")
            self.me(n)
        for sent in rng.sample(self.bag, min(3, len(self.bag))):
            self.again(sent)
        lobby = Lobby.objects.get(code=self.code)
        host = next(n for n in self.names if lobby.is_host(self.pid(n)))
        got, _ = self.send(host, LOBBY + "play-again/", keep=False)
        self.check("GOES ON", got == 200 or MORE, f"the table cannot play again: {got}")
        left = ScheduledTimer.objects.filter(key__startswith=self.game_id)
        self.check(
            "GOES ON",
            not [r.key for r in left],
            f"timers of a finished game: {[r.key[36:] for r in left]}",
        )
        leaving = rng.sample(self.names, len(self.names))
        while leaving:
            n = leaving.pop()
            if MORE and leaving and rng.random() < 0.5:
                m = leaving.pop()
                self.at_once(
                    ("POST", n, LOBBY + "leave/", None, {}),
                    lambda m=m: self.request("POST", m, LOBBY + "leave/"),
                )
            else:
                self.send(n, LOBBY + "leave/", keep=False)
            table = Lobby.objects.filter(code=self.code).first()
            seated = (
                set(
                    LobbyMember.objects.filter(lobby=table).values_list(
                        "user_id", flat=True
                    )
                )
                if table
                else set()
            )
            self.check(
                "GOES ON",
                (table is None) == (not leaving),
                f"{len(leaving)} left at the table, table {table}",
            )
            self.check(
                "GOES ON",
                table is None
                or (table.host_id in seated and len(seated) == len(leaving)),
                "a table whose host is not at it",
            )

    def play(self):
        self.lobby()
        self.deal_cards()
        for _ in range(8):
            if self.stage() is None or self.over:
                break
            self.one_stage()
            self.after()
        self.check("GOES ON", self.over, "the game never ends")
        self.end()


@pytest.mark.parametrize("seed", range(FIRST, FIRST + GAMES))
def test_an_evening_with_real_phones(
    seed, settings, django_capture_on_commit_callbacks
):
    settings.ONUW_ALLOW_UNTIMED_NIGHT = False
    with (
        recording(django_capture_on_commit_callbacks) as run,
        # the recorder's half hour is for its samples; these games count on the real one
        override_settings(ONUW_PRESENCE_STALE_SECONDS=STALE),
    ):
        evening = Evening(
            run.recorder,
            run.clock,
            run.layer,
            run.capture_on_commit,
            run.game_ids,
            next(run.codes),
        ).set_up(seed)
        try:
            evening.play()
        except AssertionError:
            raise
        except Exception as crash:
            raise AssertionError(
                f"CRASH: {type(crash).__name__}: {crash}\n  seed {seed}\n  "
                + "\n  ".join(evening.story[-14:])
            ) from crash
