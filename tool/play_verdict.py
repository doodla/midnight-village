#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""The play-tester's report, checked, and the verdict it makes: `Play-through`.

The play-tester (`.claude/agents/play-tester.md`) returns `CLEAN` or `FAULTS: <n>` and one
block per fault, then if it likes `NOTES:` and anything (what it sorted as noise, for the
lead; never read for the verdict): SHAPE, which the play-through's read-me shows it
(beside.py). Before `NOTES:`, a line that is not a numbered fault's field is notes too,
and `certainty` is read by its first word. This refuses a report that is not in that
shape, naming the line: a word before its first line, a count that is not the faults', a
fault under CLEAN, a fault with no frame number of the change's or main's, no moment,
nothing a player sees, no rule quoted in double quotes, or no `sure`/`unsure`.
Against the play-through folder (`--folder`, required: no verdict without the folder it
was checked against; one with no `changed.json`, or played with no `rules.md`, is
refused), a quote must be one rule of its `rules.md` whole or RULE_WORDS words of one in a
row, a moment one of its `changed.json`, and a frame one of that moment's. A sure fault in
a burst names `main_later`: first a frame of main's at the same time into the moment as
the change's earliest named frame or later (both times in `changed.json`), drawing what
this one lacks, then any words; one caught before is the camera's instant, not a fault.
One frame of a burst is not evidence: a sure fault in a burst whose named frames drawn
nowhere in main's (`new`) neither take in the burst's last frame nor number HOLDS is
made unsure, and the verdict says why (downgrade). A vague worry cannot fail anyone.

The verdict, from the report and the folder's `changed.json` and `change/moments.json`:
- success: `CLEAN`, only `unsure` faults (they go to the lead), or nothing a player sees
  changed (nothing was played);
- failure: a `sure` fault, its moment and what a player sees as the description;
- unexplained, from the folder alone: a still that differs from main's and that the
  change's `--intent` does not name (its screen as the read-me writes it, `night Seer`).
  Two plays of one commit never differ at rest, so it is this change's: its builder
  names it in `--intent`, or it is a fault. A CLEAN report does not clear it; the still
  and its strip page are named;
- not played: a moment was lost (named), or the game could not be played. Never a failure:
  the lead plays it once more.

A sure finding also prints its line for the owner's board: the strip pages that show it
(main beside the change) and the play-tester's words under them.

`--post <pr>` prints the commit status for the lead to post on the pull request's head (the
commit the folder played): no tool a helper holds can set a status, and the owner's
accounts are not touched. "Play-through" is not a required check: it is posted and read
for a trial of ten pull requests first.

usage: tool/play_verdict.py <report> --folder <play-through folder> [--post <pr number>]
exit:  0 success, 1 failure, 4 unexplained (posted as pending), 3 not played, 2 the
       report refused, or it or its folder could not be read
"""

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

CONTEXT = "Play-through"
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
FIELDS = ("moment", "change", "main", "sees", "rule", "certainty")
LATER = "main_later"
NOTES = "NOTES:"
FIELD = re.compile(r"\s*(?:[-*]\s+)?[*`]*(\w+)[*`]*:[*`]*\s*(.*)$")
FRAME = re.compile(r"#(\d+)")
QUOTE = re.compile(r"[\"“](.+?)[\"”]")
DESCRIPTION = 140
RULE_WORDS = 6
HOLDS = 3  # frames: the planted end board's finds name 3 to 6, the false ones 1
ITEM = re.compile(r"^\s*(?:[-*] |\d+\. |\|)")
STATES = {
    "success": "success",
    "failure": "failure",
    "unexplained": "pending",
    "not played": "error",
}
EXITS = {"success": 0, "failure": 1, "not played": 3, "unexplained": 4}


class Refused(Exception):
    """The report is not in the shape: every line that is wrong."""

    def __init__(self, problems):
        super().__init__("\n".join(problems))
        self.problems = problems


def plain(text):
    """Words to compare: no Markdown marks, one space between words."""
    return " ".join(re.sub(r"[*`]", "", text).split()).lower()


def field_of(line):
    """(name, value) when `line` is one of a fault's fields, its name maybe in bold."""
    found = FIELD.match(line)
    if found and found.group(1) in (*FIELDS, LATER):
        return found.group(1), found.group(2).strip()
    return None


def parse(text):
    """(count said, [fault {field: (line number, value)}]) or Refused. A fault starts at
    a numbered line that is a field; any other line before `NOTES:` is notes too, and a
    field said twice keeps its first. `certainty` is its first word."""
    lines = text.splitlines()
    body = [(n, x) for n, x in enumerate(lines, 1) if x.strip() and x.strip() != "```"]
    notes = next((i for i, (_, x) in enumerate(body) if x.startswith(NOTES)), None)
    body = body[:notes] if notes else body
    if not body:
        raise Refused(["line 1: the report is empty. Fix: `CLEAN` or `FAULTS: <n>`"])
    n, first = body[0]
    said = re.fullmatch(r"FAULTS: (\d+)", first.strip())
    if first.strip() != "CLEAN" and not said:
        raise Refused(
            [
                f"line {n}: {first.strip()!r}. Fix: the first line is `CLEAN` or `FAULTS: <n>`"
            ]
        )
    faults, problems = [], []
    for n, line in body[1:]:
        head = re.match(r"\s*\d+\.\s+(.*)$", line)
        if head and field_of(head.group(1)):
            faults.append({"_line": n})
            line = head.group(1)
        field = field_of(line)
        if faults and field and field[0] not in faults[-1]:
            faults[-1][field[0]] = (n, field[1])
    if not said:
        if faults:
            raise Refused(
                [
                    f"line {faults[0]['_line']}: a fault under CLEAN. Fix: `FAULTS: <n>`"
                    f" first, or the fault under `{NOTES}`"
                ]
            )
        return 0, []
    for fault in faults:
        if "certainty" in fault:
            n, value = fault["certainty"]
            word = re.match(r"\W*(\w+)", value)
            fault["certainty"] = (n, word.group(1).lower() if word else value)
    if len(faults) != int(said.group(1)):
        problems.append(
            f"line {body[0][0]}: says {said.group(1)} faults, the report has"
            f" {len(faults)}. Fix: count them"
        )
    for fault in faults:
        problems += shape(fault)
    if problems:
        raise Refused(problems)
    return len(faults), faults


def shape(fault):
    """What is wrong with one fault's fields, each with its line."""
    at = fault["_line"]
    out = [
        f"line {at}: the fault has no `{f}:`. Fix: add it"
        for f in FIELDS
        if f not in fault or not fault[f][1]
    ]
    if out:
        return out
    for side in ("change", "main"):
        n, value = fault[side]
        if not FRAME.search(value):
            out.append(
                f"line {n}: {side}: {value!r} names no frame. Fix: the frame numbers"
                " as `#n`, from under the frames"
            )
    n, value = fault["rule"]
    if not QUOTE.search(value):
        out.append(
            f"line {n}: rule: {value!r} quotes nothing. Fix: copy the rule's words from"
            " rules.md in double quotes"
        )
    n, value = fault["certainty"]
    if value not in ("sure", "unsure"):
        out.append(f"line {n}: certainty: {value!r}. Fix: `sure` or `unsure`")
    return out


def rules_of(text):
    """rules.md's rules, each in plain words: a list item or table row with the lines
    that carry it on, or a paragraph; never a heading."""
    units = []
    for line in text.splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            units.append(None)
        elif ITEM.match(line) or not units or units[-1] is None:
            units.append(ITEM.sub("", line))
        else:
            units[-1] += " " + line
    return [plain(u).strip(" |") for u in units if u]


def rule_of(quote, rules):
    """The rule `quote` is from: the whole of one, or RULE_WORDS of its words or more in
    a row; else None."""
    said = plain(quote).strip(" |")
    if said in rules:
        return said
    if len(said.split()) < RULE_WORDS:
        return None
    inside = re.compile(rf"(?<!\w){re.escape(said)}(?!\w)")
    return next((r for r in rules if inside.search(r)), None)


def unchecked(folder):
    """Why `folder` cannot check a report: no changed.json, or played with no rules.md."""
    folder = Path(folder)
    changed = folder / "changed.json"
    fix = "Fix: --folder <the play-through folder this report is of>"
    if not changed.is_file():
        return [f"0: {folder} has no changed.json, so nothing was checked. {fix}"]
    data = json.loads(changed.read_text())
    if data.get("played") is not False and not (folder / "rules.md").is_file():
        return [f"0: {folder} has no rules.md, so no quote was checked. {fix}"]
    return []


def against(faults, folder):
    """What the folder says is wrong with the faults: a quote not a rule of its rules.md,
    a moment not in its changed.json, a frame not of that moment."""
    folder = Path(folder)
    out = unchecked(folder)
    if out:
        return out
    data = json.loads((folder / "changed.json").read_text())
    if data.get("played") is False:
        return out
    rules = rules_of((folder / "rules.md").read_text())
    moments = {plain(m["moment"]): m for m in data.get("moments", [])}
    for fault in faults:
        n, value = fault["rule"]
        for quote in QUOTE.findall(value):
            if rule_of(quote, rules) is None:
                out.append(
                    f"line {n}: {quote!r} is not a rule of rules.md. Fix: copy one rule"
                    f" whole, or {RULE_WORDS} of its words or more in a row, exactly"
                )
        n, name = fault["moment"]
        moment = moments.get(plain(name))
        if moment is None:
            out.append(
                f"line {n}: no moment {name!r} in changed.json. Fix: its name as the"
                " read-me writes it"
            )
            continue
        for side, key in (("change", "frames"), ("main", "main_frames")):
            n, value = fault[side]
            own = set(moment.get(key, []))
            stray = [int(x) for x in FRAME.findall(value) if int(x) not in own]
            if stray:
                out.append(
                    f"line {n}: {side}: #{', #'.join(map(str, stray))} not of"
                    f" {name!r} ({key}: {sorted(own)}). Fix: the numbers under its frames"
                )
        downgrade(fault, moment)
        out += later(fault, moment)
    return out


def downgrade(fault, moment):
    """A sure fault in a burst stays sure only if what it names holds to the end: of its
    change frames, those drawn nowhere in main's (`new`) take in the burst's last frame,
    or HOLDS of its frames. Else it is unsure, and `why` says so."""
    frames = moment.get("frames", [])
    if moment.get("kind") != "motion" or fault["certainty"][1] != "sure" or not frames:
        return
    named = {int(x) for x in FRAME.findall(fault["change"][1])} & set(frames)
    if "new" in moment:
        named &= {row[0] for row in moment["new"]}
    if frames[-1] in named or len(named) >= HOLDS:
        return
    shown = ", ".join(f"#{x}" for x in sorted(named)) or "none"
    fault["certainty"] = (fault["certainty"][0], "unsure")
    fault["why"] = (
        f"unsure, not sure: of the frames named, those drawn nowhere in main's are"
        f" {shown}; the burst ends on #{frames[-1]}. Sure is what still shows at the"
        f" burst's last frame, or in {HOLDS} of its frames"
    )


def later(fault, moment):
    """What is wrong with a sure fault's `main_later` (an unsure one's is notes): missing
    in a burst, not a frame of main's in the moment, or caught before the change's
    earliest named frame."""
    at, name = fault["moment"]
    if fault["certainty"][1] != "sure":
        return []
    if LATER not in fault:
        if moment.get("kind") == "motion":
            return [
                f"line {at}: a sure fault in the burst {name!r} has no `{LATER}:`. Fix:"
                " main's frame at the change frame's +ms or later that draws it right,"
                " or `certainty: unsure`"
            ]
        return []
    n, value = fault[LATER]
    first = re.match(r"#(\d+)", value)
    if not first:
        return [
            f"line {n}: {LATER}: {value!r} does not start with a frame. Fix: main's"
            " frame first, as `#n`, then any words"
        ]
    named = [int(first.group(1))]
    own = moment.get("main_frames", [])
    if named[0] not in own:
        return [
            f"line {n}: {LATER}: #{named[0]} is not a frame of main's {name!r}"
            f" ({sorted(own)}). Fix: one number under main's frames, as `#n`"
        ]
    ms = dict(zip(moment.get("frames", []), moment.get("ms") or [], strict=False))
    main_ms = dict(zip(own, moment.get("main_ms") or [], strict=False))
    change = [
        ms[int(x)]
        for x in FRAME.findall(fault["change"][1])
        if ms.get(int(x)) is not None
    ]
    if not change or main_ms.get(named[0]) is None:
        return []
    if main_ms[named[0]] < min(change):
        return [
            f"line {n}: {LATER}: main's #{named[0]} is at +{main_ms[named[0]]} ms, before"
            f" the change's first named frame at +{min(change)} ms: main had not got"
            " that far. Fix: main's frame at that +ms or later, or `certainty: unsure`"
        ]
    return []


def played(folder):
    """None when the game was played whole; else (verdict, description)."""
    folder = Path(folder)
    changed = folder / "changed.json"
    data = json.loads(changed.read_text())
    if data.get("played") is False:
        why = data.get("why", "")
        if "nothing a player sees changed" in why:
            return "success", "nothing a player sees changed"
        return "not played", why
    lost = data.get("lost") or {}
    if any(lost.values()):
        where = ""
        index = folder / "change" / "moments.json"
        if index.is_file():
            where = (json.loads(index.read_text()).get("lost") or {}).get("at", "")
        side = ", ".join(s for s, v in lost.items() if v)
        return "not played", f"{side} lost a moment" + (f" at {where}" if where else "")
    return None


def screen(moment):
    """A moment's screen as the read-me writes it: its name without the game's player."""
    return moment.rsplit(": ", 1)[-1]


def unexplained(folder):
    """[(moment, its pages)]: the stills that differ from main's that the change's
    intent (changed.json's `intent`) does not name by their screen."""
    data = json.loads((Path(folder) / "changed.json").read_text())
    said = plain(data.get("intent") or "")
    return [
        (m["moment"], m.get("pages", []))
        for m in data.get("moments", [])
        if m.get("kind") == "still"
        and m.get("differs")
        and plain(screen(m["moment"])) not in said
    ]


def verdict(text, folder):
    """(verdict, description, faults) or Refused."""
    _, faults = parse(text)
    problems = against(faults, folder)
    if problems:
        raise Refused(problems)
    stopped = played(folder)
    if stopped:
        return (*stopped, faults)
    sure = [f for f in faults if f["certainty"][1] == "sure"]
    if sure:
        f = sure[0]
        said = f"{f['moment'][1]}: {f['sees'][1]}"
        more = f" (+{len(sure) - 1} more)" if len(sure) > 1 else ""
        return "failure", cut(said, DESCRIPTION - len(more)) + more, faults
    stills = unexplained(folder)
    if stills:
        moment, pages = stills[0]
        more = f" (+{len(stills) - 1} more)" if len(stills) > 1 else ""
        said = (
            f"{moment} differs at rest, nothing says it is meant ({', '.join(pages)})"
        )
        return "unexplained", cut(said, DESCRIPTION - len(more)) + more, faults
    if faults:
        return "success", f"{len(faults)} unsure finding(s), for the lead", faults
    return "success", "CLEAN", faults


def board(faults, folder):
    """For the owner's board: per sure finding, its strip page (main beside it) and the
    play-tester's own words under it."""
    changed = Path(folder) / "changed.json" if folder else None
    pages = {}
    if changed and changed.is_file():
        for m in json.loads(changed.read_text()).get("moments", []):
            pages[plain(m["moment"])] = m.get("pages", [])
    out = []
    for f in faults:
        if f["certainty"][1] != "sure":
            continue
        shown = pages.get(plain(f["moment"][1]), [])
        picture = ", ".join(str(Path(folder) / x) for x in shown) or "(no page)"
        out.append(
            f"  for the owner's board: {picture}\n    frames {f['change'][1]} (main"
            f" {f['main'][1]}): {f['sees'][1]}; breaks: {f['rule'][1]}"
        )
    return out


def cut(text, most):
    return text if len(text) <= most else text[: most - 3].rstrip() + "..."


def repo():
    url = subprocess.run(
        ["git", "remote", "get-url", "origin"],
        capture_output=True,
        text=True,
        cwd=Path(__file__).resolve().parents[1],
    ).stdout.strip()
    found = re.search(r"github\.com[:/]+([^/]+/[^/.]+?)(?:\.git)?$", url)
    return found.group(1) if found else "<owner>/<repo>"


def status(said, description, pr, folder):
    """The status to post, as the lead posts it."""
    sha = ""
    changed = Path(folder) / "changed.json" if folder else None
    if changed and changed.is_file():
        sha = json.loads(changed.read_text()).get("sha", "")
    body = {"state": STATES[said], "context": CONTEXT, "description": description}
    return (
        f"Post on pull request #{pr} (no helper's tool can set a status):\n"
        f"  POST /repos/{repo()}/statuses/{sha or '<the head commit>'}\n"
        f"  {json.dumps(body)}\n"
        f"  The commit is the one played; post it only if it is still #{pr}'s head."
    )


def options():
    a = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    a.add_argument("report")
    a.add_argument("--folder", required=True, help="the play-through folder")
    a.add_argument(
        "--post", metavar="PR", help="print the status for this pull request"
    )
    return a


def main(argv=None):
    args = options().parse_args(argv)
    report = Path(args.report)
    folder = Path(args.folder)
    try:
        said, description, faults = verdict(report.read_text(), folder)
    except Refused as refused:
        for problem in refused.problems:
            print(f"{report}:{problem.removeprefix('line ')}", file=sys.stderr)
        return 2
    except (OSError, ValueError, KeyError) as broken:
        print(
            f"{report}: could not be read with {folder}: {broken!r}. Fix: the report"
            " and the folder it is of, as play-through wrote them",
            file=sys.stderr,
        )
        return 2
    print(f"{CONTEXT}: {said}: {description}")
    unsure = [f for f in faults if f["certainty"][1] == "unsure"]
    for f in unsure:
        print(f"  unsure, for the lead: {f['moment'][1]}: {f['sees'][1]}")
        if f.get("why"):
            print(f"    ({f['why']})")
    for line in board(faults, folder):
        print(line)
    if said == "unexplained":
        for moment, pages in unexplained(folder):
            shown = ", ".join(str(folder / p) for p in pages) or "(no page)"
            print(
                f"  unexplained: {moment}: {shown}. Fix: --intent naming"
                f" `{screen(moment)}` if it is meant; else the change draws it as main"
            )
    if args.post:
        print(status(said, description, args.post, folder))
    return EXITS[said]


if __name__ == "__main__":
    sys.exit(main())
