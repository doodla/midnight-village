"""The deck benchmark drives real touch commands and waits for the last pictures."""

import asyncio
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool" / "phone_frames"))
import deck_scroll
import page_probe
import report
from moment_plan import Lost


class Scroll(unittest.TestCase):
    def setUp(self):
        self.clock = 0
        self.sent = []
        phone = self.phone = page_probe.Page(
            mock.Mock(), mock.Mock(send=self.send), 400
        )
        self.screencast = mock.AsyncMock()
        phone.screencast = self.screencast
        phone.base = mock.AsyncMock()
        phone.shots = [(0, 0)]
        phone.now = self.now
        self.run_data = SimpleNamespace(
            P=phone,
            measuring=True,
            boxes={
                deck_scroll.CARD: {"x": 123, "y": 200, "w": 110, "h": 180},
                deck_scroll.DONE: {"y": 850},
            },
            moments=[],
            quiet=self.quiet,
        )

    async def now(self):
        return self.clock * 1000

    async def sleep(self, seconds):
        self.clock += seconds

    async def send(self, method, event):
        self.assertEqual(method, "Input.dispatchTouchEvent")
        self.sent.append(event)

    async def quiet(self, *, name, **options):
        if name in deck_scroll.DRAGS:
            # A new picture after release belongs in this window. Pictures
            # are represented by their distance from the original.
            after = next(self.pictures)
            if after is not None:
                self.phone.shots.append((self.clock + 0.1, after))
        self.clock += 0.5

    def play(self, pictures):
        self.pictures = iter(pictures)
        with (
            mock.patch.object(deck_scroll, "time", monotonic=lambda: self.clock),
            mock.patch.object(deck_scroll, "asyncio", sleep=self.sleep),
            mock.patch.object(deck_scroll.checks, "png", lambda value: value),
            mock.patch.object(
                deck_scroll.checks, "differs", lambda a, b, **_: abs(b - a)
            ),
        ):
            asyncio.run(deck_scroll.play(self.run_data, "^Done"))

    def test_the_short_map_keeps_the_footer_without_scrolling(self):
        self.run_data.measuring = False
        self.run_data.boxes.clear()
        self.phone.find = mock.AsyncMock(return_value={"y": 700})
        self.play([])
        self.assertEqual(self.run_data.boxes[deck_scroll.DONE], {"y": 700})
        self.assertEqual(self.sent, [])

    def test_the_gestures_follow_the_mapped_controls_and_include_settling(self):
        self.play([0.35, 0.001] * 3)
        moments = self.run_data.moments
        self.assertEqual([m["name"] for m in moments], list(deck_scroll.DRAGS))
        self.assertEqual(len(self.sent), 6 * 47)
        for i in range(6):
            first, *moves, last = self.sent[i * 47 : (i + 1) * 47]
            self.assertEqual(first["type"], "touchStart")
            self.assertEqual(last, {"type": "touchEnd", "touchPoints": []})
            self.assertTrue(all(m["type"] == "touchMove" for m in moves))
            start, end = first["touchPoints"][0], moves[-1]["touchPoints"][0]
            self.assertEqual((start["x"], end["x"]), (178, 178))
            self.assertEqual(
                (start["y"], end["y"]), (245, 740) if i % 2 else (740, 290)
            )
        rec = {
            "frames": [],
            "lt": [],
            "loaf": [],
            "compositor_ms": [
                m["t0"] + delta for m in moments for delta in (100, 800, 975)
            ],
            "owed": {"jobs": [[m["t0"] + 800, m["t0"] + 975] for m in moments]},
        }
        raw = {"gpu": "test", "runs": [{"rec": rec, "moments": moments}]}
        result = report.results(raw, {"asked": list(deck_scroll.DRAGS)})
        s = result["summary"]
        self.assertEqual((s["drags"], s["drag_ms_p50"]), (6, 875))
        self.assertEqual((s["drawing_jobs"], s["drawing_ms_p95"]), (6, 175))
        self.assertEqual(s["capture_gaps"], 12)
        self.assertIn("settling after release", report.overview(result))

    def test_a_missing_picture_no_movement_or_a_missed_return_stops_the_run(self):
        for pictures in ([None], [0.001], [0.35, 0.16]):
            with self.subTest(shots=pictures), self.assertRaises(Lost):
                self.play(pictures)
            self.screencast.assert_awaited_with(False)

    def test_an_accidental_deck_change_is_never_a_successful_drag(self):
        self.phone.sent.append(("http://app/api/lobbies/ABCDEF/", "PATCH", 0.7))
        with self.assertRaisesRegex(Lost, "sent a change"):
            self.play([0.35])
