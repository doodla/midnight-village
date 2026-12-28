"""A whole game on a phone profile: every screen, transition and tap, measured.

One phone (headless Chrome: Android's user agent, touch, `--width` x 915 CSS px at
2.625 device pixels, the release web build players get: build_kind.sh) plays the game in
`script.py` at one of its tables (`--table`: a guest opening a link; a host setting up,
then its games; with a film or `--guest`, a guest's whole game with a bot hosting) while bots, as
many as the table has seats, fill it over the API.

The profile: CPU slowed `--cpu` times (4 by default: Chrome's "mid-tier mobile",
the factor Lighthouse uses to make a desktop core stand for a mid-range Android;
1 and 2 for a fast phone), 150 ms added latency, 9 Mbit/s down, 3 up (as
`just phone-timing`). The GPU is not slowed (headless Chrome draws WebGL in
software, SwiftShader, on another process).

Every number comes from the page (`page_probe.RECORDER`) and the compositor's
screencast; `report.py` turns them into rows and budgets (reported, never failing:
every tap is over the 100 ms one today). Each measured step is checked against the map
pass (checks.py); the first that did not do the same stops the run, loudly.
Exits 0 when everything asked for was measured, 3 when a step was lost (what was
measured before it is kept), 2 when the game could not be played or the phone ran
another build than the one asked for (build_ran.py).
`--list` prints the moments; `--moments a,b` measures only those (parts of their names)
and stops after the last. Run through `just phone-frames`, or two refs side by side
through `just speed-verdict`.

`--film <folder>` keeps the measured pass as a film (film.py) and draws its strips
(strip.py), at the owner's width unless `--width` says otherwise (`just play-through`).
"""

import argparse
import asyncio
import base64
import json
import os
import sys

import httpx
from playwright.async_api import async_playwright

import build_ran
import script
import stillness
import strip
from app_server import PHONE as NET
from capture import Capture
from film import Film
from moments import Enough, Lost, Plan, Run
from page_probe import (
    FILM_WIDTH,
    HEIGHT,
    OWING,
    RECORDER,
    SLOW,
    WIDTH,
    Page,
    phone_width,
)
from report import BUDGETS, markdown, measure, over_budget, save, table
from seeded import SEED, Seeded, seeds
from tables import bots_open

UA = (
    "Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) "
    "Chrome/131.0.0.0 Mobile Safari/537.36"
)


class Bots:
    def __init__(self, api, seeded):
        self.api, self.seeded = api, seeded
        self.c = httpx.AsyncClient(timeout=15)
        self.players = {}  # name -> (user id, headers)

    async def guest(self, name):
        r = await self.c.post(self.api + "/auth/guest/", json={"display_name": name})
        body = r.json()
        self.players[name] = (
            body["user"]["id"],
            {"Authorization": "Bearer " + body["access"]},
        )

    async def call(self, method, path, name, **kw):
        url = self.api + path
        if method == "POST" and seeds(url):
            kw["json"] = self.seeded.body(url, kw.get("json") or {})
        r = await self.c.request(method, url, headers=self.players[name][1], **kw)
        return r

    async def me(self, game, name):
        return (await self.call("GET", f"/onuw/games/{game}/me/", name)).json()

    async def staged(self, game, name, tail, body, phase=None, look=False):
        """POST at the stage the bot's /me/ shows, once it shows `phase` (and,
        with `look`, the look stage): the phone may be ahead of the server."""
        for _ in range(100):
            me = await self.me(game, name)
            stage = me.get("stage") or ""
            if stage and (phase is None or me.get("phase") == phase):
                if not look or stage.startswith("look"):
                    break
            await asyncio.sleep(0.3)
        r = await self.call(
            "POST",
            f"/onuw/games/{game}/{tail}/",
            name,
            json={**body, "stage": me.get("stage")},
        )
        if r.status_code >= 400:
            raise RuntimeError(f"{name} {tail} refused: {r.status_code} {r.text[:200]}")
        return r

    async def night(self, game, names):
        """Each bot with something to choose chooses, once its window is open."""
        left = set(names)
        for _ in range(60):
            for n in sorted(left):
                me = await self.me(game, n)
                if me.get("phase") != "night":
                    return
                prompt = me.get("action_prompt") or {}
                if prompt.get("chooses_left", 0) <= 0:
                    if me.get("current_wave") == 2:
                        left.discard(n)
                    continue
                others = [
                    p["player_id"]
                    for p in me["players"]
                    if p["player_id"] != me["player_id"]
                ]
                picks = {
                    "seer": [{"center_index": 0}, {"center_index": 1}],
                    "robber": [{"player_id": others[0]}],
                    "troublemaker": [
                        {"player_id": others[0]},
                        {"player_id": others[1]},
                    ],
                    "drunk": [{"center_index": 0}],
                    "lone_werewolf": [{"center_index": 2}],
                }.get(prompt.get("kind"), [])
                await self.call(
                    "POST",
                    f"/onuw/games/{game}/action/",
                    n,
                    json={
                        "action_type": "choose",
                        "picks": picks,
                        "chosen": prompt.get("chosen", 0),
                        "stage": me.get("stage"),
                    },
                )
            if not left:
                return
            await asyncio.sleep(0.5)


async def phone(browser, args, measuring, film=None):
    ctx = await browser.new_context(
        viewport={"width": args.width, "height": HEIGHT},
        device_scale_factor=args.dpr,
        is_mobile=True,
        has_touch=True,
        user_agent=UA,
        # A game starts clean: the app's worker, installed on 01, would work beside the
        # first moments. Openings are measured with it (tool/chrome_bench/openings.py).
        service_workers="block",
    )
    page = await ctx.new_page()
    await args.seeded.watch(page)
    if measuring and (args.trace or getattr(args, "memory", False)):
        await page.add_init_script("window.__pfMem = true;")
    await page.add_init_script(RECORDER)
    await page.add_init_script(OWING)
    if measuring and args.slow_at:
        await page.add_init_script(SLOW)
    cdp = await ctx.new_cdp_session(page)
    await cdp.send("Network.enable")
    if not measuring:
        return ctx, Page(page, cdp, args.width)
    await cdp.send(
        "Network.emulateNetworkConditions",
        {
            "offline": False,
            "latency": NET["latency"],
            "downloadThroughput": NET["down"],
            "uploadThroughput": NET["up"],
        },
    )
    await cdp.send("Emulation.setCPUThrottlingRate", {"rate": args.cpu})
    return ctx, Page(page, cdp, args.width, film)


class Table:
    """What the bots and the server do for the script (script.py's `t`). `names`: the
    bots at the table, the host bot first when it hosts."""

    def __init__(self, bots, api, seen, me, tokens, forced, names=()):
        self.bots, self.api, self.names = bots, api, list(names)
        self.seen, self.me, self.tokens, self.forced = seen, me, tokens, forced

    async def new_table(self):
        r = await self.bots.call(
            "POST",
            "/lobbies/",
            script.HOST_BOT,
            json={"game_type": "onuw", "defaults": "v2"},
        )
        self.seen["code"] = r.json()["code"]
        return self.seen["code"]

    async def _host(self, method, path, body):
        r = await self.bots.call(method, path, script.HOST_BOT, json=body)
        if r.status_code >= 400:
            raise RuntimeError(
                f"the host bot's {method} {path} was refused: {r.status_code}"
                f" {r.text[:300]}"
            )
        return r.json()

    async def host_settings(self, settings):
        """The host bot's set-up (its Done on 03, as the server sees it)."""
        await self._host(
            "PATCH", f"/lobbies/{self.seen['code']}/", {"settings": settings}
        )

    async def host_start(self):
        """The host bot deals; `Bots.call` adds the seed and the forced roles."""
        got = await self._host("POST", f"/onuw/lobbies/{self.seen['code']}/start/", {})
        self.seen["game"] = got["game_id"]

    async def host_play_again(self):
        await self._host("POST", f"/onuw/lobbies/{self.seen['code']}/play-again/", {})

    async def join(self, name):
        r = await self.bots.call("POST", f"/lobbies/{self.seen['code']}/join/", name)
        if r.status_code >= 400:
            raise RuntimeError(
                f"{name} could not sit down: {r.status_code} {r.text[:200]}"
            )
        return r

    async def settings(self, settings):
        r = await self.bots.c.patch(
            self.api + f"/lobbies/{self.seen['code']}/",
            headers={"Authorization": self.tokens["h"]},
            json={"settings": settings},
        )
        if r.status_code != 200:
            raise RuntimeError(
                f"the table's settings were refused: {r.status_code} {r.text[:300]}"
            )

    def force(self, mine, theirs, centre):
        self.seen.pop("game", None)
        self.forced.clear()
        self.forced["player_roles"] = {
            str(self.me["id"]): mine,
            **{str(self.bots.players[n][0]): r for n, r in theirs.items()},
        }
        self.forced["center"] = centre

    async def all_open(self):
        await bots_open(self.bots, self.seen["game"], self.names)

    async def all_ready(self, phase=None, look=False):
        for n in self.names:
            await self.bots.staged(
                self.seen["game"], n, "ready", {"ready": True}, phase, look
            )

    def night(self):
        return asyncio.ensure_future(self.bots.night(self.seen["game"], self.names))

    async def all_lock(self):
        ids = {n: self.bots.players[n][0] for n in self.names}
        for n in self.names:
            target = ids["Cal"] if n == "Bea" else ids["Bea"]
            await self.bots.staged(
                self.seen["game"],
                n,
                "vote",
                {"target_player_id": target, "lock": True},
                "voting",
            )


async def leg(run, ctx, play_it):
    """One leg of the script: (the run went on, why it was lost or None)."""
    lost, more = None, True
    try:
        await play_it
    except Enough:
        more = False
    except Lost as e:
        lost, more = {"at": e.name, "why": e.why}, False
        if run.args.out:
            # What the screen showed instead: its last frame, and the step's answer.
            stem = run.args.out.rsplit(".", 1)[0]
            shot = run.P.shots[-1][1] if run.P.shots else await run.P.page.screenshot()
            with open(stem + ".lost.jpg", "wb") as f:
                f.write(shot)
            lost["picture"] = stem + ".lost.jpg"
            answer = (run.expect.get(e.name) or {}).get("answer")
            if answer:
                with open(stem + ".lost.answer.png", "wb") as f:
                    f.write(base64.b64decode(answer["png"]))
                lost["answer"] = {"word": answer["word"], "box": answer["box"]}
    await run.collect()
    await ctx.close()
    return more, lost


def watched(page, me, seen, tokens):
    """The phone's own account, table and game, and its token, as its requests go."""

    async def seen_response(resp):
        if resp.request.method != "POST" or resp.status != 201:
            return
        if resp.url.endswith("/auth/guest/"):
            me.update((await resp.json())["user"])
        elif resp.url.endswith("/api/lobbies/"):
            seen["code"] = (await resp.json())["code"]
        elif resp.url.endswith("/start/"):
            seen["game"] = (await resp.json())["game_id"]

    page.on("response", seen_response)
    page.on(
        "request",
        lambda req: (
            tokens.__setitem__("h", req.headers["authorization"])
            if "authorization" in req.headers
            else None
        ),
    )


async def play(args, measuring, boxes, plan, legs, games, film=None):
    api = args.api.rstrip("/") + "/api"
    # One per pass: every phone (`phone`) and the bots seed the tables they make.
    args.seeded = Seeded(args.seed, args.dump)
    bots = Bots(api, args.seeded)
    seats = script.TABLES[args.table]
    for n in dict.fromkeys([script.HOST_BOT, *seats.bots(), *seats.bots(True)]):
        await bots.guest(n)
    runs, lost, more = [], None, True
    async with async_playwright() as p:
        browser = await p.chromium.launch(
            executable_path=args.chrome or None,
            args=[
                "--no-sandbox",
                "--enable-unsafe-swiftshader",
                "--ignore-gpu-blocklist",
                *(
                    ["--enable-precise-memory-info"]
                    if getattr(args, "memory", False)
                    else []
                ),
            ],
        )
        # Chrome's own trace of the measured pass (`--trace`): what each frame was
        # spent on (tool/chrome_bench/causes.py reads it beside the .raw.json).
        capture = Capture(browser, args.trace) if measuring and args.trace else None
        if capture:
            await capture.start()
        ctx, P = await phone(browser, args, measuring, film)
        gpu = await P.page.evaluate(
            """() => { const g = document.createElement('canvas').getContext('webgl2');
               if (!g) return 'no WebGL2'; const d = g.getExtension('WEBGL_debug_renderer_info');
               return d ? g.getParameter(d.UNMASKED_RENDERER_WEBGL) : 'WebGL2'; }"""
        )
        none = Table(bots, api, {}, {}, {}, args.seeded.forced)
        if "join" in legs:
            # Leg 1: a guest by the table's link.
            run = Run(args, P, bots, boxes, measuring, plan)
            runs.append(run)
            more, lost = await leg(run, ctx, script.join_leg(run, none))
        else:
            await ctx.close()
        if "host" in legs and more:
            # Leg 2: the host.
            ctx, P = await phone(browser, args, measuring, film)
            run = Run(args, P, bots, boxes, measuring, plan)
            runs.append(run)
            seen, me, tokens = {}, {}, {}
            watched(P.page, me, seen, tokens)
            table = Table(bots, api, seen, me, tokens, args.seeded.forced, seats.bots())
            play_it = script.host_leg(run, table, seats, games)
            more, lost = await leg(run, ctx, play_it)
        if "guest" in legs and more and seats.guest:
            # Leg 3: a guest's whole game, a bot hosting. The bots of the host leg still
            # sit at its table (nobody sits at two): new ones, of the same names.
            for n in seats.bots(True):
                await bots.guest(n)
            ctx, P = await phone(browser, args, measuring, film)
            run = Run(args, P, bots, boxes, measuring, plan)
            runs.append(run)
            seen, me, tokens = {}, {}, {}
            watched(P.page, me, seen, tokens)
            table = Table(
                bots, api, seen, me, tokens, args.seeded.forced, seats.bots(True)
            )
            more, lost = await leg(run, ctx, script.guest_leg(run, table, seats))
        if capture:
            await capture.stop()
        await browser.close()
    return runs, gpu, lost


def options():
    a = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    a.add_argument("--api", default="")
    a.add_argument("--app", default="")
    a.add_argument("--chrome", default="")
    a.add_argument(
        "--build",
        default="",
        choices=["", *build_ran.NAMES],
        help="the build the phone must run (run.sh gives it): another ends the run",
    )
    a.add_argument(
        "--thread",
        default="any",
        choices=["own", "any"],
        help="where the WebAssembly build must draw (run.sh gives it, as --build)",
    )
    a.add_argument(
        "--cpu", type=float, default=4, help="CPU slowdown (4: a mid-range Android)"
    )
    a.add_argument("--out", default="", help="write every number here (JSON)")
    a.add_argument(
        "--memory",
        action="store_true",
        help="sample JS and renderer heaps once a second in the raw report",
    )
    a.add_argument("--dump", action="store_true", help="print each screen's words")
    a.add_argument("--map-only", action="store_true", help="only the map pass")
    a.add_argument("--boxes", default="", help="keep the map pass here, reuse it")
    a.add_argument(
        "--games", type=int, default=3, help="the table's games to play (from 1)"
    )
    a.add_argument(
        "--table",
        default="four",
        choices=list(script.TABLES),
        help="where the phone sits (script.TABLES)",
    )
    a.add_argument(
        "--seed",
        type=int,
        default=SEED,
        help=f"every table's code and deal, on run.sh's fresh database ({SEED})",
    )
    a.add_argument(
        "--moments",
        default="",
        help="measure only these (comma-separated parts of their names; `--list`)",
    )
    a.add_argument(
        "--guest",
        action="store_true",
        help=f"play only the guest's single game with a bot hosting ({script.GUEST_TABLES})",
    )
    a.add_argument("--list", action="store_true", help="print the moments and stop")
    a.add_argument(
        "--dpr", type=float, default=2.625, help="device pixels per point (2.625)"
    )
    a.add_argument("--analyse", default="", help="report a saved .raw.json again")
    a.add_argument("--film", default="", help="keep every frame here, and its strips")
    a.add_argument(
        "--trace",
        default="",
        help="keep Chrome's trace of the measured pass here (large: use --moments;"
        " the trace slows the phone, so its run's times are not numbers)",
    )
    a.add_argument(
        "--width",
        type=int,
        default=None,
        help=f"the phone's width in CSS px ({WIDTH}; a film {FILM_WIDTH})",
    )
    a.add_argument(
        "--slow-at",
        default="",
        help="film these moments' motion on the slowed clock (parts of names;"
        " not a cold load)",
    )
    return a


def film_it(film, lost):
    """The film's last line, its strips and its index (moments.json)."""
    film.close()
    pages = strip.draw(film.folder)
    index = film.index(lost, pages)
    print(
        f"[phone-frames] film: {index['frames']} frames, {len(index['moments'])}"
        f" moments, {sum(len(v) for v in pages.values())} strip pages in {film.folder}"
    )


def planned(args):
    """(the plan, the legs to play, the games to play) for `--moments` and `--games`."""
    film = bool(args.film)
    if not args.moments:
        return (
            Plan(),
            script.legs(args.table, film, args.guest),
            1 if args.guest else args.games,
        )
    chosen, games = script.pick(args.moments, args.games, args.table, film, args.guest)
    names = [m["name"] for m in chosen]
    return Plan(names, names[-1]), {m["leg"] for m in chosen}, games


def main():
    args = options().parse_args()
    args.width = phone_width(args.width, args.film)
    try:
        if args.list:
            print(script.describe(args.table, args.guest, bool(args.film)))
            sys.exit(0)
        plan, legs, games = planned(args)
    except LookupError as e:
        print(f"[phone-frames] {e}", file=sys.stderr)
        sys.exit(2)
    boxes, lost, checked, ran, gave_up = {}, None, {}, None, []
    if not args.analyse:
        if not (args.api and args.app):
            print("[phone-frames] --api and --app are needed (run.sh gives them)")
            sys.exit(2)
        print(f"[phone-frames] seed {args.seed}: every table's code and deal")
        try:
            if args.boxes and os.path.exists(args.boxes):
                with open(args.boxes) as f:
                    boxes.update(json.load(f))
            else:
                print("[phone-frames] map pass (semantics on, unslowed): each control")
                asyncio.run(play(args, False, boxes, plan, legs, games))
                if args.boxes:
                    save(args.boxes, boxes)
            if args.map_only:
                sys.exit(0)
            print(
                f"[phone-frames] measured pass: CPU {args.cpu}x slower, semantics off"
            )
            film = Film(args.film) if args.film else None
            runs, gpu, lost = asyncio.run(
                play(args, True, boxes, plan, legs, games, film)
            )
            if film:
                film_it(film, lost)
        except (LookupError, RuntimeError) as e:
            print(f"[phone-frames] the game could not be played: {e}", file=sys.stderr)
            sys.exit(2)
        raw = [{"rec": r.rec, "moments": r.moments} for r in runs]
        for r in runs:
            checked.update(r.checked)
            gave_up += r.gave_up
            ran = ran or r.ran
        if args.out:
            save(
                args.out.rsplit(".", 1)[0] + ".raw.json",
                {
                    "gpu": gpu,
                    "ran": ran,
                    "gave_up": gave_up,
                    "runs": raw,
                    "lost": lost,
                },
            )
    else:
        with open(args.analyse) as f:
            got = json.load(f)
        gpu, raw, lost = got["gpu"], got["runs"], got.get("lost")
        ran, gave_up = got.get("ran"), got.get("gave_up", [])
    rows = [row for run in raw for row in measure(run["rec"], run["moments"])]
    over = over_budget(rows)
    print(table(rows))
    print(f"\nCPU {args.cpu}x slower, {args.dpr} px/pt, network {NET}, WebGL: {gpu}")
    print(f"{build_ran.said(ran)}")
    if args.out:
        save(
            args.out,
            {
                "cpu": args.cpu,
                "net": NET,
                "gpu": gpu,
                "ran": ran,
                "gave_up": gave_up,
                "budgets": BUDGETS,
                "asked": sorted(plan.names) if plan.names else None,
                "games": games,
                "seed": args.seed,
                "rows": rows,
                "over": over,
                "lost": lost,
                "checked": checked,
            },
        )
        with open(args.out.rsplit(".", 1)[0] + ".md", "w") as f:
            f.write(markdown(rows) + "\n")
    print(
        f"\n{len(over)} budget(s) over (reported; a budget never fails the run)"
        + "".join(f"\n  {o}" for o in over)
    )
    for g in gave_up:
        print(f"[phone-frames] {g['name']}: {stillness.said(g)}")
    if lost:
        print(
            f"\n[phone-frames] NOT MEASURED from {lost['at']!r} on: {lost['why']}."
            "\nNothing after it is a number; what is above it was checked and kept.",
            file=sys.stderr,
        )
        sys.exit(3)
    sys.exit(0)


if __name__ == "__main__":
    main()
