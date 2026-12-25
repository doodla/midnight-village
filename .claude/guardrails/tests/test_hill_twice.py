"""`just hill --twice` (tool/phone_frames/hill_twice.py): the second game is the first
again, seat for seat; each moment's first time beside its second, the one that cost most
more first; the compile slices inside the longest stretch of a trace. No browser.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
import hill as runner  # noqa: E402
import hill_score as hill  # noqa: E402
import hill_twice as twice  # noqa: E402
import script  # noqa: E402

FIVE = script.TABLES["five"]


def walked():
    run = script._Names("host")
    with script.keys_only():
        script.asyncio.run(script.host_leg(run, script._NoTable(), FIVE.twice(), 2))
    return run.found


def game(costs):
    """A game played twice at five: `costs` {step's name: ms of one task in it}."""
    steps, tasks = [], []
    for i, m in enumerate(walked()):
        t0 = 1000 * i
        steps.append({"name": m["name"], "kind": m["kind"], "t0": t0, "t1": t0 + 900})
        tasks += [
            [t0 + 100, ms] for part, ms in costs.items() if m["name"].endswith(part)
        ]
    rec = {
        "frames": [],
        "lt": tasks,
        "mark": "pf-clock-x",
        "markAt": 0,
        "hill": {"asks": [], "posts": [], "drawn": [], "decodes": []},
    }
    return {
        "ran": {"build": "wasm", "own_thread": True, "isolated": True},
        "lost": None,
        "table": "five",
        "twice": True,
        "runs": [{"rec": rec, "moments": steps}],
    }


COSTS = {
    "g1 Troublemaker: 04 Ready": 300,
    "g2 Troublemaker: 04 Ready": 100,
    "g1 Troublemaker: 09 pick Bea": 700,
    "g2 Troublemaker: 09 pick Bea": 90,
}


class TheSecondGame(unittest.TestCase):
    def test_it_is_the_first_again_seat_for_seat(self):
        self.assertEqual(FIVE.twice().games, [FIVE.games[0]] * 2)
        self.assertEqual(len(FIVE.games), 1)

    def test_its_steps_are_the_first_games(self):
        names = [m["name"] for m in walked()]
        first, second = (
            [n[3:] for n in names if n.startswith(g)] for g in ("g1 ", "g2 ")
        )
        self.assertEqual(first, second)
        self.assertTrue(first)

    def test_named_moments_end_after_the_second_game_has_them(self):
        missing = {n: mock.MagicMock() for n in ("websockets", "playwright", "httpx",
                                                 "playwright.async_api")}  # fmt: skip
        with mock.patch.dict(sys.modules, missing):
            import hill_game

        args = SimpleNamespace(moments="card", table="five", twice=False)
        self.assertRegex(hill_game.last_step(args), "^g1 .*04 Ready")
        args.twice = True
        self.assertRegex(hill_game.last_step(args), "^g2 .*04 Ready")


class FirstBesideSecond(unittest.TestCase):
    def test_a_game_is_scored_by_its_first_time_as_ever(self):
        got = hill.game_of(game(COSTS))
        self.assertEqual(got["card"]["work_ms"], 300)
        self.assertEqual(hill.game_of(game(COSTS), 2)["card"]["work_ms"], 100)

    def test_what_happens_once_has_no_second_time(self):
        got = hill.game_of(game(COSTS), 2)
        self.assertNotIn("arrive", got)
        self.assertNotIn("friends sit down", got)
        self.assertIn("end", got)

    def test_the_moment_that_cost_most_more_the_first_time_leads(self):
        rows = twice.paired([game(COSTS), game({**COSTS, "g1 x": 1})])
        self.assertEqual([r["moment"] for r in rows[:2]], ["vote", "card"])
        self.assertEqual(rows[0]["more"]["work_ms"]["median"], 610)
        self.assertEqual(rows[1]["second"]["longest_ms"]["median"], 100)

    def test_the_difference_is_each_games_own(self):
        # 300-100 and 800-700: two games, two differences.
        other = {"g1 Troublemaker: 04 Ready": 800, "g2 Troublemaker: 04 Ready": 700}
        rows = twice.paired([game(COSTS), game(other)])
        card = next(r for r in rows if r["moment"] == "card")
        more = card["more"]["work_ms"]
        self.assertEqual((more["low"], more["high"]), (100, 200))

    def test_the_table_says_what_else_differs(self):
        said = twice.text("five", twice.paired([game(COSTS)]), 1, None)
        self.assertLess(said.index("| vote"), said.index("| card"))
        self.assertIn("same roles", said)
        self.assertIn("taught", said)


class Compiling(unittest.TestCase):
    def trace(self, *slices, partial=False):
        """`slices`: (name, ms on the page's clock, ms long, thread)."""
        zero, folder = 5_000_000, tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        path = Path(folder.name) / "t.json"
        mark = {"name": "pf-clock-x", "ph": "I", "cat": "blink.user_timing"}
        path.write_text(
            json.dumps(
                [{**mark, "ts": zero, "pid": 1, "tid": 1}]
                + [
                    {"name": n, "ph": "X", "cat": "v8", "ts": zero + at * 1000,
                     "dur": ms * 1000, "pid": 1, "tid": tid}
                    for n, at, ms, tid in slices
                ]
            )
        )  # fmt: skip
        if partial:
            Path(f"{path}.partial").write_text("filled")
        return path

    def test_only_the_longest_stretchs_own_slices_count_and_nested_time_once(self):
        raw = game(COSTS)
        at = next(
            s["t0"] for s in raw["runs"][0]["moments"] if s["name"] == "g1 Troublemaker: 04 Ready"
        ) + 100  # fmt: skip
        path = self.trace(
            ("wasm.CompileLazy", at + 10, 20, 1),
            ("v8.compile", at + 50, 10, 1),
            ("wasm.CompileLazy", at + 52, 4, 1),
            ("wasm.CompileLazy", at + 80, 30, 2),  # another thread
            ("wasm.CompileLazy", at + 400, 30, 1),  # after the stretch
            ("V8.GC_SCAVENGER", at + 100, 30, 1),
        )
        got = twice.compiling(raw, path)
        self.assertEqual(
            got["card"]["first"], {"longest_ms": 300, "slices": 3, "ms": 30}
        )
        self.assertEqual(got["card"]["second"]["slices"], 0)

    def test_past_the_end_of_a_cut_trace_nothing_is_said(self):
        path = self.trace(("wasm.CompileLazy", 10, 5, 1), partial=True)
        got = twice.compiling(game(COSTS), path)
        self.assertIsNone(got["card"]["first"]["slices"])


class TheCommand(unittest.TestCase):
    def played(self, *words):
        names = []

        def play(out, table, name, *more, **_):
            (out / f"{table}-{name}.log").write_text("its last words")
            names.append((name, more))
            return 0

        with (
            tempfile.TemporaryDirectory() as out,
            mock.patch.object(runner, "play", play),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            args = runner.options(["--games", "2", "--twice", *words])
            runner.play_table(Path(out), "five", args)
        return names

    def test_every_game_and_the_map_play_twice_and_nothing_is_counted(self):
        got = self.played()
        self.assertEqual([n for n, _ in got], ["map", "g1", "g2"])
        self.assertTrue(all("--twice" in more for _, more in got))

    def test_a_trace_is_one_game_more(self):
        name, more = self.played("--trace")[-1]
        self.assertEqual(name, "trace")
        self.assertIn("--compiling", more)

    def refused(self, *words):
        with self.assertRaises(SystemExit), contextlib.redirect_stderr(io.StringIO()):
            runner.options([*words])

    def test_what_cannot_be_asked_together_is_refused(self):
        self.refused("--trace")
        self.refused("--twice", "--moments", "arrive")
        self.refused("--twice", "--sides", str(ROOT), str(ROOT))

    def test_the_openings_are_left_out(self):
        self.assertEqual(runner.tables_of(runner.options(["--twice"])), ["five", "ten"])


if __name__ == "__main__":
    unittest.main()
