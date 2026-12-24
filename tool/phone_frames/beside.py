"""A change's film beside main's: what differs, written for a reader and a program.

`write(out, change, main, facts)` compares the two films moment by moment, draws the
strips (strip.py, main's film on the right half of every page) into `out` and writes
`READ-ME-FIRST.md`, `changed.json` and `rules.md` (play_rules.py: the rules a frame can
break, for the changed moments' screens) beside them. One game is about 56 to 105 pages;
the read-me sends a reader to the changed moments' pages alone ("Open these", once each),
and a changed burst's pages draw only what differs (`drawn`): its frames drawn nowhere in
the other film, each with its nearest there. A frame drawn alike on both sides is never
drawn twice, so a burst within the noise is a page or two, not ten. Its "Meant to change" quotes the
pull request's intent (`--intent`): a difference it names is judged against the
screen's spec, every other one against main's. `changed.json` keeps the `--moments`
words (`moments_asked`) and each frame's time into its moment (`ms`, `main_ms`): a sure
fault in a burst names main's frame at that time or later.

The rule, for a still (the screen at rest) and a burst (the frames of a moment that
moves) alike: each frame of one film is matched with the nearest frame of the same
moment in the other film; a frame differs when even its nearest one differs by SAME of
the screen or more (film.py's near-identical rule: a pixel moved by more than THRESHOLD
of 255). So a burst caught at other instants (the camera's timing) still matches, and a
frame drawn on one side and nowhere on the other (a bare sky where main has its board)
does not. A moment's share is its worst frame's; changed moments are listed stills
first (a still differs only by the change), then bursts past the noise of two plays
(NOISE_LEVEL), then bursts within it, each biggest share first. A burst whose frame count differs is said too, after them: the count
moves with the camera's timing from one play to the next.

A still of a timed screen leaves its stage clock's reading out (CLOCK, said in the
read-me): the box where the app's own semantics label the clock in the map pass
(clock_box.CLOCK), on either film's still, padded by CLOCK_PAD. Which second a still
is caught at is the camera's; the clock's number is the app's only at a tick.
"""

import collections
import io
import json
import os

import film
import play_rules
import strip

SAME = film.SAME
RULES = "rules.md"
NOISE_LEVEL = 0.22  # the most a burst differed between two plays of one commit (NOISE)
CLOCK_PAD = 2  # CSS px around the clock's box (its digits' edges, the JPEG's blur)
CLOCK = (
    "A still of a timed screen leaves its clock's number out: the box the app's own"
    ' semantics label with the clock\'s reading ("57 s", "2:57") in the map pass,'
    f" {CLOCK_PAD} px around it, on either side's still. The second a still is caught"
    " at is the camera's."
)
# Measured: two plays of one commit, tables seeded (29 Nov 2026), what differs alone; on
# the JavaScript build. On the WebAssembly one, the default now, one play of an unchanged
# app (24 Dec 2026) had 8 bursts over NOISE_LEVEL, the worst about 39%: one play is no new
# level, so it stays, and a burst over it may be noise.
NOISE = (
    "Two plays of one commit (measured at `four` and `owners`, every table seeded: the"
    " same code, QR, badges and card backs): no still differs. Bursts differ in which"
    " instants the camera caught: a fade, a reveal or a card's flight caught mid-way"
    " (up to 22% as 02's backdrop fades in for a guest, 17% of the end board's reveal,"
    " 7% of its steps), a running clock's digits (0.2 to 0.4%), and a burst's frame"
    " count moves by one to three. A still that differs, or a burst frame drawn"
    " nowhere in main's beyond that, is this change's. These are the JavaScript build's"
    " numbers, not measured again on the WebAssembly build played now: one play of an"
    " unchanged app had bursts up to about 39%, so look before calling a burst a fault."
)


JUDGED = (
    "## How it is judged\n\n"
    "Each frame of this change against main's nearest beside it, both ways: what main"
    " shows that this lacks, and what this shows that main lacks. A difference is noise when the same"
    " things are drawn, caught at another instant of their motion (the noise below);"
    ' meant when "Meant to change" names it, and then a fault only if it breaks its'
    " screen's section of `rules.md`; else a fault when a line of `rules.md` says a"
    " player sees something wrong that main draws right. Something MISSING or WRONG in a"
    " frame is a fault even inside the noise. Under each frame, `+ms` is its time since"
    " its moment began, on both sides: a burst's frame lacks something only against a"
    " frame of main's at the same `+ms` or later that draws it. Not judged here: taste, wording,"
    " smoothness, speed, a fault main's frame shows too, a moment only main has (the"
    " tool reports it), and in a SLOWED burst anything but what is drawn at each step"
    " (its durations and clock are the slowed clock's).\n\n"
)
SHAPE = """\
FAULTS: 1

1. moment: g1 Drunk: 09 pick Bea
   change: #380, #381
   main: #371
   sees: Bea's row does not lift when picked; main's lifts with its paper mark
   main_later: #373
   rule: "your own name is never listed; the pick lifts with the paper mark;"
   certainty: sure

NOTES:
What you sorted as noise or meant, and why, for the lead.
"""
FIELD_WORDS = (
    "`moment`: its name as the read-me writes it. `change`: every frame (`#n`) that"
    " shows it; `main`: main's nearest. `main_later`, for a sure fault in a"
    " burst: a frame of main's at the change frame's `+ms` or later that draws it right."
    " `sees`: what a player sees, the missing"
    " thing named. `rule`: one rule of rules.md copied exactly, in double quotes: the whole rule, or six"
    " of its words or more in a row."
    " `certainty`: `sure` when the frames show it plainly and main's beside shows it right"
    " (in a burst: still so at its last frame);"
    " `unsure` when it could be the camera's instant or the frame is too small to read."
    " `NOTES:` ends the report: everything under it is for the lead."
)
REPORT = (
    "\n## The report\n\n`CLEAN`, or `FAULTS: <n>` and one block per fault; then"
    " `NOTES:` and what you sorted, for the lead:\n\n```\n"
    + SHAPE
    + "```\n\n"
    + FIELD_WORDS
    + "\n"
)


def nearest(mine, theirs, distance):
    """For each of `mine`: (its index, the nearest of `theirs`' index, the share)."""
    out = []
    for i, a in enumerate(mine):
        if not theirs:
            out.append((i, None, 1.0))
            continue
        shares = [distance(a, b) for b in theirs]
        j = min(range(len(shares)), key=shares.__getitem__)
        out.append((i, j, shares[j]))
    return out


def judge(name, kind, mine, theirs, distance, same=SAME):
    """One moment's facts. `mine` and `theirs`: its frames' lines in each film."""
    fact = {
        "moment": name,
        "kind": kind,
        "frames": [x["n"] for x in mine],
        "main_frames": [x["n"] for x in theirs],
        "ms": [x.get("ms") for x in mine],
        "main_ms": [x.get("ms") for x in theirs],
        "share": 0.0,
        "new": [],
        "missing": [],
        "only": None,
    }
    if not mine or not theirs:
        fact["only"] = "main" if theirs else "change"
        fact["share"] = 1.0
    for side, a, b in (("new", mine, theirs), ("missing", theirs, mine)):
        for i, j, share in nearest(a, b, distance):
            if share >= same:
                closest = b[j]["n"] if j is not None else None
                fact[side].append([a[i]["n"], closest, round(share, 4)])
                fact["share"] = max(fact["share"], share)
    fact["share"] = round(fact["share"], 4)
    fact["differs"] = fact["share"] >= same
    fact["count_differs"] = kind == "motion" and len(mine) != len(theirs)
    return fact


def compare(change, main, pictures=None):
    """Every moment of the two films in the change's order (then main's own), judged.
    A frame not the size of the phone (the screencast sometimes sends a strip of the
    screen, 411 by 83) is the camera's, not the app's: it is named, not compared."""
    pictures = pictures or Pictures(change, main)
    mine, theirs = film.read(change), film.read(main)
    every = sided([x for _, ls in mine for x in ls], "change")
    every += sided([x for _, ls in theirs for x in ls], "main")
    phone = collections.Counter(pictures.size(x) for x in every).most_common(1)
    out = []
    for name, my_lines, their_lines in strip.moments(mine, theirs):
        lines = my_lines or their_lines
        kind = "still" if all(x["kind"] == "still" for x in lines) else "motion"
        sides = [sided(my_lines, "change"), sided(their_lines, "main")]
        torn = [
            x["n"] for side in sides for x in side if pictures.size(x) != phone[0][0]
        ]
        whole = [[x for x in side if pictures.size(x) == phone[0][0]] for side in sides]
        fact = judge(name, kind, whole[0], whole[1], pictures.distance)
        fact["torn"] = torn
        out.append(fact)
    return out


class Pictures:
    """Grey pictures of two films' frames, read once each."""

    def __init__(self, change, main):
        self.folders = {"change": change, "main": main}
        self.grey = {}
        self.sizes = {}

    def distance(self, a, b):
        """The share that differs, a stage clock's reading on either left out."""
        boxes = [x["clock"] for x in (a, b) if x.get("clock")]
        return film.differing(*(blank(self.picture(x), boxes) for x in (a, b)))

    def path(self, line):
        return os.path.join(self.folders[line.get("side", "change")], line["file"])

    def size(self, line):
        from PIL import Image

        k = self.path(line)
        if k not in self.sizes:
            with Image.open(k) as im:
                self.sizes[k] = im.size
        return self.sizes[k]

    def picture(self, line):
        k = self.path(line)
        if k not in self.grey:
            with open(k, "rb") as f:
                self.grey[k] = film.grey(f.read())
        return self.grey[k]


def timed(judged, change, main):
    """`judged` with each frame's time into its moment (`ms`, `main_ms`) read from the
    two films: for facts judged before they carried it."""
    when = [
        {x["n"]: x.get("ms") for _, ls in film.read(str(f)) for x in ls}
        for f in (change, main)
    ]
    return [
        {
            **f,
            "ms": [when[0].get(n) for n in f["frames"]],
            "main_ms": [when[1].get(n) for n in f["main_frames"]],
        }
        for f in judged
    ]


def blank(picture, boxes, pad=CLOCK_PAD):
    """`picture` with each box (CSS px, as the still is) painted out."""
    if not boxes:
        return picture
    from PIL import ImageDraw

    out = picture.copy()
    draw = ImageDraw.Draw(out)
    for b in boxes:
        draw.rectangle(
            [b["x"] - pad, b["y"] - pad, b["x"] + b["w"] + pad, b["y"] + b["h"] + pad],
            fill=0,
        )
    return out


def sided(lines, side):
    return [{**x, "side": side} for x in lines]


def within_noise(f):
    """A burst that differs no more than two plays of one commit do (NOISE_LEVEL)."""
    return f["kind"] == "motion" and f["share"] <= NOISE_LEVEL


def ranked(facts):
    """Changed moments: stills, then bursts past the noise of two plays, then bursts
    within it, each biggest share first; then those whose burst only counts
    differently; then the rest, in game order."""
    changed = sorted(
        (f for f in facts if f["differs"]),
        key=lambda f: (
            f["kind"] == "motion",
            within_noise(f),
            -f["share"],
            facts.index(f),
        ),
    )
    counted = [f for f in facts if f["count_differs"] and not f["differs"]]
    rest = [f for f in facts if not f["differs"] and not f["count_differs"]]
    return changed, counted, rest


def drawn(judged):
    """{moment: (change's frames, main's frames)} a changed burst's pages draw: each
    frame drawn nowhere in the other film, and the nearest there of each."""
    out = {}
    for f in judged:
        if f["kind"] != "motion" or not f["differs"]:
            continue
        new, missing = f["new"], f["missing"]
        mine = {a for a, _, _ in new} | {b for _, b, _ in missing if b is not None}
        theirs = {a for a, _, _ in missing} | {b for _, b, _ in new if b is not None}
        out[f["moment"]] = (mine, theirs)
    return out


def pages_in_order(facts, pages):
    """The pages a reader opens: the changed moments', in the read-me's order."""
    out = []
    for f in ranked(facts)[0]:
        out += [p for p in pages.get(f["moment"], []) if p not in out]
    return out


def percent(share):
    return f"{share * 100:.1f}%" if share >= 0.001 else f"{share * 100:.2f}%"


def what(f):
    """One line: how a moment differs from main's."""
    if f["only"] == "main":
        return "only main has it (this change lost it or never played it)"
    if f["only"] == "change":
        return "only this change has it"
    parts = []
    for side, said in (("new", "drawn nowhere in main's"), ("missing", "of main's")):
        rows = f[side]
        if not rows:
            continue
        worst = max(rows, key=lambda r: r[2])
        if side == "new":
            parts.append(
                f"{len(rows)} of {len(f['frames'])} frames {said} (worst #{worst[0]},"
                f" {percent(worst[2])} of the screen against main's #{worst[1]})"
            )
        else:
            parts.append(
                f"{len(rows)} of {len(f['main_frames'])} {said} drawn nowhere here"
                f" (worst main's #{worst[0]}, {percent(worst[2])} against #{worst[1]})"
            )
    if f["count_differs"]:
        parts.append(f"{len(f['frames'])} frames, main {len(f['main_frames'])}")
    if f.get("torn"):
        parts.append(
            "a strip of the screen the camera sent, left out: #"
            + ", #".join(str(n) for n in f["torn"])
        )
    return "; ".join(parts) or "the same"


def summary(facts, pages):
    stills = [f for f in facts if f["kind"] == "still"]
    bursts = [f for f in facts if f["kind"] == "motion"]
    changed, _counted, _ = ranked(facts)
    return {
        "stills": len(stills),
        "stills_differ": [f["moment"] for f in stills if f["differs"]],
        "bursts": len(bursts),
        "bursts_differ": [f["moment"] for f in bursts if f["differs"]],
        "bursts_count_differs": [f["moment"] for f in bursts if f["count_differs"]],
        "changed_in_order": [f["moment"] for f in changed],
        "open": pages_in_order(facts, pages),
        "changed_pages": [p for f in changed for p in pages.get(f["moment"], [])],
    }


def table_line(facts):
    games = facts.get("games", 1)
    parts = [f"table {facts.get('table', 'four')}", f"{games} game(s)"]
    parts.append(f"moments: {facts.get('moments') or 'all'}")
    parts.append(f"slowed clock: {facts.get('slow_at') or 'none'}")
    return ", ".join(parts)


def read_me(facts, judged, pages, sums):
    t = io.StringIO()
    w = t.write
    w(f"# Play-through: {facts['ref']} merged with main\n\n")
    w(f"- Played: {table_line(facts)}, at 411 points wide, on the slowed phone.\n")
    if facts.get("sha"):
        w(
            f"- This change: {facts['ref']} at {facts['sha'][:12]}, played merged with"
            f" main as {facts['merged'][:12]}; its film: `change/`.\n"
        )
        reused = (
            "kept from an earlier play" if facts.get("main_reused") else "played now"
        )
        w(
            f"- Main: {facts.get('onto', 'main')} at {facts['main'][:12]}; its film"
            f" ({reused}): `{facts['main_film']}`.\n"
        )
    else:
        w("- This change: its film is `change/`; main's is the right of every page.\n")
    for side, lost in (facts.get("lost") or {}).items():
        if lost:
            w(f"- {side}'s play lost a moment: its film stops there.\n")
    w(
        "- Every page: a moment, this change on the left, main on the right; `#n` is"
        " the frame's number in its own film.\n"
    )
    w(
        f"- The rules to judge by: `{RULES}`, made from the app's rules and the spec.\n\n"
    )
    w(meant(facts.get("intent")))
    w(JUDGED)
    changed, _counted, _ = ranked(judged)
    w(NOISE + "\n\n" + CLOCK + "\n\n")
    w("## Open these, once each\n\n")
    if not changed:
        w("No still and no burst differs from main's.\n\n")
    else:
        w(
            "Every changed moment, stills first; no other page is read. A burst's pages"
            " draw only its frames drawn nowhere in the other film, each beside its"
            " nearest there: a frame left out is drawn alike on both sides.\n\n"
        )
    for i, f in enumerate(changed):
        if within_noise(f) and (i == 0 or not within_noise(changed[i - 1])):
            w(
                f"\nBursts within the noise of two plays ({percent(NOISE_LEVEL)} or"
                " less), after those above:\n\n"
            )
        files = ", ".join(pages.get(f["moment"], [])) or "no page"
        w(f"1. {files}: **{f['moment']}** ({f['kind']}): {what(f)}\n")
    w("\n## What differs from main's\n\n")
    w(
        f"- Stills: {len(sums['stills_differ'])} of {sums['stills']} differ"
        f" (a frame differs when {percent(SAME)} of the screen or more differs from"
        " the nearest one of main's)"
        + (": " + "; ".join(sums["stills_differ"]) if sums["stills_differ"] else "")
        + ".\n"
    )
    w(
        f"- Motion bursts: {len(sums['bursts_differ'])} of {sums['bursts']} differ in"
        " content"
        + (": " + "; ".join(sums["bursts_differ"]) if sums["bursts_differ"] else "")
        + ".\n"
    )
    w(
        f"- Motion bursts whose frame count differs: {len(sums['bursts_count_differs'])}"
        " (the camera catches 2 to 5 frames a second, so a count moves by one or two"
        " from play to play)"
        + (
            ": " + "; ".join(counted_line(judged))
            if sums["bursts_count_differs"]
            else ""
        )
        + ".\n\n"
    )
    w("## Every moment, in the order played\n\n")
    w("| | moment | kind | frames here / main | differs |\n|---|---|---|---|---|\n")
    for i, f in enumerate(judged, 1):
        mark = what(f) if f["differs"] or f["count_differs"] else ""
        w(
            f"| {i} | {f['moment']} | {f['kind']} | {len(f['frames'])} /"
            f" {len(f['main_frames'])} | {mark} |\n"
        )
    w(REPORT)
    return t.getvalue()


def meant(intent):
    """The read-me's "Meant to change": what the pull request says the change is for."""
    if not (intent or "").strip():
        return (
            "## Meant to change\n\nNothing was stated: every difference from main's is"
            " unexplained.\n\n"
        )
    quoted = "\n".join(f"> {line}" for line in intent.strip().splitlines())
    return (
        "## Meant to change\n\nAs the pull request states it:\n\n"
        f"{quoted}\n\nA difference this names is meant: judge it against its screen's"
        f" spec in `{RULES}`, not against main. Every other difference from main's is"
        " unexplained.\n\n"
    )


def counted_line(judged):
    return [
        f"{f['moment']} ({len(f['frames'])} / {len(f['main_frames'])})"
        for f in judged
        if f["count_differs"]
    ]


def write(out, change, main, facts):
    """Strips beside main's, READ-ME-FIRST.md and changed.json in `out`."""
    out, change, main = str(out), str(change), str(main)
    for name in os.listdir(out):
        if name.startswith("strip-") and name.endswith(".png"):
            os.remove(os.path.join(out, name))
    judged = compare(change, main)
    pages = strip.draw(change, beside=main, out=out, shown=drawn(judged))
    return record(out, facts, judged, pages)


def record(out, facts, judged, pages):
    sums = summary(judged, pages)
    data = {
        **{k: v for k, v in facts.items() if k != "reached"},
        "reached": facts.get("reached", []),
        "moments_asked": facts.get("moments") or "",
        "same": SAME,
        "threshold": film.THRESHOLD,
        **sums,
        "moments": [{**f, "pages": pages.get(f["moment"], [])} for f in judged],
    }
    with open(os.path.join(out, "changed.json"), "w") as f:
        json.dump(data, f, indent=1)
    with open(os.path.join(out, "READ-ME-FIRST.md"), "w") as f:
        f.write(read_me(facts, judged, pages, sums))
    with open(os.path.join(out, RULES), "w") as f:
        f.write(play_rules.text(sums["changed_in_order"]))
    return data


def write_stopped(out, ref, line):
    """Nothing was played: the read-me and changed.json say why."""
    with open(os.path.join(out, "changed.json"), "w") as f:
        json.dump({"ref": ref, "played": False, "why": line}, f, indent=1)
    with open(os.path.join(out, "READ-ME-FIRST.md"), "w") as f:
        f.write(f"# Play-through: {ref}\n\nNothing was played. {line}\n")
