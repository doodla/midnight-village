"""What each play-tester read, from its transcript: the check that holds the exam.

Nothing limits a reader's Read or Glob to the folder it is given, so `just play-exam score
--transcripts <dir>` reads every transcript (`*.jsonl`, one JSON event a line, as Claude
Code keeps a helper's) under `<dir>`. A transcript is a reader's when its first prompt
names an exam folder (`.../exam-NN`) and its `.meta.json`, when there is one, says
`play-tester`; its model is the one its replies name (or its
`.meta.json`). A report is void when no transcript of its model and folder is found, when
its reader was given another folder than the exam's, used a tool but Read and Glob, or read
or globbed a path outside its folder (after `..` and links are resolved). The harness's own
hand-back call (`DELIVERY`), which every helper's transcript ends with, is how its report
reaches the lead: it reads and runs nothing, so it is not counted.
"""

import json
import os
import re
from pathlib import Path

NAMED = re.compile(r"(/[^\s`'\"<>()]*?\bexam-\d\d)(?![\w-])")
TOOLS = ("Read", "Glob")
DELIVERY = "SubagentHandback"
AGENT = "play-tester"


def events(path):
    for line in Path(path).read_text().splitlines():
        try:
            yield json.loads(line)
        except ValueError:
            continue


def words(message):
    content = (message or {}).get("content")
    if isinstance(content, str):
        return content
    return " ".join(x.get("text", "") for x in content or [] if isinstance(x, dict))


def reader(path):
    """{folder, given, model, calls: [(tool, input, cwd)]}, or None: not an exam reader."""
    given, model, calls = None, "", []
    for event in events(path):
        message = event.get("message") or {}
        if given is None and event.get("type") == "user":
            found = NAMED.findall(words(message))
            if not found:
                return None
            given = found[0]
        if event.get("type") != "assistant":
            continue
        model = model or message.get("model", "")
        for part in message.get("content") or []:
            if isinstance(part, dict) and part.get("type") == "tool_use":
                calls.append(
                    (part.get("name"), part.get("input") or {}, event.get("cwd"))
                )
    meta = Path(str(path).removesuffix(".jsonl") + ".meta.json")
    told = json.loads(meta.read_text()) if meta.is_file() else {}
    if given is None or told.get("agentType", AGENT) != AGENT:
        return None
    model = model or told.get("model", "")
    return {"folder": Path(given).name, "given": given, "model": model, "calls": calls}


def target(tool, given, cwd):
    """The path a call reaches: Read's file, Glob's pattern under its path."""
    if tool == "Read":
        return given.get("file_path", "")
    pattern = given.get("pattern", "")
    base = given.get("path") or cwd or "/"
    return pattern if pattern.startswith("/") else os.path.join(base, pattern)


def outside(found, folder):
    """Why a reader's report is void: [problem], none when it stayed in `folder`."""
    home = os.path.realpath(folder)
    if os.path.realpath(found["given"]) != home:
        return [f"its reader was given {found['given']}, not {folder}"]
    out = []
    for tool, given, cwd in found["calls"]:
        if tool == DELIVERY:
            continue
        if tool not in TOOLS:
            out.append(f"its reader used {tool}")
            continue
        path = os.path.realpath(target(tool, given, cwd))
        if path != home and not path.startswith(home + os.sep):
            out.append(f"its reader's {tool} reached {path}, outside {folder}")
    return out


def readers(where):
    """[reader] of every exam transcript under `where`."""
    every = (reader(p) for p in sorted(Path(where).rglob("*.jsonl")))
    return [r for r in every if r]


def void(found, model, folder):
    """Why the report of `model` on `folder` is void, from the readers `found`."""
    mine = [
        r
        for r in found
        if r["folder"] == Path(folder).name and (model == "-" or model in r["model"])
    ]
    if not mine:
        return [f"no transcript of its reader ({model}, {Path(folder).name})"]
    return [p for r in mine for p in outside(r, folder)]
