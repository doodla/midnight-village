"""Typing a name on 01 just after it opens: RULE.txt in the scratchpad's `first` folder
says what is counted. One opening a run, by run.sh through PHONE_FRAMES_DRIVER; a
throwaway measurement, not a part of the bench.
"""

import asyncio
import json
import os
import statistics
import sys
import time
from pathlib import Path

from playwright.async_api import async_playwright

import build_ran
import phone_frames as pf
from page_probe import TYPED, WIDTH, _chops, _img
from report import save
from seeded import Seeded

NAME = "Walter"
FIRST, EVERY, WINDOW = 300, 450, 3000  # ms from Up
LONG = 50  # ms
LAYERS = "layers/night_village/"

WATCH = r"""(() => {
  const T = window.__tp = {focus: null, up: null, keys: [], inputs: [], posts: [], decodes: []};
  let isUp; T.isUp = new Promise(r => { isUp = r; });
  const field = e => { const t = e.composedPath()[0]; return t && t.tagName === 'INPUT'; };
  addEventListener('focusin', e => { if (field(e) && T.focus === null) T.focus = performance.now(); }, true);
  addEventListener('keydown', e => T.keys.push([e.key, e.timeStamp, performance.now()]), true);
  addEventListener('input', e => { if (field(e))
    T.inputs.push([performance.now(), e.composedPath()[0].value]); }, true);
  const says = (d, w) => !!d && typeof d === 'object' && Object.values(d).includes(w);
  const heard = new WeakSet(), post = Worker.prototype.postMessage, open = [];
  Worker.prototype.postMessage = function (data, ...rest) {
    if (!heard.has(this)) { heard.add(this);
      this.addEventListener('message', e => { if (!says(e.data, 'onRenderComplete')) return;
        const p = open.shift(); if (!p) return; p[1] = performance.now();
        if (T.up === null && T.focus !== null && p[0] >= T.focus) { T.up = p[1]; isUp(p[1]); } }); }
    if (says(data, 'renderPictures')) { const p = [performance.now(), null]; T.posts.push(p); open.push(p); }
    return post.call(this, data, ...rest);
  };
  const real = window.ImageDecoder, size = new WeakMap();
  if (!real) return;
  window.ImageDecoder = new Proxy(real, { construct(target, args) {
    const made = new target(...args), data = args[0] && args[0].data;
    size.set(made, (data && data.byteLength) || 0); return made; } });
  const decode = real.prototype.decode;
  real.prototype.decode = function (...args) { const n = size.get(this) || 0;
    return decode.apply(this, args).then(r => { T.decodes.push([performance.now(), n]); return r; }); };
})();"""


class NoNumber(Exception):
    """This opening cannot be given a number."""


def letters(keys, inputs, posts, frames):
    """ms from each key to the end of the drawing of its letter. A picture shows the
    letter when the last frame begun before the picture was sent to be drawn began after
    the field had the letter."""
    out = []
    for i, (_, pressed, _) in enumerate(keys):
        had = next((t for t, value in inputs if len(value) > i), None)
        if had is None:
            raise NoNumber(f"letter {i + 1} never came into the field")
        shown = None
        for sent, done in posts:
            begun = max((f[0] for f in frames if f[0] <= sent), default=None)
            if begun is not None and begun >= had and done is not None:
                shown = done
                break
        if shown is None:
            raise NoNumber(f"letter {i + 1} was never drawn")
        out.append(round(shown - pressed, 1))
    return out


def read(tp, frames, loaf, tasks, layers):
    if [k for k, _, _ in tp["keys"]] != list(NAME):
        raise NoNumber(f"the keys heard were {[k for k, _, _ in tp['keys']]}")
    up = tp["up"]
    inside = [f for f in frames if up <= f[0] < up + WINDOW]
    took = letters(tp["keys"], tp["inputs"], tp["posts"], frames)
    ends = {}
    for at, n in tp["decodes"]:
        if n in layers:
            ends[layers[n]] = at
    whole = [max(f[1], f[2]) for f in inside]

    def within(spans):
        return [d for t, d in spans if up <= t + d and t < up + WINDOW]

    return {
        "up_ms": round(up),
        "key_at_ms": [round(t - up) for _, t, _ in tp["keys"]],
        "letters_ms": took,
        "median_ms": round(statistics.median(took), 1),
        "worst_ms": max(took),
        "frames": len(inside),
        "longest_ms": round(max(whole), 1),
        "over_50": sum(w > LONG for w in whole),
        "chrome_over_50": len(within(loaf)),
        "chrome_longest_ms": round(max(within(loaf), default=0)),
        "long_tasks": len(within(tasks)),
        "village": len(ends),
        "village_from_up_ms": sorted(round(t - up) for t in ends.values()),
        "village_done_ms": round(max(ends.values()) - up) if len(ends) == 8 else None,
    }


async def play(args, check):
    layers = {
        f.stat().st_size: f.name
        for f in (
            Path(os.environ["PHONE_FRAMES_FRONTEND"])
            / "assets/skins/shadow_paper"
            / LAYERS
        ).glob("*.webp")
    }
    if len(layers) != 8:
        raise NoNumber(f"{len(layers)} night village pictures told apart, not 8")
    args.seeded = Seeded(args.seed, False)
    async with async_playwright() as p:
        browser = await p.chromium.launch(
            executable_path=args.chrome or None,
            args=[
                "--no-sandbox",
                "--enable-unsafe-swiftshader",
                "--ignore-gpu-blocklist",
            ],
        )
        try:
            _, P = await pf.phone(browser, args, True)
            await P.page.add_init_script(WATCH)
            asked = []
            P.page.on("request", lambda r: LAYERS in r.url and asked.append(r.url))
            await P.page.goto(args.app + "/", wait_until="commit")
            if check:
                await P.screencast(True)
            await asyncio.wait_for(P.page.evaluate("window.__tp.isUp"), 90)
            up = time.monotonic()
            sent = []

            async def key(at, letter):
                await asyncio.sleep(max(0, up + at / 1000 - time.monotonic()))
                for kind in ("keyDown", "keyUp"):
                    what = {
                        "type": kind,
                        "key": letter,
                        "code": f"Key{letter.upper()}",
                        "windowsVirtualKeyCode": ord(letter.upper()),
                    }
                    if kind == "keyDown":
                        what["text"] = letter
                    sent.append(
                        asyncio.ensure_future(
                            P.cdp.send("Input.dispatchKeyEvent", what)
                        )
                    )
                    await asyncio.sleep(0.06)

            await asyncio.gather(
                *(key(FIRST + EVERY * i, c) for i, c in enumerate(NAME))
            )
            await asyncio.sleep(max(0, up + WINDOW / 1000 + 1 - time.monotonic()))
            await asyncio.gather(*sent)
            typed = await P.page.evaluate(TYPED)
            if typed != NAME:
                raise NoNumber(f"the name field holds {typed!r}")
            end = time.monotonic() + 30
            while asked and time.monotonic() < end:
                done = await P.page.evaluate("window.__tp.decodes.map(d => d[1])")
                if set(layers) <= set(done):
                    break
                await asyncio.sleep(0.5)
            ran = await P.page.evaluate(build_ran.RAN)
            if why := build_ran.other(ran, args.build, args.thread):
                raise NoNumber(why)
            await asyncio.sleep(0.5)
            tp, frames, loaf, tasks = await P.page.evaluate(
                "() => { const {isUp, ...t} = window.__tp, R = window.__pf;"
                " if (R.noLoaf) throw new Error(R.noLoaf);"
                " return [t, R.frames, R.loaf.map(l => [l.start, l.dur]), R.lt]; }"
            )
            got = read(tp, frames, loaf, tasks, layers)
            got["asked"] = len(asked)
            got["first_frame_ms"] = round(await P.page.evaluate("window.__pf.first"))
            got["focus_ms"] = round(tp["focus"])
            if check:
                await P.screencast(False)
                got["check"] = checked(P, tp, got)
                await P.page.screenshot(
                    path=args.out.rsplit(".", 1)[0] + ".png", scale="css"
                )
            return {"ran": ran, **got}
        finally:
            await browser.close()


def checked(P, tp, got):
    """Unslowed tries only: the frames Chrome really showed after each key, as
    [ms from Up, pixels changed], beside when the script says the letter was drawn."""
    shots = sorted(P.shots, key=lambda s: s[0])
    out, last = [], None
    for t, jpeg in shots:
        now = _img(jpeg)
        if last is not None and last.size == now.size:
            diff = _chops().difference(last, now).point(lambda v: 255 if v > 24 else 0)
            out.append(
                [round(t * 1000 - P.origin_ms - tp["up"]), diff.histogram()[255]]
            )
        last = now
    drawn = [
        round(a + b) for a, b in zip(got["key_at_ms"], got["letters_ms"], strict=False)
    ]
    return {"drawn": drawn, "seen": [s for s in out if -500 < s[0] < 3500]}


def main():
    args = pf.options().parse_args()
    args.width = args.width or WIDTH
    got, why = None, None
    try:
        got = asyncio.run(play(args, os.environ.get("FIRST_CHECK") == "1"))
    except (NoNumber, TimeoutError, RuntimeError) as e:
        why = f"{type(e).__name__}: {e}"
    save(args.out, {"cpu": args.cpu, "no_number": why, **(got or {})})
    if got is None:
        print(f"[firstpage] NO NUMBER: {why}", file=sys.stderr)
        sys.exit(3)
    print(json.dumps({k: v for k, v in got.items() if k != "ran"}))


if __name__ == "__main__":
    main()
