"""Chrome's own trace of a whole browser, kept to a file.

`Capture(browser, path)`: `start()` before the pages open, `stop()` before the
browser closes. Every process is traced (the page's, the graphics process), with
V8's sampling profiler, so `chrome_trace.py` can say what each stretch was spent on and in
which function. Tracing costs time itself: a traced run names causes, an untraced
one gives the numbers.
"""

import base64
import os
from typing import Any

PARTIAL = ".partial"  # chrome_trace.PARTIAL: beside a trace Chrome cut short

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


# What is compiled and when, without the profiler: small enough for whole games.
COMPILING = ["v8", "v8.wasm", "blink.user_timing", "__metadata"]


class Capture:
    def __init__(self, browser, path, categories=CATEGORIES):
        self.browser, self.path, self.categories = browser, path, categories
        self.cdp: Any = None

    async def start(self):
        self.cdp = await self.browser.new_browser_cdp_session()
        await self.cdp.send(
            "Tracing.start",
            {
                "transferMode": "ReturnAsStream",
                "traceConfig": {
                    "recordMode": "recordAsMuchAsPossible",
                    "traceBufferSizeInKb": 1500000,
                    "includedCategories": self.categories,
                },
            },
        )

    async def stop(self):
        import asyncio

        done = asyncio.get_event_loop().create_future()
        self.cdp.once("Tracing.tracingComplete", lambda e: done.set_result(e))
        await self.cdp.send("Tracing.end")
        ended = await done
        stream = ended["stream"]
        with open(self.path, "wb") as f:
            while True:
                part = await self.cdp.send(
                    "IO.read", {"handle": stream, "size": 1 << 20}
                )
                data = part["data"]
                f.write(
                    base64.b64decode(data)
                    if part.get("base64Encoded")
                    else data.encode()
                )
                if part.get("eof"):
                    break
        await self.cdp.send("IO.close", {"handle": stream})
        # Chrome's buffer filled: the trace stops early. Said beside the file, so no
        # reader takes the missing time for idle time (chrome_trace.py reads it).
        lost = bool(ended.get("dataLossOccurred"))
        if lost:
            with open(self.path + PARTIAL, "w") as f:
                f.write("Chrome reported dataLossOccurred: the trace buffer filled.\n")
            print(f"[capture] the trace is cut short (its buffer filled): {self.path}")
        elif os.path.exists(self.path + PARTIAL):
            os.remove(self.path + PARTIAL)
        return lost
