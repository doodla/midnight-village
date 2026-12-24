"""One phone's own line to the server, so it can go silent as a real one does.

Playwright's `set_offline` leaves an open socket alive. Here every byte passes a forwarder
of the phone's own: `lose()` stops them all without closing anything, so neither end is
told, and what was open before stays dead after `find()`, as when a phone changes network.
`lose(kept=True)` is the short drop on one network: what was open goes on afterwards, late.
`find(moved=True)` is another address: the browser itself drops its old requests then, as
Chrome was measured to do, but not its sockets.
"""

import asyncio


def is_socket(first):
    """Whether a connection's first bytes open a WebSocket. Behind TLS Chrome offers
    HTTP/2 for requests and never for a socket."""
    if first[:1] == b"\x16":
        return b"\x02h2" not in first
    return b"upgrade: websocket" in first.lower()


class Line:
    def __init__(self, ports, instead=None):
        """`instead`: {port: the port really called for it}."""
        self.ports, self.near, self.instead = ports, {}, instead or {}
        self.up = asyncio.Event()
        self.up.set()
        self.asking = set()  # the phone's ends of its open request connections
        self.age = 0  # connections of an earlier age are dead
        self.socket_wait = 0  # s a new WebSocket takes to come up
        self.open, self.held = set(), set()  # held: or a dead line would be tidied away

    async def start(self):
        """Listen once for each server port; `near` says where."""
        for port in self.ports:

            async def meet(r, w, port=port):
                await self._meet(r, w, port)

            server = await asyncio.start_server(meet, "127.0.0.1", 0)
            self.near[port] = server.sockets[0].getsockname()[1]
            self.open.add(server)
        return self

    def rules(self):
        """Chromium's flag that sends the server's ports down this line."""
        return "--host-resolver-rules=" + ", ".join(
            f"MAP 127.0.0.1:{far} 127.0.0.1:{near}" for far, near in self.near.items()
        )

    def lose(self, kept=False):
        self.age += not kept
        self.up.clear()

    def find(self, moved=False):
        if moved:
            for w in list(self.asking):
                w.transport.abort()
        self.up.set()

    async def _meet(self, r, w, port):
        me = asyncio.current_task()
        self.held.add(me)
        try:
            await self._carry(r, w, port)
        except asyncio.CancelledError:
            pass  # the evening is over
        finally:
            self.held.discard(me)

    async def _carry(self, r, w, port):
        await self.up.wait()  # a call made on a dead line hangs
        age = self.age
        try:
            far_r, far_w = await asyncio.open_connection(
                "127.0.0.1", self.instead.get(port, port)
            )
        except OSError:
            w.close()
            return
        self.asking.add(w)
        first = await r.read(65536)
        await self.up.wait()
        if is_socket(first):
            self.asking.discard(w)
            await asyncio.sleep(self.socket_wait)
        if age == self.age:
            far_w.write(first)
        self.open |= {w, far_w}
        await asyncio.gather(self._pump(r, far_w, age), self._pump(far_r, w, age))
        self.open -= {w, far_w}
        self.asking.discard(w)

    async def _pump(self, r, w, age):
        try:
            while data := await r.read(65536):
                await self.up.wait()
                if age != self.age:
                    await asyncio.Event().wait()  # lost, and nobody is told
                w.write(data)
                await w.drain()
            if age != self.age:
                await asyncio.Event().wait()
            w.close()
        except OSError:
            w.close()

    def close(self):
        for x in list(self.open):
            x.close()
        for task in list(self.held):
            task.cancel()
