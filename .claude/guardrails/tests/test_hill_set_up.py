"""The set-up of a table of eight for `just hill --tables eight` (tool/phone_frames/
quick_taps.py): ten taps by the clock whatever the app answers, five roles in and the
same five out, each tap to the next picture; and the tables of five and ten as they
were. No browser.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import asyncio
import contextlib
import io
import sys
import time
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
import checks  # noqa: E402
import hill as runner  # noqa: E402
import hill_score as hill  # noqa: E402
import hill_sides as sides  # noqa: E402
import moments  # noqa: E402
import quick_taps  # noqa: E402
import script  # noqa: E402

EIGHT = script.TABLES["eight"]
STEP = "03 ten quick taps"


def walked(table="eight"):
    return [m["name"] for m in script.names(1, table, played={"host"})]


class TheTableOfEight(unittest.TestCase):
    def test_eight_sit_down_the_taps_come_and_then_the_deal(self):
        self.assertEqual(EIGHT.seats, 8)
        names = walked()
        self.assertLess(names.index("02 table, eight seated"), names.index(STEP))
        deal = next(i for i, n in enumerate(names) if "Start the game" in n)
        self.assertLess(names.index(STEP), deal)

    def test_five_roles_that_are_not_in_the_deck_go_in_and_come_out(self):
        self.assertEqual(len(set(EIGHT.quick)), 5)
        self.assertFalse(set(EIGHT.quick) & set(EIGHT.deck))
        self.assertEqual(sum(EIGHT.deck.values()), EIGHT.seats + 3)

    def test_the_deck_is_set_before_the_taps_and_again_after_them(self):
        done = []

        class Notes(script._Names):
            async def quick(self, name, presses, _same):
                done.append((name, len(presses)))

        class Told(script._NoTable):
            async def settings(self, _settings):
                done.append(_settings["roles"])

        with script.keys_only():
            asyncio.run(script.host_leg(Notes("host"), Told(), EIGHT, 1))
        self.assertEqual(done, [EIGHT.deck, (STEP, 10), EIGHT.deck, EIGHT.deck])

    def test_five_and_ten_never_open_the_set_up(self):
        for table in ("five", "ten"):
            self.assertFalse([n for n in walked(table) if n.startswith("03")], table)


class OnlyAtItsTable(unittest.TestCase):
    def test_it_is_the_tables_of_eight_and_no_others(self):
        every = [n for n, _, _ in hill.MOMENTS]
        self.assertEqual(hill.wanted("", "eight"), every)
        for table in ("five", "ten"):
            self.assertEqual(
                hill.wanted("", table), [n for n in every if n != "set-up"]
            )

    def test_each_step_of_eight_is_in_one_moment_or_beside(self):
        self.assertEqual([n for n in walked() if hill.place(n) == "set-up"], [STEP])
        self.assertEqual({hill.place(n) for n in walked()} - {None},
                         set(hill.wanted("", "eight")))  # fmt: skip

    def test_asked_for_at_five_it_is_refused_with_the_table_it_is_at(self):
        said = io.StringIO()
        with contextlib.redirect_stderr(said), self.assertRaises(SystemExit):
            runner.options(["--moments", "set-up"])
        self.assertIn("eight", said.getvalue())
        runner.options(["--moments", "set-up", "--tables", "eight"])


class Phone:
    """A page whose every reply to a finger takes `slow` s; `heard`: the fingers it
    says it got."""

    def __init__(self, slow, heard=10):
        self.slow, self.heard = slow, heard
        self.sent, self.fingers, self.shots = [], [], [(1000.6, b"")]
        self.film, self.width, self.cdp, self.page = None, 411, self, self

    async def send(self, _what, how):
        self.fingers.append((time.monotonic(), how["type"], how["touchPoints"]))
        await asyncio.sleep(self.slow)

    async def evaluate(self, _script, *_):
        return [500.0 + 150 * i for i in range(self.heard)]

    async def now(self):
        return 400.0

    async def origin(self):
        return 1_000_000.0

    async def base(self):
        return 0

    async def screencast(self, _on):
        return None


def tapped(phone, deck=True):
    run = moments.Run(SimpleNamespace(), phone, None, {}, True)
    run.boxes[STEP] = [{"x": 10 * i, "y": 0, "w": 10, "h": 10} for i in range(10)]
    run.expect[STEP] = {"actions": [], "answer": None}

    async def still(*_, **__):
        return None

    async def same():
        return deck

    steps = mock.patch.object(moments.Run, "_steps", lambda *_: [(0.1, 0.2)])
    with steps, mock.patch.object(moments.Run, "quiet", still):
        asyncio.run(run.quick(STEP, [None] * 10, same))
    return run.moments[0]


class ByTheClock(unittest.TestCase):
    def test_a_slow_answer_does_not_hold_the_next_finger_back(self):
        phone = Phone(slow=1.0)
        tapped(phone)
        downs = [at for at, kind, _ in phone.fingers if kind == "touchStart"]
        self.assertEqual(len(downs), 10)
        self.assertLess(downs[-1] - downs[0], 9 * quick_taps.APART + 0.5)
        self.assertGreaterEqual(downs[-1] - downs[0], 9 * quick_taps.APART - 0.01)
        kinds = [kind for _, kind, _ in phone.fingers]
        self.assertEqual(kinds, ["touchStart", "touchEnd"] * 10)
        self.assertEqual([p[0]["x"] for _, _, p in phone.fingers if p],
                         [10 * i + 5 for i in range(10)])  # fmt: skip

    def test_it_begins_at_the_first_finger_and_keeps_them_all(self):
        got = tapped(Phone(0))
        self.assertEqual((got["t0"], len(got["downs"])), (500.0, 10))
        self.assertTrue(got["same_deck"])

    def test_a_deck_that_ended_otherwise_is_kept_and_said_not_lost(self):
        self.assertFalse(tapped(Phone(0), deck=False)["same_deck"])

    def test_a_finger_the_page_never_got_loses_the_step(self):
        with self.assertRaisesRegex(checks.Lost, "9 of 10"):
            tapped(Phone(0, heard=9))


def game(late=0.0, same=True):
    """A game of eight whose only moving is after its ten taps: a picture `20 + i` ms
    after tap i (`late` more after the last)."""
    downs = [1000.0 + 150 * i for i in range(10)]
    drawn = [d + 20 + i + (late if i == 9 else 0) for i, d in enumerate(downs)]
    page = {
        "frames": [[d - 5, 4, 4] for d in drawn], "lt": [],
        "hill": {"asks": [], "posts": [d - 1 for d in drawn], "drawn": drawn, "decodes": []},
    }  # fmt: skip
    step = {"name": STEP, "kind": "transition", "t0": 1000.0, "t1": 3000.0,
            "downs": downs, "same_deck": same}  # fmt: skip
    ran = {"build": "wasm", "own_thread": True, "isolated": True}
    return {"ran": ran, "lost": None, "table": "eight", "moments": "set-up",
            "runs": [{"rec": page, "moments": [step]}]}  # fmt: skip


class EachTapToTheNextPicture(unittest.TestCase):
    def test_the_median_and_the_worst_of_the_ten(self):
        got = hill.game_of(game(late=100))["set-up"]
        self.assertEqual((got["tap_ms"], got["tap_worst_ms"]), (24.5, 129))
        self.assertEqual((got["work_ms"], got["repaints"]), (40, 10))

    def test_a_tap_that_no_picture_follows_gives_no_number(self):
        raw = game()
        raw["runs"][0]["moments"][0]["downs"][9] = 2900.0
        got = hill.game_of(raw)["set-up"]
        self.assertEqual((got["tap_ms"], got["tap_worst_ms"]), (None, None))

    def test_it_is_said_under_the_table_with_the_decks_that_ended_otherwise(self):
        got = [hill.game_of(game(same=s))["set-up"] for s in (True, False)]
        said = hill.text("eight", hill.table_of([{"set-up": g} for g in got]), 2)
        self.assertIn("tap to the next picture", said)
        self.assertIn("in 1 of 2 games", said)

    def test_two_sides_tell_it_and_are_not_judged_on_it(self):
        a, b = (sides.figures([hill.game_of(game(late=x))] * 5, []) for x in (300, 0))
        rows = {k: r for _, k, _, _, r in sides.compared(a, b)}
        self.assertEqual(rows["tap_worst_ms"], "better")
        self.assertNotIn("tap_worst_ms", sides.JUDGED)


if __name__ == "__main__":
    unittest.main()
