"""What a frame's phases cost the page's main thread, from a trace's sampled stacks.

A phase's time is INCLUSIVE: every sample with the phase's function anywhere on its stack,
whatever ran inside it. So phases overlap and never add up: a LayoutBuilder builds inside
layout, text is measured inside layout, torn edges are drawn inside paint.

The names are Flutter's and the app's own, so the build must keep them: the WebAssembly
build does with `--no-strip-wasm` (`PHONE_FRAMES_FLAGS=--no-strip-wasm just phone-frames`),
the JavaScript build shortens them. A name the whole trace never holds is None, never 0:
the build has no names, or the function was renamed.
"""

import bisect
from collections import defaultdict

PHASES = {
    "build": "BuildOwner.buildScope",
    "layout": "PipelineOwner.flushLayout",
    "paint": "PipelineOwner.flushPaint",
    "torn edges": "Deckle",
    "text layout": "TextPainter.layout",
    "picture decoding": "createImageBitmap",
}
OVERLAP = (
    "phases overlap, do not add them up: some of the screen is built inside layout"
    " (LayoutBuilder), text is measured inside layout, torn edges are drawn inside paint"
)
NO_NAMES = (
    "a dash: no function of that name in this trace. A build keeps its names with"
    " PHONE_FRAMES_FLAGS=--no-strip-wasm"
)


def of(label):
    """The phases a function's label opens."""
    return frozenset(p for p, name in PHASES.items() if name in label)


def spent(stacks, a, b):
    """{phase: ms or None} of the main thread's samples in [a, b) (µs). `stacks`:
    sorted (ts, the phases on its stack); each sample has the time until the next one."""
    known = frozenset().union(*(on for _, on in stacks))
    out = defaultdict(float)
    i = bisect.bisect_left(stacks, a, key=lambda s: s[0])
    while i < len(stacks) - 1 and stacks[i][0] < b:
        for phase in stacks[i][1]:
            out[phase] += min(stacks[i + 1][0], b) - stacks[i][0]
        i += 1
    return {p: round(out[p] / 1000) if p in known else None for p in PHASES}


def said(phases):
    return "; ".join(f"{p} {'-' if v is None else v}" for p, v in phases.items())


def ranking(rows):
    """The moments the main thread worked longest in first, as a markdown table."""
    seen = [r for r in rows if not r.get("outside_trace")]
    lines = [
        "| step | all | " + " | ".join(PHASES) + " |",
        "|---" * (len(PHASES) + 2) + "|",
    ]
    for r in sorted(seen, key=lambda r: -r["sampled_ms"]):
        cells = ["-" if v is None else str(v) for v in r["phases_ms"].values()]
        lines.append(f"| {r['name']} | {r['sampled_ms']} | " + " | ".join(cells) + " |")
    lines += ["", f"ms of the main thread, sampled; {OVERLAP}."]
    if any(None in r["phases_ms"].values() for r in seen):
        lines.append(NO_NAMES + ".")
    return "\n".join(lines)
