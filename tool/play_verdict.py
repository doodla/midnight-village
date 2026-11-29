#!/usr/bin/env python3
"""The play-tester's report, checked, and the verdict it makes: `Play-through`.

The play-tester (`.claude/agents/play-tester.md`) returns `CLEAN` or `FAULTS: <n>` and one
block per fault: SHAPE, which the play-through's read-me shows it (beside.py). This
refuses a report that is not in that shape, naming the line: a fault with no frame number of the change's or main's, no
moment, nothing a player sees, no rule quoted in double quotes, or no `sure`/`unsure`.
With the play-through folder beside it (the report's own folder, or `--folder`), a quote
must be words of its `rules.md`, a moment one of its `changed.json`, and a frame one of
that moment's. A vague worry cannot fail anyone.

The verdict, from the report and the folder's `changed.json` and `change/moments.json`:
- success: `CLEAN`, only `unsure` faults (they go to the lead), or nothing a player sees
  changed (nothing was played);
- failure: a `sure` fault, its moment and what a player sees as the description;
- not played: a moment was lost (named), or the game could not be played. Never a failure:
  the lead plays it once more.

A sure finding also prints its line for the owner's board: the strip pages that show it
(main beside the change) and the play-tester's words under them.

`--post <pr>` prints the commit status for the lead to post on the pull request's head (the
commit the folder played): no tool a helper holds can set a status, and the owner's
accounts are not touched. "Play-through" is not a required check: it is posted and read
for a trial of ten pull requests first.

usage: tool/play_verdict.py <report> [--folder <play-through folder>] [--post <pr number>]
exit:  0 success, 1 failure, 3 not played, 2 the report refused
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

1. moment: g1 Drunk: 09 -> end board reveal
   change: #412, #413, #414
   main: #398
   sees: the board is bare sky, no banner, roof or lantern; main has them from its first frame
   rule: "The board shows every card face down in the seat it keeps"
   certainty: sure
"""
FIELD_WORDS = (
    "`moment`: its name as the read-me writes it. `change` and `main`: the frame numbers"
    " (`#n`) where it shows, and main's nearest. `sees`: what a player sees, the missing"
    " thing named. `rule`: words copied exactly from rules.md, in double quotes."
    " `certainty`: `sure` when the frames show it plainly and main's beside shows it right;"
    " `unsure` when it could be the camera's instant or the frame is too small to read."
)
FIELDS = ("moment", "change", "main", "sees", "rule", "certainty")
FRAME = re.compile(r"#(\d+)")
QUOTE = re.compile(r"[\"“](.+?)[\"”]")
DESCRIPTION = 140
STATES = {"success": "success", "failure": "failure", "not played": "error"}


class Refused(Exception):
    """The report is not in the shape: every line that is wrong."""

    def __init__(self, problems):
        super().__init__("\n".join(problems))
        self.problems = problems


def plain(text):
    """Words to compare: no Markdown marks, one space between words."""
    return " ".join(re.sub(r"[*`]", "", text).split()).lower()


def parse(text):
    """(count said, [fault {field: (line number, value)}]) or Refused."""
    lines = text.splitlines()
    body = [(n, x) for n, x in enumerate(lines, 1) if x.strip() and x.strip() != "```"]
    if not body:
        raise Refused(["line 1: the report is empty. Fix: `CLEAN` or `FAULTS: <n>`"])
    n, first = body[0]
    if first.strip() == "CLEAN":
        if len(body) > 1:
            raise Refused(
                [f"line {body[1][0]}: CLEAN has nothing under it. Fix: `FAULTS: <n>`"]
            )
        return 0, []
    said = re.fullmatch(r"FAULTS: (\d+)", first.strip())
    if not said:
        raise Refused(
            [
                f"line {n}: {first.strip()!r}. Fix: the first line is `CLEAN` or `FAULTS: <n>`"
            ]
        )
    faults, problems = [], []
    for n, line in body[1:]:
        head = re.match(r"\s*\d+\.\s+(.*)$", line)
        if head:
            faults.append({"_line": n})
            line = head.group(1)
        field = re.match(r"\s*(\w+):\s*(.*)$", line)
        if not faults or not field or field.group(1) not in FIELDS:
            problems.append(
                f"line {n}: {line.strip()!r} is not a fault's field. Fix: one of"
                f" {', '.join(FIELDS)}, under a numbered fault"
            )
            continue
        faults[-1][field.group(1)] = (n, field.group(2).strip())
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


def against(faults, folder):
    """What the folder says is wrong with the faults: a quote not in its rules.md, a
    moment not in its changed.json, a frame not of that moment."""
    folder = Path(folder)
    out = []
    rules = folder / "rules.md"
    changed = folder / "changed.json"
    words = plain(rules.read_text()) if rules.is_file() else None
    moments = {}
    if changed.is_file():
        moments = {
            plain(m["moment"]): m
            for m in json.loads(changed.read_text()).get("moments", [])
        }
    for fault in faults:
        if words is not None:
            n, value = fault["rule"]
            for quote in QUOTE.findall(value):
                if plain(quote) not in words:
                    out.append(
                        f"line {n}: {quote!r} is not in rules.md. Fix: copy its words"
                        " exactly"
                    )
        if not moments:
            continue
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
    return out


def played(folder):
    """None when the game was played whole; else (verdict, description)."""
    folder = Path(folder)
    changed = folder / "changed.json"
    if not changed.is_file():
        return None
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


def verdict(text, folder=None):
    """(verdict, description, faults) or Refused."""
    _, faults = parse(text)
    if folder is not None:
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
    a.add_argument("--folder", help="the play-through folder (default: the report's)")
    a.add_argument(
        "--post", metavar="PR", help="print the status for this pull request"
    )
    return a


def main(argv=None):
    args = options().parse_args(argv)
    report = Path(args.report)
    folder = Path(args.folder) if args.folder else report.parent
    try:
        said, description, faults = verdict(report.read_text(), folder)
    except Refused as refused:
        for problem in refused.problems:
            print(f"{report}:{problem.removeprefix('line ')}", file=sys.stderr)
        return 2
    print(f"{CONTEXT}: {said}: {description}")
    unsure = [f for f in faults if f["certainty"][1] == "unsure"]
    for f in unsure:
        print(f"  unsure, for the lead: {f['moment'][1]}: {f['sees'][1]}")
    for line in board(faults, folder):
        print(line)
    if args.post:
        print(status(said, description, args.post, folder))
    return {"success": 0, "failure": 1, "not played": 3}[said]


if __name__ == "__main__":
    sys.exit(main())
