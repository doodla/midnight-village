"""Two builds beside each other in the hill's words (`just hill --sides A B`): the
arithmetic, no browser.

A is what there is, B the change. The rule (the score's own): better only when the two
ranges do not touch on the measure named before the run, and nothing else judged got
worse by the same reading. Judged is what holds on any machine: the page's own work and
what a frame holds. Told, never judged: what this machine's drawing decides (it has no
graphics chip), so the gaps, the touch, the share on time, and the repaints too: a
faster drawing shows more pictures of the same move.
"""

import hill_score as hill

LEAST = 5  # games a side: fewer are told, not judged

# {figure: (in words, does it carry over to a phone)}. All of them: less is better.
SHARE = "as a share"  # a phone's milliseconds are its own, the ratio holds
JUDGED = {
    "work_ms": ("page's own work ms", SHARE),
    "longest_ms": ("its longest piece ms", SHARE),
    "decoded": ("pictures decoded in a move", "yes"),
    "layers": ("layers, heaviest frame", "yes"),
    "strokes": ("strokes, heaviest frame", "yes"),
    "clips": ("clips, heaviest frame", "yes"),
    "pictures": ("pictures, heaviest frame", "yes"),
    "draws": ("draws, heaviest frame", "yes"),
    "uploaded_mb": ("textures sent in a move MB", "yes"),
}
TOLD = {
    "work_each_ms": ("page's own work a picture ms", SHARE),
    "handed_ms": ("touch to picture handed over ms", SHARE),
    "tap_ms": ("quick tap to the next picture, median of ten ms", "no"),
    "tap_worst_ms": ("quick tap to the next picture, worst of ten ms", "no"),
    "repaints": ("pictures shown", "no"),
    "gap_ms": ("longest gap ms", "no"),
    "touch_ms": ("touch to first change ms", "no"),
    "on_time": ("on time %", "no"),
}
WORDS = JUDGED | TOLD
MORE_IS_BETTER = {"on_time"}
# Faster drawing shows more pictures in the same move, and each costs the page work: the
# number itself is neither good nor bad (hence the work a picture beside the total).
NEITHER = {"repaints"}


def order(games):
    """A B B A A B ...: a drift over the hour falls on both sides alike."""
    out = []
    for i in range(games):
        out += ["A", "B"] if i % 2 == 0 else ["B", "A"]
    return out


def reading(figure, a, b):
    """'better', 'worse' or 'no difference' of B's range against A's (of NEITHER: 'more',
    'fewer'); '-': no number."""
    if not a or not b:
        return "-"
    if not hill.apart(a, b):
        return "no difference"
    lower = b["high"] < a["low"]
    if figure in NEITHER:
        return "fewer" if lower else "more"
    return "better" if lower != (figure in MORE_IS_BETTER) else "worse"


def figures(games, counting):
    """{moment: {figure: its range}} of a side: `games` as hill_score.game_of gives
    them, `counting` one {moment: {layers, strokes, ..., uploaded_mb}} a counting game."""
    out = {}
    for name in games[0]:
        if name == "friends sit down":
            continue
        each = [
            {**g[name], "work_each_ms": round(g[name]["work_ms"] / g[name]["repaints"], 1)}
            if g[name]["repaints"]
            else g[name]
            for g in games
        ]  # fmt: skip
        counted = [c[name] for c in counting if c.get(name)]
        out[name] = {
            k: hill.spread([x.get(k) for x in (each if k in each[0] else counted)])
            for k in WORDS
        }
    return out


def compared(a, b):
    """[(moment, figure, A's range, B's, the reading)], as both sides have them."""
    return [
        (name, k, a[name][k], b[name][k], reading(k, a[name][k], b[name][k]))
        for name in a
        if name in b
        for k in WORDS
        if a[name][k] or b[name][k]
    ]


def verdict(rows, named, games):
    """{moment: what B is there}, by the rule, on the measure `named` before the run."""
    worse = [(m, WORDS[k][0]) for m, k, _, _, r in rows if k in JUDGED and r == "worse"]
    out = {}
    for m, k, _, _, r in rows:
        if k != named:
            continue
        here = [w for at, w in worse if at == m]
        away = [f"{w} at {at}" for at, w in worse if at != m]
        if min(games) < LEAST:
            out[m] = f"not judged: {min(games)} games a side, the rule asks {LEAST}"
        elif here:
            out[m] = "worse: " + ", ".join(here)
        elif r == "better":
            out[m] = f"no step: better here, worse {'; '.join(away)}" if away else r
        else:
            out[m] = "no difference"
    return out


def cell(s):
    if not s:
        return "-"
    return f"{s['median']:.4g} ({s['low']:.4g}-{s['high']:.4g})"


def text(table, rows, named, games):
    """The two sides as a person reads them."""
    head = ["moment", "figure", "carries to a phone", "A", "B", "B is"]
    lines = [
        f"{table}: {games[0]} games of A, {games[1]} of B, played in turns; the median"
        f" (lowest-highest). Judged on {WORDS[named][0]}, named before the run",
        "| " + " | ".join(head) + " |",
        "|---" * len(head) + "|",
    ]
    same = {}
    for m, k, a, b, r in rows:
        words, carries = WORDS[k]
        if a == b and a["low"] == a["high"]:
            same.setdefault(m, []).append(f"{words} {a['median']:g}")
            continue
        says = r if k in JUDGED else f"told: {r}"
        lines.append(f"| {m} | {words} | {carries} | {cell(a)} | {cell(b)} | {says} |")
    lines += [f"the same on both, {m}: {', '.join(what)}" for m, what in same.items()]
    lines += [f"{m}, B against A: {v}" for m, v in verdict(rows, named, games).items()]
    return "\n".join(lines)
