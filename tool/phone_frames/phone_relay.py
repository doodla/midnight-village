"""Ephemeral SOCKS5 relay for the local phone lab. No URL or payload logging.

Only two fixed IPv4 loopback targets are possible. No DNS or general routing.
One aggregate serialization clock per API direction, across every connection.
Chrome's app-only CDP rule shapes static files. This relay passes them unchanged.
"""

import asyncio
import contextlib
import json
import sys
import time

LOCAL = "127.0.0.1"
DELAY_NS = 75_000_000
UP, DOWN = 375_000, 1_125_000
_CLOSED = (OSError, asyncio.IncompleteReadError)


class Direction:
    def __init__(self, rate):
        self.rate = rate
        self.free = 0
        self.total = 0
        self.minimum = None

    def reserve(self, now, size):
        # Serialize all streams, then propagate in parallel. A split HTTP body
        # pays one serialization per chunk, never one RTT per chunk.
        duration = (size * 1_000_000_000 + self.rate - 1) // self.rate
        self.free = max(self.free, now) + duration
        return self.free + DELAY_NS

    def note(self, waited_ns, size):
        self.total += size
        if self.minimum is None or waited_ns < self.minimum:
            self.minimum = waited_ns

    def counts(self):
        return {"bytes": self.total, "min_us": (self.minimum or 0) // 1000}


async def destination(reader, writer):
    """Accept only CONNECT, without authentication, to the two lab endpoints."""
    version, methods = await reader.readexactly(2)
    if version != 5 or 0 not in await reader.readexactly(methods):
        return None
    writer.write(bytes((5, 0)))
    await writer.drain()
    version, command, reserved, family = await reader.readexactly(4)
    if (version, command, reserved) != (5, 1, 0):
        return None
    if family == 1:
        if await reader.readexactly(4) != bytes((127, 0, 0, 1)):
            return None
    elif family == 3:
        length = (await reader.readexactly(1))[0]
        if await reader.readexactly(length) != LOCAL.encode("ascii"):
            return None
    else:
        return None
    return int.from_bytes(await reader.readexactly(2), "big")


async def relay(reader, writer, lane):
    if lane is None:
        while data := await reader.read(65536):
            writer.write(data)
            await writer.drain()
    else:
        pending = asyncio.Queue(maxsize=32)

        async def collect():
            while True:
                data = await reader.read(4096)
                now = time.monotonic_ns()
                await pending.put((now, lane.reserve(now, len(data)), data))
                if not data:
                    return

        async with asyncio.TaskGroup() as group:
            group.create_task(collect())
            while True:
                start, due, data = await pending.get()
                while (delay := due - time.monotonic_ns()) > 0:
                    await asyncio.sleep(delay / 1_000_000_000)
                if not data:
                    break
                writer.write(data)
                lane.note(time.monotonic_ns() - start, len(data))
                await writer.drain()
    if writer.can_write_eof():
        writer.write_eof()


class Relay:
    def __init__(self, app, api):
        if app == api or not all(1024 <= p <= 65535 for p in (app, api)):
            raise ValueError("Expected two local lab ports")
        self.app, self.api = app, api
        self.up, self.down = Direction(UP), Direction(DOWN)
        self.totals = {"app": 0, "api": 0, "blocked": 0, "faults": 0}

    def counts(self):
        return {**self.totals, "up": self.up.counts(), "down": self.down.counts()}

    async def handle(self, browser, client):
        server = None
        try:
            async with asyncio.timeout(4):
                port = await destination(browser, client)
                if port not in (self.app, self.api):
                    self.totals["blocked"] += 1
                    client.write(bytes((5, 2, 0, 1, 0, 0, 0, 0, 0, 0)))
                    await client.drain()
                    return
                # Never pass a browser-supplied address to open_connection.
                upstream, server = await asyncio.open_connection(LOCAL, port)
                self.totals["api" if port == self.api else "app"] += 1
                client.write(bytes((5, 0, 0, 1, 127, 0, 0, 1, 0, 0)))
                await client.drain()
            up, down = (self.up, self.down) if port == self.api else (None, None)
            async with asyncio.TaskGroup() as group:
                group.create_task(relay(browser, server, up))
                group.create_task(relay(upstream, client, down))
        except* _CLOSED:
            # Either peer can close a stream during teardown or a reconnect.
            pass
        finally:
            client.close()
            if server:
                server.close()


async def serve():
    relay_process = Relay(*map(int, sys.argv[1:]))
    loop = asyncio.get_running_loop()

    def fault(*_):
        relay_process.totals["faults"] += 1

    loop.set_exception_handler(fault)
    done = asyncio.Event()
    # Parent closes the pipe after Chrome exits, also on unexpected parent exit.
    loop.add_reader(sys.stdin.fileno(), done.set)
    try:
        async with await asyncio.start_server(relay_process.handle, LOCAL, 0) as srv:
            print(srv.sockets[0].getsockname()[1], flush=True)
            await done.wait()
        print(json.dumps(relay_process.counts()), flush=True)
    finally:
        loop.remove_reader(sys.stdin.fileno())


if __name__ == "__main__":
    with contextlib.suppress(BrokenPipeError):
        asyncio.run(serve())
