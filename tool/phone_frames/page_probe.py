"""What the tool reads inside the phone's page, and how it touches it.

- RECORDER (an init script, before the app loads): every animation-frame callback
  the app asks for (Flutter's frame: build, layout and paint, and in the JavaScript
  build the drawing too), timed from its start to the next task (so the microtasks and the
  browser's own paint of that frame count); the browser's long animation frames
  (`long-animation-frame`, with the scripts they ran) and long tasks; the first
  frame (`flutter-first-frame`); pointer downs and ups; and, while a step waits for
  a screen, the first frame whose semantics show one of its words.
- Touch: a finger through CDP (`Input.dispatchTouchEvent`), as Chrome on Android
  gets it, so Flutter's gesture arena sees a touch, not a mouse.
- Screencast: the compositor's frames while a tap is measured; a frame is sent only
  when the screen changed, so the first one that differs from the frame before the
  finger is the tap's first visible answer. With a film (`--film`, film.py) every one
  of them is kept too, and a still of each screen at rest.
- The slowed clock (`--slow-at`): the time requestAnimationFrame hands the app,
  divided by `window.__slow` (1 but during a slowed moment), so a motion is drawn in
  many more steps; nothing in the app changes. It shows what is drawn at each step,
  never how smooth or how long anything is: timers, the server and the bots run at
  real speed.
"""

import asyncio
import base64
import contextlib
import io
import time

import checks
import field_samples
import runtime_events
from tap_numbers import SocketActions, http_lock

# The phone's width in CSS px: speed numbers keep this one (`just speed-verdict`'s
# history); a film is made at the owner's (Chrome on Android, 411.43 points wide).
WIDTH = 412
FILM_WIDTH = 411
HEIGHT = 915
SLOWER = 24  # how many times slower the app's clock runs in a slowed moment
_ACKS: set[asyncio.Future] = set()  # a sent ack is held until it is done


def phone_width(asked, film):
    """The phone's width: as asked, else the owner's for a film, else the speed one."""
    return asked or (FILM_WIDTH if film else WIDTH)


# The drawing library's own memory (bytes; wasm memory only grows): CanvasKit's, or that of
# skwasm, one memory its drawing thread shares, as Flutter's loader leaves it
# (flutter.js). 0 before it is loaded.
LIBRARY_MEMORY = """() => {
  const ck = window.flutterCanvasKit, sk = window._flutter_skwasmInstance;
  if (ck && ck.HEAPU8) return ck.HEAPU8.length;
  return sk && sk.wasmMemory ? sk.wasmMemory.buffer.byteLength : 0;
}"""

RECORDER = r"""
(() => {
  const R = window.__pf = {frames: [], loaf: [], lt: [], first: null, want: null,
                           seen: {}, touches: []};
  const sem = () => {
    const host = document.querySelector('flt-semantics-host');
    if (!host) return '';
    return Array.from(host.querySelectorAll('flt-semantics, input'))
      .map(e => (e.getAttribute('aria-label') || '') + '|' + e.style.height + '|' +
                (e.childElementCount ? '' : (e.innerText || '')))
      .join(' / ');
  };
  R.sem = sem;
  // One mark Chrome's trace also holds (`--trace`): it ties the page's clock to the trace's.
  R.mark = 'pf-clock-' + Math.random().toString(36).slice(2);
  R.markAt = performance.mark(R.mark).startTime;
  const scan = (t) => {
    if (!R.want) return;
    const text = sem();
    for (const m of R.want) {
      // "!words": the moment the words are gone.
      // "~": the moment the screen's words or boxes change at all.
      // "=words": match plain text too ("3 of 6"). Only a stable crop counts.
      const hit = m === '~' ? text !== R.base
        : m[0] === '!' ? !text.includes(m.slice(1))
        : m[0] === '=' ? (document.querySelector('flt-semantics-host') || {})
            .textContent?.includes(m.slice(1)) || false
        : text.includes(m);
      if (hit && !(m in R.seen)) R.seen[m] = t;
    }
  };
  const raf = window.requestAnimationFrame.bind(window);
  const ch = new MessageChannel();
  let open = [];
  ch.port1.onmessage = () => {
    const t = performance.now();
    for (const f of open) f[2] = t - f[0];
    open = [];
    scan(t);
  };
  window.requestAnimationFrame = function (cb) {
    return raf(function (ts) {
      const t0 = performance.now();
      try { cb(ts); } finally {
        const f = [t0, performance.now() - t0, 0];
        R.frames.push(f); open.push(f); ch.port2.postMessage(0);
      }
    });
  };
  try {
    new PerformanceObserver(l => { for (const e of l.getEntries()) R.loaf.push({
      start: e.startTime, dur: e.duration, block: e.blockingDuration,
      scripts: (e.scripts || []).map(s => ({inv: s.invoker, type: s.invokerType,
        dur: Math.round(s.duration), fn: s.sourceFunctionName,
        src: (s.sourceURL || '').split('/').pop(), pos: s.sourceCharPosition}))}); })
      .observe({type: 'long-animation-frame', buffered: true});
  } catch (e) { R.noLoaf = String(e); }
  new PerformanceObserver(l => { for (const e of l.getEntries())
    R.lt.push([e.startTime, e.duration]); }).observe({type: 'longtask', buffered: true});
  window.addEventListener('flutter-first-frame', () => { R.first = performance.now(); });
  // With `--trace` or `--memory`, sample
  // memory once a second: the script heap, and the drawing library's own (LIBRARY_MEMORY).
  R.mem = [];
  if (window.__pfMem) setInterval(() => {
    R.mem.push([performance.now(),
      performance.memory ? performance.memory.usedJSHeapSize : 0, LIBRARY_MEMORY()]);
  }, 1000);
  for (const k of ['pointerdown', 'pointerup', 'pointercancel'])
    window.addEventListener(k, e => R.touches.push([k, e.timeStamp]), true);
})();
""".replace("LIBRARY_MEMORY()", f"({LIBRARY_MEMORY})()")

SNAPSHOT = r"""() => {
  const R = window.__pf;
  return {frames: R.frames, loaf: R.loaf, lt: R.lt, mark: R.mark, markAt: R.markAt,
          mem: R.mem, owed: window.__pfOwed, event_timing: window.__pfEventTiming?.() ?? null};
}"""

SLOW = r"""
(() => {
  const raf = window.requestAnimationFrame.bind(window);
  let real = null, app = null;
  window.__slow = 1;
  window.requestAnimationFrame = (cb) => raf((t) => {
    if (real === null) { real = t; app = t; }
    else if (t !== real) { app += (t - real) / window.__slow; real = t; }
    cb(app);
  });
})();
"""

# The box of the first semantics node whose label matches `re` (a JS regex source); while a
# scanned link's name page lies over the app (web/index.html), of its own controls alone.
FIND = r"""([re, nth]) => {
  const over = document.querySelector('#mv-name[open]');
  const host = over || document.querySelector('flt-semantics-host');
  if (!host) return null;
  const rx = new RegExp(re);
  const hits = [];
  for (const e of host.querySelectorAll(over ? 'input, button span' : 'flt-semantics, input')) {
    const label = (e.getAttribute('aria-label') || '') ||
                  (e.childElementCount ? '' : (e.innerText || ''));
    if (!rx.test(label.trim())) continue;
    const r = e.getBoundingClientRect();
    if (r.width < 2 || r.height < 2) continue;
    hits.push({x: r.x, y: r.y, w: r.width, h: r.height, label: label.trim(),
               role: e.getAttribute('role') || e.tagName});
  }
  hits.sort((a, b) => (b.role === 'button') - (a.role === 'button'));
  return hits[nth] || null;
}"""


NODES = r"""() => Array.from(document.querySelectorAll('flt-semantics, input')).map(e => {
  const r = e.getBoundingClientRect();
  const label = (e.getAttribute('aria-label') || '') || (e.childElementCount ? '' : (e.innerText || ''));
  return [label.replace(/\n/g, ' | ').slice(0, 40), e.getAttribute('role') || '',
          Math.round(r.x), Math.round(r.y), Math.round(r.width), Math.round(r.height)];
}).filter(n => n[0] || n[1])"""

# The box of the first semantics node whose label holds `re` anywhere (FIND matches a
# control's whole label; an answer's words may be part of a longer one).
FIND_ANY = r"""([re, nth]) => {
  const host = document.querySelector('flt-semantics-host');
  if (!host) return null;
  const rx = new RegExp(re);
  for (const e of host.querySelectorAll('flt-semantics, input')) {
    // The QR image shares its label with the caption but changes with each table.
    if (e.getAttribute('role') === 'img') continue;
    // A caption may contain a span. Exclude ancestors of other semantics nodes.
    const label = (e.getAttribute('aria-label') || '') ||
                  (e.childElementCount && e.querySelector('flt-semantics, input')
                    ? '' : (e.innerText || ''));
    if (!rx.test(label.trim())) continue;
    const r = e.getBoundingClientRect();
    if (r.width < 2 || r.height < 2) continue;
    return {x: r.x, y: r.y, w: r.width, h: r.height, label: label.trim(),
            role: e.getAttribute('role') || ''};
  }
  return null;
}"""

# The frames the drawing thread owes the page. The WebAssembly build draws on a thread of
# its own (skwasm): the page asks it for a frame ("renderPictures") and shows the frame
# when it answers ("onRenderComplete"), after the page's own frame has ended. The
# JavaScript build draws in the page's frame: it never owes one. The functions have names
# of their own so a trace shows what counting costs the measured page.
# `slow`: when the last picture owed for a caret's beat or longer was drawn. A caret's own
# picture is drawn before its next one (0.14 to 0.3 s at 4x, two traced runs of 24 Dec).
CARET = 500  # ms between two frames of a text field's caret (Flutter's)
OWING = r"""
(() => {
  const D = window.__pfOwed = {asked: 0, drawn: 0, at: -1e9, slow: 0, jobs: []}, since = [];
  const says = function pfOwedSays(data, word) {
    return !!data && typeof data === 'object' && Object.values(data).includes(word); };
  const heard = new WeakSet();
  const post = Worker.prototype.postMessage;
  Worker.prototype.postMessage = function pfOwedPost(data, ...rest) {
    if (!heard.has(this)) {
      heard.add(this);
      this.addEventListener('message', function pfOwedHeard(e) {
        if (!says(e.data, 'onRenderComplete')) return;
        const start = since.shift();
        if (start === undefined) return;
        D.drawn++; D.at = performance.now();
        D.jobs.push([start, D.at]);
        if (D.at - start >= CARET) D.slow = D.at; });
    }
    if (says(data, 'renderPictures')) { D.asked++; since.push(performance.now()); }
    return post.call(this, data, ...rest);
  };
})();
""".replace("CARET", str(CARET))
OWED = "() => { const D = window.__pfOwed; return D ? D.asked - D.drawn : 0; }"

# How long (ms) since the app last asked for a frame; 0 while its picture is owed, or
# drawn under SHOWN ms ago (a drawn picture reached the screencast in 32 to 40 ms at 4x).
# Counted from the page's frame, not from the end of its drawing: a clock that ticks each
# second would else never leave a gap to see.
SHOWN = 150
STILL = (
    "() => { const now = performance.now(), D = window.__pfOwed;"
    f" if (D && (D.asked > D.drawn || now - D.at < {SHOWN})) return 0;"
    " const f = window.__pf.frames, l = f[f.length - 1]; return l ? now - l[0] : 1e9; }"
)

# Flutter's text field is a real <input> (with semantics off too): has it the keyboard,
# and what does it hold?
_FOCUSED = "let e = document.activeElement; while (e && e.shadowRoot && e.shadowRoot.activeElement) e = e.shadowRoot.activeElement;"
TYPING = (
    "() => { "
    + _FOCUSED
    + " return !!e && (e.tagName == 'INPUT' || e.tagName == 'TEXTAREA'); }"
)
TYPED = "() => { " + _FOCUSED + " return e && 'value' in e ? e.value : null; }"
# What the page has instead: the focus chain and every text field, shadow roots too.
FIELDS = r"""() => { const chain = []; let e = document.activeElement;
  while (e) { chain.push(e.tagName.toLowerCase()); e = e.shadowRoot && e.shadowRoot.activeElement; }
  const all = []; const walk = r => { for (const x of r.querySelectorAll('*')) {
    if (x.tagName == 'INPUT' || x.tagName == 'TEXTAREA') all.push(x.tagName.toLowerCase() + '=' + JSON.stringify(x.value));
    if (x.shadowRoot) walk(x.shadowRoot); } };
  walk(document); return 'focus ' + chain.join(' > ') + '; fields ' + (all.join(', ') || 'none'); }"""


class Page:
    """One phone: the page, its CDP session, its network log."""

    def __init__(self, page, cdp, width=WIDTH, film=None):
        self.page, self.cdp = page, cdp
        self.runtime = runtime_events.watch(page)
        self.width = width
        self.film = film  # film.Film: every frame kept, or None
        self.origin_ms = 0.0  # the page's time origin, for the film's page times
        self.requests = []  # (url, method, start epoch s, end epoch s, status, lock)
        self.socket_actions = SocketActions(cdp)
        self.compositor_ms = []  # Page.screencastFrame times, no images retained
        self.shots = []  # (epoch s, jpeg bytes) while a screencast runs
        cdp.on("Page.screencastFrame", self._frame)

        statuses = {}

        def response(reply):
            if reply.request.method == "POST":
                statuses[reply.request] = reply.status

        def done(req, failed=False):
            if (failed and req.method != "POST") or field_samples.is_beacon(req.url):
                return
            t = req.timing
            start = t["startTime"] / 1000
            duration = -1 if failed else t.get("responseEnd", -1)
            end = start + duration / 1000 if duration >= 0 else None
            status = None if failed else statuses.get(req)
            self.requests.append(
                (req.url, req.method, start, end, status, http_lock(req))
            )

        self.inflight = 0
        self.loading = set()  # every request under way, the app's files too
        self.ended = 0  # how many of those are over
        self.sent = []  # (url, method, epoch s) as each request leaves

        def sent(req):
            self.loading.add(req)
            if "/api/" in req.url:
                self.inflight += 1
                self.sent.append((req.url, req.method, time.time()))

        def over(req):
            statuses.pop(req, None)
            self.loading.discard(req)
            self.ended += 1
            if "/api/" in req.url:
                self.inflight = max(0, self.inflight - 1)

        page.on("request", sent)
        page.on("response", response)
        page.on("requestfinished", done)
        page.on("requestfinished", over)
        page.on("requestfailed", lambda req: done(req, failed=True))
        page.on("requestfailed", over)

    def _frame(self, f):
        at, jpeg = f["metadata"]["timestamp"], base64.b64decode(f["data"])
        self.shots.append((at, jpeg))
        self.compositor_ms.append(at * 1000 - self.origin_ms)
        if self.film:
            self.film.frame(jpeg, at * 1000 - self.origin_ms, "motion")
        ack = asyncio.ensure_future(
            self.cdp.send("Page.screencastFrameAck", {"sessionId": f["sessionId"]})
        )
        _ACKS.add(ack)
        ack.add_done_callback(_ACKS.discard)

    async def retained(self):
        """Collect only once the last timed moment on this page has finished.

        Chrome reports this page's JS heap, embedder heap and backing storage
        separately. None alone measures a process or the drawing worker.
        """
        await self.cdp.send("HeapProfiler.collectGarbage")
        return {
            "heap": await self.cdp.send("Runtime.getHeapUsage"),
            "dom": await self.cdp.send("Memory.getDOMCounters"),
        }

    async def now(self):
        return await self.page.evaluate("performance.now()")

    async def origin(self):
        return await self.page.evaluate("performance.timeOrigin")

    async def text(self):
        """The screen's semantics, then its plain words (what an "=words" marker reads)."""
        return await self.page.evaluate(
            "() => window.__pf.sem() + ' || words: ' +"
            " (document.querySelector('flt-semantics-host') || {}).textContent"
        )

    async def find(self, pattern, nth=0, timeout=20.0):
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            box = await self.page.evaluate(FIND, [pattern, nth])
            if box:
                return box
            await asyncio.sleep(0.1)
        raise LookupError(f"nothing on screen matches /{pattern}/: {await self.text()}")

    async def want(self, markers):
        await self.page.evaluate(
            "m => { const R = window.__pf; R.base = R.sem(); R.want = m; R.seen = {}; }",
            list(markers),
        )

    async def reader_on(self, markers):
        """The touch that switches semantics on. 01's name already open: the page
        starts once more for the reader (`ReaderStart`), and is asked again."""
        await self.page.evaluate("window.__pf.first_page = true")
        await self.touch(self.width / 2, HEIGHT / 2)
        end = time.monotonic() + 3
        while time.monotonic() < end:
            await asyncio.sleep(0.05)
            with contextlib.suppress(Exception):  # asked between the two pages
                if await self.page.evaluate("!!window.__pf && !window.__pf.first_page"):
                    return await self.want(markers)

    async def seen(self, timeout=30.0):
        """The page time the first wanted word showed, or None."""
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            seen = await self.page.evaluate("window.__pf.seen")
            if seen:
                return min(seen.values())
            await asyncio.sleep(0.05)
        return None

    async def changed(self, since, share, timeout):
        """Until a screencast frame after `since` (epoch s) differs from the last
        one before it by `share` of the screen, or `timeout` seconds."""
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            shots = sorted(self.shots, key=lambda s: s[0])
            before = [s for s in shots if s[0] <= since]
            after = [s for s in shots if s[0] > since]
            if before and after:
                base, cur = _img(before[-1][1]), _img(after[-1][1])
                if base.size == cur.size:
                    diff = (
                        _chops()
                        .difference(base, cur)
                        .point(lambda v: 255 if v > 24 else 0)
                    )
                    if diff.histogram()[255] / (cur.size[0] * cur.size[1]) > share:
                        return True
            await asyncio.sleep(0.25)
        return False

    async def touch(self, x, y, hold=0.07):
        # Start the hold at dispatch. A busy page can acknowledge the press late.
        async def release():
            await asyncio.sleep(hold)
            await self.lift()

        await asyncio.gather(self.press(x, y), release())

    async def put_down(self, pattern, box, at=(0.5, 0.5)):
        """A screen reader's tap leaves the card up, what is under it faded: a second
        one puts it down, as a hold's end does. Nothing when `pattern` is still there."""
        # On rematches Flutter can already be covering the card while the
        # reader tree still describes its face. Tapping then reopens it.
        # Give the cover time to appear before sending a reader's second tap.
        for _ in range(6):
            if await self.page.evaluate(FIND, [pattern, 0]):
                return
            await asyncio.sleep(0.1)
        if not await self.page.evaluate(FIND, [pattern, 0]):
            await self.touch(box["x"] + box["w"] * at[0], box["y"] + box["h"] * at[1])

    async def press(self, x, y):
        """A finger down that stays down (`lift` takes it away)."""
        await self._finger("touchStart", x, y)

    async def move(self, x, y):
        await self._finger("touchMove", x, y)

    async def _finger(self, kind, x, y):
        point = [{"x": x, "y": y, "radiusX": 6, "radiusY": 6, "force": 1}]
        await self.cdp.send(
            "Input.dispatchTouchEvent", {"type": kind, "touchPoints": point}
        )

    async def hold_open(self, box, face, most):
        """A finger down at the middle of `box` until what it holds is up and still:
        `face` of the box differs from the frame before the touch (`checks.differs`,
        which a press's shift does not reach) and two looks in a row agree. False,
        the finger lifted, after `most` s."""
        shots = sorted(self.shots, key=lambda s: s[0])
        base = self._box(shots[-1][1], box) if shots else None
        pressed = time.time()
        await self.press(box["x"] + box["w"] / 2, box["y"] + box["h"] / 2)
        end, last = time.monotonic() + most, None
        while base is not None and time.monotonic() < end:
            after = sorted(
                (s for s in self.shots if s[0] > pressed), key=lambda s: s[0]
            )
            now = self._box(after[-1][1], box) if after else base
            up = checks.differs(base, now) >= face
            if (
                up
                and last is not None
                and checks.differs(last, now) <= checks.ANSWER_DIFF
            ):
                return True
            last = now if up else None
            await asyncio.sleep(0.25)
        await self.lift()
        return False

    def _box(self, jpeg, box):
        """`box` (CSS px) cut out of a frame."""
        img = _img(jpeg)
        k = img.size[0] / self.width
        x, y, w, h = (box[c] * k for c in ("x", "y", "w", "h"))
        return img.crop((int(x), int(y), int(x + w), int(y + h)))

    async def lift(self):
        await self.cdp.send(
            "Input.dispatchTouchEvent", {"type": "touchEnd", "touchPoints": []}
        )

    async def base(self):
        """A fresh picture of the screen just before the finger, the base every change
        after it is measured from. The screencast's own frames cannot be: a still
        screen sends none (the first change was then the base, and the second change was
        reported as the first answer), and the frame it sends on starting can be stale
        (a card still face up from the hold before: its turning back read as an 8 ms
        answer)."""
        t = time.time()
        shot = await self.page.screenshot(type="jpeg", quality=60, scale="css")
        self.shots.append((t, shot))
        return "screenshot"

    async def still(self):
        """The film's picture of the screen at rest."""
        if self.film is None:
            return
        shot = await self.page.screenshot(type="jpeg", quality=60, scale="css")
        self.film.frame(shot, await self.now(), "still")

    async def screencast(self, on):
        if on:
            self.shots = []
            self.origin_ms = await self.origin()
            await self.cdp.send(
                "Page.startScreencast",
                {
                    "format": "jpeg",
                    "quality": 60,
                    "maxWidth": self.width,
                    "maxHeight": HEIGHT,
                },
            )
        else:
            await self.cdp.send("Page.stopScreencast")


def _img(jpeg):
    from PIL import Image  # here: the rest of the tool runs without Pillow

    return Image.open(io.BytesIO(jpeg)).convert("L")


def _chops():
    from PIL import ImageChops

    return ImageChops


def changes(shots, since, box=None, scale=1.0, threshold=24, width=WIDTH):
    """The screencast frames after `since` (epoch s) that differ from the frame
    before it: [(seconds after, share of the box changed)]. A pixel counts when it
    moved by more than `threshold` of 255 (JPEG noise stays under it). `box` is in
    CSS px of a phone `width` wide."""
    shots = sorted(shots, key=lambda s: s[0])
    before = [s for s in shots if s[0] <= since]
    after = [s for s in shots if s[0] > since]
    if not before and len(after) > 1:
        # A cold load: the screencast's first frame (the empty page) is the base.
        before, after = after[:1], after[1:]
    if not before or not after:
        return []
    out = []
    prev = _img(before[-1][1])
    if before[-1][0] > since and prev.getextrema()[1] - prev.getpixel((0, 0)) > 64:
        # It is not empty: the page's own words are up as it opens (web/index.html).
        first = prev.point(lambda v: 255 if v > 64 else 0).histogram()[255]
        out.append(
            (round(before[-1][0] - since, 3), round(first / sum(prev.histogram()), 3))
        )
    for t, jpeg in after:
        cur = _img(jpeg)
        if cur.size != prev.size:
            prev = prev.resize(cur.size)
        diff = _chops().difference(cur, prev)
        if box:
            k = cur.size[0] / width * scale
            diff = diff.crop(
                (
                    int(box["x"] * k),
                    int(box["y"] * k),
                    int((box["x"] + box["w"]) * k) + 1,
                    int((box["y"] + box["h"]) * k) + 1,
                )
            )
        hist = diff.point(lambda v: 255 if v > threshold else 0).histogram()
        share = hist[255] / max(1, diff.size[0] * diff.size[1])
        if share > 0.002:
            out.append((round(t - since, 3), round(share, 3)))
        prev = cur
    return out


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
