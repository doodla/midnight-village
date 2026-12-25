#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.12"
# dependencies = ["playwright==1.65.3"]
# ///
"""Counts the pictures sent to the graphics side while the judge's moment plays.

    tool/board_moment.py --check [--js]        (builds, serves, and runs this)
    tool/board_uploads.py http://localhost:8790

A picture that goes up inside a movement is a hitch on a real phone, so after `ready`
there must be none, in the first play and in the second. What the page draws with is
wrapped before anything loads, also in the worker the WebAssembly build draws in; every
picture's size is noted as it goes up. Strips lower than SIDE are letters, not pictures.
It exits 1 where a play sent one. Needs Chrome (CHROME, default /usr/bin/google-chrome).
"""

import asyncio
import json
import os
import sys

from playwright.async_api import async_playwright

SIDE = 100
PLAYS = 2
WRAP = r"""
() => {
  const page = typeof window !== 'undefined';
  const wire = new BroadcastChannel('uploads');
  if (page) {
    window.uploads = [];
    wire.onmessage = (event) => window.uploads.push(event.data);
    const Plain = window.Worker;
    window.Worker = function (url, options) {
      const from = JSON.stringify(new URL(url, location.href).href);
      const load = options?.type === 'module' ? `import(${from})` : `importScripts(${from})`;
      const body = `(${WRAP_SOURCE})();\n${load};`;
      return new Plain(URL.createObjectURL(new Blob([body], {type: 'text/javascript'})), options);
    };
  }
  const say = (size) => page ? window.uploads.push(size) : wire.postMessage(size);
  for (const kind of [self.WebGL2RenderingContext, self.WebGLRenderingContext]) {
    if (!kind) continue;
    for (const [name, at] of [['texImage2D', 3], ['texSubImage2D', 4]]) {
      const plain = kind.prototype[name];
      kind.prototype[name] = function (...given) {
        const source = given.at(-1);
        if (source !== null && given.length >= 9) say([given[at], given[at + 1]]);
        else if (source !== null) say([source.width, source.height]);
        return plain.apply(this, given);
      };
    }
  }
}
"""


def pictures(sizes):
    return [(w, h) for w, h in sizes if min(w, h) >= SIDE]


def told(sizes):
    weight = sum(w * h * 4 for w, h in sizes) / 1e6
    each = ", ".join(f"{w}x{h}" for w, h in sizes)
    return f"{weight:.1f} MB in {len(sizes)} pictures" + (f": {each}" if each else "")


async def main(address):
    script = f"const WRAP_SOURCE = {json.dumps(WRAP.strip())};\n({WRAP.strip()})();"
    sent = 0
    async with async_playwright() as player:
        browser = await player.chromium.launch(
            executable_path=os.environ.get("CHROME", "/usr/bin/google-chrome"),
            args=["--enable-unsafe-swiftshader", "--use-angle=swiftshader"],
        )
        context = await browser.new_context(
            viewport={"width": 411, "height": 915}, device_scale_factor=2
        )
        page = await context.new_page()
        await page.add_init_script(script)

        async def until(moment):
            await page.wait_for_function(
                f"window.mvMoment === '{moment}'", timeout=90_000, polling=20
            )
            return pictures(await page.evaluate("window.uploads.splice(0)"))

        await page.goto(f"{address}/?scene=board&players=10&auto=0")
        before = await until("ready")
        print("before ready:", told(before))
        if not before:
            raise SystemExit("no picture seen at all: the count itself is broken")
        for play in range(1, PLAYS + 1):
            await page.evaluate("window.mvPlay()")
            during = await until("back")
            sent += len(during)
            print(f"play {play}:", told(during))
            print(
                "  the way back to dusk, not the night's:", told(await until("ready"))
            )
        await browser.close()
    return 1 if sent else 0


if __name__ == "__main__":
    sys.exit(asyncio.run(main(sys.argv[1].rstrip("/"))))
