#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = ["playwright==1.65.3", "websockets==15.0.1", "pillow==12.3.0"]
# ///
"""From the scan to the table: the app as it is beside the plain front.

    bench.py [--runs 5] [--ways today,dream] [--again] [--out f.json]

(up.sh --net table is running; put it in `just heavy --alone`.) Each run is a phone that never
saw the app (a new browser profile, 411x915, the processor slowed 4 times) opening the link of
a new table where the host and two friends sit, all three with their sockets open. Times are
milliseconds from the navigation's start and are read off the glass (the browser's own
pictures of the page), not from what the page says of itself; "the app says" is the app's own
word for it, sooner by what this machine's drawing without a graphics chip costs; "the others see it" is the moment the host's own
socket, over the same slowed line, is told of the fourth player. Today a name must be typed: it
is typed, and Enter (Join) pressed, 4.0 s after the field is there. `--again`: once
more by the same phone, to another table (it left the first): the app is in its cache and its
sign-in kept.
"""

import argparse
import asyncio
import base64
import glob
import io
import json
import statistics
import time
import urllib.request

import websockets
from PIL import Image
from playwright.async_api import async_playwright

APP, API = "http://127.0.0.1:18860", "http://127.0.0.1:18862"
LINE = "ws://127.0.0.1:18861"
TYPING_S = 4.0
FIELD = (205, 728)
UA = (
    "Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) "
    "Chrome/131.0.0.0 Mobile Safari/537.36"
)
PROBE = """
window.__places = {};
let given;
Object.defineProperty(window, 'mvPlace', {
  configurable: true,
  get: () => (place) => {
    window.__places[place] ??= performance.now();
    if (given) given(place);
  },
  set: (f) => { given = f; },
});
"""
WHO = """async () => {
  const raw = (t) => Uint8Array.from(atob(t), (c) => c.charCodeAt(0));
  const at = (n) => localStorage.getItem('FlutterSecureStorage' + n);
  const key = await crypto.subtle.importKey('raw', raw(at('')), 'AES-GCM', false, ['decrypt']);
  const [iv, shut] = at('.access_token').split('.').map(raw);
  return new TextDecoder().decode(await crypto.subtle.decrypt({name: 'AES-GCM', iv}, key, shut));
}"""
ROWS = (
    ("first thing seen", "seen"),
    ("a name can be typed", "name"),
    ("the others see the friend", "others"),
    ("the friend sees the table", "table"),
    ("the app says it is there", "says"),
    ("the app itself is there", "app"),
)


def post(path, body=None, token=None):
    asked = urllib.request.Request(
        API + "/api" + path,
        json.dumps(body or {}).encode(),
        {"Content-Type": "application/json"}
        | ({"Authorization": f"Bearer {token}"} if token else {}),
    )
    with urllib.request.urlopen(asked, timeout=30) as answer:
        said = answer.read()
        return json.loads(said) if said else None


class Table:
    """A table with the host and two friends at it, each with a socket open."""

    async def __aenter__(self):
        host, *friends = [
            post("/auth/guest/", {"display_name": n}) for n in ("Ada", "Ben", "Cleo")
        ]
        self.host = host
        made = {"game_type": "onuw", "defaults": "v2"}
        self.code = post("/lobbies/", made, host["access"])["code"]
        for friend in friends:
            post(f"/lobbies/{self.code}/join/", None, friend["access"])
        self.sockets = [
            await websockets.connect(
                f"{LINE}/ws/lobby/{self.code}/?token={one['access']}", origin=APP
            )
            for one in (host, *friends)
        ]
        self.told = asyncio.get_running_loop().create_future()
        self.reading = asyncio.create_task(self.read())
        return self

    async def read(self):
        async for said in self.sockets[0]:
            news = json.loads(said)
            if news["type"] == "lobby_update" and not self.told.done():
                if len(news["data"]["players"]) >= 4:
                    self.told.set_result(time.time() * 1000)

    async def __aexit__(self, *_):
        self.reading.cancel()
        for socket in self.sockets:
            await socket.close()


class Glass:
    """What the phone shows, picture by picture, each with its time."""

    def __init__(self, cdp):
        self.cdp, self.frames, self.acks = cdp, [], set()
        cdp.on("Page.screencastFrame", self.got)

    async def start(self):
        small = {"format": "jpeg", "quality": 60, "maxWidth": 411, "maxHeight": 915}
        await self.cdp.send("Page.startScreencast", small)

    def got(self, frame):
        self.frames.append((frame["metadata"]["timestamp"] * 1000, frame["data"]))
        ack = asyncio.ensure_future(
            self.cdp.send("Page.screencastFrameAck", {"sessionId": frame["sessionId"]})
        )
        self.acks.add(ack)
        ack.add_done_callback(self.acks.discard)

    def first(self, shows, after=0):
        for when, data in self.frames:
            if when >= after:
                shot = Image.open(io.BytesIO(base64.b64decode(data))).convert("RGB")
                if shows(shot.resize((411, 915))):
                    return when
        return None

    async def until(self, shows, after=0, seconds=60):
        end = time.time() + seconds
        while (when := self.first(shows, after)) is None:
            if time.time() > end:
                raise TimeoutError("never seen on the glass")
            await asyncio.sleep(0.1)
        return when


def light(shot, x, y):
    return min(shot.getpixel((x, y))[:2]) > 195


def something(shot):
    dark = shot.getpixel((5, 5))
    return max(dark) < 90 and max(high for _, high in shot.getextrema()) > 90


def join_page(shot):
    return light(shot, 320, 728) and not light(shot, 320, 690)


def table(shot):
    return light(shot, 280, 120) and light(shot, 340, 414) and not light(shot, 200, 460)


async def place(page, name):
    await page.wait_for_function(f"window.__places['{name}']", timeout=60000)
    return await page.evaluate(f"window.__places['{name}']")


async def visit(context, way, kept, again=False):
    async with Table() as table_:
        page = await context.new_page()
        cdp = await context.new_cdp_session(page)
        await cdp.send("Emulation.setCPUThrottlingRate", {"rate": 4})
        await page.add_init_script(PROBE)
        glass = Glass(cdp)
        await glass.start()
        query = "?today" if way == "today" else ""
        await page.goto(f"{APP}/join/{table_.code}{query}", wait_until="commit")
        zero = await page.evaluate("performance.timeOrigin")
        got = {}
        if way == "today":
            asked = await glass.until(join_page, zero)
            got["name"] = asked - zero
            if not kept:
                await page.touchscreen.tap(*FIELD)
                await page.wait_for_timeout(300)
                await page.keyboard.type("Dora", delay=60)
                left = asked + TYPING_S * 1000 - time.time() * 1000
                await page.wait_for_timeout(max(0, left))
            await page.keyboard.press("Enter")
        told = await asyncio.wait_for(table_.told, 60)
        got["others"] = told - zero
        got["says"] = await place(page, "table")
        got["table"] = got["app"] = await glass.until(table, zero) - zero
        if way == "dream":
            await page.wait_for_function("mvFront.fade", timeout=60000)
            front = await page.evaluate("mvFront")
            got |= {"name": got["table"], "app": front["fade"], "front": front}
        got["seen"] = await glass.until(something, zero) - zero
        await page.wait_for_timeout(800)
        got["still_table"] = way == "today" or all(
            table(
                Image.open(io.BytesIO(base64.b64decode(d)))
                .convert("RGB")
                .resize((411, 915))
            )
            for t, d in glass.frames
            if t >= zero + got["table"]
        )
        await page.wait_for_timeout(6000 if again else 0)
        friend = await page.evaluate(WHO)
        post(f"/lobbies/{table_.code}/leave/", None, friend)
        await page.close()
        return got


async def main(args):
    out = {}
    async with async_playwright() as p:
        chrome = sorted(glob.glob("/opt/pw-browsers/chromium-*/chrome-linux*/chrome"))[
            -1
        ]
        browser = await p.chromium.launch(
            executable_path=chrome,
            args=["--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"],
        )
        for run in range(args.runs):
            for way in args.ways.split(","):
                context = await browser.new_context(
                    viewport={"width": 411, "height": 915},
                    device_scale_factor=2.625,
                    is_mobile=True,
                    has_touch=True,
                    user_agent=UA,
                )
                for kept in (False, True) if args.again else (False,):
                    got = await visit(context, way, kept, args.again and not kept)
                    said = way + (", again" if kept else "")
                    out.setdefault(said, []).append(got)
                    print(run, said, json.dumps(got), flush=True)
                await context.close()
        await browser.close()
    if args.out:
        with open(args.out, "w") as f:
            json.dump(out, f, indent=1)
    print("\nms, median (lowest to highest)".ljust(32), *[w.ljust(26) for w in out])
    for label, key in ROWS:
        cells = []
        for runs in out.values():
            v = [r[key] for r in runs]
            cells.append(
                f"{statistics.median(v):.0f} ({min(v):.0f} to {max(v):.0f})".ljust(26)
            )
        print(label.ljust(31), *cells)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runs", type=int, default=5)
    parser.add_argument("--ways", default="today,dream")
    parser.add_argument("--again", action="store_true")
    parser.add_argument("--out")
    asyncio.run(main(parser.parse_args()))
