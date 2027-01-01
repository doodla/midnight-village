"""Game commands in phone-frame taps, with a pretend Chrome session."""

import asyncio
import base64
import importlib.util
import io
import json
import sys
import unittest
from collections import defaultdict
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool" / "phone_frames"))
import checks
import moments
import report
from page_probe import Page
from tap_numbers import contact_ms, tapped

WALL = 1_810_000_000
CLOCK = 1200


class Clips(unittest.TestCase):
    @unittest.skipUnless(importlib.util.find_spec("PIL"), "needs Pillow")
    def test_the_depressed_button_can_still_show_zero_ready(self):
        from PIL import Image, ImageDraw

        name = "g1 Drunk: 04 Ready"

        def frame(radius, shift=0, *, ready=None):
            picture = Image.new("RGB", (342, 53), "#d09640")
            draw = ImageDraw.Draw(picture)
            draw.text((150, 12 + shift), "Ready", fill="black")
            if ready is None:
                ready = int(bool(radius))
            draw.text((135, 34 + shift), f"{ready} of 4 ready", fill="black")
            if radius:
                draw.circle((134, 20 + shift), radius, fill="black")
                draw.line(
                    [(130, 20 + shift), (134, 23 + shift), (138, 17 + shift)],
                    "#d09640",
                    2,
                )
            return picture

        def encode(pic, fmt="JPEG"):
            out = io.BytesIO()
            pic.save(out, format=fmt, quality=60)
            return out.getvalue()

        done = frame(8)
        answer = {
            "word": "1 of 4 ready",
            "box": {"x": 0, "y": 0, "w": 342, "h": 53},
            "png": base64.b64encode(encode(done, "PNG")).decode(),
        }
        pressed = encode(frame(0))
        self.assertTrue(checks.shows(answer, pressed, 342))
        self.assertFalse(checks.shows(answer, pressed, 342, count="ready"))
        self.assertIsNotNone(checks.settled_answer(name, answer, frame(0))[1])
        # Same seal and ink, but the numerator failed to advance.
        stale = frame(8, ready=0)
        self.assertTrue(checks.shows(answer, encode(stale), 342))
        self.assertFalse(checks.shows(answer, encode(stale), 342, count="ready"))
        self.assertIsNotNone(checks.settled_answer(name, answer, stale)[1])
        for shift in (-1, 0, 1):
            first = encode(frame(7, shift))
            shots = [(1.227, encode(stale)), (1.294, first), (1.39, encode(done))]
            proof = checks.tap_answer(name, answer, shots, (0.9, pressed), 1, 342)
            self.assertEqual(proof, {"answer_ms": 294, "count_checked": True})
            shots.append((1.45, pressed))
            lost = checks.tap_answer(name, answer, shots, (0.9, pressed), 1, 342)
            self.assertEqual(lost, {"answer_ms": None})

    @unittest.skipUnless(importlib.util.find_spec("PIL"), "needs Pillow")
    def test_shifted_vote_count_accepts_soft_edges_but_rejects_a_wrong_table(self):
        from PIL import Image, ImageDraw, ImageFilter

        def frame(total, *, soft=False):
            picture = Image.new("L", (264, 53), 35)
            draw = ImageDraw.Draw(picture)
            draw.ellipse((60, 12, 76, 28), fill=224)
            draw.text((102, 21), f"1 of {total} voted", fill=224)
            if soft:
                picture = picture.filter(ImageFilter.GaussianBlur(0.6))
                picture = picture.transform(
                    picture.size, Image.Transform.AFFINE, (1, 0, 2, 0, 1, -1)
                )
            out = io.BytesIO()
            picture.save(out, format="JPEG" if soft else "PNG", quality=60)
            return out.getvalue()

        answer = {
            "word": "1 of 6 voted",
            "box": {"x": 0, "y": 0, "w": 264, "h": 53},
            "png": base64.b64encode(frame(6)).decode(),
        }
        wrong, right = frame(8, soft=True), frame(6, soft=True)
        self.assertTrue(checks.shows(answer, wrong, 264))
        self.assertFalse(checks.shows(answer, wrong, 264, count="vote"))
        self.assertTrue(checks.shows(answer, right, 264, count="vote"))
        self.assertIsNotNone(
            checks.settled_answer("09 Vote for", answer, checks.png(frame(8)))[1]
        )
        self.assertIsNone(
            checks.answer_ms(answer, [(1.1, right)], (0.9, right), 1, 264, count="vote")
        )

    def test_bot_actions_the_answer_and_settling_are_separate(self):
        step = {
            "name": "end board",
            "t0": 20,
            "t1": 3020,
            "trigger_done_ms": 800,
            "answer_ms": 1400,
            **checks.transition([(180, 0.1), (2700, 0.6)], ["Play again"]),
        }
        with (
            mock.patch.object(report, "window", return_value={}),
            mock.patch.object(report, "drawing", return_value={}),
        ):
            row = report.measure({}, [step])[0]
        self.assertTrue(row["answer_expected"])
        self.assertEqual(row["first_change_ms"], 180)
        self.assertEqual(row["trigger_done_ms"], 800)
        self.assertEqual(row["answer_ms"], 1400)
        self.assertEqual(row["content_ms"], 2700)

    def test_a_fractional_seat_counter_keeps_the_reference_dimensions(self):
        box = {"x": 24, "y": 265, "w": 48.75, "h": 23}
        for scale in (1, 2):
            pic = mock.Mock()
            checks.cut(pic, box, scale)
            pic.crop.assert_called_once_with(
                (24 * scale, 265 * scale, 72 * scale, 288 * scale)
            )


class VisibleAnswer(unittest.TestCase):
    before = (0.95, "Vote for")
    done = "1 of 6 voted"

    def test_seat_count_is_a_picture_but_disappearance_is_not(self):
        markers = ["~", "!old", "=3 of 6", "Scan to join"]
        self.assertEqual(checks.answer_words(markers), ["3 of 6", "Scan to join"])

    def test_never_time_a_vote_or_ready_with_another_tables_count(self):
        for step, state in (
            ("04 Ready", "ready"),
            ("08 Ready to vote", "ready"),
            ("09 Vote for", "voted"),
        ):
            name = f"g1 Minion: {step}"
            for answer in (None, {}, {"word": f"1 of 8 {state}"}):
                boxes = {name: {}, "_expect": {name: {"answer": answer}}}
                phone = SimpleNamespace(touch=mock.AsyncMock())
                run = moments.Run(
                    SimpleNamespace(tap_ms=70, app="http://127.0.0.1:8371"),
                    phone,
                    None,
                    boxes,
                    True,
                )
                with self.assertRaisesRegex(moments.Lost, "map the run again"):
                    asyncio.run(run.tap(name, "button", [f"1 of 6 {state}"]))
                phone.touch.assert_not_called()

    def test_contact_needs_one_unambiguous_press_and_release(self):
        down, up = ["pointerdown", 85], ["pointerup", 176]
        self.assertEqual(contact_ms([down, up]), 91)
        for stream in ([down], [down, ["pointercancel", 89]], [down, up, down, up]):
            self.assertIsNone(contact_ms(stream))

    def setUp(self):
        def matches(answer, frame, width, *, detail=False, count=False):
            self.assertEqual(width, 390)
            if frame == "similar":
                return not detail
            return frame == answer["word"]

        self.shows = self.enterContext(
            mock.patch.object(checks, "shows", side_effect=matches)
        )

    def test_only_the_final_continuous_match_counts_in_capture_time_order(self):
        shots = [
            (0.7, self.done),  # stale picture before the fresh baseline
            (1.05, self.done),
            (1.24, self.done),
            (1.08, "pressed"),
            (1.15, self.done),
        ]
        self.assertEqual(
            checks.answer_ms({"word": self.done}, shots, self.before, 1, 390), 150
        )
        self.assertEqual(self.shows.call_count, 4)  # baseline and back to "pressed"

    def test_similar_labels_require_detail_in_every_picture(self):
        answer = {"word": "Choose 1 more"}
        baseline = (0.95, "similar")
        old = [(1.05, "similar"), (1.11, "similar")]
        new = [(1.18, answer["word"]), (1.2, answer["word"])]
        self.assertEqual(checks.answer_ms(answer, old + new, baseline, 1, 390), 180)
        self.assertIsNone(checks.answer_ms(answer, old, baseline, 1, 390))
        self.assertIsNone(
            checks.answer_ms(answer, [(0.97, answer["word"]), *new], baseline, 1, 390)
        )

    def test_no_map_baseline_change_or_stable_end_means_no_reading(self):
        last = (1.3, self.done)
        for baseline, shots in (
            (None, [last]),
            ((1, "before"), [last]),
            ((0.95, self.done), [last]),
            (self.before, [(0.95, self.done), last]),
            (self.before, [(0.98, self.done), last]),
            (self.before, [(1, self.done), last]),
            (self.before, []),
            (self.before, [last, (1.4, "gone")]),
            (self.before, [(1.3, "other"), last]),
            (self.before, [last, (1.3, "other")]),
        ):
            with self.subTest(baseline=baseline, shots=shots):
                self.assertIsNone(
                    checks.answer_ms({"word": self.done}, shots, baseline, 1, 390)
                )
        self.assertIsNone(checks.answer_ms(None, [last], self.before, 1, 390))

    def test_opening_takes_its_own_time_from_navigation(self):
        shots = [(0.99, self.done), (1.20, "cover"), (1.49, self.done)]
        answer = {"word": self.done}
        self.assertEqual(checks.opening_ms(answer, shots, 1, 390), 490)
        self.assertIsNone(checks.opening_ms(answer, shots[:-1], 1, 390))
        self.assertIsNone(checks.opening_ms(None, shots, 1, 390))

    def test_the_answer_can_precede_a_reply_or_follow_it_or_have_none(self):
        for reply, issue in (
            (None, None),
            (1.05, None),
            (1.25, None),
            (1.05, "second touch"),
            (1.05, "gave up"),
        ):
            phone = mock.Mock(
                page=mock.AsyncMock(),
                film=None,
                width=390,
                socket_actions=None,
                shots=[self.before],
                requests=[("/api/onuw/games/g/vote/", "POST", 1.02, reply, 200)],
                base=mock.AsyncMock(return_value="screenshot"),
                screencast=mock.AsyncMock(),
                origin=mock.AsyncMock(return_value=0),
                now=mock.AsyncMock(side_effect=[980, 1800]),
            )
            phone.page.evaluate.return_value = [
                ["pointerdown", 1000],
                ["pointerup", 1120],
            ]
            if issue == "second touch":
                phone.page.evaluate.return_value.append(["pointerdown", 1200])
            phone.touch = mock.AsyncMock(
                side_effect=lambda *_, shots=phone.shots: shots.append(
                    (1.14, self.done)
                )
            )
            boxes = {
                "vote": {"label": "Vote", "x": 1, "y": 2, "w": 3, "h": 4},
                "_expect": {"vote": {"answer": {"word": self.done}}},
            }
            run = moments.Run(SimpleNamespace(), phone, None, boxes, True)
            if issue == "gave up":
                run.gave_up.append({"name": "vote"})
            run.check = mock.AsyncMock()
            run.quiet = mock.AsyncMock()
            with (
                mock.patch.object(asyncio, "sleep", mock.AsyncMock()),
                mock.patch.object(run, "_steps", return_value=[(0.05, 0.1)]),
            ):
                asyncio.run(run.tap("vote", "Vote", []))
            run.check.assert_awaited_once_with("vote", 1)
            tap = run.moments[0]["tap"]
            self.assertEqual(tap["answer_ms"], None if issue else 140)
            self.assertEqual(
                tap["contact_ms"], None if issue == "second touch" else 120
            )
            self.assertEqual(tap["final_ms"], 50)
            self.assertNotIn(self.done, json.dumps(tap))


class Events:
    def __init__(self):
        self.callbacks = defaultdict(list)

    def on(self, event, fn):
        self.callbacks[event].append(fn)

    def emit(self, event, data):
        for fn in self.callbacks[event]:
            fn(data)


class Actions(unittest.TestCase):
    def setUp(self):
        self.page, self.cdp = Events(), Events()
        self.phone = Page(self.page, self.cdp)

    def test_release_is_sent_without_waiting_for_chrome_to_finish_the_press(self):
        sent = []

        async def run():
            lifted = asyncio.Event()

            async def send(method, event):
                self.assertEqual(method, "Input.dispatchTouchEvent")
                sent.append(event["type"])
                if event["type"] == "touchStart":
                    await asyncio.wait_for(lifted.wait(), timeout=1)
                else:
                    lifted.set()

            self.phone.cdp = SimpleNamespace(send=send)
            await self.phone.touch(10, 20, hold=0)

        asyncio.run(run())
        self.assertEqual(sent, ["touchStart", "touchEnd"])

    def open(self, name="first", wall=WALL):
        self.cdp.emit(
            "Network.webSocketWillSendHandshakeRequest",
            {
                "requestId": name,
                "timestamp": CLOCK,
                "wallTime": wall,
                "request": {"headers": {"Authorization": "private-credential"}},
            },
        )

    def frame(self, direction, at, payload, name="first", opcode=1):
        self.cdp.emit(
            "Network.webSocketFrame" + direction,
            {
                "requestId": name,
                "timestamp": CLOCK + at / 1000,
                "response": {"opcode": opcode, "payloadData": payload},
            },
        )

    def send(self, at, key=87654321, kind="vote", name="first", lock=True):
        self.frame(
            "Sent",
            at,
            json.dumps(
                {
                    "type": "action",
                    "id": key,
                    "kind": kind,
                    "body": {"target_player_id": "private-target", "lock": lock},
                }
            ),
            name,
        )

    def reply(self, at, key=87654321, status=200, name="first"):
        self.frame(
            "Received",
            at,
            json.dumps(
                {
                    "type": "action_reply",
                    "id": key,
                    "status": status,
                    "body": {"stage": "private-stage"},
                }
            ),
            name,
        )

    def http(self, path, at, duration, method="POST", status=200, body=None):
        req = mock.Mock(
            url="https://game.test/api/" + path,
            method=method,
            post_data_buffer=body,
            timing={"startTime": WALL * 1000 + at, "responseEnd": duration},
        )
        self.page.emit("request", req)
        if status is None:
            self.page.emit("requestfailed", req)
        else:
            self.page.emit("response", mock.Mock(request=req, status=status))
            self.page.emit("requestfinished", req)

    def tap(self, down=0):
        return tapped(
            self.phone,
            {"label": "control"},
            0.07,
            WALL + down / 1000,
            [(0.030, 0.01)],
            [(0.090, 0.04)],
        )

    def test_the_probe_keeps_only_boolean_vote_flags_on_both_routes(self):
        self.open()
        self.send(10, key=1, lock=False)
        self.send(20, key=2, lock="private-flag")
        path = "onuw/games/g/vote/"
        self.http(
            path, 30, 10, body=b'{"lock":true,"target_player_id":"private-target"}'
        )
        self.http(path, 50, 10, body=b'{"lock":false}')
        self.http(path, 70, 10, body=b'{"lock":1}')
        self.http(path, 90, 10, body=b"private-malformed")
        tap = self.tap()
        self.assertEqual(
            [a["lock"] for a in tap["actions"]],
            [False, None, True, False, None, None],
        )
        self.assertNotIn("private-", json.dumps(tap))

    def test_only_fixed_labels_relative_times_flags_and_status_leave_the_probe(self):
        self.open()
        self.send(125)
        self.reply(171)
        tap = self.tap(100)
        self.assertEqual(
            tap["actions"],
            [
                {
                    "kind": "vote",
                    "lock": True,
                    "transport": "websocket",
                    "sent_ms": 25,
                    "reply_ms": 71,
                    "round_trip_ms": 46,
                    "status": 200,
                }
            ],
        )
        self.assertEqual((tap["server_ms"], tap["action_2xx_ms"]), (71, 71))
        self.assertEqual((tap["first_ms"], tap["final_ms"]), (30, 90))
        self.assertIs(tap["before_server"], True)
        self.assertEqual(tap["requests"], [])
        self.assertEqual((self.phone.sent, self.phone.inflight), ([], 0))
        for private in ("private-", "87654321", str(WALL), "target_player_id", "body"):
            self.assertNotIn(private, json.dumps(tap))
        self.assertEqual(
            self.tap(130)["actions"], [], "a late reply belongs to its send"
        )

    def test_connection_close_then_reuse_of_the_transport_id(self):
        self.open()
        self.send(10)
        self.cdp.emit("Network.webSocketClosed", {"requestId": "first"})
        self.open("second", WALL + 0.1)
        self.send(20, name="second")
        self.reply(140)
        self.reply(75, name="second")
        tap = self.tap()
        self.assertEqual([a["reply_ms"] for a in tap["actions"]], [None, 175])
        self.assertEqual(tap["server_ms"], 175)

    def test_two_live_connections_and_out_of_order_replies(self):
        self.open()
        self.open("other")
        self.send(5, 1, "action")
        self.send(10, 1, "ready", "other")
        self.send(12, 2, "night-results/seen")
        self.reply(20, 2)
        self.reply(32, 1, 409, "other")
        self.reply(44, 1)
        self.reply(46, 1, 500)
        actions = self.tap()["actions"]
        self.assertEqual(
            [(a["kind"], a["reply_ms"], a["status"]) for a in actions],
            [("action", 44, 200), ("ready", 32, 409), ("night_results_seen", 20, 200)],
        )

    def test_no_clock_bad_frames_and_unrelated_events_give_no_action(self):
        self.send(1)
        self.open(wall=None)
        self.send(2)
        self.open()
        self.reply(3)
        for text in (
            '{"type":"ping"}',
            '{"type":"actions"}',
            '{"action":',
            '["action"]',
        ):
            self.frame("Sent", 5, text)
        self.frame(
            "Sent", 6, '{"type":"action","id":1,"kind":"vote","body":{}}', opcode=2
        )
        for key in (True, 0, 2**53, "17"):
            self.send(10, key)
        for bad_kind in (["vote"], "private-path", "ping"):
            self.send(15, kind=bad_kind)
        self.reply(22)
        tap = self.tap()
        self.assertEqual(tap["actions"], [])
        self.assertIsNone(tap["server_ms"])
        self.assertEqual(tap["before_server"], "no request")

    def test_reads_and_invalid_replies_never_acknowledge_a_vote(self):
        self.open()
        self.send(25)
        self.http("onuw/games/g/me/", 27, 12, "GET")
        self.http("onuw/games/g/vote/", 28, 12, "OPTIONS")
        self.http("onuw/games/g/ready/", 30, 16)
        self.reply(10)
        self.reply(41, key=2)
        self.reply(42, status=True)
        self.reply(45, status=800)
        tap = self.tap()
        self.assertIsNone(tap["server_ms"])
        self.assertIsNone(tap["action_2xx_ms"])
        self.assertEqual(tap["before_server"], "no reply")

    def test_http_fallback_success_and_socket_failure_are_separate(self):
        self.open()
        self.send(10)
        self.reply(50, status=401)
        self.http("onuw/games/g/me/", 20, 10, "GET")
        self.http("onuw/games/private-game/vote/?token=private-query", 80, 70)
        tap = self.tap()
        self.assertEqual((tap["server_ms"], tap["action_2xx_ms"]), (50, 150))
        self.assertEqual([a["status"] for a in tap["actions"]], [401, 200])
        self.assertEqual(tap["actions"][1]["transport"], "http")
        self.assertNotIn("private-", json.dumps(tap))
        self.assertEqual(len(self.phone.sent), 2)
        self.assertEqual(self.phone.inflight, 0)

    def test_http_can_win_the_race_or_be_the_only_transport(self):
        self.http("onuw/games/g/vote/", 10, 60)
        self.http("onuw/games/g/me/", 12, 2, "GET")
        self.assertEqual(self.tap()["server_ms"], 70)
        self.open()
        self.send(5)
        self.reply(91)
        self.assertEqual(self.tap()["action_2xx_ms"], 70)

    def test_a_failed_http_recovery_cannot_turn_a_read_into_a_reply(self):
        self.open()
        self.send(5)
        self.cdp.emit("Network.webSocketClosed", {"requestId": "first"})
        self.http("onuw/games/g/vote/", 30, 5, status=None)
        self.http("onuw/games/g/me/", 45, 4, "GET")
        tap = self.tap()
        self.assertEqual(
            [a["transport"] for a in tap["actions"]], ["websocket", "http"]
        )
        self.assertIsNone(tap["server_ms"])
        self.assertIsNone(tap["action_2xx_ms"])
        self.assertEqual(tap["before_server"], "no reply")
        self.assertEqual(self.phone.inflight, 0)

    def test_ordinary_http_taps_still_report_their_server_time(self):
        self.http("lobbies/", 3, 20)
        tap = self.tap()
        self.assertEqual((tap["server_ms"], tap["before_server"]), (23, False))
        self.assertIsNone(tap["action_2xx_ms"])
        self.assertEqual(tap["requests"], ["POST /lobbies/ 3+20 ms"])


if __name__ == "__main__":
    unittest.main()
