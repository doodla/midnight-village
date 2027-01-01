"""The bots of phone-frames (so of speed-verdict, play-through and the scripts) and of
tap-hold open each game as soon as it is dealt, by tables.py's `bots_open`.

The server stops waiting for a player who never opened the game 25 s after the deal
(backend/apps/onuw/game_presence.py). The bots first opened it when their Ready was
due, 16 to 30 s after: a slow run ended in "That stage is over".

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import argparse
import asyncio
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool" / "tap_hold"))
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
import script  # noqa: E402

# The browser's and the network's packages are the tools' own: both are pretend here.
with mock.patch.dict(
    sys.modules,
    {k: mock.MagicMock() for k in ("httpx", "playwright", "playwright.async_api")},
):
    import check
    import phone_frames


class Bots:
    def __init__(self, log, status=200):
        self.log, self.status = log, status
        self.players = {n: (i, {}) for i, n in enumerate(["Ada", *script.NAMES])}
        self.c = SimpleNamespace(
            patch=mock.AsyncMock(return_value=SimpleNamespace(status_code=200))
        )

    async def guest(self, _name):
        pass

    async def call(self, method, path, name, **_):
        self.log.append((method, path, name))
        return SimpleNamespace(status_code=self.status, text="no", json=dict)


def reads(game, names):
    return [("GET", f"/onuw/games/{game}/me/", n) for n in names]


class PhoneFrames(unittest.TestCase):
    def test_local_bot_reads_ignore_environment_proxies(self):
        with mock.patch.object(phone_frames.httpx, "AsyncClient") as create:
            phone_frames.Bots("http://127.0.0.1:8080/api", None)
        self.assertIs(create.call_args.kwargs["trust_env"], False)

    def test_after_every_deal_and_inside_no_moment(self):
        for name, at in script.TABLES.items():
            log = []

            class Notes(script._Names):
                async def _trigger(self, name, trigger, log=log):
                    log.append(f"{name} begins")
                    got = trigger()
                    if got is not None:
                        await got
                    log.append(f"{name} ends")

                async def event(self, name, trigger, *_a, **_k):
                    await self._trigger(name, trigger)

                wait = event

                async def tap(self, name, *_a, **_k):
                    await self._trigger(name, lambda: None)

                async def rest(self, name, *_a, log=log, **_k):
                    log.append(f"{name} rests")

            class Table(script._NoTable):
                async def all_open(self, log=log):
                    log.append("the bots open it")

            async def both(at=at, notes=Notes, table=Table):
                await script.host_leg(notes("host"), table(), at, len(at.games))
                await script.guest_leg(notes("guest"), table(), at)

            with self.subTest(table=name), script.keys_only():
                if at.guest is None:
                    at = SimpleNamespace(**{**vars(at), "guest": at.games[0]})
                    at.bots = script.TABLES[name].bots
                asyncio.run(both(at))
                deals = [i for i, said in enumerate(log) if said.endswith("04 ends")]
                self.assertEqual(len(deals), len(at.games) + 1)
                for i in deals:
                    self.assertEqual(log[i + 1], "the bots open it", log[i])
                    self.assertTrue(log[i + 2].endswith("04 your card rests"))

    def table(self, log, **more):
        me, seen = {"id": 9}, {"game": "g1"}
        names = ["Bea", "Cal", "Dan"]
        return phone_frames.Table(Bots(log, **more), "", seen, me, {}, {}, names)

    def test_each_bot_reads_the_game_just_dealt(self):
        log = []
        asyncio.run(self.table(log).all_open())
        self.assertEqual(log, reads("g1", ["Bea", "Cal", "Dan"]))

    def test_the_game_before_is_never_opened_in_its_place(self):
        table = self.table([])
        table.force("Drunk", {}, [])
        with self.assertRaises(KeyError):
            asyncio.run(table.all_open())

    def test_a_bot_refused_says_so(self):
        with self.assertRaisesRegex(RuntimeError, "Bea could not open the game: 404"):
            asyncio.run(self.table([], status=404).all_open())


class Reached(Exception):
    """The check is past the deal."""


class TapHold(unittest.TestCase):
    def test_right_after_its_deal(self):
        log, hears = [], {}
        page = mock.AsyncMock()
        page.on = lambda event, hear: hears.__setitem__(event, hear)
        browser = mock.AsyncMock()
        browser.new_context.return_value.new_page.return_value = page
        playwright = mock.MagicMock()
        playwright.return_value.__aenter__.return_value.chromium.launch = (
            mock.AsyncMock(return_value=browser)
        )

        async def answered(path, **body):
            await hears["response"](
                SimpleNamespace(
                    request=SimpleNamespace(method="POST"),
                    status=201,
                    url="http://a/api" + path,
                    json=mock.AsyncMock(return_value=body),
                )
            )

        class Run(mock.AsyncMock):
            async def tap(self, name, *_a, **_k):
                if name == "start":
                    sent = {"authorization": "host"}
                    hears["request"](SimpleNamespace(headers=sent))
                    await answered("/auth/guest/", user={"id": 9})
                    await answered("/lobbies/", code="CODE")
                if name == "deal":
                    await answered("/onuw/lobbies/CODE/start/", game_id="g1")
                    log.append("dealt")

            async def quiet(self, *_a, **_k):
                if "dealt" in log:
                    raise Reached

        phone = mock.AsyncMock()
        phone.text.return_value = ""
        toucher = mock.AsyncMock()
        toucher.has.return_value = False
        args = argparse.Namespace(
            api="http://a", app="http://b", parts="04 your card", speeds="1", chrome="",
            dump="", switch="",
        )  # fmt: skip
        with (
            mock.patch.object(check, "async_playwright", playwright),
            mock.patch.object(check, "Bots", lambda *_: Bots(log)),
            mock.patch.object(check, "Page", lambda *_: phone),
            mock.patch.object(check, "Run", lambda *_: Run()),
            mock.patch.object(check, "Toucher", lambda *_: toucher),
            self.assertRaises(Reached),
        ):
            asyncio.run(check.play(args))
        after = log[log.index("dealt") + 1 :]
        self.assertEqual(after, reads("g1", ["Bea", "Cal", "Dan"]))


if __name__ == "__main__":
    unittest.main()
