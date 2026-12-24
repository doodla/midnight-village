"""When a wait for the phone's screen may end, and what it says when it gave up.

- A step inside the game ends at a gap: no frame for a moment (page_probe.STILL).
- An opening ends at its last change (`opened`). Its two screens never leave a gap: their
  text field has the keyboard as it opens, and its caret asks for a frame every 0.5 s. So
  the frames that are only such a beat (BEAT apart, none over BUSY) do not hold it: it is
  over when for REST the app drew only a beat, the picture did not change, no picture was
  owed and no request of any kind was under way. The REST it took to know is not the
  moment's: the moment ends at the last working frame or the last change, the later one.
- A wait that gave up has no end of its own: it is printed and kept with the moment.
"""

import asyncio
import time

from page_probe import changes

BEAT = 400  # ms: frames further apart than this are a caret or a clock, not a motion
BUSY = 50  # ms: a frame this long is work, however lonely
REST = 2000  # ms of beat alone. The longest pause seen inside an opening: 1.8 s

STATE = """() => { const D = window.__pfOwed;
  return {now: performance.now(), owed: D ? D.asked - D.drawn : 0,
          frames: window.__pf.frames.slice(-200)}; }"""


def worked(frames):
    """The page time (ms) the last working frame ended, or 0. `frames`: page_probe's."""
    last, before = 0, None
    for start, own, whole in frames:
        long = max(own, whole)
        if long > BUSY or (before is not None and start - before < BEAT):
            last = start + long
        before = start
    return last


def gave_up(name, most, state, requests):
    last = state["frames"][-1][0] if state["frames"] else None
    return {
        "name": name,
        "after_s": most,
        "owed": state["owed"],
        "requests": requests,
        "last_frame_ms": None if last is None else round(state["now"] - last),
    }


def said(g):
    last = g["last_frame_ms"]
    return (
        f"the wait for a still screen gave up after {g['after_s']:g} s"
        f" ({g['owed']} picture(s) owed, {g['requests']} request(s) under way, last"
        f" frame {'never' if last is None else f'{last} ms before'}): this is not its end"
    )


class Picture:
    """When the picture last changed (page ms, or 0), each screencast frame looked at once.
    A caret is under what `page_probe.changes` counts."""

    def __init__(self, P, origin):
        self.P, self.origin, self.seen, self.last = P, origin, origin / 1000, 0

    def changed(self):
        shots = self.P.shots
        steps = changes(shots, self.seen, width=self.P.width)
        if steps:
            self.last = (self.seen + steps[-1][0]) * 1000 - self.origin
        if len(shots) > 1:
            self.seen = max(t for t, _ in shots)
        return self.last


async def opened(P, name, picture, first, most):
    """Until an opening is over: (its end in page ms, None), or (now, its gave_up fields)
    after `most` s. `first`: the page ms of the app's first frame."""
    end = time.monotonic() + most
    while True:
        state = await P.page.evaluate(STATE)
        last = max(first, worked(state["frames"]), picture.changed())
        under_way = len(P.loading)
        if not state["owed"] and not under_way and state["now"] - last >= REST:
            return last, None
        if time.monotonic() >= end:
            return state["now"], gave_up(name, most, state, under_way)
        await asyncio.sleep(0.25)
