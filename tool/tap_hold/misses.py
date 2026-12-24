"""The end of a tap-hold run: its verdicts, and for a failed one what each missed touch
was (told beside one of its row that went right) and a folder with every touch
(`touches.json`) and a picture of the screen after each miss. The folder's path is the
last line. A game that stopped early is judged on the touches it had: 1 when one missed,
else 2.

The picture is taken once the touch has settled, so it shows no face that was up only
while the finger was down: a picture during a touch is page work that changes it.
"""

import itertools
import json
import sys
import tempfile
import traceback
from pathlib import Path

from parts import PARTS

FIELDS = ("part", "cpu", "busy", "kind", "ms", "measured", "hold", "tapped", "held")


class Kept:
    """What a run keeps while it plays, whether or not it reaches its end."""

    def __init__(self):
        self.results = []  # as `Toucher.part` adds them
        self.judged = None  # only the first so many are judged (None: all)
        self.made = None

    def folder(self):
        self.made = self.made or Path(tempfile.mkdtemp(prefix="tap-hold-failed-"))
        return self.made

    async def picture(self, page):
        """The screen as it is now: its file's name, or why there is none."""
        name = f"touch-{len(self.results)}.png"
        try:
            shot = await page.screenshot(scale="css", type="png", timeout=5000)
            (self.folder() / name).write_bytes(shot)
        except Exception as e:  # noqa: BLE001 (evidence only: never a verdict)
            return f"none ({str(e)[:80]})"
        return name

    def write(self):
        touches = [
            dict(zip(FIELDS, r[:9], strict=True), **r[9], judged=n < self.counted())
            for n, r in enumerate(self.results)
        ]
        (self.folder() / "touches.json").write_text(json.dumps(touches, indent=1))
        return self.folder()

    def counted(self):
        return len(self.results) if self.judged is None else self.judged


def wrong(touch):
    """What a touch did wrong, as `check.verdicts` judges it; "": nothing."""
    name, kind, tapped, held = touch[0], touch[3], touch[7], touch[8]
    if kind == "long":
        return "" if held else "did not hold"
    if not under(touch):
        return ""
    if held:
        return "started the hold"
    part = next(p for p in PARTS if p.name == name)
    return "did nothing" if part.tap and not tapped else ""


def under(touch):
    return touch[5] is not None and touch[5] < touch[6]


def lift(timing):
    """When the lift reached the page: ms after it was made (its own time, set
    right by the landing, which reached a free page at once), and after the busy
    spell ended, and the frames the app began between the spell's end (or the
    lift's own time) and it."""
    if not timing["up"] or not timing["down"]:
        return {}
    (dstamp, dcame), (stamp, came) = timing["down"][0], timing["up"][0]
    made = stamp + (dcame - dstamp)
    out = {"late": round(came - made)}
    since = made
    if timing["spell"]:
        since = timing["spell"][1]
        out["after_spell"] = round(came - since)
    out["frames"] = sum(1 for f in timing["frames"] if since <= f < came)
    return out


def nth(n):
    last = 0 if n % 100 // 10 == 1 else n % 10
    return f"{n}{ {1: 'st', 2: 'nd', 3: 'rd'}.get(last, 'th') }"


def events(timing):
    """Every landing, lift and cancel the page got, in ms after the first landing
    where there is not exactly the one."""
    start = timing["downs"][0][0] if timing["downs"] else None
    out = []
    for word, came in (
        ("down", timing["downs"]),
        ("up", timing["ups"]),
        ("cancel", timing["cancels"]),
    ):
        said = f"{len(came)} {word}{'' if len(came) == 1 else 's'}"
        if start is not None and came and (len(came) > 1 or word == "cancel"):
            said += f" ({', '.join(str(round(t[0] - start)) for t in came)} ms)"
        out.append(said)
    return ", ".join(out)


def frames(timing):
    if not timing["downs"] or not timing["ups"]:
        return "no frames counted: the page got no landing and lift"
    (dstamp, down), (ustamp, up) = timing["downs"][0], timing["ups"][0]
    drawn = [f for f in timing["frames"] if down <= f < up]
    marks = [down, *drawn, up]
    gap = max(b - a for a, b in itertools.pairwise(marks))
    return (
        f"{len(drawn)} frames begun from landing to lift, longest gap {gap:.0f} ms"
        f" (they reached the page {down - dstamp:.0f} and {up - ustamp:.0f} ms late)"
    )


def told(touch, n, of, what):
    timing = touch[9]
    downs, came, box = timing["downs"], timing["came"], timing["box"]
    since = (
        f"{(downs[0][0] - came) / 1000:.1f} s after the screen came"
        if downs and came is not None
        else "when after the screen came is not known"
    )
    said = [" ".join(s.split())[:60] for s in dict.fromkeys(timing["shown"])]
    more = f" and {len(said) - 8} more" if len(said) > 8 else ""
    words = ", ".join(f'"{s}"' for s in said[:8]) + more
    after = timing["after"]
    if after is None:
        now = "not on the screen"
    else:
        now = "the same" if place(after) == place(box) else place(after)
    out = [
        f"{nth(n)} of {of}, {what}: {since}",
        "measured " + ("nothing" if touch[5] is None else f"{touch[5]} ms"),
        frames(timing),
        events(timing),
        f"the semantics said {words or 'nothing new'}",
        f"sent to {','.join(str(round(v)) for v in timing['sent'])} in {place(box)};"
        f" the part after it: {now}",
    ]
    if "picture" in timing:
        out.append(f"picture after it: {timing['picture']}")
    return "; ".join(out)


def place(box):
    x, y, w, h = (round(box[k]) for k in "xywh")
    return f"{w}x{h} at {x},{y}"


def explain(results):
    """For each row that failed: its missed touches, then one that went right."""
    rows, lines = {}, []
    for r in results:
        rows.setdefault((*r[:5], r[6]), []).append(r)
    for (name, cpu, busy, kind, ms, _), row in rows.items():
        whats = [wrong(r) for r in row]
        if kind == "quick" and not any(under(r) for r in row):
            whats = ["was not under the hold"] * len(row)
        if not any(whats):
            continue
        lines.append(f"[tap-hold] {name} at {cpu:g}x, busy {busy}, {kind} {ms} ms:")
        lines += [
            "[tap-hold]   " + told(r, n, len(row), what)
            for n, (r, what) in enumerate(zip(row, whats, strict=True), 1)
            if what
        ]
        right = [
            n
            for n, (r, what) in enumerate(zip(row, whats, strict=True))
            if not what and (kind == "long" or under(r))
        ]
        lines.append(
            "[tap-hold]   "
            + (
                told(row[right[0]], right[0] + 1, len(row), "as it should (to compare)")
                if right
                else "no touch of this row did as it should: none to compare with"
            )
        )
    return lines


def end(kept, verdicts, seconds, stopped):
    """Prints how the run went (`stopped`: the error that ended the game early);
    the check's exit code."""
    if not kept.results and stopped is None:
        stopped = LookupError("no part was touched, so nothing was checked")
    judged = kept.results[: kept.counted()]
    lines, bad = verdicts(judged)
    if kept.results:
        print(
            *lines,
            f"[tap-hold] {len(kept.results)} touches in {seconds:.0f} s",
            sep="\n",
        )
    print(*(f"[tap-hold] FAIL {b}\n" for b in bad), sep="", end="")
    print(*(f"{line}\n" for line in explain(judged)), sep="", end="", flush=True)
    if stopped is not None:
        if not isinstance(stopped, (LookupError, RuntimeError)):
            traceback.print_exception(stopped)
        print(
            f"[tap-hold] the game could not be played: {stopped}",
            file=sys.stderr,
            flush=True,
        )
    if kept.results and (bad or stopped is not None):
        print("[tap-hold] every touch (touches.json), and the screen after each miss:")
        print(kept.write(), flush=True)
    return 1 if bad else 2 if stopped is not None else 0
