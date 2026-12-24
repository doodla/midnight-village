"""A film as designed (`--film <folder> --driven`): the app's clock stands still but for
our steps of 1/60 s, and each step is drawn completely and kept before the next.

This lab has no graphics chip: a frame takes it 0.2 to 0.6 s, so a film at real speed
holds two or three pictures of a turning card. Here the page reads one clock of ours
(requestAnimationFrame, timers, performance.now, Date), so every 1/60 s of a motion is a
picture. What the film shows is the motion AS DESIGNED: never how smooth or how long it is
on a phone. The server, the bots and the finger stay on real time: an answer that takes a
real tenth of a second comes within one step.
"""

import asyncio
import base64
import collections
import time

import film as films

# s a driven moment may take: each step of it takes this lab up to half a second.
MOST = 400.0
# ms of the app's clock with nothing to see moving, after which its motion is over: a cue
# that breathes on for seconds holds up the table's real clocks. Seen against BACK steps
# before, so a slow glide counts as moving.
CALM = 600
BACK = 6
STEP = 1000 / 60  # ms of the app's clock between two pictures

# The page's clock. Live it runs with the real one; driven it moves only in `step`.
CLOCK = r"""
(() => {
  const raf = window.requestAnimationFrame.bind(window), RealDate = Date;
  const perf = performance.now.bind(performance), wall = Date.now;
  const later = window.setTimeout.bind(window), never = window.clearTimeout.bind(window);
  let at = null;                        // the app's time while driven, else null
  const now = () => at === null ? perf() : at;
  const C = window.__pfClock = {frames: 0, idle: 0, real: perf};
  let asked = new Map(), timers = new Map(), id = 1e6;
  performance.now = now;
  class Driven extends RealDate {
    constructor(...a) { a.length ? super(...a) : super(Driven.now()); }
    static now() { return Math.round(wall() - (perf() - now())); }
  }
  window.Date = Driven;
  window.requestAnimationFrame = (cb) => {
    const n = ++id;
    asked.set(n, cb);
    if (at === null) raf(() => live(n));
    return n;
  };
  window.cancelAnimationFrame = (n) => asked.delete(n);
  const live = (n) => {
    const cb = asked.get(n);
    if (at !== null || !cb) return;     // driven: it waits for its step
    asked.delete(n);
    cb(now());
  };
  const arm = (n) => {
    const t = timers.get(n);
    t.real = later(() => { if (at === null && timers.has(n)) ring(n); }, Math.max(0, t.due - now()));
  };
  const ring = (n) => {
    const t = timers.get(n);
    if (t.every === null) timers.delete(n);
    else { t.due = Math.max(t.due + t.every, now()); if (at === null) arm(n); }
    t.cb(...t.args);
  };
  const timer = (every) => (cb, ms, ...args) => {
    const n = ++id, wait = Math.max(0, +ms || 0);
    timers.set(n, {cb: typeof cb === 'function' ? cb : () => (0, eval)(cb), args,
                   due: now() + wait, every: every ? Math.max(1, wait) : null});
    if (at === null || wait === 0) at === null ? arm(n) : later(() => { if (timers.has(n)) ring(n); }, 0);
    return n;
  };
  const clear = (n) => { const t = timers.get(n); if (t) never(t.real); timers.delete(n); never(n); };
  window.setTimeout = timer(false);
  window.setInterval = timer(true);
  window.clearTimeout = window.clearInterval = clear;
  C.drive = () => { if (at === null) at = now(); C.idle = 0; };
  C.free = () => {
    if (at === null) return;
    at = null;                          // what moved is at rest: on to the real time
    for (const n of timers.keys()) arm(n);
    for (const n of asked.keys()) raf(() => live(n));
  };
  // One step: the timers due by then, in order, then the frame the app asked for.
  C.step = (ms) => new Promise((done) => raf(() => {
    if (at === null) return done([now(), 0]);  // let go while this step was under way
    const until = at + ms;
    for (;;) {
      let first = null;
      for (const [n, t] of timers) if (t.due <= until && (first === null || t.due < timers.get(first).due)) first = n;
      if (first === null) break;
      at = Math.max(at, timers.get(first).due);
      ring(first);
    }
    at = until;
    const frame = asked; asked = new Map();
    C.idle = frame.size ? 0 : C.idle + 1;
    C.frames += frame.size ? 1 : 0;
    for (const cb of frame.values()) cb(at);
    later(() => done([at, C.idle]), 0);
  }));
})();
"""

# The step's picture is drawn: the drawing thread owes the page nothing (page_probe.OWING).
DRAWN = """() => new Promise((done) => {
  const D = window.__pfOwed, c = new MessageChannel();
  c.port1.onmessage = () => { if (!D || D.asked <= D.drawn) done(true); else c.port2.postMessage(0); };
  c.port2.postMessage(0);
})"""


class Driver:
    """Steps the page and keeps each picture, from `start` to `stop`."""

    def __init__(self, page, film):
        self.P, self.film, self.idle = page, film, 0
        self.task: asyncio.Future = asyncio.get_running_loop().create_future()
        self.at = self.moved = 0.0  # the app's time, ms: now, and when it last moved

    async def start(self):
        await self.P.page.evaluate("() => window.__pfClock.drive()")
        self.idle, self.task = 0, asyncio.ensure_future(self._run())

    async def _run(self):
        began, before = None, collections.deque(maxlen=BACK)
        while True:
            self.at, self.idle = await self.P.page.evaluate(
                "ms => window.__pfClock.step(ms)", STEP
            )
            if began is None:
                began = self.moved = self.at
            if self.idle:
                self.film.again()
                continue
            await self.P.page.evaluate(DRAWN)
            shot = await self.P.cdp.send(
                "Page.captureScreenshot", {"format": "jpeg", "quality": 80}
            )
            jpeg = base64.b64decode(shot["data"])
            self.film.frame(jpeg, self.at, "motion", self.at - began)
            # What the steps and their checks read (no screencast runs beside it).
            self.P.shots.append((time.time(), jpeg))
            before.append(films.grey(jpeg))
            if films.differing(before[0], before[-1]) >= films.SAME:
                self.moved = self.at

    async def passes(self, ms):
        """Until `ms` of the app's time have gone by."""
        until = self.at + ms
        while self.at < until and not self.task.done():
            await asyncio.sleep(0.01)

    async def still(self, gap, most):
        """Until, for `gap` s of the app's time and of ours, the app asked for no frame
        (or for CALM drew nothing new) and no request of its was under way; False after
        `most` s."""
        clock = asyncio.get_running_loop().time
        end, busy = clock() + most, clock()
        while clock() < end:
            if self.task.done():
                self.task.result()
            calm = self.at - self.moved >= CALM
            if not (self.idle or calm) or self.P.inflight:
                busy = clock()
            if (calm or self.idle >= gap * 60) and clock() - busy >= gap:
                return True
            await asyncio.sleep(0.02)
        return False

    async def stop(self):
        self.task.cancel()
        try:
            await self.task
        except asyncio.CancelledError:
            pass
        await self.P.page.evaluate("() => window.__pfClock.free()")


# What a moment asks of it (moments.Run): each says no for a phone that is not driven.


async def start(phone):
    driver = Driver(phone, phone.film)
    first = await phone.cdp.send("Page.captureScreenshot", {"format": "jpeg"})
    phone.shots = [(time.time(), base64.b64decode(first["data"]))]
    await driver.start()
    phone.driver = driver


async def still(phone, gap):
    driver = getattr(phone, "driver", None)
    return bool(driver) and await driver.still(gap, MOST)


def most(phone, usual):
    return MOST if getattr(phone, "driver", None) else usual


async def stop(phone):
    driver = getattr(phone, "driver", None)
    if driver:
        phone.driver = None
        await driver.stop()
    return bool(driver)
