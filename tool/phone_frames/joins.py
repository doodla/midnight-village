"""What a friend sitting down costs the phone of someone at the table (02): RULE.txt
in the scratchpad's street folder says what is counted. Run by run.sh through
PHONE_FRAMES_DRIVER; a throwaway measurement, not a part of the bench.
"""

import asyncio
import json
import os
import sys
import tempfile
import time
from pathlib import Path

import websockets  # ty: ignore[import-not-found]
from PIL import Image
from playwright.async_api import async_playwright

import phone_frames as pf
from app_words import say, whole
from build_ran import said
from capture import Capture
from moments import Lost, Run
from page_probe import STILL, WIDTH
from report import save
from seeded import Seeded
from tables import NAMES

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "chrome_bench"))
from chrome_trace import GPU_WAIT, LAYOUT, PAINT, kind_of

OPEN, START = "first screen 01 (cold)", "Start a table -> 02"
SITTERS = NAMES[:5]
CATEGORIES = [
    "devtools.timeline",
    "disabled-by-default-devtools.timeline",
    "blink.user_timing",
    "gpu",
    "__metadata",
]
QUIET = 1500  # ms without a frame, a picture owed or a request: still
LONG = 50  # ms
HEARD = 3000  # ms from the join's first message to the friend's phone being heard
OPENS = 0.3  # s from a friend's join to their socket, on the bench's 150 ms line
VILLAGE = "/village/"  # the houses, lights and signs of the street
FRAME = "FireAnimationFrame"
FOLLOWS = ("HandlePostMessage", "WidgetBase::WillBeginMainFrame")

# Each picture the app decodes: when, its size, and how many bytes went in.
DECODES = r"""(() => {
  const got = window.__pfDecodes = [], real = window.ImageDecoder;
  if (!real) { window.__pfNoDecoder = true; return; }
  const bytes = new WeakMap();
  window.ImageDecoder = new Proxy(real, { construct(target, args) {
    const made = new target(...args), data = args[0] && args[0].data;
    bytes.set(made, (data && data.byteLength) || 0);
    return made; } });
  const decode = real.prototype.decode;
  real.prototype.decode = function (...args) {
    const at = performance.now(), from = bytes.get(this) || 0;
    return decode.apply(this, args).then(r => {
      got.push([at, from, r.image.codedWidth, r.image.codedHeight]); return r; });
  };
})();"""
MARK = "n => { const m = performance.mark(n); return m.startTime; }"


class NoNumber(Exception):
    """This game cannot be given a number."""


class Net:
    """The page's network, on the trace's clock (µs)."""

    def __init__(self, cdp):
        self.urls, self.files, self.said, self.asked = {}, [], [], []
        cdp.on("Network.requestWillBeSent", self._sent)
        cdp.on("Network.loadingFinished", self._in)
        cdp.on("Network.webSocketFrameReceived", self._word)

    def _sent(self, e):
        self.urls[e["requestId"]] = e["request"]["url"]
        self.asked.append((e["timestamp"] * 1e6, e["request"]["url"]))

    def _in(self, e):
        url = self.urls.get(e["requestId"], "")
        self.files.append((e["timestamp"] * 1e6, url, e["encodedDataLength"]))

    def _word(self, e):
        self.said.append((e["timestamp"] * 1e6, e["response"]["payloadData"][:200]))


class Phones:
    """The friends' phones: each opens its socket as the app does once it has sat
    down, and holds it, so the table shows its friend as here."""

    def __init__(self, bots, api, app):
        self.bots, self.app, self.open = bots, app, []
        self.at = api.removesuffix("/api").replace("http", "ws", 1)

    async def sit(self, table, name):
        await table.join(name)
        await asyncio.sleep(OPENS)
        token = self.bots.players[name][1]["Authorization"].split()[1]
        line = await websockets.connect(
            f"{self.at}/ws/lobby/{table.seen['code']}/?token={token}",
            origin=self.app,
            proxy=None,
        )
        self.open.append((line, asyncio.ensure_future(self._listen(line))))

    async def _listen(self, line):
        async for _ in line:
            pass

    async def close(self):
        for line, listening in self.open:
            listening.cancel()
            await line.close()


async def still(P, first, most=30):
    """Leaves the page alone for `first` s, then looks every 2 s."""
    end = time.monotonic() + most
    await asyncio.sleep(first)
    while time.monotonic() < end:
        if await P.page.evaluate(STILL) > QUIET and not P.inflight and not P.loading:
            return
        await asyncio.sleep(2)
    raise NoNumber(f"the page was not still after {most} s")


async def measured(run, P, table, phones, path, shots):
    """Start a table, then five friends: [(name, its two marks)]."""
    capture = Capture(P.page.context.browser, path, CATEGORIES)
    await capture.start()
    await asyncio.sleep(1)
    marks, clock = [], None

    async def step(name, do, first):
        nonlocal clock
        at = await P.page.evaluate(MARK, f"{name} from")
        clock = clock or (f"{name} from", at)
        await do()
        await still(P, first)
        await P.page.evaluate(MARK, f"{name} to")
        marks.append(name)
        if shots:
            await P.page.screenshot(path=f"{shots}-{len(marks)}.png", scale="css")
            await asyncio.sleep(1)

    box = run.boxes[START]
    await step(
        "table",
        lambda: P.touch(box["x"] + box["w"] / 2, box["y"] + box["h"] / 2),
        8,
    )
    if not table.seen.get("code"):
        raise NoNumber("no table was made")
    for n, name in enumerate(SITTERS, 2):
        await step(f"join {n}", lambda name=name: phones.sit(table, name), 6)
        lobby = await table.bots.call("GET", f"/lobbies/{table.seen['code']}/", name)
        here = len(lobby.json()["players"])
        if here != n:
            raise NoNumber(f"{here} at the table after friend {n - 1} sat down")
        gone = [p for p in lobby.json()["players"] if not p["connected"]]
        if gone:
            raise NoNumber(f"{len(gone)} shown as away after friend {n - 1} sat down")
    decodes = await P.page.evaluate("window.__pfNoDecoder ? null : window.__pfDecodes")
    counted = await P.page.evaluate("window.__pf.frames.map(f => f[0])")
    if await capture.stop():
        raise NoNumber("Chrome cut the trace short")
    return marks, clock, decodes, counted


def tasks_of(ran):
    """The top-level tasks of one thread's slices: [start, end, blocked, names]."""
    tasks, blocked_to = [], 0
    for start, end, name in sorted(ran, key=lambda s: (s[0], -s[1])):
        if not tasks or start >= tasks[-1][1]:
            tasks.append([start, end, 0, []])
        task = tasks[-1]
        task[3].append(name)
        if kind_of(name) == GPU_WAIT and end > blocked_to:
            task[2] += end - max(start, blocked_to)
            blocked_to = end
    return tasks


def follows(names):
    return "TimerFire" not in names and any(
        n in FOLLOWS or kind_of(n) in (PAINT, LAYOUT) for n in names
    )


def read(path, marks, clock, decodes, counted, net):
    with open(path) as f:
        events = json.load(f)["traceEvents"]
    at = {
        e["name"]: e
        for e in events
        if (
            "blink.user_timing" in e.get("cat", "")
            and e.get("name", "")[-5:] == " from"
        )
        or ("blink.user_timing" in e.get("cat", "") and e.get("name", "")[-3:] == " to")
    }
    first = at[clock[0]]
    page = (first["pid"], first["tid"])
    zero = first["ts"] - clock[1] * 1000
    workers = {
        (e["pid"], e["tid"])
        for e in events
        if e.get("name") == "thread_name"
        and e["pid"] == page[0]
        and e["args"]["name"].startswith("DedicatedWorker")
    }
    main, drawing = [], {w: [] for w in workers}
    for e in events:
        if e.get("ph") not in ("X", "I"):
            continue
        thread = (e.get("pid"), e.get("tid"))
        slice_ = (e["ts"], e["ts"] + e.get("dur", 0), e["name"])
        if thread == page:
            main.append(slice_)
        elif thread in drawing:
            drawing[thread].append(slice_)
    main = tasks_of(main)
    drawing = [t for d in drawing.values() for t in tasks_of(d)]
    rows = []
    for name in marks:
        a, b = at[f"{name} from"]["ts"], at[f"{name} to"]["ts"]
        inside = [t for t in main if a < t[0] and t[1] < b]
        begins = a
        if name != "table":
            # The app hears a join as `player_joined`, then reads the table again.
            words = [
                t
                for t, w in net.said
                if a < t < b and ("player_joined" in w or "lobby_update" in w)
            ]
            word = words[0] if words else None
            heard = [t for t in inside if any("WebSocket" in n for n in t[3])]
            if word is None or not heard:
                raise NoNumber(f"{name}: no message about it came by the socket")
            # The network's own clock is a little before the page's task.
            begins = min(heard, key=lambda t: abs(t[0] - word))[0]
            heard_ms = round((words[-1] - word) / 1000)
            if len(words) < 2 or heard_ms > HEARD:
                raise NoNumber(f"{name}: the friend's phone was not heard in time")
        frames, last, later = [], 0, None
        for i, t in enumerate(inside):
            if t[0] < begins:
                continue
            work = (t[1] - t[0] - t[2]) / 1000
            if FRAME in t[3]:
                # Still for 1.5 s after the friend was heard: the join is over.
                if (
                    name != "table"
                    and frames
                    and t[0] - max(inside[last][1], words[-1]) >= QUIET * 1000
                ):
                    later = after_still(inside[i:], begins)
                    break
                frames.append([t[0], work])
                last = i
            elif frames and follows(t[3]):
                frames[-1][1] += work
                last = i
        if not frames:
            raise NoNumber(f"{name}: nothing was drawn")
        ends = inside[last][1]
        whole_ = [t for t in inside if begins <= t[0] and t[1] <= ends]
        after = [t for t in inside if t[0] >= ends]
        seen = sum(a <= zero + c * 1000 < b for c in counted)
        traced = sum(t[3].count(FRAME) for t in inside)
        if seen != traced:
            raise NoNumber(
                f"{name}: the page drew {seen} frames, the trace has {traced}"
            )
        works = [w for _, w in frames]
        pictures = [(u, n) for t, u, n in net.files if a <= t < b and _picture(u)]
        decoded = [
            [round((zero + t * 1000 - begins) / 1000), n, w, h]
            for t, n, w, h in decodes or []
            if a <= zero + t * 1000 < b
        ]
        rows.append(
            {
                "name": name,
                "work_ms": round(sum(t[1] - t[0] - t[2] for t in whole_) / 1000, 1),
                "waited_ms": round(sum(t[2] for t in whole_) / 1000, 1),
                "frames": len(frames),
                "frames_ms": round(sum(works), 1),
                "longest_ms": round(max(works), 1),
                "over_50": sum(w > LONG for w in works),
                "lasted_ms": round((ends - begins) / 1000),
                "heard_ms": heard_ms if name != "table" else None,
                "later": later,
                "after_ms": round(sum(t[1] - t[0] - t[2] for t in after) / 1000, 1),
                "drawing_ms": round(
                    sum(t[1] - t[0] - t[2] for t in drawing if begins <= t[0] < ends)
                    / 1000
                ),
                "fetched": len(pictures),
                "fetched_bytes": sum(n for _, n in pictures),
                "fetched_names": [u.rsplit("/assets/", 1)[-1] for u, _ in pictures],
                "decoded": len(decoded) if decodes is not None else None,
                "decoded_pixels": sum(w * h for _, _, w, h in decoded),
                "decodes": decoded,
                "ahead": ahead(net, a, b, inside, ends, decodes, zero)
                if name == "table"
                else None,
                "each": [[round((s - begins) / 1000), round(w, 1)] for s, w in frames],
            }
        )
    return rows


def after_still(tasks, begins):
    """What is drawn once the page has been still: the street's own five seconds, when
    it stops waiting for a new friend's phone, draws it once more."""
    works = []
    for t in tasks:
        work = (t[1] - t[0] - t[2]) / 1000
        if FRAME in t[3]:
            works.append(work)
        elif works and follows(t[3]):
            works[-1] += work
    return {
        "from_ms": round((tasks[0][0] - begins) / 1000),
        "frames": len(works),
        "work_ms": round(sum(works), 1),
        "longest_ms": round(max(works), 1),
    }


def ahead(net, a, b, inside, ends, decodes, zero):
    """The street's pictures decoded ahead: the ones asked for only once a first one
    had come (what 02 itself shows is asked for together, before any is in; the rest
    one at a time). From the first of them to the last frame."""
    asked = [(t, u) for t, u in net.asked if a <= t < b and VILLAGE in u]
    came = [t for t, u, _ in net.files if a <= t < b and VILLAGE in u]
    later = [(t, u) for t, u in asked if came and t > min(came)]
    if not later:
        return None
    begins = min(t for t, _ in later)
    # The task that asked: the network's own clock is a little behind it.
    tasks = [t for t in inside if t[1] > begins - 1000 and t[1] <= ends]
    works, on = [], False
    for t in tasks:
        work = (t[1] - t[0] - t[2]) / 1000
        if FRAME in t[3]:
            works.append(work)
            on = True
        elif on and follows(t[3]):
            works[-1] += work
    bytes_ = {u: n for _, u, n in net.files}
    return {
        "from_ms": round((begins - a) / 1000),
        "lasted_ms": round((ends - begins) / 1000),
        "work_ms": round(sum(t[1] - t[0] - t[2] for t in tasks) / 1000, 1),
        "frames": len(works),
        "longest_ms": round(max(works, default=0), 1),
        "over_50": sum(w > LONG for w in works),
        "pictures": len(later),
        "bytes": sum(bytes_.get(u, 0) for _, u in later),
        "decoded": sum(begins <= zero + d[0] * 1000 < b for d in decodes or []),
        "held_mb": held(u for _, u in later),
        "street_pictures": len({u for _, u in asked}),
        "street_held_mb": held(u for _, u in asked),
    }


def held(urls):
    """Megabytes of the pictures decoded at their full size, 4 bytes a pixel. On this
    phone none is halved: the narrowest house is shown at over half its pixels
    (`ArtImage.decodeWidth`)."""
    folder = Path(os.environ["PHONE_FRAMES_FRONTEND"]) / "assets"
    sizes = [
        Image.open(folder / u.split("?")[0].rsplit("/assets/", 1)[-1]).size
        for u in set(urls)
    ]
    return round(sum(w * h * 4 for w, h in sizes) / 1e6, 2)


def _picture(url):
    return url.split("?")[0].endswith((".webp", ".png", ".jpg", ".svg"))


async def play(args, measuring, boxes):
    api = args.api.rstrip("/") + "/api"
    args.seeded = Seeded(args.seed, False)
    bots = pf.Bots(api, args.seeded)
    for n in SITTERS:
        await bots.guest(n)
    async with async_playwright() as p:
        browser = await p.chromium.launch(
            executable_path=args.chrome or None,
            args=[
                "--no-sandbox",
                "--enable-unsafe-swiftshader",
                "--ignore-gpu-blocklist",
            ],
        )
        _ctx, P = await pf.phone(browser, args, measuring)
        await P.page.add_init_script(DECODES)
        run = Run(args, P, bots, boxes, measuring)
        seen, me, tokens = {}, {}, {}
        pf.watched(P.page, me, seen, tokens)
        table = pf.Table(bots, api, seen, me, tokens, args.seeded.forced, SITTERS)
        net, phones = Net(P.cdp), Phones(bots, api, args.app)
        try:
            await run.cold(OPEN, "/", [say("JoinCopy.startTable")])
            await run.type_name("Host")
            if not measuring:
                await run.tap(
                    START,
                    whole("JoinCopy.startTable"),
                    [say("TableCopy.needPlayers"), say("TableCopy.scan")],
                    screen=True,
                )
                return None
            await still_caret(P)
            shots = args.out.rsplit(".", 1)[0] if args.out else ""
            with tempfile.TemporaryDirectory() as folder:
                path = str(Path(folder) / "t.json")
                got = await measured(run, P, table, phones, path, shots)
                rows = read(path, *got, net)
            before = [
                (u, n)
                for t, u, n in net.files
                if _picture(u)
                and not any(u.endswith(f) for f in rows[0]["fetched_names"])
            ]
            return {
                "ran": run.ran,
                "rows": rows,
                "fetched_on_01": [len(before), sum(n for _, n in before)],
                "decoder_seen": got[2] is not None,
                "messages": [w for _, w in net.said],
            }
        finally:
            await phones.close()
            await browser.close()


async def still_caret(P):
    """01 with its caret: no request under way for 3 s."""
    calm, end = time.monotonic(), time.monotonic() + 40
    while time.monotonic() < end:
        if P.loading:
            calm = time.monotonic()
        if time.monotonic() - calm > 3:
            return
        await asyncio.sleep(0.5)
    raise NoNumber("01 went on loading for 40 s")


def main():
    args = pf.options().parse_args()
    args.width = args.width or WIDTH
    boxes, got, why = {}, None, None
    try:
        asyncio.run(play(args, False, boxes))
        got = asyncio.run(play(args, True, boxes))
    except (NoNumber, Lost, LookupError, RuntimeError) as e:
        why = f"{type(e).__name__}: {e}"
    if args.out:
        save(args.out, {"cpu": args.cpu, "no_number": why, **(got or {})})
    if got is None:
        print(f"[joins] NO NUMBER: {why}", file=sys.stderr)
        sys.exit(3)
    print(f"[joins] CPU {args.cpu}x; {said(got['ran'])}")
    for r in got["rows"]:
        keep = {
            k: v for k, v in r.items() if k not in ("each", "decodes", "fetched_names")
        }
        print(json.dumps(keep))


if __name__ == "__main__":
    main()
