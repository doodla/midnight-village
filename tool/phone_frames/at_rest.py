"""What each screen costs while a player only looks at it (`just phone-frames --at-rest`).

Ambient motion plays a short burst, then rests for 8 to 16 s, so the 3 s a run looks at
each screen can miss it. Here the first game is played as ever, and where the script
rests on a screen (script.py) the phone is then left alone for SECONDS more, inside a
Chrome trace of its own. No profiler: only the tasks of the page's main thread. A run
without the option does none of this, and its numbers are its own.

What the main thread did in that time, one task at a time, less the time it stood
blocked on the graphics process (here software; a phone has a chip):

- a frame: a task that runs an animation frame, with what follows it up to the next one
  (the drawing thread's answer, the browser putting the picture up);
- the network's: a task in which a socket's message or a request's answer came in;
- unsorted: the rest (UNSORTED says what a trace cannot tell apart there).

A look has no number, and says why, when the game moved on under it, when Chrome cut its
trace short, or when the trace and the page counted different frames.
"""

import asyncio
import json
import os
import re
import statistics
import sys
import tempfile
from dataclasses import dataclass, field
from pathlib import Path

import build_ran
import script
from app_server import PHONE as NET
from capture import PARTIAL, Capture
from moments import Run
from report import save
from stillness import BEAT

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "chrome_bench"))
from chrome_trace import GPU_WAIT, LAYOUT, PAINT, kind_of

SECONDS = 30
SETTLE = 1  # s between the trace's start and the look: starting it is work of its own
FROM, TO = "at-rest-from", "at-rest-to"
MARK = """name => { performance.mark(name);
  return {frames: window.__pf.frames.length, pictures: window.__pfOwed.drawn}; }"""
CATEGORIES = [
    "devtools.timeline",
    "disabled-by-default-devtools.timeline",
    "blink.user_timing",
    "gpu",
    "__metadata",
]
# Long enough that no stage ends by its clock during a look, on a slowed phone.
LENGTHS = {
    "card_look_seconds": 120,  # the server's longest
    "night_wave_seconds": 240,
    "discussion_seconds": 240,
    "voting_seconds": 240,
}
# Each of these changes what the phone does, or which screens it reaches.
NOT_WITH = ("trace", "film", "moments", "analyse")

FRAME = "FireAnimationFrame"
FOLLOWS = ("HandlePostMessage", "WidgetBase::WillBeginMainFrame")
NETWORK = ("WebSocket", "XHR", "Resource")

UNSORTED = (
    "unsorted: timers (polls, clocks, the end of a rest), garbage collection, the"
    " browser's own tasks, and what the app does later about a message it was sent."
    " The trace does not say which is which"
)
NOTES = (
    "ms/s: main-thread work a second over the look, less the wait on this machine's"
    " software drawing (`waited`). The drawing thread's own work is not in it",
    "a frame drawn because of a message or a clock counts as a frame",
    UNSORTED,
    "the trace slows the phone a little: compare only with another --at-rest run."
    " What a change ADDS is this run less one made before the change",
)
NOT_WATCHED = (
    "01b (scan a code): needs a camera",
    "03b, and the wait after your own Ready, choice or vote: they can stand still,"
    " but the script does not stop there",
    "05: shows only while the phone's own cards load",
)


class NoNumber(Exception):
    """This look cannot be given a number."""


def screen(name):
    """The screen's number in the spec, from the name of a rest of the script."""
    said = name.rsplit(": ", 1)[-1]
    number = re.match(r"\d\d\b", said)
    if number:
        return {"12": "10"}.get(number[0], number[0])
    for start, its in (("night", "06"), ("join", "01")):
        if said.startswith(start):
            return its
    raise LookupError(f"no screen's number is known for the rest {name!r}")


@dataclass
class Task:
    """One task of the page's main thread, in µs, and the names of what ran inside it."""

    start: float
    end: float
    blocked: float = 0
    blocked_to: float = 0
    names: list[str] = field(default_factory=list)


def _tasks(events):
    """The tasks wholly inside the look, and the look's own (start, end)."""
    marks = {
        e["name"]: e
        for e in events
        if e.get("name") in (FROM, TO) and "blink.user_timing" in e.get("cat", "")
    }
    if len(marks) < 2:
        raise NoNumber("the trace does not hold both ends of the look")
    a, b = marks[FROM]["ts"], marks[TO]["ts"]
    page = (marks[FROM]["pid"], marks[FROM]["tid"])
    # What came in from the network is an instant inside its task, not a slice.
    ran = sorted(
        (
            (e["ts"], e["ts"] + e.get("dur", 0), e["name"])
            for e in events
            if e.get("ph") in ("X", "I") and (e.get("pid"), e.get("tid")) == page
        ),
        key=lambda s: (s[0], -s[1]),
    )
    tasks: list[Task] = []
    for start, end, name in ran:
        if not tasks or start >= tasks[-1].end:
            tasks.append(Task(start, end))
        task = tasks[-1]
        task.names.append(name)
        if kind_of(name) == GPU_WAIT and end > task.blocked_to:
            task.blocked += end - max(start, task.blocked_to)
            task.blocked_to = end
    # The two marks' own tasks are the tool's: each is only partly inside.
    return [t for t in tasks if a < t.start and t.end < b], (a, b)


def _longest(starts):
    best, first = (0, 0), 0
    for i, at in enumerate(starts):
        if i and at - starts[i - 1] >= BEAT * 1000:
            first = i
        best = max(best, (at - starts[first], i - first + 1))
    return {"frames": best[1], "seconds": round(best[0] / 1e6, 1)}


def _follows(names):
    """Is this task what a frame before it brings?"""
    return "TimerFire" not in names and any(
        n in FOLLOWS or kind_of(n) in (PAINT, LAYOUT) for n in names
    )


def cost(path):
    if os.path.exists(path + PARTIAL):
        raise NoNumber("Chrome cut the look's trace short")
    with open(path) as f:
        tasks, (a, b) = _tasks(json.load(f)["traceEvents"])
    frames, network, unsorted, waited, callbacks = [], 0, 0, 0, 0
    for task in tasks:
        names, blocked = task.names, task.blocked / 1000
        work = (task.end - task.start) / 1000 - blocked
        waited += blocked
        if FRAME in names:
            callbacks += names.count(FRAME)
            frames.append([task.start, work])
        elif any(n.startswith(NETWORK) for n in names):
            network += work
        elif frames and _follows(names):
            frames[-1][1] += work
        else:
            unsorted += work
    seconds = (b - a) / 1e6
    works = [w for _, w in frames]
    return {
        "seconds": round(seconds, 1),
        "frames": len(frames),
        "callbacks": callbacks,
        "frames_ms_per_s": round(sum(works) / seconds, 1),
        "median_ms": round(statistics.median(works), 1) if works else 0,
        "dearest_ms": round(max(works, default=0), 1),
        "longest_run": _longest([s for s, _ in frames]),
        "network_ms_per_s": round(network / seconds, 1),
        "unsorted_ms_per_s": round(unsorted / seconds, 1),
        "waited_ms_per_s": round(waited / seconds, 1),
        "each": [[round((s - a) / 1000), round(w, 1)] for s, w in frames],
    }


class Resting(Run):
    """The bench's run, with a long look after each of the script's rests."""

    def __init__(self, *args, **kw):
        super().__init__(*args, **kw)
        self.looks = []
        self.token = None
        if self.measuring:
            self.P.page.on("request", self._heard)

    def _heard(self, request):
        self.token = request.headers.get("authorization", self.token)

    @property
    def browser(self):
        return self.P.page.context.browser

    async def stage(self):
        """Where the server says this phone's game is."""
        if not self.token:
            return "no game"
        api, headers = self.args.api.rstrip("/"), {"Authorization": self.token}

        async def get(path):
            r = await self.bots.c.get(f"{api}/api/onuw/{path}", headers=headers)
            if r.status_code != 200:
                raise RuntimeError(f"{path} answered {r.status_code} {r.text[:200]}")
            return r.json()

        game = (await get("me/current-game/")).get("game_id")
        return (await get(f"games/{game}/me/"))["stage"] if game else "no game"

    async def rest(self, name, seconds=3.0):
        await super().rest(name, seconds)
        if not self.measuring:
            return
        row = {"screen": screen(name), "moment": name, "no_number": None}
        try:
            row |= await self._look()
        except NoNumber as why:
            row["no_number"] = str(why)
        self.looks.append(row)
        print(f"[phone-frames] {name}: {row['no_number'] or 'watched'}", flush=True)

    async def _look(self):
        with tempfile.TemporaryDirectory() as folder:
            path = str(Path(folder) / "look.trace.json")
            capture = Capture(self.browser, path, CATEGORIES)
            before = await self.stage()
            await capture.start()
            await asyncio.sleep(SETTLE)
            first = await self.P.page.evaluate(MARK, FROM)
            await asyncio.sleep(SECONDS)
            last = await self.P.page.evaluate(MARK, TO)
            after = await self.stage()
            await capture.stop()
            if before != after:
                raise NoNumber(
                    f"the game cut the look short: it went from {before!r} to {after!r}"
                )
            got = cost(path)
        counted, traced = last["frames"] - first["frames"], got.pop("callbacks")
        if counted != traced:
            raise NoNumber(
                f"the page counted {counted} frames and the trace holds {traced}"
            )
        return got | {"pictures": last["pictures"] - first["pictures"]}


def kind(args):
    """The kind of run `args` ask for; for `--at-rest`, the table's lengths too."""
    if not args.at_rest:
        return Run
    for other in NOT_WITH:
        if getattr(args, other):
            print(
                f"[phone-frames] --at-rest cannot go with --{other}: run them apart",
                file=sys.stderr,
            )
            sys.exit(2)
    args.games = 1
    script.LENGTHS.update(LENGTHS)
    return Resting


COLUMNS = (
    ("frames", lambda r: r["frames"]),
    ("frames ms/s", lambda r: r["frames_ms_per_s"]),
    ("median ms", lambda r: r["median_ms"]),
    ("dearest ms", lambda r: r["dearest_ms"]),
    (
        "longest run",
        lambda r: f"{r['longest_run']['frames']} in {r['longest_run']['seconds']} s",
    ),
    ("network ms/s", lambda r: r["network_ms_per_s"]),
    ("unsorted ms/s", lambda r: r["unsorted_ms_per_s"]),
    ("waited ms/s", lambda r: r["waited_ms_per_s"]),
)


def table(rows):
    wide = max([len(r.get("moment", "")) for r in rows] + [6])
    lines = [f"scr  {'moment':<{wide}}" + "".join(f"{n:>15}" for n, _ in COLUMNS)]
    for r in rows:
        head = f"{r['screen']:<5}{r.get('moment', ''):<{wide}}"
        if r["no_number"]:
            lines.append(f"{head}  NO NUMBER: {r['no_number']}")
        else:
            lines.append(head + "".join(f"{value(r)!s:>15}" for _, value in COLUMNS))
    return "\n".join(lines)


def finish(args, runs, gpu, lost):
    """Prints and keeps what the looks found: the run's exit code."""
    rows = [row for run in runs for row in run.looks]
    ran = next((run.ran for run in runs if run.ran), None)
    print(f"\nEach screen left alone for {SECONDS} s, CPU {args.cpu}x slower\n")
    print(table(rows))
    print("\n" + "\n".join(f"- {n}" for n in NOTES))
    print("Not watched:\n" + "\n".join(f"- {n}" for n in NOT_WATCHED))
    print(f"WebGL: {gpu}\n{build_ran.said(ran)}")
    if args.out:
        save(
            args.out,
            {
                "at_rest": {"seconds": SECONDS, "lengths": LENGTHS},
                "cpu": args.cpu,
                "net": NET,
                "gpu": gpu,
                "ran": ran,
                "seed": args.seed,
                "rows": rows,
                "notes": NOTES,
                "not_watched": NOT_WATCHED,
                "lost": lost,
            },
        )
    if lost:
        print(
            f"\n[phone-frames] NOT WATCHED from {lost['at']!r} on: {lost['why']}",
            file=sys.stderr,
        )
    return 3 if lost or any(r["no_number"] for r in rows) else 0
