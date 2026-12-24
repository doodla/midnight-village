"""The table bench's cut line: silent while lost, and dead after it for what was open."""

import asyncio
import importlib.util
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
spec = importlib.util.spec_from_file_location("line", ROOT / "tool/playtest/line.py")
assert spec and spec.loader
line = importlib.util.module_from_spec(spec)
spec.loader.exec_module(line)


async def echo(r, w):
    while data := await r.read(100):
        w.write(data)
        await w.drain()
    w.close()


async def said(r, wait=5.0):
    try:
        return await asyncio.wait_for(r.read(100), wait)
    except TimeoutError:
        return None


class PlaytestLineTest(unittest.IsolatedAsyncioTestCase):
    async def test_a_lost_line_is_silent_and_what_was_open_stays_dead(self):
        far = await asyncio.start_server(echo, "127.0.0.1", 0)
        port = far.sockets[0].getsockname()[1]
        phone = await line.Line([port]).start()
        near = phone.near[port]
        old_r, old_w = await asyncio.open_connection("127.0.0.1", near)
        old_w.write(b"one")
        self.assertEqual(await said(old_r), b"one")

        phone.lose()
        old_w.write(b"two")
        new_r, new_w = await asyncio.open_connection("127.0.0.1", near)
        new_w.write(b"three")
        self.assertIsNone(await said(old_r, 0.3))
        self.assertIsNone(await said(new_r, 0.1))

        phone.find()
        self.assertEqual(await said(new_r), b"three")
        self.assertIsNone(await said(old_r, 0.3))
        for w in (old_w, new_w):
            w.close()
        phone.close()
        far.close()

    async def test_a_socket_that_comes_late_holds_no_request_up(self):
        far = await asyncio.start_server(echo, "127.0.0.1", 0)
        port = far.sockets[0].getsockname()[1]
        phone = await line.Line([port]).start()
        phone.socket_wait = 0.5
        hello = b"GET /ws/ HTTP/1.1\r\nUpgrade: websocket\r\n\r\n"
        self.assertTrue(line.is_socket(hello))
        sock_r, sock_w = await asyncio.open_connection("127.0.0.1", phone.near[port])
        sock_w.write(hello)
        ask_r, ask_w = await asyncio.open_connection("127.0.0.1", phone.near[port])
        ask_w.write(b"GET / HTTP/1.1\r\n\r\n")
        self.assertEqual(await said(ask_r, 0.3), b"GET / HTTP/1.1\r\n\r\n")
        self.assertIsNone(await said(sock_r, 0.05))
        self.assertEqual(await said(sock_r), hello)
        for w in (sock_w, ask_w):
            w.close()
        phone.close()
        far.close()

    async def test_a_kept_line_goes_on_where_it_was(self):
        far = await asyncio.start_server(echo, "127.0.0.1", 0)
        port = far.sockets[0].getsockname()[1]
        phone = await line.Line([port]).start()
        r, w = await asyncio.open_connection("127.0.0.1", phone.near[port])
        w.write(b"one")
        self.assertEqual(await said(r), b"one")
        phone.lose(kept=True)
        w.write(b"two")
        self.assertIsNone(await said(r, 0.3))
        phone.find()
        self.assertEqual(await said(r), b"two")
        w.close()
        phone.close()
        far.close()

    async def test_at_another_address_old_requests_are_dropped_and_sockets_are_not(
        self,
    ):
        far = await asyncio.start_server(echo, "127.0.0.1", 0)
        port = far.sockets[0].getsockname()[1]
        phone = await line.Line([port]).start()
        ask_r, ask_w = await asyncio.open_connection("127.0.0.1", phone.near[port])
        ask_w.write(b"GET / HTTP/1.1")
        live_r, live_w = await asyncio.open_connection("127.0.0.1", phone.near[port])
        live_w.write(b"GET /ws HTTP/1.1 Upgrade: websocket")
        self.assertTrue(await said(ask_r) and await said(live_r))
        phone.lose()
        phone.find(moved=True)
        self.assertEqual(await said(ask_r), b"")
        self.assertIsNone(await said(live_r, 0.3))
        for w in (ask_w, live_w):
            w.close()
        phone.close()
        far.close()


if __name__ == "__main__":
    unittest.main()
