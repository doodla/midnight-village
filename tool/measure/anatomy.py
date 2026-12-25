"""Where helpers' time goes. Reads this session's helper records on disk; prints numbers and command names only."""

import collections
import datetime
import glob
import json
import os
import re

root = max(
    glob.glob(
        os.path.expanduser("~/.claude/projects/-home-user-midnight-village/*.jsonl")
    ),
    key=os.path.getmtime,
)[:-6]


def when(s):
    return datetime.datetime.fromisoformat(s.replace("Z", "+00:00")).timestamp()


def kind(name, i):
    if name != "Bash":
        return name
    c = re.sub(r"'[^']*'|\"[^\"]*\"", "", i.get("command", ""))
    for k, r in (
        ("handover", r"handover"),
        ("piece-check", r"piece-check|piece_check"),
        ("heavy/gate", r"heavy|gate-full"),
        ("flutter test", r"flutter test|just look|contact"),
        ("pytest", r"pytest|just test"),
        ("commit", r"git commit"),
        ("git", r"\bgit\b"),
        ("brief", r"brief"),
        ("read", r"\b(cat|sed|rg|grep|ls|head|tail|find|wc)\b"),
    ):
        if re.search(r, c):
            return k
    return "other bash"


tot, n, rows = collections.Counter(), collections.Counter(), []
for f in sorted(
    glob.glob(root + "/subagents/**/*.jsonl", recursive=True), key=os.path.getmtime
):
    try:
        meta = json.load(open(f[:-6] + ".meta.json")).get("agentType", "?")
    except OSError:
        meta = "?"
    use, last, t, calls, out, first, longest = (
        {},
        None,
        collections.Counter(),
        collections.Counter(),
        0,
        None,
        (0, ""),
    )
    seen = set()
    for line in open(f):
        try:
            d = json.loads(line)
        except ValueError:
            continue
        if d.get("type") not in ("user", "assistant") or not d.get("timestamp"):
            continue
        at = when(d["timestamp"])
        first = first or at
        m = d["message"]
        c = m.get("content")
        if d["type"] == "assistant":
            if last is not None:
                t["model"] += max(0, at - last)
            if m.get("id") not in seen:
                seen.add(m.get("id"))
                out += (m.get("usage") or {}).get("output_tokens", 0)
            for b in c if isinstance(c, list) else []:
                if b.get("type") == "tool_use":
                    use[b["id"]] = kind(b["name"], b["input"])
                    calls[use[b["id"]]] += 1
        else:
            ks = (
                [
                    use.get(b.get("tool_use_id"), "?")
                    for b in c
                    if isinstance(b, dict) and b.get("type") == "tool_result"
                ]
                if isinstance(c, list)
                else []
            )
            gap = max(0, at - last) if last is not None else 0
            k = ks[0] if ks else "idle until woken"
            t[k] += gap
            longest = max(longest, (round(gap), k))
        last = at
    if first is None:
        continue
    rows.append(
        (
            round((last - first) / 60),
            meta,
            out,
            sum(calls.values()),
            {k: round(v / 60, 1) for k, v in t.most_common(6)},
            longest,
        )
    )
    tot.update({(meta, k): v for k, v in t.items()})
    n[meta] += 1
for a in n:
    s = sum(v for (x, _), v in tot.items() if x == a)
    print(
        a,
        n[a],
        "helpers",
        round(s / 3600, 1),
        "h:",
        ", ".join(
            f"{k} {100 * v / s:.0f}%"
            for (x, k), v in tot.most_common()
            if x == a and v / s > 0.015
        ),
    )
rows = [r for r in rows if "developer" in r[1]]
print(
    "newest 25 builders of",
    len(rows),
    "(minutes, kind, tokens written, calls, minutes by what, longest single wait in s)",
)
for r in rows[-25:]:
    print(*r)
