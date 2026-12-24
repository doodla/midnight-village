"""A table where every player is a real browser phone (Chromium), played by its own screen.

Each `Phone` opens the app, reads its screen by the app's semantics (what a screen reader is
told) and touches what a player would. The server's DEBUG oracle says what is true; `Table`
compares. Nothing but the deal and the table's lengths goes through the API.

With semantics on, the app thinks a screen reader is in use: a hold is a tap, and the end
board skips its reveal. Holds and motion are phone_frames' to film, not this bench's.
"""

import asyncio
import json
import re
import time

import httpx

FIND = r"""([re, any]) => {
  const rx = new RegExp(re);
  for (const e of document.querySelectorAll('flt-semantics-host flt-semantics, flt-semantics-host input')) {
    const label = ((e.getAttribute('aria-label') || '') || (e.childElementCount ? '' : e.innerText || '')).trim();
    if (!rx.test(label)) continue;
    const r = e.getBoundingClientRect();
    if (r.width < 2 || r.height < 2) continue;
    return {x: r.x, y: r.y, w: r.width, h: r.height, label, off: e.getAttribute('aria-disabled') === 'true'};
  }
  return null;
}"""
TEXT = r"""() => Array.from(document.querySelectorAll('flt-semantics-host flt-semantics, flt-semantics-host input'))
  .map(e => ((e.getAttribute('aria-label') || '') || (e.childElementCount ? '' : e.innerText || '')).trim()
       + (e.getAttribute('aria-disabled') === 'true' ? ' [off]' : ''))
  .filter(t => t && t !== '[off]')"""
SEMANTICS = r"""() => { const p = document.querySelector('flt-semantics-placeholder');
  if (!p) return false; p.click(); return true; }"""


class Fault(Exception):
    """The table is not where the script expected: something to look at."""


class Phone:
    def __init__(self, name, ctx, page, cdp, folder, app):
        self.name, self.ctx, self.page, self.cdp = name, ctx, page, cdp
        self.folder, self.app = folder, app
        self.user, self.token, self.code, self.game = None, None, None, None
        self.heard, self.shots, self.errors = [], 0, []
        page.on("console", self._console)
        page.on("pageerror", lambda e: self.errors.append(f"page error: {e}"))
        page.on("request", self._request)
        page.on("response", lambda r: asyncio.ensure_future(self._response(r)))
        page.on("websocket", self._socket)

    def _console(self, m):
        if m.type == "error":
            self.errors.append(m.text[:300])

    def _request(self, r):
        if r.headers.get("authorization"):
            self.token = r.headers["authorization"]

    async def _response(self, r):
        if "/api/" not in r.url:
            return
        try:
            body = await r.text()
        except Exception:  # noqa: BLE001 (a page that left takes its answers with it)
            body = ""
        path = r.url.split("/api", 1)[1]
        self.heard.append((time.time(), f"{r.request.method} {path} {r.status}", body))
        try:
            got = json.loads(body)
        except ValueError:
            return
        if path == "/auth/guest/" and r.ok:
            self.user = got["user"]["id"]
        elif path == "/lobbies/" and r.ok:
            self.code = got["code"]

    def _socket(self, ws):
        ws.on("framereceived", lambda f: self.heard.append((time.time(), "ws", str(f))))

    async def open(self, path="/"):
        await self.page.goto(self.app + path, wait_until="commit")
        await self.read_on()

    async def read_on(self):
        end = time.time() + 90
        while time.time() < end:
            if await self.page.evaluate(SEMANTICS):
                return
            await asyncio.sleep(0.2)
        raise Fault(f"{self.name}: the app never drew")

    async def text(self):
        return await self.page.evaluate(TEXT)

    async def says(self, pattern):
        return await self.page.evaluate(FIND, [pattern, 1])

    async def wait(self, pattern, most=30, on=False):
        end = time.time() + most
        while time.time() < end:
            box = await self.says(pattern)
            if box and not (on and box["off"]):
                return box
            await asyncio.sleep(0.1)
        await self.shot("stuck")
        raise Fault(
            f"{self.name}: no /{pattern}/ in {most} s; shows {await self.text()}"
        )

    async def touch(self, x, y, hold=0.06):
        point = [{"x": x, "y": y, "radiusX": 6, "radiusY": 6, "force": 1}]
        send = self.cdp.send
        await send(
            "Input.dispatchTouchEvent", {"type": "touchStart", "touchPoints": point}
        )
        await asyncio.sleep(hold)
        await send("Input.dispatchTouchEvent", {"type": "touchEnd", "touchPoints": []})

    async def tap(self, pattern, most=30):
        box = await self.wait(pattern, most, on=True)
        await self.touch(box["x"] + box["w"] / 2, box["y"] + box["h"] / 2)
        return box

    async def shot(self, what):
        self.shots += 1
        file = f"{self.folder}/{self.name}-{self.shots:02d}-{re.sub(r'[^a-z0-9]+', '-', what.lower())}"
        await self.page.screenshot(path=file + ".png")
        with open(file + ".txt", "w") as f:
            f.write("\n".join(await self.text()))

    async def type_name(self):
        for _ in range(4):
            await self.tap("^Your name")
            await asyncio.sleep(0.4)
            await self.page.keyboard.type(self.name, delay=15)
            await asyncio.sleep(0.3)
            got = await self.page.evaluate(
                "() => (document.activeElement || {}).value || ''"
            )
            if got == self.name:
                return
            await self.page.keyboard.press("Control+A")
            await self.page.keyboard.press("Delete")
        raise Fault(f"{self.name}: the name field holds {got!r}")

    async def start_table(self):
        await self.open()
        await self.type_name()
        await self.tap("^Start a table$")
        await self.wait("^Scan to join|Need 3 players")

    async def join(self, code):
        await self.open(f"/join/{code}")
        await self.type_name()
        await self.tap("^Join$")
        await self.wait("^Leave$")


class Table:
    """The phones of one evening, the referee (`oracle`) and what went wrong (`faults`)."""

    def __init__(self, api, phones):
        self.api, self.phones = api, phones
        self.host = phones[0]
        self.by = {p.name: p for p in phones}
        self.http = httpx.AsyncClient(timeout=30)
        self.game, self.faults = None, []

    def fault(self, words):
        self.faults.append(words)
        print("  FAULT", words, flush=True)

    async def call(self, phone, method, path, body=None):
        r = await self.http.request(
            method,
            f"{self.api}/api{path}",
            json=body,
            headers={"Authorization": phone.token},
        )
        if r.status_code >= 400:
            raise Fault(f"{phone.name} {method} {path}: {r.status_code} {r.text[:300]}")
        return r.json()

    async def me(self, phone):
        return await self.call(phone, "GET", f"/onuw/games/{self.game}/me/")

    async def oracle(self):
        return await self.call(
            self.host, "GET", f"/onuw/games/{self.game}/debug-state/"
        )

    async def phase(self, wanted, most=40):
        end = time.time() + most
        while time.time() < end:
            now = (await self.oracle())["phase"]
            if now == wanted:
                return
            await asyncio.sleep(0.2)
        raise Fault(f"the server is at {now!r}, not {wanted!r}, after {most} s")

    async def every(self, act, phones=None):
        """`act(phone)` on every phone at once; each one's fault kept, the first raised."""
        done = await asyncio.gather(
            *(act(p) for p in phones or self.phones), return_exceptions=True
        )
        bad = [d for d in done if isinstance(d, BaseException)]
        for b in bad[1:]:
            self.fault(str(b))
        if bad:
            raise bad[0]
        return done

    async def sit(self):
        await self.host.start_table()
        for _ in range(100):
            if self.host.code:
                break
            await asyncio.sleep(0.1)
        for p in self.phones[1:]:
            await p.join(self.host.code)

    async def deal(self, roles, centre, lengths):
        """The host's own Start, the roles forced through a DEBUG server's `debug`."""
        deck = {}
        for r in [*roles.values(), *centre]:
            deck[r] = deck.get(r, 0) + 1
        await self.call(
            self.host,
            "PATCH",
            f"/lobbies/{self.host.code}/",
            {"settings": {"deck": "custom", "roles": deck, **lengths}},
        )
        forced = {
            "player_roles": {str(self.by[n].user): r for n, r in roles.items()},
            "center": centre,
        }
        got = {}

        async def route(route):
            body = json.loads(route.request.post_data or "{}")
            body["debug"] = {"seed": 246, "forced_assignment": forced}
            answer = await route.fetch(post_data=json.dumps(body))
            got.update(await answer.json())
            await route.fulfill(response=answer)

        rx = re.compile(r"/api/onuw/lobbies/[^/]+/start/$")
        await self.host.page.route(rx, route)
        await self.host.tap("^Start the game")
        for _ in range(150):
            if got:
                break
            await asyncio.sleep(0.1)
        await self.host.page.unroute(rx)
        if "game_id" not in got:
            raise Fault(f"the deal was refused: {got}")
        self.game = got["game_id"]
