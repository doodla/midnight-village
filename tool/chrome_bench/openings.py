"""Opening the app in Chrome on a phone: a first visit and the repeat ones.

`just phone-frames --openings [--runs 3] [--cpu 4] [--net phone|none] [--at /,join]
 [--trace <folder>] [--out f.json]` (run.sh builds, starts the backend and calls this)

Each run is a phone that never saw the app: a new browser profile. It opens the app cold
(`/`) or by a table's link (`/join/<code>`, a new table each time), and then twice more, the browser closed and started again in between:

- first: nothing kept, no service worker;
- second: the worker and the cache of the first visit are there;
- later: as the second, whose own fetches filled what the first had left out.

A visit ends at its first screen: the picture's last change over 1% before it held still
for 1.5 s with no file coming. One that never got there, that lost a file (404, dropped:
a screen without its picture is there sooner) or that ran another build than asked for
ends the run and says why: no number is kept of it.

Measured to the first screen: the time; the main thread's own processor time (Chrome's
thread clock, so waiting is not in it); its tasks over 50 ms; and from the app's file
server the app's own files, their bytes over the wire and the time any of them was on its
way. Given apart: what the app fetches later, and what the service worker asks for itself
(its script, the cache it fills), whenever it comes. Each visit's last picture is kept
beside `--out`. Nobody has played on this phone: a repeat visit asks the name again.

The network is slowed by default (150 ms, 9 Mbit/s down, one line for all files), in the file
server, so the service worker's own fetches wait too. `--net none` shows what is left when
nothing is waited for: compare the two rather than subtract the download, since the app
starts while it still loads. Opening a connection costs nothing here (no TLS), and files
come over HTTP/1.1, six at a time, not over the live host's HTTP/2. The processor is
slowed for the page's main thread only: the drawing thread's first picture takes the same
0.16 to 0.22 s of processor at 1x and 4x.
"""

import argparse
import asyncio
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request

import opening_times as times
import opening_vitals
from playwright.async_api import async_playwright
from start import (
    DPR,
    HEIGHT,
    NETS,
    PROBE,
    UA,
    WIDTH,
    Capture,
    Open,
    chrome_path,
    refused,
    spread,
    worker_active,
)

import build_ran
from page_probe import OWING

SERVER = os.path.join(
    os.path.dirname(os.path.abspath(__file__)), "..", "phone_frames", "app_server.py"
)
VISITS = ("first", "second", "later")
QUIET_S = 2.0
ROWS = (
    ("first paint, ms", "fcp"),
    ("Flutter's first frame, ms", "first_frame"),
    ("FIRST SCREEN, ms", "screen"),
    ("main thread's processor time, ms", "busy"),
    ("  of it to Flutter's first frame", "busy_first_frame"),
    ("tasks over 50 ms", "long_count"),
    ("  together, ms", "long_total"),
    ("  the longest, ms", "long_longest"),
    ("the app's files asked for", "files"),
    ("  answered 'unchanged'", "unchanged"),
    ("sent over the wire, kB", "kb"),
    ("a file on its way, ms", "downloading_ms"),
    ("after the first screen: files", "files_after"),
    ("  sent, kB", "kb_after"),
    ("the worker's own, whenever: files", "files_worker"),
    ("  sent, kB", "kb_worker"),
)


class Visit(Open):
    """One visit: `Open`, with the file server's network and the main thread's clock."""

    SCRIPTS = (PROBE, OWING, opening_vitals.OBSERVER)

    def __init__(self, ctx, args):
        super().__init__(ctx, args)
        self.looks = []

    async def prepare(self, cdp):
        await cdp.send("Performance.enable", {"timeDomain": "threadTicks"})
        net = NETS[self.args.net]
        if net:  # The file server slows its own answers; this slows the game server's.
            await cdp.send(
                "Network.emulateNetworkConditionsByRule",
                {
                    "offline": False,
                    "matchedNetworkConditions": [
                        {
                            "urlPattern": self.args.api + "/*",
                            "latency": net["latency"],
                            "downloadThroughput": net["down"],
                            "uploadThroughput": net["up"],
                        }
                    ],
                },
            )

    async def look(self, cdp):
        got = await cdp.send("Performance.getMetrics")
        self.looks.append({m["name"]: m["value"] for m in got["metrics"]})


def post(url, body, **headers):
    asked = urllib.request.Request(
        url,
        json.dumps(body).encode(),
        {"Content-Type": "application/json", **headers},
    )
    with urllib.request.urlopen(asked, timeout=30) as answer:
        return json.load(answer)


def new_table(api):
    """The code of a table a friend has just made."""
    friend = post(f"{api}/api/auth/guest/", {"display_name": "Ada"})
    table = post(
        f"{api}/api/lobbies/",
        {"game_type": "onuw", "defaults": "v2"},
        Authorization="Bearer " + friend["access"],
    )
    return table["code"]


def read(log):
    with open(log) as f:
        return [json.loads(line) for line in f]


async def quiet(log, most=60.0):
    """Until the file server has answered nothing for QUIET_S."""
    end = time.monotonic() + most
    while time.monotonic() < end:
        if time.time() - os.path.getmtime(log) > QUIET_S:
            return
        await asyncio.sleep(0.2)
    print("[openings] files were still being fetched a minute after the first screen")


async def visit(p, args, profile, log, path, name):
    ctx = await p.chromium.launch_persistent_context(
        profile,
        executable_path=chrome_path(args.chrome),
        args=[
            "--no-sandbox",
            "--enable-unsafe-swiftshader",
            "--ignore-gpu-blocklist",
        ],
        viewport={"width": WIDTH, "height": HEIGHT},
        device_scale_factor=DPR,
        is_mobile=True,
        has_touch=True,
        user_agent=UA,
    )
    trace = os.path.join(args.trace, f"{name}.json") if args.trace else ""
    capture = Capture(ctx.browser, trace) if trace else None
    if capture:
        await capture.start()
    before = len(read(log))
    args.path = path
    opened = Visit(ctx, args)
    page, got = await opened.run()
    vitals = await page.evaluate(opening_vitals.READ)
    if args.out and opened.shots:
        with open(f"{os.path.splitext(args.out)[0]}-{name}.jpg", "wb") as f:
            f.write(opened.shots[-1][1])
    why = refused(got) or build_ran.other(
        await page.evaluate(build_ran.RAN), args.build, args.thread
    )
    if why:
        raise RuntimeError(f"{name}: {why}")
    asked = await page.evaluate(
        """() => performance.getEntriesByType('resource')
             .map(r => [r.name, r.startTime, r.responseEnd])"""
    )
    if capture:
        await capture.stop()
    if not await worker_active(page):
        raise RuntimeError(f"{name}: the app's service worker never started")
    await quiet(log)
    answered = read(log)[before:]
    got["failed"] += times.failed(answered, opened.called_off)
    if refused(got):
        raise RuntimeError(f"{name}: {refused(got)}")
    await ctx.close()
    screen = got["settled"]
    long = times.long_tasks(got["longtasks"], screen)
    return {
        "visit": name,
        "vitals": vitals,
        "screen": screen,
        "busy": times.busy_ms(opened.looks, screen),
        "busy_first_frame": times.busy_ms(opened.looks, got["first_frame"]),
        **{f"long_{k}": v for k, v in long.items()},
        **times.answers(answered, got["origin"], screen),
        **{k: got[k] for k in ("fcp", "first_frame", "program", "origin")},
        "asked": asked,
    }


async def measure(args, log):
    visits = {}
    async with async_playwright() as p:
        for run in range(1, args.runs + 1):
            for at in args.at.split(","):
                profile = tempfile.mkdtemp(prefix="openings-")
                try:
                    for name in VISITS:
                        path = f"/join/{new_table(args.api)}" if at == "join" else at
                        kind = f"{'link' if at == 'join' else 'cold'} {name}"
                        said = f"{kind} {run}".replace(" ", "-")
                        got = await visit(p, args, profile, log, path, said)
                        visits.setdefault(kind, []).append(got)
                        print(
                            f"[openings] {kind} {run}: first screen {got['screen']:.0f} ms,"
                            f" {got['busy'] or 0:.0f} of processor, {got['kb']:.0f} kB"
                            f" in {got['files']} files; ran {got['program']}",
                            flush=True,
                        )
                finally:
                    shutil.rmtree(profile, ignore_errors=True)
    return visits


def table(visits):
    """Every row's median (lowest to highest), a column a kind of visit."""
    lines = ["| | " + " | ".join(visits) + " |", "|---" * (len(visits) + 1) + "|"]
    for said, key in ROWS:
        if key == "screen":
            for label, metric, value in (
                ("Opening LCP, ms", "lcp", "ms"),
                ("  LCP source", "lcp", "source"),
                ("Opening CLS", "cls", "score"),
            ):
                cells = [opening_vitals.cell(r, metric, value) for r in visits.values()]
                lines.append(f"| {label} | " + " | ".join(cells) + " |")
        cells = []
        for runs in visits.values():
            got = spread([one[key] for one in runs])
            cells.append(
                "-"
                if got is None
                else f"{got['median']:.0f} ({got['low']:.0f} to {got['high']:.0f})"
            )
        lines.append(f"| {said} | " + " | ".join(cells) + " |")
    return "\n".join(lines)


def main():
    a = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    a.add_argument("--openings", action="store_true", help="as run.sh is asked")
    a.add_argument("--build", default="", choices=["", *build_ran.NAMES])
    a.add_argument("--thread", default="any", choices=["own", "any"])
    a.add_argument("--packed", required=True)
    a.add_argument("--headers", required=True)
    a.add_argument("--port", required=True)
    a.add_argument("--api", required=True)
    a.add_argument("--chrome", default="")
    a.add_argument("--cpu", type=float, default=4)
    a.add_argument("--runs", type=int, default=3)
    a.add_argument("--net", default="phone", choices=list(NETS))
    a.add_argument("--at", default="/,join", help="addresses: / and join")
    a.add_argument("--trace", default="", help="Chrome's trace of each visit, in here")
    a.add_argument("--out", default="")
    args = a.parse_args()
    args.app, args.most, args.shot = f"http://127.0.0.1:{args.port}", 90.0, ""
    if args.trace:
        os.makedirs(args.trace, exist_ok=True)
    with tempfile.NamedTemporaryFile(suffix=".jsonl") as log:
        serve = ["serve", args.packed, args.port, args.headers, args.net, log.name]
        served = subprocess.Popen([sys.executable, "-I", SERVER, *serve])
        try:
            visits = asyncio.run(measure(args, log.name))
        finally:
            served.terminate()
    print(
        f"\nCPU {args.cpu:g}x, network {args.net}, {args.runs} runs: median (range)\n"
    )
    print(table(visits))
    print(
        "\nOpening LCP and CLS cover eligible HTML through the settled screen. "
        "Fractions show measured visits. Flutter can still be drawing inside its "
        "canvas. Check the form separately. Field p75 requires real visits."
    )
    if args.out:
        with open(args.out, "w") as f:
            json.dump({"cpu": args.cpu, "net": args.net, "visits": visits}, f, indent=1)


if __name__ == "__main__":
    main()
