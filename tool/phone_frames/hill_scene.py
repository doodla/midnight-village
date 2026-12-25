"""A page with its own entry point, without a server, against today's look in the same
build (`just hill --scene <web folder>`): one night, two scenes in turns, the page's own
work the judge.

The page's side of it (`?scene=board|today&players=10&auto=0&finger=1`):
- `window.mvMoment` is 'ready' when its pictures are unpacked and the screen stands still;
- with finger=1 a run plays the light, then waits for the press however late it comes;
- `window.mvPlay()` plays one run and comes back to 'ready';
- marks (performance.mark) in both scenes: PARTS, each `<part>:start` and `<part>:end`;
- where to press: `window.mvCard` ([x, y] in CSS px, read once the light is over),
  or `--press x,y`.

Each run is a fresh phone (411 wide, processor slowed 4x once the page is ready) and the
first play on it, as a player meets it; a second play on the same phone is told beside.
A run's work and longest stretch are hill_score's; draw calls, off-screen surfaces and
bytes sent up are counted in the drawing thread (DRAWN), which the page's own work does
not hold. A page that is not isolated, or draws on the page's own thread, gives no number.
`--js` plays the JavaScript build, as an iPhone runs it: that one draws on the page's own
thread, so its work holds this machine's drawing too: only the counts carry over, and it
is told, never judged.
Exit 0 every run without a press counted, 2 not, 3 the board is worse. A pressed run that
is lost is named under the table and changes no exit.
"""

import argparse
import asyncio
import collections
import functools
import http.server
import json
import sys
import threading
from pathlib import Path

import build_ran
import hill_score as hill
import hill_sides as sides
from hill_page import NOTES

CHROMES = ("/usr/bin/google-chrome", "/usr/bin/chromium", "/usr/bin/chromium-browser")
SCENES = {"A": "today", "B": "board"}
PARTS = ("light", "card-open", "card-close", "run")
JUDGE = {"work_ms": "page's own work a run ms", "longest_ms": "its longest stretch ms"}
COUNTS = {
    "draws": "draw calls a run",
    "surfaces": "off-screen surfaces a run",
    "sent_kb": "sent up a run kB",
    "pictures_kb": "of it pictures kB",
}
TOLD = {
    "work_each_ms": "page's own work a picture ms",
    "all_tasks_ms": "every task of the page's thread ms",
    "repaints": "pictures shown",
    "gap_ms": "longest gap ms",
    "on_time": "on time %",
}
PHONE = {
    "work_ms": sides.SHARE,
    "longest_ms": sides.SHARE,
    "all_tasks_ms": sides.SHARE,
    "work_each_ms": sides.SHARE,
}
HEADERS = {
    "Cross-Origin-Opener-Policy": "same-origin",
    "Cross-Origin-Embedder-Policy": "require-corp",
    "Cross-Origin-Resource-Policy": "same-origin",
    "Cache-Control": "no-store",
}

# Asked of the drawing thread itself: what it asks of the graphics side, when (ms since 1970):
# the page goes back to dusk after a run, which is none of the run's.
DRAWN = r"""
() => {
  if (self.__drawn) return;
  const c = {draws: 0, surfaces: 0, sent: 0, pictures: 0};
  const log = [], each = [];
  self.__drawn = {log, each};
  const now = () => performance.timeOrigin + performance.now();
  const kept = () => { const t = now(), last = log.at(-1);
    if (last && t - last[0] < 1) last.splice(1, 4, c.draws, c.surfaces, c.sent, c.pictures);
    else log.push([t, c.draws, c.surfaces, c.sent, c.pictures]); };
  const P = WebGL2RenderingContext.prototype;
  const wrap = (name, f) => { const real = P[name];
    P[name] = function (...a) { f(a); kept(); return real.apply(this, a); }; };
  for (const n of ['drawElements', 'drawArrays', 'drawElementsInstanced',
                   'drawArraysInstanced', 'drawRangeElements']) wrap(n, () => { c.draws++; });
  wrap('bindFramebuffer', (a) => { if (a[1]) c.surfaces++; });
  const CHANNELS = {0x1903: 1, 0x1906: 1, 0x1909: 1, 0x8227: 2, 0x1907: 3};
  const EACH = {0x1401: 1, 0x1406: 4};
  const texture = (wide) => (a) => {
    const from = a.length < 9 ? a.at(-1) : null;
    let bytes = 0;
    const [w, h] = from ? [from.displayWidth || from.width, from.displayHeight || from.height]
      : [a[wide], a[wide + 1]];
    if (from) bytes = w * h * 4;
    else if (a[8] && typeof a[8] === 'object')
      bytes = w * h * (CHANNELS[a[6]] || 4) * (EACH[a[7]] || 2);
    c.sent += bytes; c.pictures += bytes;
    if (bytes) each.push([now(), w, h, bytes]);
  };
  wrap('texImage2D', texture(3)); wrap('texSubImage2D', texture(4));
  // a picture's smaller copies, made on the graphics side: a row of no size
  wrap('generateMipmap', () => { each.push([now(), 0, 0, 0]); });
  const buffer = (at, from) => (a) => {
    const data = a[at];
    if (data && typeof data === 'object')
      c.sent += a[from + 1] ? a[from + 1] * (data.BYTES_PER_ELEMENT || 1)
        : data.byteLength - (a[from] || 0) * (data.BYTES_PER_ELEMENT || 1);
  };
  wrap('bufferData', buffer(1, 3)); wrap('bufferSubData', buffer(2, 3));
}
"""

MARKS = """() => performance.getEntriesByType('mark')
  .map((m) => [m.name, m.startTime]).filter((m) => /:(start|end)$/.test(m[0]))"""


class NoRun(Exception):
    """This run cannot be given a number."""


def steps(marks, since=0.0):
    """The parts of the run that began at `since`: [{name, t0, t1}], from its marks."""
    out = []
    for part in PARTS:
        times = {
            end: [t for n, t in marks if n == f"{part}:{end}" and t >= since]
            for end in ("start", "end")
        }
        after = [t for t in times["end"] if times["start"] and t > times["start"][0]]
        if after:
            out.append({"name": part, "t0": times["start"][0], "t1": after[0]})
    if not out or out[-1]["name"] != "run":
        raise NoRun(f"no run:start and run:end after the play (marks: {marks})")
    return out


def run_of(page, marks, since):
    """One run's figures, and its parts': {figure: value, "parts": {part: {...}}}.
    `longest_at`: the part its longest stretch begins in ("run": none), and the ms
    after that part's start."""
    found = steps(marks, since)
    parts = {s["name"]: hill.moment_of(page, [s]) for s in found}
    run = found[-1]
    ms, began = hill.longest(page, run["t0"], run["t1"])
    within = next((s for s in found if s["t0"] <= began < s["t1"]), run)
    at = [within["name"], round(began - within["t0"])] if ms else None
    return {**parts.pop("run"), "longest_at": at, "parts": parts}


def judged(runs):
    """{figure: (today's range, the board's, the reading)} of {scene letter: [runs]}."""
    out = {}
    for k in [*JUDGE, *COUNTS, *TOLD]:
        a, b = (hill.spread([r.get(k) for r in runs[n]]) for n in "AB")
        out[k] = (a, b, sides.reading(k, a, b))
    return out


def least(runs):
    return min(len(r) for r in runs.values())


def stops(got, runs, js=False):
    """What says stop: a judge worse beyond the ranges, of enough runs a side. The
    JavaScript build is never judged."""
    if js or least(runs) < sides.LEAST:
        return []
    return [JUDGE[k] for k in JUDGE if got[k][2] == "worse"]


def text(got, runs, js=False):
    names = JUDGE | COUNTS | TOLD
    lines = [
        f"{len(runs['A'])} runs of today, {len(runs['B'])} of the board, in turns; the"
        " median (lowest-highest)",
        "| figure | part | carries to a phone | today | board | the board is |",
        "|---|---|---|---|---|---|",
    ]
    for k, (a, b, says) in got.items():
        part = (
            "decides" if k in JUDGE and not js else "beside" if k in COUNTS else "told"
        )
        carries = "yes" if k in COUNTS else "no" if js else PHONE.get(k, "no")
        lines.append(
            f"| {names[k]} | {part} | {carries} | {sides.cell(a)} | {sides.cell(b)} | {says} |"
        )
    for part in PARTS[:-1]:
        cells = [
            sides.cell(hill.spread([r["parts"].get(part, {}).get("work_ms") for r in runs[n]]))
            for n in "AB"
        ]  # fmt: skip
        lines.append(
            f"| own work in {part} ms | told | {'no' if js else sides.SHARE} | {' | '.join(cells)} | |"
        )
    if got["work_ms"][2] == "better" and got["repaints"][2] == "fewer":
        lines.append(
            "The board showed fewer pictures: its work a run is no win, its work a picture says"
        )
    stop = stops(got, runs)
    if js:
        lines.append(
            "Told, not judged: this build draws on the page's thread, so the lab's drawing is in its work"
        )
    elif least(runs) < sides.LEAST:
        lines.append(
            f"Not judged: {least(runs)} runs a side, the rule asks {sides.LEAST}"
        )
    elif stop:
        lines.append(f"STOP: the board is worse on {' and '.join(stop)}")
    else:
        lines.append("Go on: the board is not worse on either of the two that decide")
    return "\n".join(lines)


def presses(got):
    """A line a scene that was pressed: how many runs count, and the first picture."""
    lines = []
    for n, scene in SCENES.items():
        lost = [why for who, why in got["not_counted"] if who == f"{scene}, touch"]
        runs = got["touch"][n]
        if not runs and not lost:
            continue
        first = hill.spread([r["first_picture_after_touch_ms"] for r in runs])
        lines.append(
            f"{scene}, pressed: {len(runs)} of {len(runs) + len(lost)} runs counted;"
            f" a press to the first picture after it: {sides.cell(first)} ms"
        )
    return lines


def left_out(got):
    """A line for each reason a run was not counted, with how many it took."""
    return [
        f"Not counted, {who}: {why} ({times})"
        for (who, why), times in collections.Counter(
            tuple(one) for one in got["not_counted"]
        ).items()
    ]


PICKS = "var settings = {};"  # frontend/web/flutter_bootstrap.js: which build runs
PICKS_JS = "var settings = { config: MV_JS };"


def page_in_js(folder):
    """The page's first file, made to pick its JavaScript build."""
    page = (Path(folder) / "index.html").read_text()
    if page.count(PICKS) != 1:
        raise SystemExit(f"{folder}/index.html does not pick its build by `{PICKS}`")
    return page.replace(PICKS, PICKS_JS).encode()


def serve(folder, js=False):
    """The built page on a free port, with the two headers of the live host."""
    body = page_in_js(folder) if js else None

    class Handler(http.server.SimpleHTTPRequestHandler):
        extensions_map = {
            **http.server.SimpleHTTPRequestHandler.extensions_map,
            ".mjs": "text/javascript",
            ".wasm": "application/wasm",
        }

        def end_headers(self):
            for name, value in HEADERS.items():
                self.send_header(name, value)
            super().end_headers()

        def do_GET(self):
            if body is None or self.path.split("?")[0] != "/":
                return super().do_GET()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, format, *args):  # noqa: A002 (the library names it)
            pass

    at = functools.partial(Handler, directory=str(folder))
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), at)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


class Phone:
    """A fresh phone with one scene open and ready."""

    def __init__(self, browser, args, at):
        self.browser, self.args, self.at, self.asked = browser, args, at, []

    async def open(self, scene, touch=False):
        import page_probe as probe
        import phone_frames as pf

        self.ctx = await self.browser.new_context(
            viewport={"width": pf.FILM_WIDTH, "height": pf.HEIGHT},
            device_scale_factor=2.625, is_mobile=True, has_touch=True,
            user_agent=pf.UA, service_workers="block",
        )  # fmt: skip
        self.page = page = await self.ctx.new_page()
        for script in (probe.RECORDER, probe.OWING, NOTES):
            await page.add_init_script(script)
        if self.args.js:
            await page.add_init_script(f"({DRAWN})()")
        page.on("worker", lambda w: self.asked.append(asyncio.ensure_future(w.evaluate(DRAWN))))  # fmt: skip
        self.cdp = await self.ctx.new_cdp_session(page)
        await self.cdp.send("Performance.enable")
        auto = "auto=0&finger=1" if touch else "auto=0"
        await page.goto(f"{self.at}/?scene={scene}&players={self.args.players}&{auto}")
        await self.ready()
        await asyncio.gather(*self.asked)
        await self.cdp.send(
            "Emulation.setCPUThrottlingRate", {"rate": float(self.args.cpu)}
        )
        return self

    async def ready(self):
        await self.until("() => window.mvMoment === 'ready'", "it was never 'ready'")

    async def until(self, what, why):
        from playwright.async_api import TimeoutError as TooLong

        try:
            # By the clock: asked on every frame, the question would be work of the page's.
            await self.page.wait_for_function(what, polling=200, timeout=90_000)
        except TooLong as e:
            raise NoRun(why) from e

    async def counts(self, marks, since):
        """What was asked of the graphics side from run:start to run:end, no later."""
        known = [
            t
            for w in (self.page, *self.page.workers)
            if (t := await w.evaluate("() => self.__drawn || null")) and t["log"]
        ]
        zero = await self.page.evaluate("() => performance.timeOrigin")
        parts = [
            (s["name"], zero + s["t0"], zero + s["t1"]) for s in steps(marks, since)
        ]
        _, t0, t1 = parts[-1]
        out = (
            dict.fromkeys(("draws", "surfaces", "sent", "pictures"), 0) if known else {}
        )
        for t in known:
            at = [
                next((r for r in reversed(t["log"]) if r[0] < end), [0] * 5)
                for end in (t0, t1)
            ]
            for i, k in enumerate(out):
                out[k] += at[1][i + 1] - at[0][i + 1]
        each = [
            [next((n for n, a, b in parts[:-1] if a <= p[0] < b), "between"),
             round(p[0] - t0), *p[1:]]
            for t in known for p in t["each"] if t0 <= p[0] < t1
        ]  # fmt: skip
        return {**out, "each": each}

    async def tasks_ms(self):
        got = (await self.cdp.send("Performance.getMetrics"))["metrics"]
        return next(m["value"] for m in got if m["name"] == "TaskDuration") * 1000

    async def play(self, press=None):
        """One run: its figures. `press`: what to do once the light has gone down."""
        tasks = await self.tasks_ms()
        since = await self.page.evaluate(
            "() => { const t = performance.now(); window.mvPlay(); return t; }"
        )
        if press:
            await self.over("light", since)
            await press()
        await self.over("run", since)
        await self.ready()
        tasks = await self.tasks_ms() - tasks
        rec = await self.page.evaluate("() => ({...window.__pf, hill: window.__hill})")
        ran = await self.page.evaluate(build_ran.RAN)
        wrong = (
            ran["build"] != "js"
            if self.args.js
            else ran["build"] != "wasm" or not (ran["isolated"] and ran["own_thread"])
        )
        if wrong:
            raise NoRun(f"not as players get it: {ran}")
        marks = await self.page.evaluate(MARKS)
        got = run_of(rec, marks, since)
        sent = await self.counts(marks, since)
        got["all_tasks_ms"] = round(tasks)
        shown = got["repaints"]
        got["work_each_ms"] = round(got["work_ms"] / shown, 1) if shown else None
        got["pictures_sent"] = sent.pop("each")
        if sent:
            got |= {k: sent[k] for k in ("draws", "surfaces")}
            got["sent_kb"] = round(sent["sent"] / 1000)
            got["pictures_kb"] = round(sent["pictures"] / 1000)
        got["touches"] = [t for t in rec["touches"] if t[1] >= since]
        got["first_picture_after_touch_ms"] = next(
            (round(d - got["touches"][0][1]) for d in sorted(rec["hill"]["drawn"])
             if got["touches"] and d > got["touches"][0][1]), None,
        )  # fmt: skip
        return got

    async def over(self, part, since):
        await self.until(
            f"() => performance.getEntriesByName('{part}:end')"
            f".some((m) => m.startTime >= {since})",
            f"no mark {part}:end within 90 s",
        )

    async def press(self):
        """A press held on the own card, then let go."""
        at = self.args.press or await self.page.evaluate("() => window.mvCard || null")
        if not at:
            raise NoRun("the page does not say where the own card is (window.mvCard)")
        x, y = at
        touch = "Input.dispatchTouchEvent"
        await self.cdp.send(touch, {"type": "touchStart", "touchPoints": [{"x": x, "y": y}]})  # fmt: skip
        await asyncio.sleep(1.5)
        await self.cdp.send(touch, {"type": "touchEnd", "touchPoints": []})


async def play(args, folder):
    from playwright.async_api import async_playwright

    server = serve(folder, args.js)
    at = f"http://127.0.0.1:{server.server_address[1]}"
    got = {"first": {"A": [], "B": []}, "again": {"A": [], "B": []},
           "touch": {"A": [], "B": []}, "not_counted": []}  # fmt: skip
    async with async_playwright() as p:
        browser = await p.chromium.launch(
            executable_path=args.chrome or None,
            args=["--no-sandbox", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"],
        )  # fmt: skip
        turns = [(n, False) for n in sides.order(args.runs)]
        turns += [(n, True) for n in sides.order(args.touches)]
        for n, touch in turns:
            phone = Phone(browser, args, at)
            try:
                await phone.open(SCENES[n], touch)
                if touch:
                    got["touch"][n].append(await phone.play(phone.press))
                else:
                    got["first"][n].append(await phone.play())
                    got["again"][n].append(await phone.play())
            except NoRun as e:
                got["not_counted"].append([f"{SCENES[n]}{', touch' * touch}", str(e)])
                print(f"[scene] {': '.join(got['not_counted'][-1])}", flush=True)
            else:
                print(f"[scene] {SCENES[n]}{', touch' * touch}: played", flush=True)
            await phone.ctx.close()
            if args.out:
                Path(args.out).write_text(json.dumps(got, indent=1))
        await browser.close()
    server.shutdown()
    return got


def options(argv):
    a = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    a.add_argument("--scene", required=True, help="the built page's folder")
    a.add_argument("--runs", type=int, default=10, help="runs a side (10)")
    a.add_argument("--touches", type=int, default=0, help="runs a side with a press")
    a.add_argument("--press", default="", help="where the own card is: x,y in CSS px")
    a.add_argument("--players", type=int, default=10)
    a.add_argument("--js", action="store_true", help="the JavaScript build (iPhones)")
    a.add_argument("--cpu", default="4", help="processor slowdown (4)")
    a.add_argument(
        "--chrome", default=next((c for c in CHROMES if Path(c).exists()), "")
    )
    a.add_argument("--out", default="", help="keep every run here (JSON)")
    args = a.parse_args(argv)
    args.press = [float(v) for v in args.press.split(",")] if args.press else None
    folder = Path(args.scene)
    if not (folder / "index.html").exists():
        a.error(f"{folder} has no index.html: give the built page's folder")
    return args


def main(argv):
    args = options(argv)
    got = asyncio.run(play(args, args.scene))
    if not all(got["first"].values()):
        print("\n".join(left_out(got)))
        print("[scene] a side has no run: no table")
        return 2
    table = judged(got["first"])
    print("The first play on a fresh phone\n" + text(table, got["first"], args.js))
    print(
        "\nA second play on it, told\n"
        + text(judged(got["again"]), got["again"], args.js)
    )
    print("\n" + "\n".join(presses(got) + left_out(got)))
    if any(len(runs) < args.runs for runs in got["first"].values()):
        return 2
    return 3 if stops(table, got["first"], args.js) else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
