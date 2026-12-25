"""A table where every player is a real browser phone (Chromium), played by its own screen.

Each `Phone` opens the app, reads its screen by the app's semantics (what a screen reader is
told) and touches what a player would. The server's DEBUG oracle says what is true; `Table`
compares. Only the deal and the table's lengths go through the API.

With semantics on, the app thinks a screen reader is in use: a hold is a tap, and the end
board skips its reveal. Holds and motion are phone_frames' to film, not this bench's.
"""

import asyncio
import json
import re
import time

import httpx
from door import by_link
from playwright.async_api import Error as Gone

# A node's own words: its label, or its text when no other node is inside it.
WORDS = r"""
  const parts = ':is(flt-semantics, input, h1, h2, h3, h4)';
  const nodes = Array.from(document.querySelectorAll('flt-semantics-host ' + parts));
  const words = e => (e.getAttribute('aria-label') || (e.querySelector(parts) ? '' : e.textContent) || '').trim();
  const off = e => e.getAttribute('aria-disabled') === 'true';
"""
FIND = (
    "(re) => {"
    + WORDS
    + r"""
  const rx = new RegExp(re);
  for (const e of nodes) {
    if (!rx.test(words(e))) continue;
    const r = e.getBoundingClientRect();
    if (r.width < 2 || r.height < 2) continue;
    return {x: r.x, y: r.y, w: r.width, h: r.height, label: words(e), off: off(e)};
  }
  return null;
}"""
)
TEXT = (
    "() => {"
    + WORDS
    + " return nodes.filter(words).map(e => words(e) + (off(e) ? ' [off]' : '')); }"
)
# The same, the last one: a sheet's button over the screen's own of that name.
FIND_LAST = FIND.replace("of nodes)", "of nodes.reverse())")
PLACEHOLDER = "() => !!document.querySelector('flt-semantics-placeholder')"


class Fault(Exception):
    """The table is not where the script expected: something to look at."""


def still(words):
    """A screen's words without its clock."""
    return [w for w in words if not re.fullmatch(r"\d+ s|\d+:\d\d", w)]


class Phone:
    def __init__(self, name, ctx, page, cdp, folder, app, line):
        self.name, self.ctx, self.page, self.cdp = name, ctx, page, cdp
        self.folder, self.app, self.line = folder, app, line
        self.user, self.token, self.code, self.game = None, None, None, None
        self.shown = name  # what they type as their name; two players may type the same
        self.heard, self.shots, self.errors = [], 0, []
        self.round, self.cpu = 1, 1.0
        self.patience, self.back, self.back_at = 0, None, 0.0
        self.absent, self.dealt = False, 0  # dealt: how much was heard before this game
        self._listen(page)

    def _listen(self, page):
        page.on("console", self._console)
        page.on("pageerror", self._broke)
        page.on("request", self._request)
        page.on("requestfailed", lambda r: self._asked("gave up", r))
        page.on("response", lambda r: asyncio.ensure_future(self._response(r)))
        page.on("websocket", self._socket)

    def _broke(self, e):
        self.errors.append(f"page error: {e}")
        self.heard.append((time.time(), "page error", f"{e}\n{e.stack}"))

    def _console(self, m):
        if m.type == "error":
            self.errors.append(m.text[:300])

    def _request(self, r):
        if r.headers.get("authorization"):
            self.token = r.headers["authorization"]
        self._asked("asked", r)

    def _asked(self, what, r):
        """When a request left and when it was given up: a slow answer shows its wait."""
        if "/api/" in r.url:
            path = r.url.split("/api", 1)[1]
            self.heard.append((time.time(), f"{what} {r.method} {path}", ""))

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

    async def reload(self):
        await self.page.reload(wait_until="commit")
        await self.read_on()

    async def second_tab(self):
        """The game opened again beside the first tab, which stays open; play goes on here."""
        self.page = await self.ctx.new_page()
        self._listen(self.page)
        self.cdp = await self.ctx.new_cdp_session(self.page)
        await self.open()

    async def hold_choose(self, refused=False):
        """The next choose is lost: its first copy is never answered. The app's second
        copy is out for 8 s, or is `refused` (400, as the server words it); any later
        copy goes through."""
        answered, copies = asyncio.Event(), []
        self.refused = answered if refused else None
        self.back_at, self.back = (
            time.time(),
            asyncio.get_running_loop().create_future(),
        )
        self.back.set_result(None)
        self.heard.append((time.time(), "bench", "choose gone"))

        async def hold(route):
            if route.request.method != "POST":
                return await route.continue_()
            copies.append(time.time())
            self.heard.append((time.time(), "bench", f"copy {len(copies)} is out"))
            if len(copies) == 1:
                return None
            if len(copies) == 2 and refused:
                body = {"detail": "Refused by the bench.", "code": "bad_request"}
                await route.fulfill(status=400, json=body)
                return answered.set()
            if len(copies) == 2:
                await asyncio.sleep(8)
            self.heard.append((time.time(), "bench", "a copy goes through"))
            return await route.continue_()

        await self.page.route(re.compile(r"/action/"), hold)

    async def cut(self, times, told=True, kept=False, moved=False):
        """The network gone for each of `times` seconds, 3 s apart; the player goes on
        tapping meanwhile. `told`: the browser hears it go and come back. `kept`: its
        open connections go on afterwards; `moved`: it comes back at another address
        (line.py)."""
        if self.back:
            await self.back

        async def lose():
            self.line.lose(kept)
            if told:
                await self.ctx.set_offline(True)

        async def rest():
            for i, seconds in enumerate(times):
                if i:
                    await asyncio.sleep(3)
                    await lose()
                self.heard.append((time.time(), "bench", f"network gone {seconds} s"))
                await asyncio.sleep(seconds)
                self.line.find(moved)
                if told:
                    await self.ctx.set_offline(False)
                self.back_at = time.time()
                self.heard.append((self.back_at, "bench", "network back"))

        self.patience = sum(times) + 60
        await lose()
        self.back = asyncio.ensure_future(rest())

    async def shut(self):
        """The app closed in the lobby a while before the deal, and never opened again."""
        self.absent = True
        await self.page.close()
        await asyncio.sleep(5)

    async def read_and_die(self):
        """Reads the game once it is dealt and dies before its game socket opens: the
        socket's address is never answered, and the line goes after the first `/me/`."""
        await self.page.route_web_socket(re.compile("/ws/game/"), lambda ws: None)
        self.absent, seen = True, len(self.heard)

        async def die():
            while not any(
                re.search(r"^GET /onuw/games/[^/]+/me/ 200", k)
                for _, k, _ in self.heard[seen:]
            ):
                await asyncio.sleep(0.02)
            self.line.lose()
            self.heard.append((time.time(), "bench", "dead for good"))

        self.back = asyncio.ensure_future(die())

    async def go_dark(self):
        """The phone dies in the lobby with its connection still standing."""
        self.absent = True
        self.line.lose()

    async def read_on(self):
        """The app's words on, as a screen reader's touch turns them on; the first touch
        can come before the app listens, so until there are words."""
        size = self.page.viewport_size or {"width": 411, "height": 915}
        end = time.time() + 90
        while time.time() < end:
            try:
                said = await self.text()
            except Gone:  # a first visit may load the page a second time
                continue
            if said:
                return
            if await self.page.evaluate(PLACEHOLDER):
                await self.touch(size["width"] / 2, size["height"] / 2)
            await asyncio.sleep(0.5)
        raise Fault(f"{self.name}: the app never said a word")

    async def text(self):
        return await self.page.evaluate(TEXT)

    async def says(self, pattern):
        return await self.page.evaluate(FIND, pattern)

    async def wait(self, pattern, most=30, on=False):
        end = time.time() + most + self.patience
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

    async def tap_name(self, word):
        """Tap a name on the voting list, scrolled to where it lies below the edge."""
        for _ in range(4):
            box = await self.wait(f"^{word}\\b", on=True)
            foot = await self.says("^Pick a name|^Vote for")
            if not foot or box["y"] + box["h"] / 2 < foot["y"] - 60:
                break
            x, y = box["x"] + box["w"] / 2, foot["y"] - 90
            moves = [
                ("touchMove" if i else "touchStart", y - i * 18) for i in range(12)
            ]
            for kind, at in [*moves, ("touchEnd", None)]:
                event = {"type": kind, "touchPoints": [{"x": x, "y": at}] if at else []}
                await self.cdp.send("Input.dispatchTouchEvent", event)
                await asyncio.sleep(0.03)
            await asyncio.sleep(1)
        await self.tap(f"^{word}\\b")

    async def pick(self, word):
        """Tap a card once its picture is up, as a player would; did the words answer?"""
        await self.wait(f"^{word}(,|$)", on=True)
        await self.page.screenshot()
        await self.page.screenshot()
        before = still(await self.text())
        await self.tap(f"^{word}(,|$)")
        end = time.time() + 4
        while time.time() < end:
            if still(await self.text()) != before:
                return True
            await asyncio.sleep(0.1)
        return False

    async def shot(self, what):
        self.shots += 1
        file = f"{self.folder}/{self.name}-g{self.round}-{self.shots:02d}-{re.sub(r'[^a-z0-9]+', '-', what.lower())}"
        # The first picture is the frame before the last touch's: thrown away. Then as
        # long as the screen takes to settle: early pictures looked like faults.
        await self.page.screenshot()
        await asyncio.sleep(2.5)
        await self.page.screenshot(path=file + ".png")
        with open(file + ".txt", "w") as f:
            f.write("\n".join(await self.text()))

    async def type_name(self):
        for _ in range(4):
            await self.tap("^Your name")
            await asyncio.sleep(0.4)
            await self.page.keyboard.type(self.shown, delay=15)
            await asyncio.sleep(0.3)
            got = await self.page.evaluate(
                "() => (document.activeElement || {}).value || ''"
            )
            if got == self.shown:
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
        await by_link(self, code)
        await self.wait("^Leave$")
        self.absent, self.code = False, code

    async def knock(self, code):
        """Tries a table by its link while its game is on; what they are told."""
        await by_link(self, code)
        await asyncio.sleep(4)
        await self.shot("knocked")
        return await self.text()

    async def leave(self, when=None):
        """`when` its line is gone for 5 s: "offline", 1 s before it is back, or
        "recovering", the moment it is; or "unread": it is back at another address, the
        Leave goes through, and every read of where they sit hangs for 40 s."""
        await asyncio.sleep(2)  # the board before this one may still be going
        if when:
            await self.cut((5,), moved=when == "unread")
            await asyncio.sleep(4)
            while when != "offline" and self.back and not self.back.done():
                await asyncio.sleep(0.05)
        if when == "unread":
            reads, until = (
                re.compile(r"/api/(lobbies|me|onuw/games)/"),
                time.time() + 40,
            )

            async def hang(route):
                if route.request.method == "GET":
                    self.heard.append(
                        (time.time(), "bench", f"holds {route.request.url}")
                    )
                    await asyncio.sleep(max(0, until - time.time()))
                await route.continue_()

            await self.page.route(reads, hang)
        await self.tap("^Leave$")
        await asyncio.sleep(1)
        if await self.says("^Stay$"):  # a host at the table is asked first
            await self.shot("asked")
            box = await self.page.evaluate(FIND_LAST, "^Leave$")
            await self.touch(box["x"] + box["w"] / 2, box["y"] + box["h"] / 2)
        await asyncio.sleep(3)
        await self.shot("left")
        self.absent = True
        return await self.text()


class Table:
    """The phones of one evening, the referee (`oracle`) and what went wrong (`faults`)."""

    def __init__(self, api, phones):
        self.api, self.phones = api, phones
        self.host = phones[0]
        self.by = {p.name: p for p in phones}
        self.http = httpx.AsyncClient(timeout=30)
        self.game, self.faults = None, []
        self.one_holds, self.at_once, self.tries = asyncio.Lock(), False, 0
        self.plan, self.pace, self.missed = {}, 0, set()
        self.taps_again, self.fired, self.unsure = True, set(), set()
        self.verdicts: list[str] = []
        self.returning: list[asyncio.Future] = []

    def since_back(self, phone):
        """How long after its network came back; before it, how long it still has to go."""
        if not phone.back:
            return ""
        if not phone.back.done():
            return ", its network still gone"
        return f", {time.time() - phone.back_at:.1f} s after its network came back"

    async def do(self, phone, act):
        """`act`: "reload", or a method and what it is given."""
        name, *given = [act] if isinstance(act, str) else act
        await getattr(phone, name)(*given)

    async def at(self, phone, stage):
        """What the game plans for this phone at this moment: a reload, a second tab."""
        act = self.plan.get((phone.name, stage))
        if not act:
            return
        began = time.time()
        await self.do(phone, act)
        await asyncio.sleep(2)
        self.note(f"{phone.name}: {act} at {stage}, {time.time() - began - 2:.0f} s")
        word = act if isinstance(act, str) else act[0]
        await phone.shot(f"after {word} {stage}")

    def note(self, words):
        print("  NOTE", words, flush=True)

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

    async def watch(self):
        """Says when each stage began, in seconds from the deal, and who was shown gone."""
        began, was = time.time(), None
        while True:
            now = await self.me(self.host)
            named = {p["player_id"]: p["display_name"] for p in now["players"]}
            gone = [named[i] for i in (now.get("progress") or {}).get("gone", [])]
            stage = (now["phase"], now["current_wave"], f"gone: {gone}")
            if stage != was:
                self.note(f"{time.time() - began:.0f} s: {stage}")
                was = stage
            await asyncio.sleep(0.5)

    async def oracle(self):
        return await self.call(
            self.host, "GET", f"/onuw/games/{self.game}/debug-state/"
        )

    async def phase(self, wanted, most=40):
        end = time.time() + most + max(p.patience for p in self.phones)
        while time.time() < end:
            now = (await self.oracle())["phase"]
            if now == wanted:
                return
            await asyncio.sleep(0.2)
        raise Fault(f"the server is at {now!r}, not {wanted!r}, after {most} s")

    async def every(self, act, phones=None):
        """`act(phone)` on every phone at once; each one's fault kept, the first raised."""
        done = await asyncio.gather(
            *(act(p) for p in phones or self.phones if not p.absent),
            return_exceptions=True,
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
            if not p.absent:
                await p.join(self.host.code)

    async def come_and_go(self, steps):
        """Each of `steps` [(player, "leave" or "join")]; the host is then whoever the
        server says."""
        code = self.host.code
        for name, act in steps:
            who = self.by[name]
            if act.startswith("leave"):
                seen = await who.leave(act.partition(" ")[2] or None)
                self.note(f"{name} {act}s, then sees {seen[:6]}")
                await self.is_out(who, code)
                self.returning.append(asyncio.ensure_future(self.stays_out(who)))
            else:
                await who.join(code)
                self.note(f"{name} joins, then sees {(await who.text())[:8]}")
            here = [p for p in self.phones if not p.absent]
            for p in here:
                await p.shot(f"{name} {act}s")
            table = await self.call(here[0], "GET", f"/lobbies/{code}/")
            host = [p for p in here if p.user == table["host"]["id"]]
            if not host:
                raise Fault(f"the server's host is not at the table: {table['host']}")
            self.host = host[0]
            self.host.code = code
            self.note(f"the host is {self.host.name}")

    async def is_out(self, who, code):
        """The server has let `who` go: how long it took, what they were shown meanwhile;
        still on the same screen after 20 s, they tap Leave again, as a player would."""
        began, other = time.time(), next(p for p in self.phones if not p.absent)
        shown, again = None, False
        while time.time() - began < 60:
            took = time.time() - began
            table = await self.call(other, "GET", f"/lobbies/{code}/")
            if who.user not in [m["user"]["id"] for m in table["players"]]:
                how = "a second Leave" if again else "one Leave"
                self.verdicts.append(f"{who.name} is out {took:.0f} s on, {how}")
                return
            seen = [w for w in await who.text() if re.search("Not |Try|Leav|^Stay", w)]
            if seen != shown:
                self.note(
                    f"{who.name}: still at the table {took:.0f} s on, sees {seen}"
                )
                await who.shot("not out yet")
                shown = seen
            if took > 20 and not again and await who.says("^Leave$"):
                await who.tap("^Leave$")
                again = True
            await asyncio.sleep(0.5)
        raise Fault(f"{who.name} left twice, and is still at the table 60 s later")

    async def stays_out(self, who):
        """A phone that left shows the door, nothing of the table's next game, and does not
        go after it either: a game it never read before it left."""
        end, known = time.time() + 45, " ".join(k for _, k, _ in who.heard)
        while time.time() < end and who.absent:
            seen = await who.text()
            if any(
                re.search("Your card|village (wakes|sleeps)|^Ready|Who d", w)
                for w in seen
            ):
                await who.shot("in the next game")
                self.fault(f"{who.name} left, and is shown the next game: {seen[:6]}")
                return
            for _, k, _ in who.heard:
                asked = re.match(r"asked GET /onuw/games/([0-9a-f-]{36})/", k)
                if asked and asked[1] not in known:
                    self.fault(f"{who.name} left, and the phone asks for the next game")
                    await who.shot("asks for the next game")
                    return
            await asyncio.sleep(0.2)

    async def deal(self, roles, centre, lengths):
        """The host's own Start, the roles forced through a DEBUG server's `debug`."""
        deck = {}
        for r in [*roles.values(), *centre]:
            deck[r] = deck.get(r, 0) + 1
        asked = {"settings": {"deck": "custom", "roles": deck, **lengths}}
        await self.call(self.host, "PATCH", f"/lobbies/{self.host.code}/", asked)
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
