"""`just deal-effects [--guest] [--dpr 1]`: which graphics programs the deal needs, and
which of them the table already had built.

A browser builds a graphics program the first time something is drawn with it, and the
picture waits for it. The app draws a few moments of the deal off the page while the
table stands still (frontend/lib/features/game/presentation/shell/deal_ahead.dart), so
the deal finds them built. This plays phone-frames' game to the deal, notes which
programs drew each picture (programs_worker.js), and prints the deal's programs built
too late with and without what the table draws ahead. Run it when the deal, the table or 04 is drawn
another way, and after a Flutter upgrade. The deal waits until the table has drawn all it
draws ahead: a host who starts sooner finds fewer programs built.

Exit 0: the deal built none. 1: programs are missing (named). 2 or 3: not played. The
pictures drawn ahead are counted, and those that gave the deal a program named.

run.sh starts it, with the build players get. With `--out f.json` all it noted is in
f.programs.json. Not in the required checks: it needs Chrome and a web build.
"""

import asyncio
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
DEAL = {"host": "deal -> 04", "guest": "the host deals -> 04"}
# Longer than the still second the app waits for before it draws.
QUIET_MS = 3000

# What a program is, as far as its text tells: (the word, what is in the text).
SHAPES = (
    ("rounded box", "radii_selector"),
    ("circle", "inCircleEdge"),
    ("ellipse", "inEllipseOffsets0"),
    ("curve", "inQuadEdge"),
    ("letters", "inTextureCoords"),
    ("leaning box", "in vec3 position;"),
    ("soft-edged box", "overage"),
    ("box", "in vec2 position;"),
)
PAINTS = (
    ("gradient", r"uscale|leftBorderColor|ustart"),
    ("picture", "uniform sampler2D"),
    ("blur", "ukernel|uoffsetsAndKernel"),
    ("cut by edges", "uedgeArray"),
    ("cut by a rounded box", "uinnerRect"),
    ("cut by a circle", "ucircle"),
)


def kind(program):
    text = program["text"]
    shape = next((word for word, mark in SHAPES if mark in text), "other shape")
    paint = [word for word, mark in PAINTS if re.search(mark, text)]
    return ", ".join([shape, *(paint or ["colour"]), f"blend {program['blend']}"])


def read(told, dealt, ended=float("inf")):
    """The deal's programs, from what the drawing thread told and when the deal began
    and ended: `need`, those of them `had` anyway (the page had drawn with them), `late`
    (built in the deal), and for each picture drawn ahead what it `adds` (needed, not had,
    not in a picture before it)."""
    before = [p for p in told["pictures"] if p["at"] < dealt]
    deal = [p for p in told["pictures"] if p["page"] and dealt <= p["at"] < ended]
    need = {n for p in deal for n in p["used"]}
    had = need & {n for p in before if p["page"] for n in p["used"]}
    late = {n for p in deal for n in p["made"]}
    adds, seen = [], set(had)
    for p in before:
        if not p["page"]:
            adds.append(sorted(need & set(p["used"]) - seen))
            seen |= set(p["used"])
    return {
        "need": sorted(need),
        "had": sorted(had),
        "late": sorted(late),
        "late_ms": sum(p["ms"] for p in deal if p["made"]),
        "adds": adds,
    }


def said(told, found):
    """(what to print, the exit code)."""
    programs, late = told["programs"], found["late"]
    without = len(found["need"]) - len(found["had"])
    lines = [
        f"[deal-effects] the deal draws with {len(found['need'])} graphics programs;"
        f" {len(found['had'])} were built by the pages before it",
        f"  built in the deal: {len(late)} ({found['late_ms']:.0f} ms in those pictures'"
        f" graphics calls); without what was drawn ahead: {without}",
    ]
    lines += [f"    missing: {kind(programs[n])}" for n in late]
    gave = [(i, added) for i, added in enumerate(found["adds"], 1) if added]
    lines.append(
        f"  drawn ahead: {len(found['adds'])} pictures, {len(gave)} with what the deal needs"
    )
    for i, added in gave:
        lines += [f"    picture {i}: {kind(programs[n])}" for n in added]
    return "\n".join(lines), int(bool(late))


def after_quiet(act, quiet, deal):
    """`act` (a run's `tap` or `event`), which for the deal first awaits `quiet`."""

    async def acting(name, *args, **kwargs):
        if deal in name:
            await quiet()
        return await act(name, *args, **kwargs)

    return acting


def watch(phone_frames, result, deal):
    """phone_frames' phone, its drawing thread watched; `result` gets what it told."""
    phone, leg = phone_frames.phone, phone_frames.leg
    page = (HERE / "programs_page.js").read_text()
    worker = (HERE / "programs_worker.js").read_text()

    async def watched(browser, args, measuring, film=None):
        ctx, P = await phone(browser, args, measuring, film)
        if measuring:
            start = page[page.index("(watch)") :].strip()
            await P.page.add_init_script(f"({start})({json.dumps(worker)})")
        return ctx, P

    async def told(run, ctx, play_it):
        close = ctx.close

        async def closing():
            if run.measuring and run.moments:
                origin = await run.P.page.evaluate("performance.timeOrigin")
                result["moments"] = [[m["name"], m["t0"] + origin] for m in run.moments]
                for w in run.P.page.workers:
                    ask = w.evaluate("self.__pfTold ? self.__pfTold() : null")
                    result["told"] = result.get("told") or await asyncio.wait_for(
                        ask, 30
                    )
            await close()

        async def quiet():
            for w in run.P.page.workers:
                ask = w.evaluate(f"self.__pfQuiet ? self.__pfQuiet({QUIET_MS}) : null")
                await asyncio.wait_for(ask, 60)

        if run.measuring:
            run.tap = after_quiet(run.tap, quiet, deal)
            run.event = after_quiet(run.event, quiet, deal)
        ctx.close = closing
        return await leg(run, ctx, play_it)

    phone_frames.phone, phone_frames.leg = watched, told


def main():
    import phone_frames  # its packages are run.sh's

    sys.argv.remove("--deal-effects")
    deal = DEAL["guest" if "--guest" in sys.argv else "host"]
    sys.argv[1:1] = ["--moments", deal, "--games", "1", "--cpu", "1"]
    result = {}
    watch(phone_frames, result, deal)
    try:
        phone_frames.main()
    except SystemExit as e:
        if e.code:
            raise
    told = result.get("told")
    at = next((t for name, t in result.get("moments", []) if deal in name), None)
    if not told or at is None:
        print("[deal-effects] the drawing thread told nothing", file=sys.stderr)
        sys.exit(2)
    if "--out" in sys.argv:
        out = Path(sys.argv[sys.argv.index("--out") + 1])
        out.with_suffix(".programs.json").write_text(json.dumps(result))
    words, code = said(told, read(told, at))
    print(words)
    sys.exit(code)


if __name__ == "__main__":
    main()
