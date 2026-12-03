"""Chrome's own trace of a whole browser, kept to a file.

`Capture(browser, path)`: `start()` before the pages open, `stop()` before the
browser closes. Every process is traced (the page's, the graphics process), with
V8's sampling profiler, so `trace.py` can say what each stretch was spent on and in
which function. Tracing costs time itself: a traced run names causes, an untraced
one gives the numbers.
"""

import base64

CATEGORIES = [
    "devtools.timeline",
    "disabled-by-default-devtools.timeline",
    "v8",
    "v8.execute",
    "disabled-by-default-v8.cpu_profiler",
    "disabled-by-default-v8.gc",
    "blink.user_timing",
    "gpu",
    "__metadata",
]


class Capture:
    def __init__(self, browser, path):
        self.browser, self.path = browser, path
        self.cdp = None

    async def start(self):
        self.cdp = await self.browser.new_browser_cdp_session()
        await self.cdp.send(
            "Tracing.start",
            {
                "transferMode": "ReturnAsStream",
                "traceConfig": {
                    "recordMode": "recordAsMuchAsPossible",
                    "traceBufferSizeInKb": 1500000,
                    "includedCategories": CATEGORIES,
                },
            },
        )

    async def stop(self):
        import asyncio

        done = asyncio.get_event_loop().create_future()
        self.cdp.once("Tracing.tracingComplete", lambda e: done.set_result(e))
        await self.cdp.send("Tracing.end")
        stream = (await done)["stream"]
        with open(self.path, "wb") as f:
            while True:
                part = await self.cdp.send("IO.read", {"handle": stream, "size": 1 << 20})
                data = part["data"]
                f.write(base64.b64decode(data) if part.get("base64Encoded") else data.encode())
                if part.get("eof"):
                    break
        await self.cdp.send("IO.close", {"handle": stream})
