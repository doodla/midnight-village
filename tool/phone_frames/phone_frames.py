"""A whole game on a phone profile: every screen, transition and tap, measured.

Headless Chrome plays the release build on a touch phone. Bots fill the remaining
seats of `--table`. By default the CPU runs 4x slower. Chrome's network profile
sets 150 ms at 9 Mbit/s down and 3 up. Add `--api-link` to delay socket traffic.

Checks the measured page and screencast against the map pass (checks.py).
Exits 0 on completion even over budget, 3 on a lost step (keeps earlier
measurements) or 2 for setup, build or runtime errors. See report.py for scoring.
`--list` prints moments. `--moments a,b` stops after the last partial match.
`--film <folder>` draws strips at the owner's width unless `--width` is set.
"""

import argparse
import asyncio
import base64
import json
import os
import sys

import httpx
from playwright.async_api import async_playwright

import api_link
import build_ran
import deck_scroll
import field_samples
import lab_vitals
import runtime_events
import script
import stillness
import strip
from app_server import PHONE as NET
from capture import Capture
from checks import HOLD_CHECKED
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
    watched,
)
from report import DEFAULT_TAP_MS, markdown, overview, results, run_profile, save, table
from seeded import SEED, Seeded, seeds
from tables import bots_open

UA = (
    "Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) "
    "Chrome/131.0.0.0 Mobile Safari/537.36"
)


class Bots:
    def __init__(self, api, seeded):
        self.api, self.seeded = api, seeded
        self.c = httpx.AsyncClient(timeout=15, trust_env=False)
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
        return await self.c.request(method, url, headers=self.players[name][1], **kw)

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
    await field_samples.install(page, args, measuring)
    await lab_vitals.install(page, args, measuring)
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
    await api_link.shape(cdp, args)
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
    await lab_vitals.collect(run)
    await runtime_events.close_page(run, ctx)
    return more, lost


async def play(args, measuring, boxes, plan, legs, games, film=None):
    api = args.api.rstrip("/") + "/api"
    # One per pass: every phone (`phone`) and the bots seed the tables they make.
    args.seeded = Seeded(args.seed, args.dump)
    bots = Bots(api, args.seeded)
    seats = script.TABLES[args.table]
    for n in dict.fromkeys([script.HOST_BOT, *seats.bots(), *seats.bots(True)]):
        await bots.guest(n)
    runs, lost, more = [], None, True
    async with async_playwright() as p, api_link.launch(args, measuring) as proxy:
        memory = getattr(args, "memory", False)
        browser = await p.chromium.launch(
            **proxy,
            executable_path=args.chrome or None,
            args=[
                "--no-sandbox",
                "--enable-unsafe-swiftshader",
                "--ignore-gpu-blocklist",
                *(["--enable-precise-memory-info"] if memory else []),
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
            more, lost = await leg(run, ctx, script.host_leg(run, table, seats, games))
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


def tap_ms(text):
    ms = int(text)
    limit = int(HOLD_CHECKED * 1000)
    if not 0 <= ms < limit:
        raise argparse.ArgumentTypeError(f"expected 0 to {limit - 1} ms")
    return ms


def options():
    a = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    a.add_argument("--api-link", action="store_true", help="shape local HTTP and WS")
    for name in ("--api", "--app", "--chrome"):
        a.add_argument(name, default="")
    field_samples.add_option(a)
    lab_vitals.add_option(a)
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
    a.add_argument("--cpu", type=float, default=4, help="CPU slowdown (default 4)")
    a.add_argument("--out", default="", help="write every number here (JSON)")
    a.add_argument(
        "--tap-ms",
        type=tap_ms,
        default=DEFAULT_TAP_MS,
        help="measured tap duration in ms (default %(default)s, 0 lifts immediately)",
    )
    a.add_argument(
        "--memory",
        action="store_true",
        help="sample JS and drawing heaps each second and check memory after"
        " garbage collection once each page has finished",
    )
    a.add_argument("--dump", action="store_true", help="print each screen's words")
    a.add_argument(
        "--deck-scroll",
        action="store_true",
        help="measure three drags down the host's deck and back",
    )
    a.add_argument("--map-only", action="store_true", help="only the map pass")
    a.add_argument("--boxes", default="", help="keep the map pass here, reuse it")
    a.add_argument(
        "--games", type=int, default=3, help="play up to this many games at the table"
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
    a.add_argument("--dpr", type=float, default=2.625, help="device pixels per point")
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
    if args.deck_scroll:
        if args.guest or args.moments or film or args.slow_at:
            raise LookupError("--deck-scroll runs alone on the host's deck")
        # The usual checked tap after scrolling proves the original card is back.
        return Plan(deck_scroll.DRAGS, deck_scroll.CARD), {"host"}, 0
    # speed-verdict passes 0 for a selection entirely before the first deal.
    if args.games < 0 or (args.games == 0 and not args.moments):
        raise LookupError("--games must be positive for a full run")
    if not args.moments:
        available = len(script.TABLES[args.table].games)
        games = 1 if args.guest else min(args.games, available)
        return Plan(), script.legs(args.table, film, args.guest), games
    chosen, games = script.pick(args.moments, args.games, args.table, film, args.guest)
    names = [m["name"] for m in chosen]
    return Plan(names, names[-1]), {m["leg"] for m in chosen}, games


def main():
    args = options().parse_args()
    args.width = phone_width(args.width, args.film)
    try:
        if args.list:
            print(script.describe(args.table, args.guest, args.film, args.deck_scroll))
            sys.exit(0)
        plan, legs, games = planned(args)
        if args.api_link:
            api_link.ports(args)
        lab_vitals.prepare(args)
        if args.field_samples and not args.analyse:
            field_samples.require_local(args.app, args.api)
    except LookupError as e:
        print(f"[phone-frames] {e}", file=sys.stderr)
        sys.exit(2)
    profile = run_profile(args, NET, plan, games)
    if not args.analyse:
        profile["runtime_counts"] = True
        if args.field_samples:
            profile["field_samples"] = True
        if plan.names is None:
            profile["expected"] = script.expected(games, args.table, args.film, legs)
        boxes, checked, ran, gave_up = {}, {}, None, []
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
        recording = {
            "gpu": gpu,
            "ran": ran,
            "gave_up": gave_up,
            "runs": raw,
            "lost": lost,
            "checked": checked,
            "profile": profile,
            **({"link_counters": args.link_counters} if args.api_link else {}),
        }
        if args.out:
            save(args.out.rsplit(".", 1)[0] + ".raw.json", recording)
    else:
        with open(args.analyse) as f:
            recording = json.load(f)
        profile = recording.get("profile", profile)
    result = results(recording, profile)
    rows, over, lost = result["rows"], result["over"], result["lost"]
    intro = overview(result)
    print(intro, table(rows), sep="\n\n")
    print(
        f"\nCPU {profile['cpu']}x slower, {profile['dpr']} px/pt, network {profile['net']}, WebGL: {result['gpu']}"
    )
    print(build_ran.said(result["ran"]))
    if args.out:
        save(args.out, result)
        with open(args.out.rsplit(".", 1)[0] + ".md", "w") as f:
            f.write(intro + "\n\n" + markdown(rows) + "\n")
    print(
        f"\n{len(over)} budget(s) over (reported; a budget never fails the run)"
        + "".join(f"\n  {o}" for o in over)
    )
    for g in result["gave_up"]:
        print(f"[phone-frames] {g['name']}: {stillness.said(g)}")
    runtime = result.get("runtime_by_page")
    if api_link.problem(result) or runtime_events.problem(runtime):
        sys.exit(2)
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
