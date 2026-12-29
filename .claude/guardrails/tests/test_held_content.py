"""First mapped held picture and readable opportunity before actual release."""

import asyncio
import base64
import importlib.util
import io
import re
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool" / "phone_frames"))
import bar
import held_content
from app_words import say
from page_probe import FIND, FIND_ANY, OWED

STORY = "g1 Insomniac: 08 hold My night"
CARD = "guest Troublemaker: 04 hold the card"
CONTROL = {"x": 12, "y": 145, "w": 80, "h": 48}
BOX = {"x": 12, "y": 12, "w": 80, "h": 125}


def gate(name, evidence, contact=1500):
    tap = {
        "held_ms": 1500,
        "first_ms": 13,
        "answer_ms": 1762,
        "contact_ms": contact,
        **evidence,
    }
    row = {
        "name": name,
        "kind": "tap",
        "frames": 12,
        "over16": 0,
        "worst_ms": 15,
        "drawing_jobs": 12,
        "drawing_ms_p95": 15,
        "tap": tap,
    }
    return bar.evaluate(
        {
            "rows": [row],
            "expected": [name],
            "profile_recorded": True,
            "ran": {"build": "wasm", "own_thread": True},
            "summary": {"moments": 1},
        }
    )


class HeldBudget(unittest.TestCase):
    def test_only_scripted_holds_need_proof_and_cannot_use_the_footer(self):
        self.assertIsNone(held_content.kind("09 Vote for"))
        for name in CARD, STORY:
            result = gate(name, {})
            self.assertEqual(result["status"], "partial")
            self.assertIn(name, result["checks"]["hold_content_ms"]["missing"])
            self.assertIn("map the game again", bar.render(result))
            self.assertEqual(result["checks"]["tap_first_ms"]["worst"], 13)
            self.assertEqual(result["checks"]["tap_answer_ms"]["eligible"], 0)

    def test_real_contact_and_time_left_are_consistent_and_checked(self):
        held = {
            "kind": "story",
            "first_ms": 485,
            "left_ms": 1015,
            "span_ms": 430,
            "frames": 2,
        }
        result = gate(STORY, {"held": held})
        self.assertEqual(result["status"], "pass")
        self.assertIn("485 ms, 1015 ms before lift", bar.render(result))
        self.assertIn("span 430 ms", bar.render(result))
        for change in (
            {"span_ms": 1016},
            {"frames": 1},
            {"frames": True},
            {"kind": "card"},
            {"first_ms": True},
            {"first_ms": -1},
            {"first_ms": float("nan")},
            {"left_ms": None},
            {"left_ms": 0, "first_ms": 1500, "span_ms": 0},
        ):
            with self.subTest(change=change):
                rating = gate(STORY, {"held": {**held, **change}})
                self.assertEqual(rating["status"], "partial")
        for bad in [None, False, 1250, 1504, float("inf")]:
            with self.subTest(contact=bad):
                self.assertEqual(gate(STORY, {"held": held}, bad)["status"], "partial")

    def test_slow_reveal_can_miss_despite_fast_button(self):
        slow = {
            "kind": "card",
            "first_ms": 1000.1,
            "left_ms": 480,
            "span_ms": 0,
            "frames": 1,
        }
        result = gate(CARD, {"held": slow}, 1480)
        self.assertEqual(result["status"], "miss")
        self.assertEqual(result["checks"]["hold_content_ms"]["misses"], {CARD: 1000.1})


@unittest.skipUnless(importlib.util.find_spec("PIL"), "needs Pillow")
class Pictures(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        from PIL import Image, ImageDraw

        def encode(img, mode="JPEG"):
            stream = io.BytesIO()
            img.save(stream, mode, quality=60)
            return stream.getvalue()

        img = Image.new("L", (110, 200), 22)
        cls.cover = encode(img)
        cls.before = encode(img, "PNG")
        draw = ImageDraw.Draw(img)
        draw.rectangle((14, 145, 88, 182), fill=175)
        cls.pressed = encode(img)
        draw.rectangle((17, 19, 86, 120), fill=217)
        draw.polygon([(22, 30), (77, 30), (48, 80)], fill=49)
        cls.wrong = encode(img)
        draw.text((22, 91), "Drunk", fill=15)
        cls.face = encode(img)
        cls.reference = encode(img, "PNG")
        roi = encode(img.crop((12, 12, 92, 137)), "PNG")
        cls.expected = {
            "held": {"kind": "story", "box": BOX, "png": base64.b64encode(roi).decode()}
        }

    def read(self, sequence, *, expected=None, touches=None, baseline=True):
        before = (20 - 0.1, self.cover)
        phone = SimpleNamespace(
            width=110,
            shots=[before, *[(20 + t / 1000, image) for t, image in sequence]],
        )
        return held_content.measure(
            self.expected if expected is None else expected,
            phone,
            before if baseline else None,
            20,
            touches
            if touches is not None
            else [["pointerdown", 8], ["pointerup", 1258]],
        )

    def test_first_picture_of_the_final_run_before_lift(self):
        result = self.read(
            [
                (34, self.pressed),
                (240, self.face),
                (320, self.wrong),
                (400, self.face),
                (1030, self.face),
                (1260, self.face),
                (1490, self.cover),
            ]
        )
        self.assertEqual(
            result,
            {
                "held": {
                    "kind": "story",
                    "first_ms": 400,
                    "left_ms": 850,
                    "span_ms": 630,
                    "frames": 2,
                }
            },
        )
        self.assertEqual(gate(STORY, result, 1250)["status"], "pass")

    def test_still_image_does_not_invent_a_second_observation(self):
        result = self.read([(810, self.face), (1400, self.cover)])
        self.assertEqual(result["held"]["frames"], 1)
        self.assertEqual(result["held"]["span_ms"], 0)
        self.assertEqual(result["held"]["left_ms"], 440)

    def test_unrelated_motion_missing_words_late_and_stuck_pictures_do_not_count(self):
        for sequence in (
            [(55, self.pressed)],
            [(240, self.wrong)],
            [(240, self.face), (350, self.wrong)],
            [(1250, self.face)],
            [(1360, self.face)],
            [(240, self.face), (240, self.wrong)],
            [(240, self.wrong), (240, self.face)],
            [(-20, self.face), (240, self.face)],
        ):
            result = self.read([*sequence, (1500, self.cover)])
            self.assertIn("missing", result["held"])
        for sequence in ([(230, self.face)], [(230, self.face), (1900, self.face)]):
            self.assertIn("closed", self.read(sequence)["held"]["missing"])

    def test_no_down_up_or_no_reference(self):
        good = [(100, self.face), (1700, self.cover)]
        for touches in (
            [],
            [["pointerdown", 1]],
            [["pointerdown", 1], ["pointercancel", 1500]],
            [["pointerdown", 2], ["pointerup", 1]],
        ):
            self.assertIn("missing", self.read(good, touches=touches)["held"])
        self.assertIn("missing", self.read(good, baseline=False)["held"])
        self.assertEqual(self.read(good, expected={}), {})
        self.assertEqual(
            self.read(good, expected={"held": {"missing": "unseen"}}),
            {"held": {"missing": "unseen"}},
        )

    @mock.patch("held_content.asyncio.sleep", new_callable=mock.AsyncMock)
    def test_map_saves_only_the_stable_role_crop_and_lifts(self, _sleep):
        label = say("NightStoryCopy.cardUp", who=say("NightCopy.you"), role="Insomniac")

        async def answer(js, value=None):
            if js == OWED:
                return 0
            self.assertEqual(js, FIND_ANY)
            assert value is not None
            self.assertTrue(re.search(value[0], label))
            return {**BOX, "label": label}

        phone = mock.AsyncMock()
        phone.page.evaluate.side_effect = answer
        phone.page.screenshot.side_effect = [
            self.before,
            self.before,
            self.reference,
            self.reference,
        ]
        ref = asyncio.run(
            held_content.map_touch(phone, STORY, CONTROL, (0.5, 0.5), 1.5)
        )
        self.assertEqual(set(ref), {"box", "png", "kind"})
        self.assertEqual(ref["box"], BOX)
        self.assertEqual(phone.page.screenshot.await_count, 4)
        phone.press.assert_awaited_once_with(52, 169)
        phone.lift.assert_awaited_once()
        self.assertEqual(
            self.read([(230, self.face), (1400, self.cover)], expected={"held": ref})[
                "held"
            ]["first_ms"],
            230,
        )

    @mock.patch("held_content.asyncio.sleep", new_callable=mock.AsyncMock)
    def test_map_rejects_a_hidden_label_and_releases_after_errors(self, _sleep):
        target = say("CardCopy.headline")
        hidden = say("SpokenCopy.hidden", target=target)
        phone = mock.AsyncMock()
        phone.page.evaluate.return_value = {**BOX, "role": "button", "label": hidden}
        self.assertIsNone(asyncio.run(held_content._shown(phone, CARD, BOX)))
        self.assertEqual(phone.page.evaluate.await_args.args[0], FIND)
        phone.page.evaluate.return_value = {**BOX, "role": "button", "label": target}
        self.assertEqual(
            asyncio.run(held_content._shown(phone, CARD, BOX)),
            {**BOX, "h": BOX["h"] + 24},
        )
        phone.page.screenshot.return_value = self.before
        phone.page.evaluate.side_effect = RuntimeError("unavailable")
        with self.assertRaisesRegex(RuntimeError, "unavailable"):
            asyncio.run(held_content.map_touch(phone, CARD, BOX, (0.5, 0.5), 3.5))
        phone.lift.assert_awaited_once()
