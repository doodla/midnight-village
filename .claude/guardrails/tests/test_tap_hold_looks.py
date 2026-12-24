"""04's rows over the deals of tap-hold (tool/tap_hold/looks.py), on a pretend phone.

Each speed has a deal of its own (looks.py says why): every row is played, on the same
cards, and a look that runs out all the same is never a verdict.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import argparse
import asyncio
import contextlib
import io
import json
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from typing import Any
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool" / "tap_hold"))
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
import looks  # noqa: E402

# The browser's and the network's packages are the tools' own: both are pretend here.
with mock.patch.dict(
    sys.modules,
    {k: mock.MagicMock() for k in ("httpx", "playwright", "playwright.async_api")},
):
    import check

BOTS = ["Bea", "Cal", "Dan"]
STAGES = ["look", "night", "discussion", "voting", "results"]


class NightReached(Exception):
    """04 is over."""


class Table:
    """The server, the bots and the phone at once. `slow`: the speeds whose touches
    take longer than the look; `late`: it ends as the bots press Ready."""

    def __init__(self, slow=(), late=False):
        self.late = late
        self.slow, self.log, self.hears = slow, [], {}
        self.route: Any = None
        self.games, self.stage = 0, "results"
        self.players = {n: (i, {}) for i, n in enumerate(BOTS, 1)}
        self.c = SimpleNamespace(
            patch=mock.AsyncMock(return_value=SimpleNamespace(status_code=200))
        )

    async def guest(self, _name):
        pass

    async def call(self, method, path, name, **_):
        if path.endswith("/debug-fire-timer/"):
            self.stage = STAGES[STAGES.index(self.stage) + 1]
        if path.endswith("/me/"):
            self.log.append(("read", path.split("/")[3], name))
        return SimpleNamespace(status_code=200, text="", json=lambda: {"fired": True})

    async def me(self, _game, _name):
        phase = "night" if self.stage == "look" else self.stage
        return {"phase": phase, "stage": f"{self.stage}:1"}

    async def staged(self, game, name, *_a, **_k):
        if self.late:
            self.stage = "night"
            raise RuntimeError(f"{name} ready refused: 409")
        self.log.append(("ready", game, name))

    async def tap(self, name, pattern, *_a, **_k):
        if name == "start":
            self.hears["request"](SimpleNamespace(headers={"authorization": "h"}))
            await self.answered("/auth/guest/", user={"id": 9})
            await self.answered("/lobbies/", code="CODE")
        if "Play again" in pattern:
            self.log.append(("play again", f"g{self.games}", self.stage))
        if name == "deal":
            route = mock.AsyncMock()
            route.request = SimpleNamespace(method="POST", post_data="{}")
            await self.route(route)
            sent = json.loads(route.continue_.call_args.kwargs["post_data"])
            assert self.stage == "results", "the game before is not over: refused"
            self.games, self.stage = self.games + 1, "look"
            self.log.append(("deal", sent["debug"]["forced_assignment"]))
            await self.answered("/start/", game_id=f"g{self.games}")

    async def answered(self, path, **body):
        response = SimpleNamespace(
            request=SimpleNamespace(method="POST"),
            status=201,
            url="http://a/api" + path,
            json=mock.AsyncMock(return_value=body),
        )
        await self.hears["response"](response)

    async def speeds(self, _toucher, part, cpus):
        for cpu in cpus:
            self.log.append(("rows", f"g{self.games}", part.name, cpu))
            if cpu in self.slow:
                self.stage = "night"

    async def want(self, words):
        if "Choose" in words:
            raise NightReached

    def play(self, speeds, parts="04 your card"):
        """What the check did up to the night, or the error it ended with."""
        page = mock.AsyncMock()
        page.on = self.hears.__setitem__

        async def routed(_where, handler):
            self.route = handler

        page.route = routed
        browser = mock.AsyncMock()
        browser.new_context.return_value.new_page.return_value = page
        playwright = mock.MagicMock()
        playwright.return_value.__aenter__.return_value.chromium.launch = (
            mock.AsyncMock(return_value=browser)
        )
        phone = mock.AsyncMock(want=self.want)
        phone.text.return_value = ""
        run = mock.AsyncMock(tap=self.tap)
        toucher = mock.AsyncMock()
        toucher.has.return_value = False
        args = argparse.Namespace(
            api="http://a", app="http://b", parts=parts, speeds=speeds, chrome="",
            dump="",
        )  # fmt: skip
        self.said = io.StringIO()
        with (
            mock.patch.object(check, "async_playwright", playwright),
            mock.patch.object(check, "Bots", lambda *_: self),
            mock.patch.object(check, "Page", lambda *_: phone),
            mock.patch.object(check, "Run", lambda *_: run),
            mock.patch.object(check, "Toucher", lambda *_: toucher),
            mock.patch.object(check, "speeds", self.speeds),
            contextlib.redirect_stdout(self.said),
        ):
            asyncio.run(check.play(args))

    def of(self, kind):
        return [said[1:] for said in self.log if said[0] == kind]


class TheRowsOverTheDeals(unittest.TestCase):
    def test_each_speed_has_a_deal_of_its_own_in_the_order_asked(self):
        for cpus in ([1.0], [4.0], [1.0, 4.0], [1.0, 2.0, 4.0]):
            with self.subTest(cpus=cpus):
                self.assertEqual(looks.deals(cpus, True), [[c] for c in cpus])

    def test_without_04_there_is_one_deal_and_no_row(self):
        self.assertEqual(looks.deals([1.0, 4.0], False), [[]])


class PlayedOnAPretendPhone(unittest.TestCase):
    def test_each_speeds_rows_are_played_in_a_game_of_their_own(self):
        for speeds in ("4", "1,4", "1,2,4"):
            with self.subTest(speeds=speeds):
                table = Table()
                with self.assertRaises(NightReached):
                    table.play(speeds)
                cpus = [float(c) for c in speeds.split(",")]
                games = [f"g{n}" for n in range(1, len(cpus) + 1)]
                self.assertEqual(
                    table.of("rows"),
                    [(g, "04 your card", c) for g, c in zip(games, cpus, strict=True)],
                )
                self.assertEqual(
                    table.of("read"), [(g, n) for g in games for n in BOTS]
                )
                self.assertEqual(
                    table.of("play again"), [(g, "results") for g in games[:-1]]
                )
                self.assertEqual(table.of("ready"), [(games[-1], n) for n in BOTS])

    def test_every_deal_has_the_same_cards(self):
        table = Table()
        with self.assertRaises(NightReached):
            table.play("1,4")
        first, second = table.of("deal")
        self.assertEqual(first, second)
        self.assertEqual(first[0]["player_roles"]["9"], "Drunk")

    def test_other_parts_alone_are_one_deal(self):
        table = Table()
        with self.assertRaises(NightReached):
            table.play("1,4", parts="06")
        self.assertEqual((len(table.of("deal")), table.of("rows")), (1, []))

    def test_a_look_that_runs_out_says_so_whichever_deal_it_is(self):
        for slow in (1.0, 4.0):
            with (
                self.subTest(slow=slow),
                self.assertRaisesRegex(
                    LookupError,
                    rf"04 at {slow:g}x outlasted its look .*nothing is judged",
                ),
            ):
                Table(slow=(slow,)).play("1,4")

    def test_a_look_that_runs_out_before_every_ready_says_so_too(self):
        with self.assertRaisesRegex(
            LookupError, r"04 at 4x outlasted its look .*nothing is judged.*Bea ready"
        ):
            Table(late=True).play("1,4")

    def test_how_much_of_each_look_was_used_is_said(self):
        table = Table()
        with self.assertRaises(NightReached):
            table.play("1,4")
        for cpu in ("1", "4"):
            self.assertRegex(
                table.said.getvalue(), rf"04 at {cpu}x: \d+ s of its look's 120 s"
            )


if __name__ == "__main__":
    unittest.main()
