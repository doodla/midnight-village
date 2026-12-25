"""told.py WORD [WORD ...]: what was I told, and what did I tell others? Searches this session's own
full record on disk, compactions included. Newest first; a later word overturns an earlier one."""

import glob
import json
import os
import re
import sys
import time

W = [w.lower() for w in sys.argv[1:]] or sys.exit(__doc__)
D = os.path.expanduser("~/.claude/projects/-home-user-midnight-village/")
seen, hits = set(), []


def add(at, who, text):
    if text not in seen and all(w in text.lower() for w in W):
        seen.add(text)
        hits.append((at, who, text))


for line in open(max(glob.glob(D + "*.jsonl"), key=os.path.getmtime)):
    d = json.loads(line)
    m = d.get("message")
    if not isinstance(m, dict) or d.get("isSidechain") or d.get("isCompactSummary"):
        continue
    c, at = m.get("content"), d.get("timestamp", "")
    if isinstance(c, str):
        if not re.match(r"<system|This session is being", c) and not re.search(
            "cross-session-message|agent-message|<task-notification>", c
        ):
            add(at, "typed or task", c)
        c = [{"text": c}]
    for b in c or []:
        if b.get("type") == "tool_use":
            if b["name"].endswith("send_message"):
                add(
                    at,
                    "ME to " + str(b["input"].get("session_id"))[-6:],
                    str(b["input"].get("message")),
                )
            continue
        t = b.get("text") or b.get("content") or ""
        if not isinstance(t, str):
            t = " ".join(x.get("text", "") for x in t if isinstance(x, dict))
        for who, body in re.findall(
            r'<cross-session-message from-session="([^"]+)">(.*?)</cross-session-message>',
            t,
            re.S,
        ):
            add(at, who[-6:], body.split("do not reach it.")[-1].strip())
hits.sort(reverse=True)
for at, who, t in hits[:6]:
    i = min(t.lower().find(w) for w in W)
    print(f"{at[5:16]} {who}: ...{t[max(0, i - 250) : i + 450]}...\n")
print(len(hits), "found for", W)
open(os.path.expanduser("~/told.log"), "a").write(
    f"{time.strftime('%FT%TZ', time.gmtime())}\t{' '.join(W)}\t{len(hits)}\n"
)
