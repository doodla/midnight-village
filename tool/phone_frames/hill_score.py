"""A game's feel in the hill's words (`just hill`): the arithmetic, no browser.

The score's moments and the bench's steps in each (`MOMENTS`), and what is said of
one: pictures on time, the longest gap between two, a touch to its first change.

What moves. The app moves from the moment it asks the browser for a frame while it stood
still, to its last picture with no further frame asked for within STILL ms (as the page a
real phone opens counts it: frontend/tool/phone_truth). A stretch of under MOTION
pictures is a change, not a motion (a clock's tick): only the touch counts it. Beats and
gaps are counted inside stretches, the first gap from the stretch's start.
A picture's time is when the drawing thread hands it back; the glass comes later.

A gap told apart (`split`), along what the late picture waited for: the page's own work
before it handed the picture over, then its drawing (it includes a queue behind the one
before), and the rest, waiting for the browser's next beat or for news.
"""

import statistics

BEAT = 1000 / 60
STILL = 35  # ms
MOTION = 3  # pictures

# (the score's moment, in words, the parts of the bench's step names in it)
MOMENTS = [
    ("arrive", "the table opens", ["Start a table -> 02", "02 table, alone"]),
    ("set-up", "ten quick taps on roles", ["03 ten quick taps"]),
    ("card", "dealt, held, Ready", ["Start the game -> deal", ": 04 your card", ": 04 hold", ": 04 Ready"]),
    ("night pick", "night opens, two picks, Swap", [": 04 -> night", ": night Troublemaker", ": night pick", ": night Swap"]),
    ("dawn", "night to talk", ["touch the result away", ": night -> talk"]),
    ("talk", "the talk, My night held, Ready to vote", [": 08 talk", ": 08 hold", ": 08 Ready"]),
    ("vote", "talk to vote, a name, Vote", [": 08 -> 09", ": 09 vote", ": 09 pick", ": 09 Vote for"]),
    ("reveal", "the end board arrives", [": 09 -> end board"]),
    ("end", "the end board, Play again", [": 12 end board", "Play again -> 02", "02 table again"]),
]  # fmt: skip
# Played, and shown beside: opening the app (its own figure) and friends sitting down.
BESIDE = ["first screen", " seated", " joins (socket)", "number of seats",
          "03 set-up", "Done -> 02"]  # fmt: skip
# A moment only one table has; the others are played and scored without it.
ONLY_AT = {"set-up": "eight"}
# What a game played twice on one page has only the first time (hill_twice.py).
ONCE = ("arrive", "set-up")

MEASURES = ("on_time", "gap_ms", "touch_ms")
BESIDES = ("gap_work", "gap_drawing", "gap_waiting", "handed_ms", "work_ms",
           "longest_ms", "repaints", "decoded", "decoded_mb", "tap_ms",
           "tap_worst_ms")  # fmt: skip


class NoNumber(Exception):
    """This game cannot be given a number."""


def names(parts, step):
    return any(p in step for p in parts)


def place(step):
    """The score's moment a step of the bench is in; None: beside it."""
    if names(BESIDE, step):
        return None
    for name, _, parts in MOMENTS:
        if names(parts, step):
            return name
    raise NoNumber(f"{step!r} is in no moment of the score: add it to MOMENTS")


def joined(spans, slack=0.0):
    """Spans that touch (or come within `slack`) as one, in order."""
    out = []
    for a, b in sorted(spans):
        if out and a <= out[-1][1] + slack:
            out[-1][1] = max(out[-1][1], b)
        else:
            out.append([a, b])
    return [tuple(s) for s in out]


def inside(spans, a, b):
    return sum(max(0, min(b, y) - max(a, x)) for x, y in spans)


def busy(page):
    """When the page's own thread worked: every frame, and every task over 50 ms."""
    frames = [(f[0], f[0] + max(f[1], f[2])) for f in page["frames"]]
    return joined(frames + [(t, t + d) for t, d in page["lt"]])


def stretches(page):
    """When the app moved: [(from its first ask, to its last picture)]."""
    H = page["hill"]
    drawn = sorted(H["drawn"])
    spans = list(zip(H["posts"], drawn, strict=False))
    # An ask is over when its frame has run (one frame answers every ask before it).
    starts, i = sorted(f[0] for f in page["frames"]), 0
    for ask in sorted(H["asks"]):
        while i < len(starts) and starts[i] < ask:
            i += 1
        if i < len(starts):
            spans.append((ask, starts[i]))
    spans += [(f[0], f[0] + f[1]) for f in page["frames"]]
    out = []
    for a, b in joined(spans, STILL):
        shown = [d for d in drawn if a < d <= b]
        if len(shown) >= MOTION:
            out.append((a, shown[-1]))
    return out


def split(a, b, posted, busy):
    handed = min(max(a, posted), b)
    work = inside(busy, a, handed)
    return {
        "work": round(work),
        "drawing": round(b - handed),
        "waiting": round(handed - a - work),
    }


def longest(page, t0, t1):
    """The page's longest single piece of work that touches t0 to t1: (ms, its start)."""
    pieces = [(f[0], max(f[1], f[2])) for f in page["frames"]] + page["lt"]
    return max(((d, t) for t, d in pieces if t < t1 and t + d > t0), default=(0, t0))


def next_pictures(drawn, downs):
    """From each finger to the first picture after it, whatever it shows (ms); None when
    a finger has none."""
    waits = [min((d - t for d in drawn if d > t), default=None) for t in downs]
    return None if None in waits else waits


def moment_of(page, steps):
    """One of the score's moments: the figures of its steps together."""
    H, own, moves = page["hill"], busy(page), stretches(page)
    pictures = list(zip(H["posts"], sorted(H["drawn"]), strict=False))
    got = {"shown": 0, "missed": 0, "gap_ms": None, "gap_at": None, "repaints": 0,
           "work_ms": 0, "longest_ms": 0, "touch_ms": None, "touch_at": None,
           "handed_ms": None, "decoded": 0, "decoded_mb": 0.0,
           "gap_work": None, "gap_drawing": None, "gap_waiting": None,
           "tap_ms": None, "tap_worst_ms": None, "decks_off": None}  # fmt: skip
    for step in steps:
        t0, t1 = step["t0"], step["t1"]
        got["repaints"] += sum(t0 < d <= t1 for _, d in pictures)
        got["work_ms"] += inside(own, t0, t1)
        got["longest_ms"] = max(got["longest_ms"], longest(page, t0, t1)[0])
        for a, b in moves:
            last, end = max(a, t0), min(b, t1)
            if last >= end:
                continue
            for from_, to, w, h in H["decodes"] or []:
                if from_ < end and to > last:
                    got["decoded"] += 1
                    got["decoded_mb"] += w * h * 4 / 1e6
            for posted, d in pictures:
                if not last < d <= end:
                    continue
                gap = d - last
                beats = round(gap / BEAT)
                got["shown"] += beats > 0
                got["missed"] += max(0, beats - 1)
                if got["gap_ms"] is None or gap > got["gap_ms"]:
                    parts = split(last, d, posted, own)
                    got.update({f"gap_{k}": v for k, v in parts.items()})
                    got.update(gap_ms=gap, gap_at=step["name"])
                last = d
        if step.get("downs"):
            waits = next_pictures([d for _, d in pictures], step["downs"])
            if waits:
                got.update(tap_ms=statistics.median(waits), tap_worst_ms=max(waits))
            got["decks_off"] = int(not step["same_deck"])
        tap = step.get("tap")
        if tap:
            first = tap["first_ms"]
            first = tap["first_anywhere_ms"] if first is None else first
            if first is not None and first > (got["touch_ms"] or -1):
                handed = min((d - t0 for _, d in pictures if d > t0), default=None)
                got.update(touch_ms=first, touch_at=step["name"], handed_ms=handed)
    beats = got["shown"] + got["missed"]
    got["on_time"] = round(100 * got["shown"] / beats, 1) if beats else None
    return {k: round(v, 1) if isinstance(v, float) else v for k, v in got.items()}


def wanted(said, table):
    """The score's moments at `table` named in `said` ("card,night pick"; "" all of
    them); a word that names none is a LookupError."""
    every = [n for n, _, _ in MOMENTS if ONLY_AT.get(n, table) == table]
    words = [w.strip() for w in said.split(",") if w.strip()]
    for w in words:
        if w not in every:
            only = f" ({w}: only at --tables {ONLY_AT[w]})" if w in ONLY_AT else ""
            raise LookupError(
                f"no moment at {table} is named {w!r}{only}: {', '.join(every)}"
            )
    return [n for n in every if n in words or not words]


def proved(game):
    """Raises NoNumber unless this game was played whole on the build players get."""
    ran, lost = game.get("ran"), game.get("lost")
    if lost:
        raise NoNumber(f"lost at {lost['at']!r}: {lost['why']}")
    if not ran:
        raise NoNumber("no opening said which build ran")
    if ran["build"] != "wasm" or not ran["own_thread"] or not ran["isolated"]:
        raise NoNumber(f"not the build players get in Chrome: {ran}")


def moments_of(game, nth):
    """{the score's moment: its steps} the first or the second time it was played."""
    steps = {}
    for step in game["runs"][0]["moments"]:
        if step["name"].startswith("g2 ") == (nth == 2):
            steps.setdefault(place(step["name"]), []).append(step)
    asked = wanted(game.get("moments", ""), game.get("table"))
    asked = [n for n in asked if nth == 1 or n not in ONCE]
    missing = [name for name in asked if name not in steps]
    if missing:
        raise NoNumber(f"not played: {', '.join(missing)}")
    return {name: steps[name] for name in asked}


def game_of(game, nth=1):
    """{the score's moment: its figures} of one game (hill_game.py's file). `nth` 2: of
    the second game on its page."""
    proved(game)
    page = game["runs"][0]["rec"]
    H = page["hill"]
    if abs(len(H["posts"]) - len(H["drawn"])) > 1:
        raise NoNumber(f"{len(H['posts'])} pictures asked, {len(H['drawn'])} drawn")
    got = {name: moment_of(page, s) for name, s in moments_of(game, nth).items()}
    if nth == 1:
        joins = [
            s for s in game["runs"][0]["moments"] if " joins (socket)" in s["name"]
        ]
        got["friends sit down"] = moment_of(page, joins)
    return got


def spread(values):
    known = sorted(v for v in values if v is not None)
    if not known:
        return None
    middle = round(statistics.median(known), 1)
    return {"median": middle, "low": known[0], "high": known[-1], "n": len(known)}


def table_of(games):
    """{moment: {figure: its median and range}} of a table size's games."""
    return {
        name: {k: spread([g[name][k] for g in games]) for k in MEASURES + BESIDES}
        | {at: most_often(g[name][at] for g in games) for at in ("gap_at", "touch_at")}
        | {"decks_off": total(g[name]["decks_off"] for g in games)}
        for name in games[0]
    }


def total(counts):
    known = [n for n in counts if n is not None]
    return sum(known) if known else None


def most_often(names):
    known = [n for n in names if n]
    return max(known, key=known.count) if known else None


def worst_first(table):
    """The moments, the worst first: longest gap, then touch, then on time."""

    def bad(name):
        gap, touch, share = (table[name][k] for k in ("gap_ms", "touch_ms", "on_time"))
        return (
            -(gap["median"] if gap else -1),
            -(touch["median"] if touch else -1),
            share["median"] if share else 101,
        )

    return sorted(table, key=bad)


def apart(one, other):
    """Do two sides' ranges not touch? Only then is one better."""
    return one["high"] < other["low"] or other["high"] < one["low"]


def heaviest(drawn, steps):
    """The frame with the most draws in these steps of a counting game."""
    frames = [c for t, c in drawn if any(s["t0"] < t <= s["t1"] for s in steps)]
    return max(frames, key=lambda c: c["draws"], default=None)


def uploaded(ups, page, steps):
    """Bytes of textures handed over in these steps while something moved."""
    moves = stretches(page)
    return sum(
        n
        for t, n in ups
        if any(s["t0"] < t <= s["t1"] for s in steps)
        and any(a <= t <= b for a, b in moves)
    )


def text(size, table, games):
    """The table a person reads."""

    def cell(s, unit=""):
        if not s:
            return "-"
        low, high = (f"{s[k]:.0f}" for k in ("low", "high"))
        return f"{s['median']:.0f}{unit} ({low}-{high})"

    head = ["moment", "longest gap ms", "of it work/drawing/wait", "touch ms",
            "on time %", "work ms", "longest piece ms", "repaints", "decoded"]  # fmt: skip
    # Its milliseconds are this machine's: the share between two builds holds.
    phone = ["carries to a phone", "no", "work: as a share", "no", "no", "as a share",
             "as a share", "no", "yes"]  # fmt: skip
    rows = [head, ["---"] * len(head), phone]
    scored = {n: t for n, t in table.items() if n != "friends sit down"}
    for name in [*worst_first(scored), *(set(table) - set(scored))]:
        t = table[name]
        parts = [t[f"gap_{k}"] for k in ("work", "drawing", "waiting")]
        rows.append(
            [name if name in scored else f"{name} (not scored)", cell(t["gap_ms"]),
             "/".join(f"{p['median']:.0f}" if p else "-" for p in parts),
             cell(t["touch_ms"]), cell(t["on_time"]), cell(t["work_ms"]),
             cell(t["longest_ms"]), cell(t["repaints"]), cell(t["decoded"])]
        )  # fmt: skip
    lines = ["| " + " | ".join(r) + " |" for r in rows]
    for name, t in table.items():
        if t["decks_off"] is not None:
            lines.append(
                f"{name}: tap to the next picture, the median of a game's ten"
                f" {cell(t['tap_ms'], ' ms')}, the worst {cell(t['tap_worst_ms'], ' ms')};"
                f" the deck did not end as it began in {t['decks_off']} of"
                f" {games} games"
            )
    worst = worst_first(scored)[0]
    return "\n".join(
        [f"{size}: {games} games, the median (lowest-highest), the worst moment first",
         *lines, f"THE SCORE, {size}: {worst}"]
    )  # fmt: skip
