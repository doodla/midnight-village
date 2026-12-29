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


def gate(name, evidence, contact=1500, **extra):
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
        "drawing_ms_max": 25,
        "drawing_ms_p95": 15,
        "tap": tap,
    }
    return bar.evaluate(
        {
            "rows": [row],
            "expected": [name],
            "profile_recorded": True,
            "ran": {"build": "wasm", "own_thread": True},
            "summary": {"moments": 1, "pages": 1},
            **extra,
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

    def test_old_map_cannot_make_a_new_capture_pass_without_cover_evidence(self):
        held = {
            "kind": "card",
            "first_ms": 210,
            "left_ms": 1040,
            "span_ms": 0,
            "frames": 1,
        }
        legacy = gate(CARD, {"held": held}, 1250)
        self.assertEqual(legacy["status"], "pass")
        self.assertIn("Covered image after lift · unmeasured", bar.render(legacy))
        pages = [{"pageerror": 0, "crash": 0, "console_error": 0}]
        fresh = gate(CARD, {"held": held}, 1250, runtime_by_page=pages)
        self.assertEqual(fresh["status"], "partial")
        self.assertIn("cover after lift", fresh["reason"])
        self.assertEqual(fresh["checks"]["hold_content_ms"]["worst"], 210)
        held["cover_ms"] = 1600
        self.assertEqual(
            gate(CARD, {"held": held}, 1250, runtime_by_page=pages)["status"], "pass"
        )
        held["cover_missing"] = "conflicting photos"
        self.assertEqual(gate(CARD, {"held": held}, 1250)["status"], "partial")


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
        # The covered picture can change once the player learns the gesture.
        img = Image.new("L", (110, 200), 22)
        ImageDraw.Draw(img).rectangle((23, 25, 47, 41), fill=220)
        cls.restored = encode(img)
        cls.after = encode(img, "PNG")
        cls.moved = encode(
            img.transform(img.size, Image.Transform.AFFINE, (1, 0, -7, 0, 1, 0))
        )
        cls.mapped = {
            "held": {
                **cls.expected["held"],
                "kind": "card",
                "cover_png": held_content._encode(img.crop((12, 12, 92, 137))),
            }
        }

    def read(self, sequence, *, expected=None, touches=None, baseline=True, base=None):
        before = (20 - 0.1, base or self.cover)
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

    def test_cover_needs_the_last_run_of_the_restored_image_after_the_actual_lift(self):
        result = self.read(
            [
                (320, self.face),
                (1260, self.restored),
                (1360, self.face),
                (1400, self.cover),
                (1430, self.moved),
                (1700, self.restored),
                (1490, self.restored),
            ],
            expected=self.mapped,
        )
        self.assertEqual(result["held"]["cover_ms"], 240)
        self.assertEqual(result["held"]["first_ms"], 320)
        report = bar.render(gate(CARD, result, 1250))
        self.assertIn("Covered image after lift · 240 ms", report)
        self.assertIn("measured on 1 / 1 holds", report)
        self.assertNotIn("cover_png", str(result))

    def test_missing_or_ambiguous_cover_does_not_become_zero_or_change_the_reveal(self):
        cases = (
            [(1250, self.restored)],
            [(1340, self.cover)],
            [(1390, self.restored), (1510, self.moved)],
            [(1400, self.moved), (1400, self.restored)],
            [(1400, self.restored), (1400, self.moved)],
        )
        for tail in cases:
            result = self.read([(210, self.face), *tail], expected=self.mapped)
            self.assertEqual(result["held"]["first_ms"], 210)
            self.assertNotIn("cover_ms", result["held"])
            self.assertIn("cover_missing", result["held"])
            self.assertEqual(gate(CARD, result, 1250)["status"], "partial")
        for extra in (
            {},
            {"cover_png": "!"},
            {"cover_png": self.expected["held"]["png"]},
            {"cover_png": base64.b64encode(self.after).decode()},
        ):
            result = self.read(
                [(240, self.face), (1300, self.restored)],
                expected={"held": {**self.expected["held"], "kind": "card", **extra}},
            )
            self.assertNotIn("cover_ms", result["held"])
            self.assertIn(
                "Covered image after lift · unmeasured",
                bar.render(gate(CARD, result, 1250)),
            )

    def test_one_observed_cover_and_no_invented_timing(self):
        result = self.read(
            [(220, self.face), (1294, self.restored)], expected=self.mapped
        )
        self.assertEqual(result["held"]["cover_ms"], 44)
        for value in (False, -2, "0", None, float("inf")):
            result["held"]["cover_ms"] = value
            self.assertEqual(gate(CARD, result, 1250)["status"], "partial")
            self.assertIn(
                "measured on 0 / 1 holds", bar.render(gate(CARD, result, 1250))
            )
        for touches in ([], [["pointerdown", 8], ["pointercancel", 1258]]):
            result = self.read(
                [(200, self.face), (1300, self.restored)],
                expected=self.mapped,
                touches=touches,
            )
            self.assertIn("missing", result["held"])
            self.assertNotIn("cover_ms", result["held"])

    @mock.patch("held_content.asyncio.sleep", new_callable=mock.AsyncMock)
    def test_map_uses_a_stable_covered_area_at_the_original_position(self, _sleep):
        label = say("SpokenCopy.hidden", target=say("CardCopy.headline"))
        phone = mock.AsyncMock()
        for changes, first, owed, saved in (
            ({}, self.after, 0, True),
            ({"y": 155}, self.after, 0, False),
            ({"label": say("CardCopy.headline")}, self.after, 0, False),
            ({}, self.after, 1, False),
            ({}, self.reference, 0, False),
        ):
            ref = {**self.expected["held"], "kind": "card"}
            returned = {**CONTROL, "label": label, "role": "button", **changes}
            phone.page.screenshot.side_effect = [first, self.after] * 5
            phone.page.evaluate.return_value = owed
            asyncio.run(held_content.map_cover(phone, ref, CONTROL, returned))
            self.assertEqual("cover_png" in ref, saved)
            if saved:
                self.assertEqual(ref["cover_png"], self.mapped["held"]["cover_png"])
            else:
                self.assertIn("cover_missing", ref)

    @mock.patch("held_content.asyncio.sleep", new_callable=mock.AsyncMock)
    def test_map_waits_for_the_card_turn_to_settle_and_rechecks_the_label(self, _sleep):
        label = say("SpokenCopy.hidden", target=say("CardCopy.headline"))
        hidden = {**CONTROL, "label": label, "role": "button"}
        for status in (hidden, {**hidden, "y": 155}, None):
            phone = mock.AsyncMock()
            ref = {**self.expected["held"], "kind": "card"}
            phone.page.screenshot.side_effect = [
                self.reference,
                self.after,
                self.after,
                self.after,
            ]
            phone.page.evaluate.side_effect = [0, 1, 0, status]
            asyncio.run(held_content.map_cover(phone, ref, CONTROL, hidden))
            self.assertEqual("cover_png" in ref, status == hidden)
            phone.touch.assert_not_called()

    @mock.patch("held_content.asyncio.sleep", new_callable=mock.AsyncMock)
    def test_return_to_verified_board_includes_rail_and_this_rooms_badges(self, _sleep):
        from PIL import Image, ImageDraw

        control = {**CONTROL, "x": 16}
        target = say("TalkCopy.myNight")
        visible = {**control, "label": target, "role": "button"}
        hidden = {**visible, "label": say("SpokenCopy.hidden", target=target)}
        tag = {"x": 17, "y": 91, "w": 36, "h": 20}
        phone = mock.AsyncMock()
        phone.page.screenshot.side_effect = [self.after, self.after]
        phone.page.evaluate.side_effect = [None, hidden, 0, tag]
        ref = dict(self.expected["held"])
        asyncio.run(held_content.map_cover(phone, ref, control, visible))
        png = ref["cover_png"]
        assert isinstance(png, str)
        self.assertEqual(
            held_content.checks.png(base64.b64decode(png)).width, 88
        )  # 80px story + 8px rail
        phone.touch.assert_not_called()

        def changed(*areas):
            image = Image.open(io.BytesIO(self.after)).copy()
            for area in areas:
                ImageDraw.Draw(image).rectangle(area, fill=222)
            stream = io.BytesIO()
            image.save(stream, "JPEG", quality=60)
            return stream.getvalue()

        badge = (22, 96, 38, 112)
        mine = changed(badge)
        marked = changed(badge, (92, 40, 99, 60))
        wrong_deck = changed(badge, (61, 34, 76, 57))
        result = self.read(
            [(301, self.face), (1300, mine), (1340, marked), (1400, mine)],
            expected={"held": ref},
            base=mine,
        )
        self.assertNotIn("cover_missing", result["held"])
        self.assertEqual(result["held"]["cover_ms"], 150)
        self.assertIn(
            "Covered image after lift · 150 ms",
            bar.render(gate(STORY, result, 1250)),
        )
        for before, shots, board in (
            (mine, [(1300, marked)], ref),
            (mine, [(1300, mine), (1400, self.restored)], ref),
            (mine, [(1300, mine), (1300, marked)], ref),
            (mine, [(1250, mine)], ref),
            (mine, [(-1, marked), (1300, mine)], ref),
            (wrong_deck, [(1300, wrong_deck)], ref),
            (mine, [(1300, mine)], {**ref, "deck_height": False}),
            (mine, [(1300, mine)], {**ref, "cover_png": "invalid"}),
        ):
            outcome = self.read(
                [(301, self.face), *shots], expected={"held": board}, base=before
            )
            self.assertNotIn("cover_ms", outcome["held"])
            self.assertIn("cover_missing", outcome["held"])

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
