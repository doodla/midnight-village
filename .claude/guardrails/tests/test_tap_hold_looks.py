"""04's rows over the deals of tap-hold (tool/tap_hold/looks.py), on a pretend phone.

Each speed has a deal of its own (looks.py says why): every row is played, on the same
cards, and the touches of a look that ended under them are never a verdict.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import argparse
import asyncio
import contextlib
import io
import json
import shutil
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
import misses  # noqa: E402

# The browser's and the network's packages are the tools' own: both are pretend here.
with mock.patch.dict(
    sys.modules,
    {k: mock.MagicMock() for k in ("httpx", "playwright", "playwright.async_api")},
):
    import check

BOTS = ["Bea", "Cal", "Dan"]
STAGES = ["look", "night", "discussion", "voting", "results"]


TIMING = {
    "downs": [[0, 0]], "ups": [[500, 500]], "cancels": [], "shown": [], "frames": [],
    "came": 0, "sent": [0, 0], "box": dict.fromkeys("xywh", 0), "after": None,
}  # fmt: skip


class NightReached(Exception):
    """04 is over."""


class Table:
    """The server, the bots and the phone at once. `rows`: how long the rows at a speed
    take, in seconds (else 10); `closed`: the speeds the game ends the look under;
    `lost`: those whose part is not found; `missed`: those with a touch that did not
    hold; `ready`: how long the bots' Ready takes, which is then refused; `stuck`: the
    game never closes; `ended`: the end board shows."""

    def __init__(
        self, rows=None, closed=(), lost=(), missed=(), ready=0,
        stuck=False, ended=True,
    ):  # fmt: skip
        self.took, self.closed, self.lost, self.missed = (
            rows or {},
            closed,
            lost,
            missed,
        )
        self.ready, self.stuck, self.ended = ready, stuck, ended
        self.clock, self.kept = 1000.0, misses.Kept()
        self.log, self.hears = [], {}
        self.route: Any = None
        self.games, self.stage, self.dealt = 0, "results", 0.0
        self.players = {n: (i, {}) for i, n in enumerate(BOTS, 1)}
        self.c = SimpleNamespace(
            patch=mock.AsyncMock(return_value=SimpleNamespace(status_code=200))
        )

    async def guest(self, _name):
        pass

    async def call(self, method, path, name, **_):
        if path.endswith("/debug-fire-timer/") and not self.stuck:
            self.stage = STAGES[STAGES.index(self.stage) + 1]
        if path.endswith("/me/"):
            self.log.append(("read", path.split("/")[3], name))
        return SimpleNamespace(status_code=200, text="", json=lambda: {"fired": True})

    async def me(self, _game, _name):
        phase = "night" if self.stage == "look" else self.stage
        return {"phase": phase, "stage": f"{self.stage}:1"}

    async def staged(self, game, name, *_a, **_k):
        if self.ready:
            self.passes(self.ready)
            raise RuntimeError(f"{name} ready refused: 409")
        self.log.append(("ready", game, name))

    def passes(self, seconds):
        self.clock += seconds
        if self.clock - self.dealt >= looks.LOOK_S and self.stage == "look":
            self.stage = "night"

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
            self.dealt = self.clock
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
            held = cpu not in self.missed
            self.kept.results.append(
                (part.name, cpu, 0, "long", 500, 500, 120, False, held, TIMING)
            )
            self.passes(self.took.get(cpu, 10))
            if cpu in self.closed:
                self.stage = "night"
            if cpu in self.lost:
                raise LookupError("nothing on screen matches")

    async def want(self, words):
        if "Choose" in words:
            raise NightReached

    @contextlib.contextmanager
    def pretend(self):
        """The check's browser, bots, waits and clock are this table's."""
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
        run.P.seen.return_value = 1 if self.ended else None
        toucher = mock.AsyncMock()
        toucher.has.return_value = False
        clock = SimpleNamespace(monotonic=lambda: self.clock)
        waits = SimpleNamespace(sleep=mock.AsyncMock())
        self.said = io.StringIO()
        with (
            mock.patch.object(check, "async_playwright", playwright),
            mock.patch.object(check, "Bots", lambda *_: self),
            mock.patch.object(check, "Page", lambda *_: phone),
            mock.patch.object(check, "Run", lambda *_: run),
            mock.patch.object(check, "Toucher", lambda *_: toucher),
            mock.patch.object(check, "speeds", self.speeds),
            mock.patch.object(check, "Kept", lambda: self.kept),
            mock.patch.object(check, "time", clock),
            mock.patch.object(looks, "time", clock),
            mock.patch.object(looks, "asyncio", waits),
            contextlib.redirect_stdout(self.said),
            contextlib.redirect_stderr(self.said),
        ):
            yield

    def play(self, speeds, parts="04 your card"):
        """What the check did up to the night, or the error it ended with."""
        args = argparse.Namespace(
            api="http://a", app="http://b", parts=parts, speeds=speeds, chrome="",
            dump="", kept=self.kept,
        )  # fmt: skip
        with self.pretend():
            asyncio.run(check.play(args))

    def run(self, speeds):
        """The whole check's exit code."""
        line = ["check.py", "--api", "http://a", "--app", "http://b"]
        line += ["--parts", "04", "--speeds", speeds]
        try:
            with self.pretend(), mock.patch.object(sys, "argv", line):
                check.main()
        except SystemExit as e:
            return e.code
        finally:
            if self.kept.made:
                shutil.rmtree(self.kept.made)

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

    def ends(self, table, words, error: type[Exception] = LookupError):
        with self.assertRaisesRegex(error, words):
            table.play("1,4")

    def test_a_look_that_runs_out_says_so_whichever_deal_it_is(self):
        for slow in (1.0, 4.0):
            for lost in ((), (slow,)):
                with self.subTest(slow=slow, lost=lost):
                    table = Table(rows={slow: 130}, lost=lost)
                    self.ends(
                        table, rf"^04 at {slow:g}x outlasted its look .*not judged"
                    )

    def test_a_look_the_game_closed_early_is_not_the_machines_fault(self):
        for closed in (1.0, 4.0):
            with self.subTest(closed=closed):
                self.ends(
                    Table(rows={closed: 40}, closed=(closed,)),
                    rf"^04 at {closed:g}x: the look ended after 40 s, before its 120 s:"
                    " the game closed it",
                )

    def test_a_look_that_ends_before_every_ready_says_so_too(self):
        self.ends(Table(ready=115), "^04 at 4x outlasted its look .*Bea ready")

    def test_an_error_while_the_look_is_still_on_is_told_as_it_is(self):
        for table, words, error in (
            (Table(lost=(1.0,)), "^nothing on screen", LookupError),
            (Table(ready=5), "^Bea ready refused", RuntimeError),
        ):
            with self.subTest(words=words):
                self.ends(table, words, error)

    def test_a_game_that_does_not_end_is_not_dealt_over(self):
        for table, words, error in (
            (Table(stuck=True), "never closed", RuntimeError),
            (Table(ended=False), "end board never showed", LookupError),
        ):
            with self.subTest(words=words):
                self.ends(table, words, error)
                self.assertEqual(len(table.of("deal")), 1)

    def test_a_miss_of_an_earlier_deal_is_the_exit_code_whatever_comes_after(self):
        for after in ({}, {"rows": {4.0: 130}}, {"lost": (4.0,)}):
            with self.subTest(after=after):
                table = Table(missed=(1.0,), **after)
                self.assertEqual(table.run("1,4"), 1)
                self.assertIn("did not hold", table.said.getvalue())

    def test_a_touch_of_a_look_that_was_over_is_no_miss(self):
        table = Table(missed=(4.0,), rows={4.0: 130})
        self.assertEqual(table.run("1,4"), 2)
        self.assertNotIn("FAIL", table.said.getvalue())
        self.assertIn("04 your card at 1x: 1 of 1", table.said.getvalue())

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
