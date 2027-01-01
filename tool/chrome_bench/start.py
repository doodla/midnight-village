#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = ["playwright==1.65.3", "pillow==12.3.0"]
# ///
"""How long the app takes to open in Chrome on a phone, and what it fetches to do so.

`tool/chrome_bench/start.py --app <origin> [--cpu 4] [--runs 5] [--net phone|none] [--out f.json]`

One headless Chrome phone (Android's user agent, touch, 411x915 at 2.625 device
pixels; CPU slowed `--cpu` times; the network of `just phone-frames`: 150 ms added
latency, 9 Mbit/s down, 3 up) opens the app's first screen:

- cold: a browser profile that has never seen the app (nothing cached, no service
  worker), `--runs` times, a new profile each time;
- warm: the same profile opens it again once its service worker is active (the
  HTTP cache and the worker's cache are full), `--runs` times.

For each open, from the page's own clock (0 = the navigation's start):
`ttfb` the first byte of index.html; `fcp` the browser's first paint with content
(the launch mark); `program` the app's own file it fetched (main.dart.wasm, or
main.dart.js: the JavaScript build, also fallen back to); `first_frame` Flutter's
`flutter-first-frame`; `settled` the last moment the picture changed by more than
1% before it held still for 1.5 s with no file coming (the screen is all there); and every file
fetched before `settled`: how many, their bytes over the wire, their bytes
unpacked, and where each came from (network, HTTP cache, service worker).
For dedicated worker scripts, wire bytes include headers only when Chrome
reports the actual header block.

An open that gave up (nothing drawn, or never still, in `--most` s) or lost a file of the
app's (404, dropped) has no number: the run ends and says which. The others' numbers are
their median with the lowest and highest. It only reads the app, as any phone opening
it does.
"""

import argparse
import asyncio
import base64
import glob
import io
import json
import os
import statistics
import sys
import time
from urllib.parse import urlsplit

from playwright.async_api import Error as PlaywrightError
from playwright.async_api import async_playwright

sys.path.insert(
    0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "phone_frames")
)
from opening_times import ICON, Coming, WorkerScripts, empty, there

from app_server import NETS
from capture import Capture

UA = (
    "Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) "
    "Chrome/131.0.0.0 Mobile Safari/537.36"
)
WIDTH, HEIGHT, DPR = 411, 915, 2.625
STILL_S = 1.5
CHANGE = 0.01

PROBE = r"""
(() => {
  const R = window.__start = {first: null, fcp: null, lt: []};
  performance.mark('start-open');
  window.addEventListener('flutter-first-frame', () => {
    R.first = performance.now(); performance.mark('start-first-frame'); });
  new PerformanceObserver(l => { for (const e of l.getEntries())
    if (e.name === 'first-contentful-paint') R.fcp = e.startTime; })
    .observe({type: 'paint', buffered: true});
  new PerformanceObserver(l => { for (const e of l.getEntries())
    R.lt.push([e.startTime, e.duration]); }).observe({type: 'longtask', buffered: true});
})();
"""


def chrome_path(asked):
    if asked:
        return asked
    for c in (
        "/usr/bin/google-chrome",
        "/usr/bin/chromium",
        "/usr/bin/chromium-browser",
    ):
        if glob.glob(c):
            return c
    found = sorted(glob.glob("/opt/pw-browsers/chromium-*/chrome-linux*/chrome"))
    return found[-1] if found else None


def share_changed(a, b):
    from PIL import Image, ImageChops

    x, y = (
        Image.open(io.BytesIO(a)).convert("L"),
        Image.open(io.BytesIO(b)).convert("L"),
    )
    if x.size != y.size:
        return 1.0
    diff = ImageChops.difference(x, y).point(lambda v: 255 if v > 24 else 0)
    return diff.histogram()[255] / (x.size[0] * x.size[1])


def colours(shot):
    from PIL import Image

    return Image.open(io.BytesIO(shot)).convert("RGB").getextrema()


class Open:
    """One open of the app in `ctx`: its times and its fetches."""

    SCRIPTS = (PROBE,)

    def __init__(self, ctx, args):
        self.ctx, self.args = ctx, args
        self.shots = []
        self.files, self.failed, self.called_off = {}, [], set()
        self.acks = set()
        self.compared, self.last = 0, None
        self.coming = Coming()
        self.workers = WorkerScripts()

    def _frame(self, cdp, f):
        self.shots.append((f["metadata"]["timestamp"], base64.b64decode(f["data"])))
        ack = asyncio.ensure_future(
            cdp.send("Page.screencastFrameAck", {"sessionId": f["sessionId"]})
        )
        self.acks.add(ack)
        ack.add_done_callback(self.acks.discard)

    def _lost(self, e):
        url = self.coming.now.get(e["requestId"])
        self.coming.came(e["requestId"], time.time())
        path = urlsplit(url or "").path
        if e.get("canceled"):
            self.called_off.add(path)
        elif url and not path.startswith("/api/"):
            self.failed.append(f"{path} (dropped)")

    def _response(self, e):
        r = e["response"]
        source = "network"
        if r.get("fromServiceWorker"):
            source = "service worker"
        elif r.get("fromDiskCache") or r.get("fromPrefetchCache"):
            source = "http cache"
        self._file(e["requestId"], r["url"], e.get("type", ""), r["status"], source)

    def _file(self, name, url, kind, status, source):
        path = urlsplit(url).path
        own = url.startswith(self.args.app) and not path.startswith("/api/")
        if own and path != ICON and status >= 400:
            self.failed.append(f"{path} ({status})")
        self.files[name] = {
            "url": url.split("?")[0],
            "type": kind,
            "from": source,
            "status": status,
            "wire": 0,
            "unpacked": 0,
            "end": None,
        }

    def _data(self, e):
        f = self.files.get(e["requestId"])
        if f:
            f["unpacked"] += e.get("dataLength", 0)

    def _finished(self, e):
        self.coming.came(e["requestId"], time.time())
        f = self.files.get(e["requestId"])
        if f:
            f["wire"] = e.get("encodedDataLength", 0)
            f["end"] = e["timestamp"]

    def _asked(self, event):
        self.coming.asked(event["requestId"], event["request"]["url"])
        self.workers.asked(event)

    def _workers(self):
        for name, req, reply in self.workers.ready(self.coming):
            if reply and name not in self.files:
                source = "service worker" if reply.from_service_worker else "network"
                self._file(name, req.url, "Script", reply.status, source)
            if not reply or (req.failure and reply.status < 400):
                self._lost(
                    {"requestId": name, "canceled": req.failure == "net::ERR_ABORTED"}
                )
            else:
                self.coming.came(name, time.time())
                self.files[name]["end"] = time.monotonic()
                if reply.status < 400:
                    self.workers.files[name] = self.files[name], reply

    async def _worker_bytes(self, page):
        if not self.workers.files:
            return
        timings = await page.evaluate(
            """performance.getEntriesByType('resource')
                .filter(r => ['other', 'worker'].includes(r.initiatorType))
                .map(r => ({name: r.name, transferSize: r.transferSize,
                            encodedBodySize: r.encodedBodySize, decodedBodySize: r.decodedBodySize}))"""
        )
        for file, reply in self.workers.account(timings):
            # Resource Timing omits sizes on some service worker responses.
            try:
                file["unpacked"] = len(await reply.body())
            except PlaywrightError:
                # A worker can exit and take its CDP session with it.
                if "content-encoding" not in reply.headers:
                    file["unpacked"] = int(reply.headers.get("content-length", 0))

    async def prepare(self, cdp):
        """Before the page opens: the phone's network."""
        net = NETS[self.args.net]
        if net:
            await cdp.send(
                "Network.emulateNetworkConditions",
                {
                    "offline": False,
                    "latency": net["latency"],
                    "downloadThroughput": net["down"],
                    "uploadThroughput": net["up"],
                },
            )

    async def look(self, cdp):
        """Every tenth of a second or so until the screen is there."""

    async def run(self):
        page = await self.ctx.new_page()
        for script in self.SCRIPTS:
            await page.add_init_script(script)
        cdp = await self.ctx.new_cdp_session(page)
        await cdp.send("Network.enable")
        await self.prepare(cdp)
        await cdp.send("Emulation.setCPUThrottlingRate", {"rate": self.args.cpu})
        cdp.on("Page.screencastFrame", lambda f: self._frame(cdp, f))
        page.on("request", self.workers.request)
        page.on("response", self.workers.response)
        page.on("requestfinished", self.workers.end)
        page.on("requestfailed", self.workers.end)
        cdp.on("Network.requestWillBeSent", self._asked)
        cdp.on("Network.responseReceivedExtraInfo", self.workers.extra)
        cdp.on("Network.loadingFailed", self._lost)
        cdp.on("Network.responseReceived", self._response)
        cdp.on("Network.dataReceived", self._data)
        cdp.on("Network.loadingFinished", self._finished)
        await cdp.send(
            "Page.startScreencast",
            {"format": "jpeg", "quality": 50, "maxWidth": 206, "maxHeight": 458},
        )
        wall0 = time.time()
        await page.goto(self.args.app + self.args.path, wait_until="commit")
        # Until the picture has held still for STILL_S after Flutter's first frame, with
        # no file still coming.
        end = time.monotonic() + self.args.most
        last_change = gave_up = None
        first = None
        blank = covered = False
        while time.monotonic() < end:
            await asyncio.sleep(0.1)
            await self.look(cdp)
            self._workers()
            first, covered = await page.evaluate(
                "[window.__start && window.__start.first !== null"
                " ? performance.timeOrigin + window.__start.first : null,"
                " !!document.getElementById('launch')]"
            )
            if first is None or covered or not self.shots:
                continue
            # The launch mark holds still too, and the first engine callback
            # can precede the first rasterized Flutter scene.
            last_change = max(self._last_change(), first / 1000)
            blank = empty(colours(self.shots[-1][1]))
            if there(time.time(), last_change, self.coming, STILL_S, blank):
                break
        else:
            last_change = None
            waited = self._waited_for(first, blank, covered)
            gave_up = f"gave up after {self.args.most:.0f} s: {waited}"
            print(f"[start] {gave_up}")
        origin = await page.evaluate("performance.timeOrigin") / 1000
        got = await page.evaluate(
            """() => { const n = performance.getEntriesByType('navigation')[0];
                 return {ttfb: n.responseStart, fcp: window.__start.fcp,
                         first_frame: window.__start.first, lt: window.__start.lt,
                         heap: performance.memory ? performance.memory.usedJSHeapSize : null}; }"""
        )
        settled = None if last_change is None else (last_change - origin) * 1000
        await cdp.send("Page.stopScreencast")
        mono = await cdp.send("Runtime.evaluate", {"expression": "0"})  # flush events
        del mono
        await self._worker_bytes(page)
        files = list(self.files.values())
        got_files = {f["url"].split("?")[0].split("/")[-1] for f in files if f["end"]}
        out = {
            "origin": origin,
            "longtasks": got["lt"],
            "ttfb": got["ttfb"],
            "fcp": got["fcp"],
            "first_frame": got["first_frame"],
            "settled": settled,
            "gave_up": gave_up,
            "failed": self.failed,
            "longtask_ms_before_first_frame": sum(
                d for s, d in got["lt"] if got["first_frame"] and s < got["first_frame"]
            ),
            "longtask_ms": sum(d for _, d in got["lt"]),
            "heap_mb": None if got["heap"] is None else got["heap"] / 1e6,
            "files": len(files),
            "wire_kb": sum(f["wire"] for f in files) / 1000,
            "unpacked_kb": sum(f["unpacked"] for f in files) / 1000,
            "from": {
                k: sum(1 for f in files if f["from"] == k)
                for k in ("network", "http cache", "service worker")
            },
            "wall_s": time.time() - wall0,
            "file_list": sorted(
                (
                    {k: f[k] for k in ("url", "from", "wire", "unpacked", "status")}
                    for f in files
                ),
                key=lambda f: -f["unpacked"],
            ),
            "program": sorted(got_files & {"main.dart.wasm", "main.dart.js"}),
        }
        if self.args.shot:
            await page.screenshot(path=self.args.shot)
        return page, out

    def _waited_for(self, first, blank, covered):
        if first is None:
            return "Flutter's first frame never came"
        if covered:
            return "the launch mark never left"
        if not self.shots:
            return "a picture never came"
        if self.coming.now:
            return f"still waiting for {', '.join(sorted(self.coming.now.values()))}"
        return "the screen was still empty" if blank else "the picture never held still"

    def _last_change(self):
        """When the picture last changed; each picture is compared once."""
        if self.last is None:
            self.last = self.shots[0][0]
        while self.compared < len(self.shots) - 1:
            before, after = self.shots[self.compared : self.compared + 2]
            if share_changed(before[1], after[1]) > CHANGE:
                self.last = after[0]
            self.compared += 1
        return self.last


async def worker_active(page, most=60.0):
    """Until the app's service worker is active and has stopped fetching, or `most` s."""
    end = time.monotonic() + most
    while time.monotonic() < end:
        state = await page.evaluate(
            """async () => { const r = await navigator.serviceWorker.getRegistration();
                 return r && r.active ? r.active.state : null; }"""
        )
        if state == "activated":
            await asyncio.sleep(3)
            return True
        await asyncio.sleep(0.5)
    return False


def spread(values):
    values = [v for v in values if v is not None]
    if not values:
        return None
    return {
        "median": round(statistics.median(values), 1),
        "low": round(min(values), 1),
        "high": round(max(values), 1),
        "runs": len(values),
    }


KEYS = (
    "ttfb",
    "fcp",
    "first_frame",
    "settled",
    "longtask_ms_before_first_frame",
    "heap_mb",
    "files",
    "wire_kb",
    "unpacked_kb",
)


def refused(got):
    """Why an open has no number: it gave up, or lost a file of the app's. None: it has."""
    if got["gave_up"]:
        return got["gave_up"]
    if got["failed"]:
        lost = ", ".join(dict.fromkeys(got["failed"]))
        return f"not the app's own first screen, it lost {lost}"
    return None


def summary(opens):
    for n, got in enumerate(opens, 1):
        why = refused(got)
        if why:
            raise RuntimeError(f"open {n}: {why}")
    out = {k: spread([o[k] for o in opens]) for k in KEYS}
    out["from"] = opens[-1]["from"]
    return out


async def measure(args):
    cold, warm, labels = [], [], []
    async with async_playwright() as p:
        browser = await p.chromium.launch(
            executable_path=chrome_path(args.chrome),
            args=[
                "--no-sandbox",
                "--enable-unsafe-swiftshader",
                "--ignore-gpu-blocklist",
            ],
        )
        capture = Capture(browser, args.trace) if args.trace else None
        if capture:
            await capture.start()
        for i in range(args.runs):
            ctx = await browser.new_context(
                viewport={"width": WIDTH, "height": HEIGHT},
                device_scale_factor=DPR,
                is_mobile=True,
                has_touch=True,
                user_agent=UA,
            )
            page, got = await Open(ctx, args).run()
            cold.append(got)
            labels.append(f"cold {i + 1}")
            print(f"[start] cold {i + 1}: " + line(got), flush=True)
            if i == 0 and args.warm:
                if not await worker_active(page):
                    print("[start] no active service worker after 60 s: no warm opens")
                else:
                    await page.close()
                    for j in range(args.runs):
                        page, got = await Open(ctx, args).run()
                        warm.append(got)
                        labels.append(f"warm {j + 1}")
                        print(f"[start] warm {j + 1}: " + line(got), flush=True)
                        await page.close()
            await ctx.close()
        if capture:
            await capture.stop()
        await browser.close()
    return cold, warm, labels


def traced(args, labels):
    """What each traced open spent its main thread on (chrome_trace.py's `traced_opens`)."""
    from chrome_trace import SourceMap, Trace, traced_opens, wasm_symbols

    t = Trace(
        args.trace,
        SourceMap(args.map) if args.map else None,
        wasm_symbols(args.wasm_symbols) if args.wasm_symbols else None,
    )
    return traced_opens(t, labels)


def line(o):
    def n(v):
        return "-" if v is None else str(round(v))

    return (
        f"ttfb {n(o['ttfb'])} fcp {n(o['fcp'])} first frame {n(o['first_frame'])}"
        f" settled {n(o['settled'])} ms; {o['files']} files, {n(o['wire_kb'])} kB wire,"
        f" {n(o['unpacked_kb'])} kB unpacked; {o['from']}"
    )


def main():
    a = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    a.add_argument("--app", required=True, help="the app's origin")
    a.add_argument("--path", default="/", help="the address opened (/)")
    a.add_argument("--cpu", type=float, default=4)
    a.add_argument("--runs", type=int, default=5)
    a.add_argument("--net", default="phone", choices=list(NETS))
    a.add_argument("--chrome", default="")
    a.add_argument("--out", default="")
    a.add_argument("--shot", default="", help="keep the settled screen's picture here")
    a.add_argument("--most", type=float, default=90.0, help="give up an open after (s)")
    a.add_argument("--no-warm", dest="warm", action="store_false")
    a.add_argument("--trace", default="", help="keep Chrome's trace of every open here")
    a.add_argument("--map", default="", help="the build's main.dart.js.map")
    a.add_argument("--wasm-symbols", default="", help="canvaskit.js.symbols")
    args = a.parse_args()
    args.app = args.app.rstrip("/")
    cold, warm, labels = asyncio.run(measure(args))
    result = {
        "app": args.app,
        "cpu": args.cpu,
        "net": args.net,
        "cold": summary(cold),
        "warm": summary(warm) if warm else None,
        "cold_files": cold[0]["file_list"],
        "warm_files": warm[-1]["file_list"] if warm else None,
    }
    print(
        json.dumps(
            {k: result[k] for k in ("app", "cpu", "net", "cold", "warm")}, indent=1
        )
    )
    if args.trace:
        result["traced_opens"] = traced(args, labels)
        print(json.dumps(result["traced_opens"], indent=1))
    if args.out:
        with open(args.out, "w") as f:
            json.dump(result, f, indent=1)
    sys.exit(0)


if __name__ == "__main__":
    main()
