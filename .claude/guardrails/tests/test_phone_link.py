"""Synthetic relay tests. No network, server, subprocess or browser is needed."""

import asyncio
import json
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
import api_link as link  # noqa: E402
import bar  # noqa: E402
import phone_relay as relay  # noqa: E402
import report  # noqa: E402


def args(**options):
    opts = {
        "app": "http://127.0.0.1:8371",
        "api": "http://127.0.0.1:8237",
        "api_link": True,
        "analyse": False,
    }
    return SimpleNamespace(**(opts | options))


def counters():
    return {
        "app": 2,
        "api": 3,
        "blocked": 0,
        "faults": 0,
        "up": {"bytes": 1421, "min_us": 75200},
        "down": {"bytes": 5731, "min_us": 75100},
    }


def handshake(port, address=b"\x01\x7f\0\0\x01", cmd=1):
    return bytes((5, 1, 0, 5, cmd, 0)) + address + port.to_bytes(2, "big")


def stream(content):
    reader = asyncio.StreamReader()
    reader.feed_data(content)
    reader.feed_eof()
    return reader


def writer():
    return mock.Mock(drain=mock.AsyncMock())


class ControlledPath(unittest.IsolatedAsyncioTestCase):
    async def test_static_rule_has_exact_origin_and_no_catch_all(self):
        cdp = mock.Mock(send=mock.AsyncMock(return_value={"ruleIds": ["ok"]}))
        await link.shape(cdp, args())
        cdp.send.assert_awaited_once()
        method, config = cdp.send.await_args.args
        self.assertEqual(method, "Network.emulateNetworkConditionsByRule")
        self.assertEqual(
            config["matchedNetworkConditions"],
            [
                {
                    "urlPattern": "http://127.0.0.1:8371/*",
                    "latency": 150,
                    "uploadThroughput": 375000,
                    "downloadThroughput": 1125000,
                }
            ],
        )
        cdp.send.return_value = {"ruleIds": []}
        with self.assertRaises(RuntimeError):
            await link.shape(cdp, args())
        await link.shape(cdp, args(api_link=False))
        self.assertEqual(
            cdp.send.await_args.args[0], "Network.emulateNetworkConditions"
        )

    async def test_preflight_rejects_external_or_ambiguous_origins(self):
        for changed in (
            {"app": "http://127.0.0.1:8371/"},
            {"api": "https://127.0.0.1:8237"},
            {"api": "http://127.0.0.1:8237@elsewhere.invalid"},
            {"api": "http://127.0.0.1:8371"},
            {"app": "http://127.0.0.1:65536"},
            {"api": "http://127.0.0.1:1023"},
            {"analyse": True},
        ):
            with self.assertRaises(LookupError):
                link.ports(args(**changed))

    async def test_only_measured_opt_in_pass_routes_browser_and_collects_totals(self):
        child = mock.Mock(
            stdout=stream(b"43521\n" + json.dumps(counters()).encode() + b"\n"),
            returncode=0,
            wait=mock.AsyncMock(),
        )
        phone = args(app="http://127.0.0.1:41776", api="http://127.0.0.1:49215")
        with mock.patch.object(
            asyncio, "create_subprocess_exec", new=mock.AsyncMock(return_value=child)
        ) as start:
            async with link.launch(phone, False) as disabled:
                self.assertEqual(disabled, {})
            async with link.launch(args(api_link=False), True) as disabled:
                self.assertEqual(disabled, {})
            start.assert_not_called()
            async with link.launch(phone, True) as options:
                self.assertEqual(
                    options, {"proxy": {"server": "socks5://127.0.0.1:43521"}}
                )
            start.assert_awaited_once()
            called = start.await_args
            assert called is not None
            self.assertEqual(called.args[-2:], ("41776", "49215"))
            child.stdin.close.assert_called_once_with()
            child.wait.assert_awaited_once()
            self.assertEqual(phone.link_counters, counters())

    async def test_relay_cannot_forward_elsewhere(self):
        proxy = relay.Relay(8371, 8237)
        with mock.patch.object(asyncio, "open_connection") as connect:
            for packet in (
                handshake(8238),
                handshake(8370),
                handshake(8237, b"\x01\x7f\0\0\x02"),
                handshake(8237, b"\x03\x09localhost"),
                handshake(8371, b"\x03\x0a127.0.0.1."),
                handshake(8371, b"\x04" + bytes(16)),
                handshake(8237, cmd=3),
                b"\x05\x01\x02",
            ):
                client = writer()
                await proxy.handle(stream(packet), client)
                client.close.assert_called_once()
            connect.assert_not_called()
        self.assertEqual(proxy.counts()["blocked"], 8)

    async def test_both_directions_shaped_only_for_api_without_retained_content(self):
        proxy = relay.Relay(8371, 8237)
        for port in (8371, 8237):
            browser = stream(
                handshake(port, b"\x03\x09127.0.0.1") + b"opaque-placeholder"
            )
            client, backend = writer(), writer()
            values = stream(b"response-placeholder"), backend
            with mock.patch.object(
                asyncio, "open_connection", return_value=values
            ) as opened:
                await proxy.handle(browser, client)
                opened.assert_awaited_once_with("127.0.0.1", port)
            backend.write.assert_called_once_with(b"opaque-placeholder")
            client.write.assert_called_with(b"response-placeholder")
            if port == 8371:
                self.assertEqual(proxy.counts()["up"]["bytes"], 0)
        result = proxy.counts()
        self.assertEqual((result["app"], result["api"]), (1, 1))
        for direction, size in (("up", 18), ("down", 20)):
            self.assertEqual(result[direction]["bytes"], size)
            self.assertGreaterEqual(result[direction]["min_us"], 75000)
        self.assertNotIn("placeholder", json.dumps(result))
        self.assertEqual(result, link.checked(result))


class Scoring(unittest.TestCase):
    def test_caps_shared_across_bursts_without_compounding_one_way_delay(self):
        lane = relay.Direction(375000)
        self.assertEqual(lane.reserve(0, 375), 76_000_000)
        self.assertEqual(lane.reserve(0, 375), 77_000_000)
        self.assertEqual(lane.reserve(4_000_000, 375), 80_000_000)
        self.assertEqual(relay.Direction(1125000).reserve(0, 1125), 76_000_000)

    def test_every_answer_must_clear_the_floor_even_on_replay(self):
        actions: list[dict[str, object]] = [
            {
                "transport": "http",
                "round_trip_ms": 162,
                "status": 200,
                "sent_ms": 15,
                "reply_ms": 177,
            },
            {
                "transport": "websocket",
                "round_trip_ms": 149,
                "status": 503,
                "sent_ms": 10,
                "reply_ms": 160,
            },
            {"transport": "websocket", "status": None, "reply_ms": None},
        ]
        data = {
            "api_link": link.MODE,
            "link_counters": counters(),
            "net": link.LIMITS,
            "rows": [{"tap": {"actions": actions}}],
        }
        self.assertIsNone(link.problem(data))
        self.assertIn("WebSocket replies 1, min 149 ms", link.describe(data))
        for bad in (True, None, "200", 99, 600):
            actions[0]["status"] = bad
            self.assertIsNotNone(link.problem(data))
        actions[0]["status"] = 200
        actions[2]["round_trip_ms"] = 10
        self.assertIsNotNone(link.problem(data))
        del actions[2]["round_trip_ms"]
        for bad in (True, None, 148, 39):
            actions[1]["round_trip_ms"] = bad
            self.assertIsNotNone(link.problem(data))
        actions[1].update(sent_ms=100, reply_ms=140, round_trip_ms=160)
        self.assertIsNotNone(link.problem(data))
        actions[1]["round_trip_ms"] = 40
        self.assertIn("faster", link.problem(data))

    def test_no_data_cannot_prove_the_link_but_old_scores_are_preserved(self):
        profile = {"api_link": link.MODE, "net": link.LIMITS}
        data = {"runs": [], "gpu": "test", "profile": profile}
        for bad in (
            {},
            counters() | {"api": 0},
            counters() | {"app": 0},
            counters() | {"api": True},
            counters() | {"faults": 1},
            counters() | {"up": {"min_us": 74999, "bytes": 9}},
            counters() | {"down": {"min_us": 77000, "bytes": 0}},
            counters() | {"url": "sensitive"},
        ):
            bad_data = data | {"link_counters": bad}
            got = report.results(bad_data, profile)
            self.assertEqual(got["bar"]["status"], "invalid")
            self.assertNotIn("sensitive", json.dumps(got))
            self.assertIsNone(got["summary"])
        self.assertEqual(report.results(data, profile)["bar"]["status"], "invalid")
        linked = report.results(data | {"link_counters": counters()}, profile)
        self.assertIn("replies unobserved", report.overview(linked))
        linked["link_counters"]["api"] = 0
        self.assertEqual(bar.evaluate(linked)["status"], "invalid")
        legacy = report.results({"runs": [], "gpu": "test"}, {})
        self.assertEqual(legacy["bar"]["status"], "no_data")
        self.assertIn("WebSocket propagation was not verified", report.overview(legacy))
