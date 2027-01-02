#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""What real phones measured in real play: `just field-report`.

The live app's quiet recorder sends a summary at the end of each game, and one of the
play before a disconnect or a tab is hidden (`frontend/lib/core/perf/field_summary.dart`, kept by
`backend/apps/observe/`). This reads the server's merged report of the last summaries,
`GET /api/observe/report/?last=N`, which is the owner's only: it is sent the key in
this machine's `FIELD_REPORT_KEY` environment variable (the server must have the same
one; without one there, the report answers 404 to everyone). It prints:

* per kind of tap and device class, each leg's median and 90th percentile, in ms.
  A tap starts at lift, a hold at press. Screen ends at the first Flutter frame,
  left at request dispatch. Answer is its round trip. Applied runs from the answer
  until the request handler finishes, which can precede validation. Shown ends at
  the next Flutter frame mark. Total runs from the start to that mark or the first
  frame. Taps that started nothing are counted separately.
* per device class, the screens with the most long frames;
* per device class, how steadily pictures came while something moved (an animation, a
  finger), per screen and per declared change of screen, the most missed first: how
  smooth (the share of a 60-a-second screen's slots that a picture came in), pictures a
  second, and the hitches: how many came late (over 25 ms after the one before), the
  worst gap, and of the late ones how many had a slow page or slow drawing;
* per device class, the slowest screen changes, timed from their cause (a tap or socket
  message within a second before); apart, the count of those with no recent cause,
  and of those from older builds, which took any last input as the cause;
* each request's round trip, the server's own time and the time outside it; and,
  where the browser gives them (the server sends `Timing-Allow-Origin`), a new
  connection's cost, the time before the request went (a CORS preflight has no
  record of its own: it is here, with the browser's queue) and the wait for the
  first byte;
* cold starts seen in play (`boot`: a request far slower outside the server than the
  summary's others, an instance starting; `db_wake`: its database connection was,
  Neon waking), with how long the phone had asked nothing before.

Then the same window split per build, renderer and phone (`by`: "build 14ac810 ·
skwasm (own thread) · android chrome: 3 summaries ..."), newest group first, each with
its screens, movement and taps, so a change shipped in one build, or one renderer against the
other, can be read apart. A build from before the renderer was recorded is "unknown".
At the top and per group: how many summaries reported a freeze of a second or more (of those
that measured it) and the worst, and how many came back after the page died, was
reloaded or was dropped by the browser mid-game; then the requests that failed and the
taps that were lost, by kind; first of all, where the app itself broke. Under it:
whether anything got clearly slower, or failed more, with the newest release
(tool/field_since_release.py).

usage: FIELD_REPORT_KEY=... tool/field_report.py [--last N] [--commit PREFIX]
       [--renderer skwasm|canvaskit|unknown] [--groups N] [--api ORIGIN] [--json]
       [--evenings N]

`--commit` and `--renderer` choose the summaries first, on the server, so `--last N` is
the last N of that build or renderer. `--groups N` is how many groups to show (6 by
default, at most 12); the rest are counted, not dropped silently.
`--evenings N` prints the newest N evenings instead (tool/field_evenings.py).
`--json` prints the report as the server sent it.
Only the standard library.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent))
import field_evenings
import field_since_release

LIVE_API = "https://midnight-village-anthelion.vercel.app"
LEGS = ("screen", "left", "answer", "applied", "shown", "total")
NET_LEGS = ("setup", "before", "wait")
UNCAUSED = (
    ("none", "No recent cause"),
    ("older build", "From older builds (any last input taken as the cause)"),
)
KEY_HEADER = "X-Field-Report-Key"
CLOSED = (
    "field-report: the report is closed. Set FIELD_REPORT_KEY here to the key the "
    "server has (its own FIELD_REPORT_KEY environment variable); while the server has "
    "none, the report is closed to everyone and the summaries are still kept."
)


def fetch(
    api: str,
    last: int,
    key: str,
    commit: str = "",
    renderer: str = "",
    groups: int | None = None,
    end: str = "",
) -> dict[str, Any]:
    query: dict[str, Any] = {"last": last}
    if commit:
        query["commit"] = commit
    if renderer:
        query["renderer"] = renderer
    if groups is not None:
        query["groups"] = groups
    if end:
        query["end"] = end
    url = f"{api.rstrip('/')}/api/observe/report/?{urllib.parse.urlencode(query)}"
    request = urllib.request.Request(
        url, headers={"Accept": "application/json", KEY_HEADER: key}
    )
    with urllib.request.urlopen(request, timeout=30) as answer:
        return json.load(answer)


def _ms(value: float | None) -> str:
    return "-" if value is None else f"{round(value)}"


def _spread(leg: dict[str, Any] | None) -> str:
    if not leg:
        return "-"
    return f"{_ms(leg.get('p50'))}/{_ms(leg.get('p90'))}"


def _on(row: dict[str, Any]) -> str:
    return f" [{row['device']}]" if row.get("device") else ""


def _counts(counts: dict[str, int]) -> str:
    return ", ".join(f"{name} x{n}" for name, n in counts.items()) or "-"


MONTHS = "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split()


def _hour(wire: str) -> str:
    return f"{int(wire[8:10])} {MONTHS[int(wire[5:7]) - 1]} {wire[11:13]}h"


def _span(first: str, last: str) -> str:
    if first[:13] == last[:13]:
        return _hour(first)
    if first[:10] == last[:10]:
        return f"{_hour(first)} to {last[11:13]}h"
    return f"{_hour(first)} to {_hour(last)}"


def _thread(group: dict[str, Any]) -> str:
    isolated = group.get("isolated")
    return {True: " (own thread)", False: " (same thread)"}.get(isolated, "")


def _fallback(group: dict[str, Any]) -> str:
    return " · WebAssembly did not start" if group.get("fallback") else ""


CAME_BACK = (
    ("died", "the page died"),
    ("reloaded", "the page was reloaded"),
    ("discarded", "the browser dropped the page"),
)


def _many(n: int, word: str) -> str:
    if word == "summary" and n != 1:
        return f"{n} summaries"
    return f"{n} {word}{'' if n == 1 else 's'}"


TAPS = {
    "choose": "night actions",
    "vote": "votes",
    "ready": "Readys",
    "ack": "results seen",
}


def trouble(part: dict[str, Any]) -> list[str]:
    """Screens that broke, taps lost, requests that failed, reported freezes, and
    pages that came back mid-game."""
    out = []
    errors = part.get("errors") or {}
    for e in errors.get("by") or []:
        out.append(f"  broke on {e['screen']}: {e['kind']} x{e['n']}")
    if errors.get("by"):
        n = errors["summaries_with_any"]
        out.append(f"  (in {_many(n, 'summary')} of {part['summaries']})")
    for kind, n in ((part.get("vote_transport") or {}).get("by") or {}).items():
        out.append(
            f"  vote {kind}: {n['socket']} socket attempts, {n['accepted']} socket confirmations, "
            f"{n['fallback']} switched to HTTP, {n['http']} started on HTTP"
        )
    for kind, n in ((part.get("lost_taps") or {}).get("by") or {}).items():
        never = max(n["lost"] - n["landed"], 0)
        out.append(
            f"  {TAPS.get(kind, kind)} lost: {n['lost']}, landed later {n['landed']}, "
            f"never seen to land {never}"
        )
    for path, n in ((part.get("failed") or {}).get("by") or {}).items():
        out.append(
            f"  failed, {path}: no answer {n['no_answer']}, "
            f"server error {n['server_error']}"
        )
    stalls = part.get("stalls") or {}
    if stalls.get("measured"):
        line = (
            f"  froze for a second or more: {_many(stalls['with_any'], 'summary')} "
            f"of {stalls['measured']} measured"
        )
        if stalls["with_any"]:
            line += (
                f", worst {(stalls.get('worst') or 0) / 1000:.1f} s "
                f"({_many(stalls['frames'], 'frame')}, {_many(stalls['tasks'], 'task')})"
            )
        out.append(line)
    restarts = part.get("restarts") or {}
    for word, what in CAME_BACK:
        if restarts.get(word):
            out.append(f"  came back after {what}: {restarts[word]}")
    return out


SERVER = {
    "request_failed": "requests answered with a server error",
    "timer_failed": "timers that failed (each try)",
    "socket_failed": "sockets that died of a server error",
    "repair_failed": "repairs that failed",
}


def server_text(server: dict[str, Any]) -> list[str]:
    """What the server counted of its own failures."""
    day, month = server.get("last_day") or {}, server.get("last_30_days") or {}
    lines = [
        f"  {what}: {day.get(word, 0)} in the last day, {month[word]} in 30 days"
        for word, what in SERVER.items()
        if month.get(word)
    ]
    return ["", "The server's own failures:", *(lines or ["  none in 30 days"])]


def rung_text(rung: dict[str, Any]) -> list[str]:
    """On how many days an alarm raised by play would have rung; it told nobody."""
    if not rung:  # a server from before it
        return []

    def days(n: int) -> str:
        return f"{n} day{'' if n == 1 else 's'}"

    return [
        "",
        f"An alarm that is only tried out (it tells nobody), all builds and phones since "
        f"{rung['since'][:10]} (UTC days). A game ended on {days(rung['days_played'])}, "
        f"{rung['summaries_at_game_end']} summaries (about one per phone in each game).",
        *(
            f"  {n} or more in one hour: it would have rung on {days(at['days'])} "
            f"(the server's own failures: {days(at['server'])}; phones that got a "
            f"server error: {days(at['requests'])}). Not in it, lost taps: "
            f"{days(at['lost_taps'])}"
            for n, at in rung["at"].items()
        ),
        "  A lost tap may be one bad line, or a last vote that did arrive.",
    ]


def heading(group: dict[str, Any]) -> str:
    ends = f" ({group['at_game_end']} at game end)"
    n = group["summaries"]
    return (
        f"build {group['commit']} · {group['renderer']}{_thread(group)}{_fallback(group)} · "
        f"{group['device']}: {_many(n, 'summary')}{ends}, "
        f"{_span(group['first'], group['last'])} (UTC)"
    )


def movement(part: dict[str, Any], *, group: bool = False) -> list[str]:
    """The gaps between pictures, or nothing for builds that measured none."""
    pace = part.get("pace") or {}
    rows = [(r["screen"], r) for r in pace.get("screens") or []]
    rows += [(f"change {r['change']}", r) for r in pace.get("changes") or []]
    if not rows:
        return []
    indent = "  " if group else ""
    out = [
        f"{indent}Movement: smooth (the 60-a-second slots a picture came in), pictures a "
        "second; hitches: late (over 25 ms after the one before), over 50 ms, over 100 ms, "
        "worst; of the late, slow page, slow drawing (or a page too busy to take it back). "
        "Low smooth with pictures near due means uneven drawing times, not missing pictures"
    ]
    for title, r in rows:
        smooth = "-" if r["smooth"] is None else f"{r['smooth']:.1%}"
        out.append(
            f"{indent}  {title}{'' if group else _on(r)}: {smooth} smooth "
            f"({r['missed']} missed; {r['pictures']} pictures / {r['due']} due), "
            f"{r['per_second']} a second; "
            f"late {r['late']}, {r['over_50']}, "
            f"{r['over_100']}, {_ms(r['worst'])} ms; page {r['page']}, "
            f"drawing {r['drawing']}"
        )
    return out


def group_text(group: dict[str, Any]) -> list[str]:
    out = [heading(group), *trouble(group), "  Taps, ms median/90th: " + " ".join(LEGS)]
    for tap in group["taps"]:
        legs = " ".join(_spread(tap["legs"].get(leg)) for leg in LEGS)
        idle = f" ({tap['idle']} started nothing)" if tap.get("idle") else ""
        out.append(f"    {tap['kind']} x{tap['taps']}{idle}: {legs}")
    out.append("  Screens: frames, over 50 ms, over 100 ms, worst")
    for s in group["screens"]:
        out.append(
            f"    {s['screen']}: {s['frames']}, {s['over_50']}, {s['over_100']}, "
            f"{_ms(s['worst'])} ms"
        )
    out.extend(movement(group, group=True))
    return out


def groups_text(report: dict[str, Any]) -> list[str]:
    by = report.get("by")
    if not by:
        return []
    out = ["", "By build, renderer and device class, newest first:"]
    for group in by:
        out.append("")
        out.extend(group_text(group))
    left = report.get("groups_left_out", 0)
    if left:
        out.append("")
        out.append(
            f"{left} more group{'s' if left != 1 else ''} left out "
            f"({report['groups']} in all): --groups N shows more, --commit or "
            "--renderer narrows."
        )
    return out


def _filtered(report: dict[str, Any]) -> str:
    only = report.get("filter") or {}
    if not only:
        return ""
    return " (only " + ", ".join(f"{k} {v}" for k, v in only.items()) + ")"


def text(report: dict[str, Any]) -> str:
    out: list[str] = []
    rows = report.get("summaries", 0)
    if not rows:
        why = (
            f"no summaries match{_filtered(report)}."
            if report.get("filter")
            else "no summaries yet."
        )
        server = server_text(report.get("server") or {})
        rung = rung_text(report.get("would_have_rung") or {})
        return "\n".join([f"Field report: {why}", *server, *rung])
    out.append(
        f"Field report: {_many(rows, 'summary')} ({report['at_game_end']} at a game's end, the "
        f"rest before disconnect or tab hide), {report['first'][:13]}h to "
        f"{report['last'][:13]}h (UTC){_filtered(report)}"
    )
    out.append(f"  builds: {_counts(report['commits'])}")
    out.append(f"  summaries by device class: {_counts(report['devices'])}")
    out.extend(trouble(report))
    out.extend(field_since_release.lines(report))
    out.append("")
    out.append("Taps, ms median/90th: " + " ".join(LEGS))
    out.append("  Taps start at lift, holds at press. Screen ends at a Flutter frame.")
    out.append("  Applied ends when the request finishes. Shown times the next Flutter")
    out.append("  frame mark. Neither verifies a vote appeared on screen.")
    for tap in report["taps"]:
        legs = " ".join(_spread(tap["legs"].get(leg)) for leg in LEGS)
        idle = f" ({tap['idle']} started nothing)" if tap.get("idle") else ""
        out.append(f"  {tap['kind']} [{tap['device']}] x{tap['taps']}{idle}: {legs}")
    out.append("")
    out.append(
        "Screens by device class, most long frames first: frames, over 50 ms, "
        "over 100 ms, worst"
    )
    for s in report["screens"][:16]:
        out.append(
            f"  {s['screen']}{_on(s)}: {s['frames']}, {s['over_50']}, {s['over_100']}, "
            f"{_ms(s['worst'])} ms"
        )
    if moved := movement(report):
        out.extend(["", *moved])
    out.append("")
    out.append(
        "Screen changes, slowest first, from their cause (a tap or socket message "
        "within 1 s before): ms median/90th to first frame, to content"
    )
    for c in report["changes"][:12]:
        out.append(
            f"  {c['change']}{_on(c)} x{c['n']}: {_spread(c.get('first'))} "
            f"{_spread(c.get('content'))}"
        )
    for why, title in UNCAUSED:
        found = [u for u in report.get("uncaused", []) if u["why"] == why]
        if found:
            total = sum(u["n"] for u in found)
            out.append(f"  {title} x{total}, counted, not timed:")
            out.extend(f"    {u['change']}{_on(u)} x{u['n']}" for u in found[:8])
    out.append("")
    out.append(
        "Requests, ms median/90th: round trip, server's own (Server-Timing total), "
        "outside the server, database connect; then, where the browser gives "
        "them, a new connection (0: reused), before it went (a preflight, "
        "the queue), wait for the first byte"
    )
    for r in report["requests"][:12]:
        net = (
            " | " + " ".join(_spread(r.get(leg)) for leg in NET_LEGS)
            if any(r.get(leg) for leg in NET_LEGS)
            else ""
        )
        out.append(
            f"  {r['path']} x{r['n']}: {_spread(r.get('round'))} "
            f"{_spread(r.get('server'))} {_spread(r.get('outside'))} "
            f"{_spread(r.get('connect'))}{net}"
        )
    cold = report["cold"]
    out.append("")
    out.append(
        f"Cold starts seen: {cold['boot']} server starting, {cold['db_wake']} "
        f"database waking, in {cold['summaries_with_any']} of {_many(rows, 'summary')}"
    )
    for one in cold["latest"]:
        gap = one.get("gap_s")
        quiet = (
            "" if gap is None else f", {round(gap)} s after the phone's last request"
        )
        out.append(
            f"  {one['received_at'][:13]}h {one['device']} {one['kind']}: "
            f"{one['path']}, round trip {_ms(one.get('round'))} ms, server "
            f"{_ms(one.get('server'))} ms, connect {_ms(one.get('connect'))} ms{quiet}"
        )
    out.extend(server_text(report.get("server") or {}))
    out.extend(rung_text(report.get("would_have_rung") or {}))
    out.extend(groups_text(report))
    return "\n".join(out)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--last", type=int, default=30, help="the last N summaries (30, at most 60)"
    )
    parser.add_argument(
        "--commit", default="", help="only summaries of this build (a hex prefix)"
    )
    parser.add_argument(
        "--renderer",
        default="",
        choices=("", "skwasm", "canvaskit", "unknown"),
        help="only summaries of this renderer (unknown: a build that sent none)",
    )
    parser.add_argument(
        "--groups", type=int, default=None, help="groups shown (6, at most 12)"
    )
    parser.add_argument(
        "--end",
        choices=("end_board", "hidden", "disconnect"),
        default="",
        help="when the summary was sent. Game end may cover only play since the tab returned",
    )
    parser.add_argument(
        "--evenings",
        type=int,
        default=0,
        metavar="N",
        help="instead: the newest N evenings as plain events (at most 20)",
    )
    parser.add_argument("--api", default=LIVE_API, help="the server's origin")
    parser.add_argument("--json", action="store_true", help="the report as JSON")
    args = parser.parse_args(argv)
    key = os.environ.get("FIELD_REPORT_KEY", "")
    if not key:
        print(CLOSED, file=sys.stderr)
        return 2
    try:
        if args.evenings:
            told = field_evenings.fetch(args.api, args.evenings, {KEY_HEADER: key})
            print(
                json.dumps(told, indent=2) if args.json else field_evenings.text(told)
            )
            return 0
        report = fetch(
            args.api, args.last, key, args.commit, args.renderer, args.groups, args.end
        )
        if args.end and report.get("filter", {}).get("end") != args.end:
            print("field-report: server did not apply --end", file=sys.stderr)
            return 2
    except urllib.error.HTTPError as error:
        print(
            CLOSED if error.code == 404 else f"field-report: answered {error.code}",
            file=sys.stderr,
        )
        return 2
    except OSError as error:
        print(f"field-report: could not read {args.api}: {error}", file=sys.stderr)
        return 2
    print(json.dumps(report, indent=2) if args.json else text(report))
    return 0


if __name__ == "__main__":
    sys.exit(main())
