"""One whole game for `just hill` (hill.py): the host's phone at a table of TABLES, its
friends' phones connected, hill_page's notes taken. run.sh calls it in place of
phone_frames.py (PHONE_FRAMES_DRIVER) and it takes the same arguments, but `--moments` is
the score's (hill_score.MOMENTS: the game ends after the last of them), and `--count`: a
counting game, whose times are not numbers; `--twice`: the game, then Play again and the
same game on the same page; `--compiling`: `--trace` keeps only what Chrome compiled.

Its file (`--out`) holds the page's notes and the moments as they came; hill_score.py
reads them. Exit 0 played, 2 not played, 3 a step lost.
"""

import asyncio
import json
import os
import sys

import websockets  # ty: ignore[import-not-found]
from playwright.async_api import async_playwright

import hill_score as hill
import phone_frames as pf
import script
from build_ran import said
from capture import CATEGORIES, COMPILING, Capture
from hill_page import COUNTS, NOTES, UPLOADS
from moments import Plan, Run
from report import save
from seeded import Seeded

OPENS = 0.3  # s from a friend's join to their socket, on the bench's 150 ms line


class Friends(pf.Table):
    """The table, each friend's phone holding its socket open as the app does once it
    has sat down: with none, every friend is drawn as away."""

    def __init__(self, app, *table):
        super().__init__(*table)
        self.app, self.lines = app, []

    async def join(self, name):
        got = await super().join(name)
        await asyncio.sleep(OPENS)
        token = self.bots.players[name][1]["Authorization"].split()[1]
        at = self.api.removesuffix("/api").replace("http", "ws", 1)
        line = await websockets.connect(
            f"{at}/ws/lobby/{self.seen['code']}/?token={token}",
            origin=self.app,
            proxy=None,
        )
        self.lines.append((line, asyncio.ensure_future(self._listen(line))))
        return got

    async def _listen(self, line):
        async for _ in line:
            pass

    async def close(self):
        for line, listening in self.lines:
            listening.cancel()
            await line.close()


async def play(args, measuring, boxes, last):
    api = args.api.rstrip("/") + "/api"
    args.seeded = Seeded(args.seed, args.dump)
    bots, at = pf.Bots(api, args.seeded), script.TABLES[args.table]
    at = at.twice() if args.twice else at
    for name in at.bots():
        await bots.guest(name)
    async with async_playwright() as p:
        browser = await p.chromium.launch(
            executable_path=args.chrome or None,
            args=[
                "--no-sandbox",
                "--enable-unsafe-swiftshader",
                "--ignore-gpu-blocklist",
            ],
        )
        kept = COMPILING if args.compiling else CATEGORIES
        tracing = measuring and args.trace
        capture = Capture(browser, args.trace, kept) if tracing else None
        if capture:
            await capture.start()
        ctx, P = await pf.phone(browser, args, measuring)
        patched = []  # the drawing threads being given UPLOADS
        if measuring:
            await P.page.add_init_script(NOTES)
            if args.count:
                await P.page.add_init_script(COUNTS)
                P.page.on("worker", lambda w: patched.append(count_uploads(w)))
        run = Run(args, P, bots, boxes, measuring, Plan(last=last))
        seen, me, tokens = {}, {}, {}
        pf.watched(P.page, me, seen, tokens)
        table = Friends(
            args.app, bots, api, seen, me, tokens, args.seeded.forced, at.bots()
        )
        notes = {}

        async def noted():
            try:
                await script.host_leg(run, table, at, len(at.games))
            finally:
                if measuring:
                    notes.update(await P.page.evaluate(READ))
                    notes["uploads"] = await uploads(P.page) if patched else None

        try:
            _, lost = await pf.leg(run, ctx, noted())
        finally:
            await table.close()
            if capture:
                await capture.stop()
            await browser.close()
    return {
        "ran": run.ran,
        "lost": lost,
        "gave_up": run.gave_up,
        # As phone_frames.py's raw file, so tool/chrome_bench/causes.py reads it too.
        "runs": [
            {
                "rec": {**(run.rec or {}), "hill": notes.get("hill")},
                "moments": run.moments,
            }
        ],
        "drawn": notes.get("drawn"),
        "uploads": notes.get("uploads"),
        "cpu": args.cpu,
        "width": args.width,
        "table": args.table,
        "moments": args.moments,
        "twice": args.twice,
    }


def last_step(args):
    """The step a game ends after: the last of the moments asked for (None: played out)."""
    asked = hill.wanted(args.moments, args.table)
    if asked[-1] == hill.MOMENTS[-1][0]:
        return None
    steps = script.names(1, args.table, played={"host"})
    last = [
        s["name"] for s in steps
        if s["kind"] in script.TIMED and hill.place(s["name"]) in asked
    ][-1]  # fmt: skip
    return last.replace("g1 ", "g2 ", 1) if args.twice else last


def count_uploads(worker):
    return asyncio.ensure_future(worker.evaluate(UPLOADS))


async def uploads(page):
    """Each upload on the page's clock: [(ms, bytes)]; None when no thread said."""
    origin = await page.evaluate("performance.timeOrigin")
    told = [await w.evaluate("() => self.__hillUploads || null") for w in page.workers]
    known = [t for t in told if t is not None]
    return [[at - origin, n] for t in known for at, n in t] if known else None


READ = "() => ({hill: window.__hill, drawn: window.__hillDrawn || null})"


def main():
    a = pf.options()
    a.add_argument("--count", action="store_true", help="count what each frame draws")
    a.add_argument("--twice", action="store_true", help="the same game again after it")
    a.add_argument(
        "--compiling", action="store_true", help="trace only what is compiled"
    )
    args = a.parse_args()
    args.width = args.width or pf.FILM_WIDTH
    boxes, last = {}, last_step(args)
    try:
        if os.path.exists(args.boxes):
            with open(args.boxes) as f:
                boxes = json.load(f)
        else:
            print("[hill] map pass: where each control is")
            asyncio.run(play(args, False, boxes, last))
            save(args.boxes, boxes)
        if args.map_only:
            return 0
        got = asyncio.run(play(args, True, boxes, last))
    except (LookupError, RuntimeError) as e:
        print(f"[hill] the game could not be played: {e}", file=sys.stderr)
        return 2
    save(args.out, got)
    print(f"[hill] CPU {args.cpu}x, {args.width} wide; {said(got['ran'])}")
    if got["lost"]:
        print(f"[hill] LOST at {got['lost']['at']}: {got['lost']['why']}")
        return 3
    return 0


if __name__ == "__main__":
    sys.exit(main())
