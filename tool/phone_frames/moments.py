"""The moments of a game: a screen at rest, a transition, a tap. Two passes.

The map pass turns the app's semantics on (a touch at the very centre of its
placeholder, as a screen reader's) to find each control by its words, and keeps
where it was, and what each step did (checks.py: its actions, its answer's picture).
Semantics is not left on for the numbers: it builds a DOM tree each frame and it tells
the app a screen reader is in use (`accessibleNavigation`: the end board then skips its
reveal), which a friend's phone never does. So the measured pass is the app as a phone
runs it: a finger at the places the map pass found, and the compositor's screencast to
see what changed and when. Each measured step is checked against the map pass; a step
that did not do the same is lost (`Lost`): the run stops there, loudly.

A plan (`Plan`) names the moments to measure: the others are played, and checked, but
not timed, and the run ends after the last one asked for (`Enough`).

With a film (`--film`, film.py) the measured pass keeps every moment: a rest's still,
and every screencast frame of the others. `--slow-at` names moments whose motion is
filmed under the slowed clock (page_probe.SLOW); they are marked so in the film.
"""

import asyncio
import base64
import re
import time

import build_ran
import checks
import stillness
from app_words import starts
from clock_box import clock_box
from page_probe import (
    FIELDS,
    FIND_ANY,
    HEIGHT,
    NODES,
    OWED,
    SLOWER,
    STILL,
    TYPED,
    TYPING,
    changes,
)
from tap_numbers import STEP, tapped

# A slowed moment's motion takes SLOWER times as long: it may take this long (s) to
# go still, so the film holds the motion through.
SLOWED_MOST = 20.0


def named(words, name):
    """Does `words` (comma-separated, each a case-insensitive part of a name, as
    `--moments` takes them) name this moment?"""
    parts = [w.strip().lower() for w in (words or "").split(",") if w.strip()]
    return any(w in name.lower() for w in parts)


class Lost(Exception):
    """The measured pass did not do what the map pass did at this step."""

    def __init__(self, name, why):
        super().__init__(f"{name}: {why}")
        self.name, self.why = name, why


class Enough(Exception):
    """Every moment the plan asked for is measured."""


class Plan:
    """The moments to measure (None: all) and the last of them, where the run ends."""

    def __init__(self, names=None, last=None):
        self.names = None if names is None else set(names)
        self.last = last

    def wants(self, name):
        return self.names is None or name in self.names


# What an option Run reads is worth to a caller whose own parser does not have it
# (tool/tap_hold/check.py): nothing asked for. `app` has no such value: every caller says it.
UNSAID = {"dump": "", "slow_at": "", "build": "", "thread": "any"}


class Run:
    def __init__(self, args, phone, bots, boxes, measuring, plan=None):
        for option, value in UNSAID.items():
            if not hasattr(args, option):
                setattr(args, option, value)
        self.args = args
        self.P = phone
        self.bots = bots
        self.boxes = boxes
        self.expect = boxes.setdefault("_expect", {})
        self.measuring = measuring
        self.plan = plan or Plan()
        self.moments = []
        # The share of each step's answer that differed from the map pass's picture.
        self.checked = {}
        # Each wait for a still screen that ended by its clock (stillness.gave_up).
        self.gave_up = []
        self.ran = None  # the build that ran (build_ran.py), once an opening is over
        self.rec = None
        self.slowed = False

    def _done(self, name):
        if name == self.plan.last:
            raise Enough()

    async def note(self, what):
        if self.args.dump and not self.measuring:
            nodes = await self.P.page.evaluate(NODES)
            print(f"--- {what}\n{nodes}", flush=True)

    async def quiet(self, gap=0.4, most=6.0, name="a wait"):
        """Until the app asks for no frame for `gap` seconds, its last picture is on the
        screen (page_probe.STILL) and no request of the app's is in flight. After `most`
        seconds it gives up, says so and keeps it (stillness.py)."""
        if self.slowed:
            most = max(most, SLOWED_MOST)
        end = time.monotonic() + most
        while time.monotonic() < end:
            if await self.P.page.evaluate(STILL) > gap * 1000 and not self.P.inflight:
                return
            await asyncio.sleep(0.1)
        state = await self.P.page.evaluate(stillness.STATE)
        self._gave_up(stillness.gave_up(name, most, state, self.P.inflight))

    def _gave_up(self, one):
        self.gave_up.append(one)
        print(f"[phone-frames] {one['name']}: {stillness.said(one)}", flush=True)

    async def films(self, name):
        """Measured pass: the film's next moment begins, slowed if `--slow-at` names it."""
        if not self.measuring:
            return
        self.slowed = named(self.args.slow_at, name)
        if self.P.film:
            self.P.film.begin(name, "motion", self.slowed)
        if self.slowed:
            await self.P.page.evaluate("n => { window.__slow = n; }", SLOWER)

    async def filmed(self, name):
        """The clock at its own speed again, and still, before the step is checked."""
        if self.slowed:
            await self.P.page.evaluate("() => { window.__slow = 1; }")
            self.slowed = False
            await self.quiet(name=name)

    async def rest(self, name, seconds=3.0):
        t0 = await self.P.now()
        await asyncio.sleep(seconds)
        clocks = self.boxes.setdefault("_clock", {})
        if not self.measuring:
            box = await clock_box(self.P.page)
            if box:
                clocks[name] = box
        if self.measuring and self.P.film:
            self.P.film.begin(name, "still", clock=clocks.get(name))
            await self.P.still()
        if self.measuring and self.plan.wants(name):
            self.moments.append(
                {"name": name, "kind": "screen", "t0": t0, "t1": await self.P.now()}
            )
        await self.note(name)

    async def watch(self, name, seconds=3.0):
        """The screen left alone for `seconds`, every frame kept (a film's: the clock
        going down, a line arriving late). Not timed, not checked."""
        if not (self.measuring and self.P.film):
            await asyncio.sleep(seconds)
            return
        self.P.film.begin(name, "motion")
        await self.P.screencast(True)
        await asyncio.sleep(seconds)
        await self.P.screencast(False)

    async def story(self, name, toggle, steps=4, at=(0.5, 0.35)):
        """A film's What happened: the control named by `toggle` opens the night, a
        touch on the board (`at`, a share of the screen) is each next step, `steps`
        of them, and the control again closes it. The map pass only finds the
        control: the night is the phone's own, nothing the server sees."""
        if not self.measuring:
            self.boxes[name] = await self.P.find(toggle)
            return
        if not self.P.film:
            return
        P, box = self.P, self.boxes[name]
        P.film.begin(name, "motion")
        await P.screencast(True)
        middle = (box["x"] + box["w"] / 2, box["y"] + box["h"] / 2)
        await P.touch(*middle)
        for _ in range(steps):
            await asyncio.sleep(1.5)
            await P.touch(P.width * at[0], HEIGHT * at[1])
        await asyncio.sleep(1.5)
        await P.touch(*middle)
        await self.quiet(gap=0.6, name=name)
        await P.screencast(False)

    def _steps(self, since_s, box=None):
        return changes(self.P.shots, since_s, box, width=self.P.width)

    # ---- what a step did, recorded by the map pass, checked by the measured one ----

    async def _crop(self, box):
        clip = {"x": box["x"], "y": box["y"], "width": box["w"], "height": box["h"]}
        return await self.P.page.screenshot(clip=clip, scale="css", type="png")

    async def before(self, markers):
        """Map pass: the screen before a step that brings another, so its answer is
        kept only once drawn (checks.Settling); None if its words are already there."""
        if self.measuring:
            return None
        for word in (m for m in markers if m[:1] not in ("!", "~", "=")):
            if await self.P.page.evaluate(FIND_ANY, [re.escape(word), 0]):
                return None
        return checks.png(await self.P.page.screenshot(scale="css", type="png"))

    async def _answer(self, words, before):
        """The first of `words` on the screen as a picture, drawn and still
        (checks.Settling): (the answer, None), or (None, why there is none)."""
        end = time.monotonic() + checks.ANSWER_DRAWN_MOST
        settling = checks.Settling(before)
        while True:
            for word in words:
                box = await self.P.page.evaluate(FIND_ANY, [re.escape(word), 0])
                # Words only: a picture (the table's QR code) differs from table to table.
                if not box or box["role"] == "img":
                    continue
                owed = await self.P.page.evaluate(OWED)
                crop = await self._crop(box)
                owed = owed or await self.P.page.evaluate(OWED)
                if settling.kept(word, box, checks.png(crop), owed):
                    return {"word": word, "box": box, "png": crop}, None
            if time.monotonic() >= end:
                return None, settling.why(words)
            await asyncio.sleep(0.25)

    async def record(self, name, wall, markers, before=None):
        """Map pass: the actions the step sent at once and its answer's picture."""
        soon = checks.actions(self.P.sent, wall, wall + checks.ACT_SOON)
        seen = await self.P.page.evaluate("window.__pf.seen") or {}
        order = sorted(seen, key=lambda m: seen[m])
        words = [m for m in order if m[:1] not in ("!", "~", "=")]
        answer, why = await self._answer(words, before) if words else (None, None)
        if answer:
            answer["png"] = base64.b64encode(answer["png"]).decode()
        elif why:
            print(f"[phone-frames] map: {name}: {why}: answer unchecked", flush=True)
        elif any(m[:1] not in ("!", "~", "=") for m in markers):
            # Words it waits for that never showed: the script's words are stale.
            print(
                f"[phone-frames] map: {name}: none of {markers} showed as words, so its"
                " answer cannot be checked (only that the screen changed). Fix: give"
                " it words its screen shows (`--dump` prints them).",
                flush=True,
            )
        self.expect[name] = {"actions": soon, "answer": answer}

    async def check(self, name, wall):
        """Measured pass: raises Lost when the step did not do what the map pass saw."""
        exp = self.expect.get(name)
        if exp is None:
            raise Lost(name, "the map pass has no record of this step (map it again)")
        want = exp.get("actions") or []
        end = time.monotonic() + checks.ACT_WAIT
        sent = checks.actions(self.P.sent, wall)
        while checks.missing(want, sent) and time.monotonic() < end:
            await asyncio.sleep(0.1)
            sent = checks.actions(self.P.sent, wall)
        why = checks.lost_actions(name, want, sent)
        if why:
            raise Lost(name, why)
        answer = exp.get("answer")
        if answer:
            got = checks.png(await self._crop(answer["box"]))
            share = checks.differs(checks.png(base64.b64decode(answer["png"])), got)
            self.checked[name] = round(share, 3)
            why = checks.lost_answer(answer["word"], share)
            if why:
                raise Lost(name, why)

    def _shows(self, name, before=None):
        """Does the newest screencast frame (before `before`, epoch s) show the step's
        answer where the map pass saw it? None when the step has no answer to see."""
        answer = (self.expect.get(name) or {}).get("answer")
        if not answer:
            return None
        shots = sorted(
            (s for s in self.P.shots if before is None or s[0] <= before),
            key=lambda s: s[0],
        )
        return bool(shots) and checks.shows(answer, shots[-1][1], self.P.width)

    async def _arrives(self, name, since, most, share=STEP):
        """Until the step's answer shows (or, for a step with no answer to picture,
        until `share` of the screen changes): False after `most` seconds."""
        if self._shows(name) is None:
            return await self.P.changed(since, share, most)
        end = time.monotonic() + most
        while time.monotonic() < end:
            if self._shows(name):
                return True
            await asyncio.sleep(0.25)
        return False

    # ---- the moments ------------------------------------------------------------------

    async def wait(self, name, trigger, markers, most=30.0):
        """A step the script goes through and checks but does not time."""
        P = self.P
        if not self.measuring:
            await P.want(markers)
            before = await self.before(markers)
            wall = time.time()
            await trigger()
            if await P.seen() is None:
                raise LookupError(f"{name}: none of {markers} showed: {await P.text()}")
            await self.quiet(name=name)
            await self.record(name, wall, markers, before)
            return
        await self.films(name)
        await P.screencast(True)
        await asyncio.sleep(0.4)
        await P.base()
        wall = time.time()
        await trigger()
        came = await self._arrives(name, wall, most)
        await self.quiet(name=name)
        await P.screencast(False)
        await self.filmed(name)
        if not came:
            raise Lost(name, f"none of {markers} showed within {most:.0f} s")
        await self.check(name, wall)

    async def event(self, name, trigger, markers, most=6.0, held=None, share=STEP):
        """A screen change the server causes (another player's request). `held`: the
        name of a tap whose control a finger holds down, the change caused only once
        the hold has shown, until it has come (the measured pass; a screen reader's
        map pass has no hold).
        `share`: how much of the screen a change with no answer to picture moves."""
        P = self.P
        if not self.measuring:
            await P.want(markers)
            before = await self.before(markers)
            wall = time.time()
            await trigger()
            if await P.seen() is None:
                raise LookupError(f"{name}: none of {markers} showed: {await P.text()}")
            await self.quiet(most=most, name=name)
            await self.record(name, wall, markers, before)
            await self.note(name)
            self._done(name)
            return
        await self.films(name)
        await P.screencast(True)
        await asyncio.sleep(0.4)
        await P.base()
        t0 = await P.now()
        since = (await P.origin() + t0) / 1000
        if self._shows(name, before=since):
            raise Lost(
                name,
                "its answer was on the screen before it began, so there is nothing to"
                " time. Fix the script (script.py): make it a `run.wait`, or start it"
                " before what brings the answer",
            )
        box = self.boxes.get(held) if held else None
        if box:
            # Until the face is up and still: the slowed phone shows it seconds after
            # the touch, and the change must not come before it (#263).
            if not await P.hold_open(box, checks.HOLD_FACE, checks.HOLD_SHOWS_MOST):
                raise Lost(
                    name, "the held card never turned face up: no hold registered"
                )
        await trigger()
        came = await self._arrives(name, since, 30, share)
        if box:
            await P.lift()
        await self.quiet(most=most, name=name)
        t1 = await P.now()
        await P.screencast(False)
        await self.filmed(name)
        steps = [(round(t * 1000), s) for t, s in self._steps(since) if s > share]
        if not came or not steps:
            raise Lost(name, f"none of {markers} showed within 30 s of it")
        await self.check(name, since)
        if self.plan.wants(name):
            self.moments.append(
                {
                    "name": name,
                    "kind": "transition",
                    "t0": t0,
                    "t1": t1,
                    "content_ms": steps[-1][0],
                    "first_change_ms": steps[0][0],
                    "steps": steps[:12],
                }
            )
        self._done(name)

    async def tap(
        self,
        name,
        pattern,
        final,
        hold=0.07,
        tolerate=False,
        at=(0.5, 0.5),
        most=6.0,
        screen=False,
    ):
        """A finger on the control named by `pattern` (map pass: until one of
        `final` shows; measured pass: until the screen and the network are still)."""
        P = self.P
        if not self.measuring:
            box = await P.find(pattern)
            self.boxes[name] = box
            await P.want(final)
            before = await self.before(final) if screen else None
            wall = time.time()
            # Hold long enough for Flutter to distinguish a physical hold
            # from a reader activation, just as in the measured pass.
            await P.touch(
                box["x"] + box["w"] * at[0], box["y"] + box["h"] * at[1], hold
            )
            if await P.seen(20) is None and not tolerate:
                raise LookupError(
                    f"{name}: none of {final} showed after the tap: {await P.text()}"
                )
            if hold >= checks.HOLD_CHECKED:
                # Ready can already be in semantics while the face is still
                # turning. A second tap then may be ignored, leaving the
                # button faded in both reference crops for the next game.
                await self.quiet(most=most, name=name)
                await P.put_down(pattern, box, at)
            await self.quiet(most=most, name=name)
            if hold >= checks.HOLD_CHECKED:
                # A face still up hides the button. Never save that empty
                # crop as the answer to a successful hold.
                await P.find(pattern, timeout=3)
            await self.record(name, wall, final, before)
            await self.note(name)
            self._done(name)
            return
        box = self.boxes.get(name)
        if box is None:
            raise LookupError(f"{name}: the map pass never reached it")
        await self.films(name)
        await P.screencast(True)
        await asyncio.sleep(0.4)
        based = await P.base()
        t0 = await P.now()
        wall = time.time()
        await P.touch(box["x"] + box["w"] * at[0], box["y"] + box["h"] * at[1], hold)
        await asyncio.sleep(0.3)
        came = True
        if screen:
            # A tap that opens another screen: until it has arrived (its answer shows).
            came = await self._arrives(name, wall, 20)
        await self.quiet(gap=0.6, most=most, name=name)
        t1 = await P.now()
        await P.screencast(False)
        await self.filmed(name)
        origin = await P.origin()
        downs = await P.page.evaluate(
            "t => window.__pf.touches.filter(e => e[0] == 'pointerdown' && e[1] >= t)",
            t0,
        )
        if not downs:
            raise Lost(name, "the page never got the finger (no pointerdown)")
        down = downs[0][1]
        down_s = (origin + down) / 1000
        near = self._steps(down_s, box)
        anywhere = self._steps(down_s)
        if not came:
            raise Lost(name, "the screen it opens never came (20 s)")
        if hold >= checks.HOLD_CHECKED and not checks.held_showed(anywhere, hold):
            raise Lost(
                name,
                f"nothing showed while it was held ({hold} s): the hold did not register",
            )
        await self.check(name, down_s)
        if self.plan.wants(name):
            self.moments.append(
                {
                    "name": name,
                    "kind": "tap",
                    "t0": down,
                    "t1": t1,
                    "tap": {
                        **tapped(P, box, hold, down_s, near, anywhere),
                        "base": based,
                    },
                }
            )
        self._done(name)

    async def type_name(self, name, fresh=False):
        """`fresh`: a field that took the keyboard as its screen opened (a table's
        link): a touch on blank ground first lets it go, so the touch on the field is
        the one that gives it the keyboard."""
        P = self.P
        key = "name field (fresh)" if fresh else "name field"
        if not self.measuring:
            self.boxes[key] = await P.find(starts("JoinCopy.nameHint"))
        box = self.boxes[key]
        if fresh:
            await P.touch(P.width / 2, 8)
            await asyncio.sleep(0.5)
        # Until the field has the keyboard (set-up, not timed: a touch again if not),
        # and then the field must hold the name: the join screen's name (focused as it
        # opens) was never typed on the headless phone, and its Join was timed as a tap
        # on a button that does nothing.
        touches = 0
        for touches in range(1, 4):  # noqa: B007 (the count is said after the loop)
            await P.touch(box["x"] + box["w"] / 2, box["y"] + box["h"] / 2)
            end = time.monotonic() + 3
            while time.monotonic() < end and not await P.page.evaluate(TYPING):
                await asyncio.sleep(0.1)
            if await P.page.evaluate(TYPING):
                break
        await P.page.keyboard.type(name, delay=60)
        await asyncio.sleep(0.3)
        got = await P.page.evaluate(TYPED)
        if got != name:
            why = (
                f"the name field holds {got!r}, not {name!r}: the next tap would do"
                f" nothing ({touches} touches; {await P.page.evaluate(FIELDS)})"
            )
            if self.measuring:
                raise Lost(f"typing {name}", why)
            raise LookupError(why)

    async def cold(self, name, path, markers):
        P = self.P
        url = self.args.app + path
        await P.page.goto(url, wait_until="commit")
        await P.page.wait_for_function("window.__pf !== undefined")
        if not self.measuring:
            await P.want(markers)
            wall = time.time()
            await P.page.wait_for_selector(
                "flt-semantics-placeholder", state="attached", timeout=90000
            )
            await P.reader_on(markers)
            if await P.seen(90) is None:
                raise LookupError(f"{name}: none of {markers} showed")
            await self.quiet(name=name)
            await self._built()
            await self.record(name, wall, markers)
            await self.note(name)
            self._done(name)
            return
        if P.film:
            P.film.begin(name, "motion")
        await P.screencast(True)
        origin = await P.origin()
        await P.page.wait_for_function("window.__pf.first !== null", timeout=90000)
        first = await P.page.evaluate("window.__pf.first")
        picture = stillness.Picture(P, origin)
        t1, gave_up = await stillness.opened(P, name, picture, first, most=20)
        if gave_up:
            self._gave_up(gave_up)
        ran = await self._built()
        await P.screencast(False)
        steps = [
            (round(t * 1000), s) for t, s in changes(P.shots, origin / 1000) if s > STEP
        ]
        if not steps:
            raise Lost(name, "nothing showed within 90 s of opening it")
        await self.check(name, origin / 1000)
        if not self.plan.wants(name):
            self._done(name)
            return
        loaf = await P.page.evaluate("window.__pf.noLoaf || 'on'")
        note = {"first_frame": round(first), "files": ran["files"], "loaf": loaf}
        self.moments.append(
            {
                "name": name,
                "kind": "transition",
                "t0": 0,
                "t1": t1,
                "content_ms": steps[-1][0],
                "first_change_ms": steps[0][0],
                "steps": steps[:12],
                "note": note,
            }
        )
        self._done(name)

    async def _built(self):
        """What build the phone ran; RuntimeError when the run is to measure another."""
        self.ran = ran = await self.P.page.evaluate(build_ran.RAN)
        why = build_ran.other(ran, self.args.build, self.args.thread)
        if why:
            raise RuntimeError(why)
        return ran

    async def collect(self):
        for m in self.moments:
            ends = [g for g in self.gave_up if g["name"] == m["name"]]
            if ends:
                m["gave_up"] = ends
        self.rec = await self.P.page.evaluate(
            "() => { const R = window.__pf; return {frames: R.frames, loaf: R.loaf, lt: R.lt,"
            " mark: R.mark, markAt: R.markAt, mem: R.mem, owed: window.__pfOwed}; }"
        )
        self.rec["compositor_ms"] = sorted(self.P.compositor_ms)
