"""What a tab has on its glass: the pictures it really showed, and when."""

import asyncio
import base64
import io
import time
from pathlib import Path

from PIL import Image
from seats import Fault


def amber(picture):
    """Whether the night's foot button is lit: the board has a whole pick."""
    high = picture.height
    spot = picture.crop((40, high - 60, 80, high - 44)).resize((1, 1))
    r, _, b = spot.convert("RGB").getpixel((0, 0))
    return r > b + 40


def night_foot(picture, _):
    """The night's foot button is there, navy or amber; the look is dark in that place."""
    w, h = picture.size
    part = (int(w * 0.3), int(h * 0.915), int(w * 0.34), int(h * 0.945))
    r, _, b = picture.crop(part).resize((1, 1)).getpixel((0, 0))
    return b > 65 or r > 150


def lobby_foot(picture, _):
    """The end board's Leave is on white paper; the lobby has the dark ground there."""
    w, h = picture.size
    part = (int(w * 0.18), int(h * 0.94), int(w * 0.215), int(h * 0.965))
    r, _, _ = picture.crop(part).resize((1, 1)).getpixel((0, 0))
    return r < 110


def guard_lines(page):
    """What a build made for measuring prints about its sleeping buttons, as it comes."""
    said = []
    page.on("console", lambda m: said.append(m.text) if "GUARD" in m.text else None)
    return said


class Film:
    """What a tab has on its glass, small, each picture kept in `folder` by its time: `seen`
    is when `there` was first true after `mark`. A word on the socket or a frame drawn says less: on a
    busy machine the night was on the glass seconds later."""

    def __init__(self, page, there, folder=None):
        self.page, self.there, self.seen = page, there, None
        self.zero, self.folder = 0 if folder is None else None, folder

    async def roll(self):
        self.send = await self.page.context.new_cdp_session(self.page)
        self.send.on("Page.screencastFrame", self.frame)
        how = {"format": "jpeg", "quality": 60, "maxWidth": 206, "maxHeight": 458}
        await self.send.send("Page.startScreencast", how)

    def mark(self):
        self.zero = time.time()

    def frame(self, f):
        self.ack = asyncio.ensure_future(
            self.send.send("Page.screencastFrameAck", {"sessionId": f["sessionId"]})
        )
        at, data = f["metadata"]["timestamp"], base64.b64decode(f["data"])
        if self.zero is None or at < self.zero:
            return
        if self.folder:
            Path(self.folder).mkdir(parents=True, exist_ok=True)
            Path(self.folder, f"{at - self.zero:06.2f}.jpg").write_bytes(data)
        if self.seen:
            return
        if self.there(Image.open(io.BytesIO(data)).convert("RGB"), None):
            self.seen = at

    async def shown(self, most=40):
        end = time.time() + most
        while not self.seen:
            if time.time() > end:
                raise Fault("BENCH: what was waited for never came to the glass")
            await asyncio.sleep(0.004)
        return self.seen


class Reel:
    """Every picture a tab puts on its glass, small, each named by its time after `zero`."""

    def __init__(self, page, folder, zero):
        self.page, self.folder, self.zero = page, Path(folder), zero

    async def roll(self):
        self.folder.mkdir(parents=True, exist_ok=True)
        self.send = await self.page.context.new_cdp_session(self.page)
        self.send.on("Page.screencastFrame", self.frame)
        how = {"format": "jpeg", "quality": 60, "maxWidth": 206, "maxHeight": 458}
        await self.send.send("Page.startScreencast", how)

    def frame(self, f):
        self.ack = asyncio.ensure_future(
            self.send.send("Page.screencastFrameAck", {"sessionId": f["sessionId"]})
        )
        at = f["metadata"]["timestamp"] - self.zero
        (self.folder / f"{at + 100:07.2f}.jpg").write_bytes(base64.b64decode(f["data"]))

    async def stop(self):
        await self.send.send("Page.stopScreencast")
