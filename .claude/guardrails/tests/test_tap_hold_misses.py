"""How a tap-hold run ends (tool/tap_hold/misses.py), on made-up touches and a pretend
phone: its exit code, and what a failed one says of each missed touch and keeps.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import argparse
import asyncio
import contextlib
import io
import itertools
import json
import shutil
import sys
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool" / "tap_hold"))
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
import misses  # noqa: E402

# The browser's and the network's packages are the tools' own: both are pretend here.
with mock.patch.dict(
    sys.modules,
    {k: mock.MagicMock() for k in ("httpx", "playwright", "playwright.async_api")},
):
    import check

CARD = "06 own night card"
BOX = {"x": 100, "y": 400, "w": 200, "h": 300, "label": "You"}


def timing(**said):
    """What the page recorded of one good hold: down at 50 s, up 6.4 s later."""
    return {
        "down": [[50_000, 50_010]],
        "up": [[56_400, 56_900]],
        "spell": None,
        "frames": [49_990, 50_020, 51_020, 53_520, 56_800, 57_300],
        "downs": [[50_000, 50_010]],
        "ups": [[56_400, 56_900]],
        "cancels": [],
        "shown": ["You"],
        "came": 20_000,
        "sent": [200, 550],
        "box": BOX,
        "after": BOX,
    } | said


def touch(held=True, tapped=False, kind="long", length=6400, name=CARD, **said):
    ms = 6400 if kind == "long" else 80
    return (name, 4.0, 0, kind, ms, length, 120, tapped, held, timing(**said))


def ran(results, *argv, stopped=None):
    """The exit code and what was printed, for a game with these touches that
    `stopped` ended early."""

    async def play(args):
        args.kept.results += results
        if stopped:
            raise stopped

    out = io.StringIO()
    with (
        mock.patch.object(check, "play", play),
        mock.patch.object(sys, "argv", ["check.py", "--api", "a", "--app", "b", *argv]),
        contextlib.redirect_stdout(out),
        contextlib.redirect_stderr(out),
    ):
        try:
            check.main()
        except SystemExit as e:
            return e.code, out.getvalue().splitlines()
    raise AssertionError("main() ends with an exit code")


class Ended(unittest.TestCase):
    def failed(self, results, **how):
        code, lines = ran(results, **how)
        folder = Path(lines[-1])
        self.assertTrue(folder.is_dir(), "\n".join(lines))
        self.addCleanup(shutil.rmtree, folder)
        return code, lines, folder


class AFailedRun(Ended):
    def test_the_missed_touch_is_told_beside_one_that_held(self):
        missed = touch(
            held=False,
            shown=["Choose a card"],
            downs=[[50_000, 50_010], [50_700, 50_710]],
            cancels=[[50_650, 50_660]],
            after=BOX | {"y": 340},
        )
        code, lines, _ = self.failed([touch(), missed, touch()])
        self.assertEqual(code, 1)
        told = [line for line in lines if " of 3, " in line]
        self.assertEqual(len(told), 2, "\n".join(lines))
        for words in (
            "2nd of 3, did not hold",
            "30.0 s after the screen came",
            "measured 6400 ms",
            "4 frames begun from landing to lift, longest gap 3280 ms",
            "2 downs (0, 700 ms), 1 up, 1 cancel (650 ms)",
            'the semantics said "Choose a card"',
            "sent to 200,550 in 200x300 at 100,400; the part after it: 200x300 at 100,340",
        ):
            self.assertIn(words, told[0])
        self.assertIn("1st of 3, as it should (to compare)", told[1])
        self.assertIn("1 down, 1 up, 0 cancels", told[1])
        self.assertIn("the part after it: the same", told[1])

    def test_a_lift_that_never_came_and_a_part_that_went_are_told(self):
        gone = touch(held=False, length=None, up=[], ups=[], shown=[], after=None)
        _, lines, _ = self.failed([gone])
        for words in (
            "measured nothing",
            "1 down, 0 ups",
            "the semantics said nothing new",
            "the part after it: not on the screen",
            "no touch of this row did as it should",
        ):
            self.assertIn(words, "\n".join(lines))

    def test_every_touch_of_the_run_is_kept(self):
        results = [touch(kind="quick", length=80, tapped=True, held=False)]
        results += [touch(), touch(held=False)]
        _, _, folder = self.failed(results)
        kept = json.loads((folder / "touches.json").read_text())
        self.assertEqual([t["kind"] for t in kept], ["quick", "long", "long"])
        self.assertEqual([t["held"] for t in kept], [False, True, False])
        self.assertEqual(kept[2]["part"], CARD)
        self.assertEqual(kept[2]["downs"], [[50_000, 50_010]])


class AGameThatStopped(Ended):
    NIGHT = LookupError("the night never opened")

    def test_a_miss_before_it_is_told_and_is_the_exit_code(self):
        code, lines, folder = self.failed([touch(held=False)], stopped=self.NIGHT)
        self.assertEqual(code, 1)
        told = "\n".join(lines)
        self.assertLess(told.index("FAIL 1 of 1"), told.index("1st of 1, did not hold"))
        self.assertLess(told.index("1st of 1"), told.index("the night never opened"))
        self.assertTrue((folder / "touches.json").is_file())

    def test_without_a_miss_its_rows_are_said_and_it_is_no_verdict(self):
        code, lines, folder = self.failed([touch()], stopped=self.NIGHT)
        self.assertEqual(code, 2)
        self.assertEqual(lines[0], f"{CARD} at 4x: 1 of 1 6400 ms touches held")
        self.assertEqual(len(json.loads((folder / "touches.json").read_text())), 1)

    def test_an_error_nobody_expected_is_no_miss_and_says_where_it_was(self):
        code, lines = ran([], stopped=ValueError("odd"))
        self.assertEqual(code, 2)
        self.assertIn("Traceback", "\n".join(lines))

    def test_one_that_never_began_only_says_why(self):
        code, lines = ran([], stopped=self.NIGHT)
        self.assertEqual((code, len(lines)), (2, 1))


class NothingTouched(unittest.TestCase):
    def test_a_run_without_a_touch_is_refused(self):
        code, lines = ran([])
        self.assertEqual(code, 2)
        self.assertIn("no part was touched", lines[-1])

    def test_a_part_that_is_not_there_is_refused_before_the_game(self):
        for asked in ("07", "06,07"):
            with self.subTest(asked=asked):
                code, lines = ran([touch()], "--parts", asked)
                self.assertEqual(code, 2)
                self.assertIn("no part's name holds ['07']", lines[-1])

    def test_no_quick_touches_are_refused_before_the_game(self):
        code, lines = ran([touch()], "--touches", "0")
        self.assertEqual(code, 2)
        self.assertIn("--touches: at least 1", lines[-1])


class APassingRun(unittest.TestCase):
    def test_it_prints_its_rows_and_its_time_and_keeps_nothing(self):
        with mock.patch.object(misses.tempfile, "mkdtemp") as folder:
            code, lines = ran([touch(), touch(), touch()])
        folder.assert_not_called()
        self.assertEqual(code, 0)
        self.assertEqual(lines[0], f"{CARD} at 4x: 3 of 3 6400 ms touches held")
        self.assertRegex(lines[1], r"^\[tap-hold\] 3 touches in \d+ s$")
        self.assertEqual(len(lines), 2)


class ToldExactlyWhenJudgedWrong(unittest.TestCase):
    def test_a_row_is_told_when_and_only_when_the_verdict_fails_it(self):
        for name, kind, length, tapped, held in itertools.product(
            (CARD, "04 your card"),
            ("quick", "long"),
            (None, 80, 6400),
            (True, False),
            (True, False),
        ):
            row = [touch(held, tapped, kind, length, name)]
            with self.subTest(row=row[0][:9]):
                self.assertEqual(
                    bool(misses.explain(row)), bool(check.verdicts(row)[1])
                )


class Phone:
    """A phone whose touches settle at once; `holds`: which of them show the face."""

    def __init__(self, holds, picture):
        self.holds, self.inflight = iter(holds), 0
        self.cdp = mock.AsyncMock()
        self.page = mock.AsyncMock()
        self.page.evaluate = self.evaluate
        self.page.screenshot.side_effect = [picture] * 9

    async def evaluate(self, script, *_):
        if script == check.SETTLED:
            said = timing(shown=["You"] if next(self.holds) else [])
            read = ("downs", "ups", "cancels", "shown", "frames", "after")
            return {k: said[k] for k in read}
        return {check.START: 0, check.DRAWN: [60_000, 600, 9, 0], check.CAME: 20_000}[
            script
        ]

    async def text(self):
        return "Choose for me"

    async def find(self, _pattern):
        return BOX


class APictureAfterAMiss(unittest.TestCase):
    def touched(self, holds, picture: bytes | Exception = b"png"):
        phone = Phone(holds, picture)
        kept = misses.Kept()
        args = argparse.Namespace(
            dump="", busy="0", touches=0, kept=kept, build="js", long=0
        )
        toucher = check.Toucher(mock.AsyncMock(P=phone), args)
        part = next(p for p in check.PARTS if p.name == CARD)
        pretend = mock.MagicMock(sleep=mock.AsyncMock())
        with mock.patch.object(check, "asyncio", pretend):
            asyncio.run(toucher.part(part, 4.0))
        if kept.made:
            self.addCleanup(shutil.rmtree, kept.made)
        return phone, kept

    def test_touches_that_held_take_no_picture(self):
        phone, kept = self.touched([True, True, True])
        phone.page.screenshot.assert_not_called()
        self.assertIsNone(kept.made)

    def test_only_the_missed_touch_takes_one_and_is_told_with_it(self):
        phone, kept = self.touched([True, False, True])
        phone.page.screenshot.assert_called_once()
        pictures = list(kept.folder().glob("*.png"))
        self.assertEqual([p.read_bytes() for p in pictures], [b"png"])
        self.assertIn(pictures[0].name, "\n".join(misses.explain(kept.results)))
        self.assertEqual(kept.results[1][9]["came"], 20_000)
        self.assertEqual(kept.results[1][9]["sent"], [200, 550])

    def test_a_picture_that_fails_changes_no_verdict(self):
        _, kept = self.touched([True, False, True], OSError("no answer"))
        self.assertEqual([r[8] for r in kept.results], [True, False, True])
        self.assertIn("no answer", "\n".join(misses.explain(kept.results)))


if __name__ == "__main__":
    unittest.main()
