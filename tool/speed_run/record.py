# /// script
# requires-python = ">=3.12"
# dependencies = ["httpx==0.29.0", "websockets==15.0.1"]
# ///
"""`just speed-record`: one phone's whole game at a table of ten, for the speed run (/speed).

Starts `just harness-serve` on a database of its own (dropped after), plays one seeded game
(the phone is the host and the Robber), and writes what that phone was told to
frontend/assets/speed_run/ten.json. It stops what it started, and talks to nothing but
that server.
"""

import asyncio
import json
import os
import signal
import socket
import subprocess
import sys
import tempfile
from pathlib import Path

import httpx
from websockets.asyncio.client import connect

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "frontend/assets/speed_run/ten.json"
SEED = 246
# Ten long sample names: 20 letters is the most a name has.
NAMES = [
    "Maximiliana Rosewood",
    "Bartholomew Nightjar",
    "Christopher Lantern",
    "Wilhelmina Thornbury",
    "Alexandrina Moonfall",
    "Montgomery Ashgrove",
    "Evangeline Blackwood",
    "Thaddeus Winterborne",
    "Persephone Hollowell",
    "Constantine Marsh",
]
ROLES = [
    "Robber",
    "Werewolf",
    "Seer",
    "Troublemaker",
    "Werewolf",
    "Minion",
    "Mason",
    "Mason",
    "Insomniac",
    "Villager",
]
CENTRE = ["Drunk", "Hunter", "Tanner"]
# Whose card or slip the phone's finger taps: the night's first pick is changed before it is
# sent, the vote after.
TAPS = {"choice": [NAMES[5], NAMES[6]], "vote": [NAMES[3]], "change": [NAMES[1]]}
SETTINGS = {
    "seats": 10,
    "deck": "custom",
    "roles": {role: (ROLES + CENTRE).count(role) for role in sorted({*ROLES, *CENTRE})},
    "card_look_seconds": 120,
    "night_wave_seconds": 60,
    "night_min_window_seconds": 0,
    "night_doppelganger_window_seconds": 0,
    "discussion_seconds": 300,
    "voting_seconds": 120,
    "disconnect_grace_seconds": 0,
}


class Ear:
    """A socket the phone holds: every frame it gets, in order."""

    def __init__(self, origin, path, token):
        self.url = f"{origin.replace('http', 'ws', 1)}{path}?token={token}"
        self.origin, self.heard = origin, []

    async def open(self):
        self.ws = await connect(self.url, origin=self.origin, proxy=None)
        self.task = asyncio.create_task(self._listen())

    async def _listen(self):
        async for frame in self.ws:
            self.heard.append(json.loads(frame))

    async def close(self):
        self.task.cancel()
        await self.ws.close()

    def take(self):
        """What came since the last call, without the heartbeats."""
        heard, self.heard = self.heard, []
        return [f for f in heard if f["type"] != "beat"]


class Game:
    def __init__(self, api, client):
        self.api, self.client = api, client
        self.players, self.steps, self.kept = {}, [], {}
        self.code = self.game = self.now = None

    async def guest(self, name):
        r = await self.client.post(
            f"{self.api}/api/auth/guest/", json={"display_name": name}
        )
        r.raise_for_status()
        body = r.json()
        self.players[name] = (body["user"]["id"], body["access"])

    def id(self, name):
        return self.players[name][0]

    async def call(self, method, name, path, body=None):
        r = await self.client.request(
            method,
            f"{self.api}/api{path}",
            json=body,
            headers={"Authorization": f"Bearer {self.players[name][1]}"},
        )
        if r.status_code >= 400:
            raise RuntimeError(f"{name} {method} {path}: {r.status_code} {r.text}")
        self.now = float(r.headers["Server-Now"])
        return r.json()

    def at(self, tail):
        return f"/onuw/games/{self.game}/{tail}/"

    async def staged(self, name, tail, body):
        me = await self.call("GET", name, self.at("me"))
        return await self.call(
            "POST", name, self.at(tail), {**body, "stage": me["stage"]}
        )

    async def step(self, name, did, by=None):
        """One step: what [did] (a coroutine) caused, as the phone heard and then reads it.
        `by`: the phone's own request that brings it, whose answer is [did]'s."""
        answer = await did
        at = self.now
        await asyncio.sleep(0.6)
        step = {"name": name, "at": at}
        if by:
            step["by"] = {"path": by, "answer": answer}
        for socket_name, ear in self.ears.items():
            # What was said before the first step is the table filling up: no phone replays it.
            if (said := ear.take()) and self.steps:
                step[socket_name] = said
        step["beats"] = await self.beats()
        reads = await self.reads()
        step["reads"] = {p: b for p, b in reads.items() if self.kept.get(p) != b}
        self.kept.update(reads)
        self.steps.append(step)

    async def beats(self):
        out = {}
        for name, path in self.sockets().items():
            ear = Ear(self.api, path, self.players[NAMES[0]][1])
            await ear.open()
            for _ in range(50):
                if beat := next((f for f in ear.heard if f["type"] == "beat"), None):
                    out[name] = beat
                    break
                await asyncio.sleep(0.05)
            await ear.close()
        for ear in self.ears.values():
            ear.heard = [f for f in ear.heard if f["type"] != "player_presence"]
        return out

    def sockets(self):
        out = {"lobby": f"/ws/lobby/{self.code}/"}
        return {**out, "game": f"/ws/game/{self.game}/"} if self.game else out

    async def reads(self):
        phone = NAMES[0]
        paths = [
            "/me/table/",
            f"/lobbies/{self.code}/",
            "/stats/online/",
            "/onuw/me/recent-games/",
        ]
        if self.game:
            paths.append(self.at("me"))
        out = {p: await self.call("GET", phone, p) for p in paths}
        if self.game and out[self.at("me")]["phase"] == "results":
            out[self.at("results")] = await self.call("GET", phone, self.at("results"))
        return out

    async def play(self):
        phone, others = NAMES[0], NAMES[1:]
        for name in NAMES:
            await self.guest(name)
        made = await self.call(
            "POST",
            phone,
            "/lobbies/",
            {"game_type": "onuw", "defaults": "v2", "debug": {"seed": SEED}},
        )
        self.code = made["code"]
        self.ears = {
            "lobby": Ear(self.api, f"/ws/lobby/{self.code}/", self.players[phone][1])
        }
        await self.ears["lobby"].open()
        for name in others:
            await self.call("POST", name, f"/lobbies/{self.code}/join/")
        set_up = self.call(
            "PATCH", phone, f"/lobbies/{self.code}/", {"settings": SETTINGS}
        )
        await self.step("table", set_up)

        start = f"/onuw/lobbies/{self.code}/start/"
        await self.step("look", self.deal(start), by=start)
        await self.step(
            "looked",
            self.staged(phone, "ready", {"ready": True}),
            by=self.at("ready"),
        )
        await self.step("night", self.each(others, "ready", {"ready": True}))
        choose = {"action_type": "choose", "chosen": 0}
        pick = {**choose, "picks": [{"player_id": self.id(TAPS["choice"][-1])}]}
        await self.step(
            "chosen", self.staged(phone, "action", pick), by=self.at("action")
        )
        await self.step("talk", self.night(others, choose))
        await self.step(
            "seen",
            self.call("POST", phone, self.at("night-results/seen"), {"seen": 1}),
            by=self.at("night-results/seen"),
        )
        await self.step(
            "ready",
            self.staged(phone, "ready", {"ready": True}),
            by=self.at("ready"),
        )
        await self.step("vote", self.each(others, "ready", {"ready": True}))
        [first], [then] = TAPS["vote"], TAPS["change"]
        # A pick after a vote is not sent: only the change itself is.
        for name, target, lock in [
            ("picked", first, False),
            ("voted", first, True),
            ("changed", then, True),
        ]:
            vote = {"target_player_id": self.id(target), "lock": lock}
            await self.step(name, self.staged(phone, "vote", vote), by=self.at("vote"))
        await self.step("results", self.votes(others))
        for ear in self.ears.values():
            await ear.close()

    async def deal(self, start):
        dealt = {str(self.id(n)): r for n, r in zip(NAMES, ROLES, strict=True)}
        forced = {"player_roles": dealt, "center": CENTRE}
        answer = await self.call(
            "POST",
            NAMES[0],
            start,
            {"debug": {"seed": SEED, "forced_assignment": forced}},
        )
        self.game = answer["game_id"]
        self.ears["game"] = Ear(
            self.api, f"/ws/game/{self.game}/", self.players[NAMES[0]][1]
        )
        await self.ears["game"].open()
        for name in NAMES[1:]:
            await self.call("GET", name, self.at("me"))
        return answer

    async def each(self, names, tail, body):
        for name in names:
            await self.staged(name, tail, body)

    async def night(self, others, choose):
        picks = {
            "Seer": [{"player_id": self.id(NAMES[1])}],
            "Troublemaker": [
                {"player_id": self.id(NAMES[8])},
                {"player_id": self.id(NAMES[9])},
            ],
        }
        for name, role in zip(others, ROLES[1:], strict=True):
            if role in picks:
                await self.staged(name, "action", {**choose, "picks": picks[role]})
        for _ in range(40):
            me = await self.call("GET", NAMES[0], self.at("me"))
            if me["phase"] == "discussion":
                return
            await asyncio.sleep(0.25)
        raise RuntimeError("the night did not end")

    async def votes(self, others):
        for name in others:
            target = NAMES[4] if name == NAMES[1] else NAMES[1]
            await self.staged(
                name, "vote", {"target_player_id": self.id(target), "lock": True}
            )

    def recording(self):
        return {
            "about": "One phone's game at a table of ten, made by `just speed-record`. Never edit by hand.",
            "me": {"id": self.id(NAMES[0]), "display_name": NAMES[0]},
            "code": self.code,
            "game": self.game,
            "taps": TAPS,
            "steps": self.steps,
        }


async def record(api):
    async with httpx.AsyncClient(timeout=15, trust_env=False) as client:
        for _ in range(240):
            try:
                if (await client.get(f"{api}/api/health/")).status_code == 200:
                    break
            except httpx.TransportError:
                pass
            await asyncio.sleep(0.5)
        game = Game(api, client)
        await game.play()
        return game.recording()


def drop(database):
    """The run's own database, which nothing else ever used."""
    env = dict(os.environ)
    if (kept := ROOT / "backend/.env").exists():
        pairs = (line.partition("=") for line in kept.read_text().splitlines())
        env |= {k.strip(): v.strip() for k, eq, v in pairs if eq and k[:1] != "#"}
    where = ["-h", env.get("DB_HOST", "localhost"), "-p", env.get("DB_PORT", "5432")]
    if user := env.get("DB_USER"):
        where += ["-U", user]
    env["PGPASSWORD"] = env.get("DB_PASSWORD", "")
    subprocess.run(["dropdb", "--if-exists", *where, database], env=env, check=False)


def main():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        port = s.getsockname()[1]
    database = f"midnight_village_harness_speed_{port}"
    env = {**os.environ, "HARNESS_PORT": str(port), "HARNESS_DB_NAME": database}
    with tempfile.TemporaryFile("w+") as log:
        server = subprocess.Popen(
            ["just", "harness-serve"],
            cwd=ROOT,
            env=env,
            stdout=log,
            stderr=log,
            start_new_session=True,
        )
        try:
            recording = asyncio.run(record(f"http://127.0.0.1:{port}"))
        except BaseException:
            log.seek(0)
            print("".join(log.readlines()[-30:]), file=sys.stderr)
            raise
        finally:
            os.killpg(server.pid, signal.SIGTERM)
            server.wait(20)
            drop(database)
    OUT.write_text(json.dumps(recording, ensure_ascii=False, separators=(",", ":")))
    names = [step["name"] for step in recording["steps"]]
    print(f"{OUT.relative_to(ROOT)}: {OUT.stat().st_size} bytes, {' '.join(names)}")


if __name__ == "__main__":
    main()
