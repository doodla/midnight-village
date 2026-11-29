#!/usr/bin/env python3
"""`just play-exam`: the play-tester's exam, kept and re-run whenever its definition, the
read-me (beside.py), the strip or the rules it is given (play_rules.py) change.

prepare: eleven play-through folders, `exam-01` to `exam-11`, and `key.json` beside them.
  Five are a change with main's own tree played against main's film (CLEAN: the same game
  played twice; its noise is the camera's). Six are three recorded mistakes of
  tool/breaks_app.py (PLANTED), each played twice: each is put into a commit of its own
  made from main's tree with breaks_kit.apply_edit, never in a branch or a checkout. Each
  play is `just play-through <commit> --always` through the heavy queue, its main pinned
  for the whole exam (PLAY_THROUGH_MAIN), so main's film is played once per table and
  moments and reused. The folders are named in an order shuffled with SEED, and nothing
  in one says what was planted: the key is outside them.
refresh: rewrites each folder's READ-ME-FIRST.md and rules.md from its changed.json
  (beside.record), and with --strips its strips from the films kept in `.films/`: a change
  to the read-me, the rules or the strip is examined without playing again.
score <reports>: reads the reports the lead saved as `<reports>/exam-NN.md`, or
  `<reports>/<model>/exam-NN.md` per model, and prints per model: each planted mistake
  caught or missed (caught: a `sure` fault in one of its moments), the false sure findings
  on the clean folders, the unsure ones, and PASS when every planted mistake was caught
  both times and no clean folder has a sure finding (issue #236).

usage: tool/play_exam.py prepare [--out <dir>] [--only exam-03,...]
       tool/play_exam.py refresh [--out <dir>] [--strips]
       tool/play_exam.py score <reports> [--out <dir>]
"""

import argparse
import datetime
import json
import os
import random
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tool"))
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
import play_verdict  # noqa: E402
from breaks_app import APP  # noqa: E402
from breaks_kit import apply_edit  # noqa: E402
from change_base import MAIN, fetch  # noqa: E402

OUT = ROOT / "frontend" / "build" / "play-exam"
SEED = 236
FIXED = {
    "GIT_AUTHOR_NAME": "play-through",
    "GIT_AUTHOR_EMAIL": "play-through@localhost",
    "GIT_AUTHOR_DATE": "2000-01-01T00:00:00Z",
    "GIT_COMMITTER_NAME": "play-through",
    "GIT_COMMITTER_EMAIL": "play-through@localhost",
    "GIT_COMMITTER_DATE": "2000-01-01T00:00:00Z",
}
END = {"table": "four", "moments": "g1 Drunk: Play again"}
TALK = {"table": "owners", "moments": "g1 Minion: 08 hold My night"}
SEER = {"table": "four", "moments": "guest Seer: night See"}
PLANTED = {
    "the_end_board_opens_without_its_art": {
        **END,
        "where": ["end board reveal"],
        "fault": "the end board opens on a bare sky; main has its banner, roof and"
        " lantern from the first frame",
    },
    "talk_deck_four_to_a_row_or_words_alone": {
        **TALK,
        "where": ["08 talk", "08 its clock", "08 hold My night", "night -> talk"],
        "fault": "the talk's deck is names alone, no portraits; main shows the pictures",
    },
    "the_seers_or_on_a_name": {
        **SEER,
        "where": ["night Seer", "night its clock", "night pick Bea", "night See"],
        "fault": 'the paper of the Seer\'s "or" covers the foot of the name above it',
    },
}
CLEAN = [END, END, TALK, TALK, SEER]
SAID = "[play-exam]"


def git(*args, env=None, stdin=None, raw=False):
    done = subprocess.run(
        ["git", *args],
        cwd=ROOT,
        input=stdin,
        capture_output=True,
        text=True,
        env={**os.environ, **(env or {})},
        check=True,
    )
    return done.stdout if raw else done.stdout.strip()


def exam():
    """[(folder, entry)] in the order SEED shuffles: entry {kind, table, moments, ...}."""
    entries = [{"kind": "clean", **c} for c in CLEAN]
    for name, plant in PLANTED.items():
        entries += [{"kind": "planted", "break": name, **plant}] * 2
    order = list(range(len(entries)))
    random.Random(SEED).shuffle(order)
    return [(f"exam-{i + 1:02d}", dict(entries[j])) for i, j in enumerate(order)]


def planted_commit(main, name):
    """A commit of main's tree with the break `name` put in; main's own tree for None."""
    tree = git("rev-parse", f"{main}^{{tree}}")
    if name:
        brk = next(b for b in APP if b.name == name)
        with tempfile.TemporaryDirectory() as scratch:
            index = {"GIT_INDEX_FILE": str(Path(scratch) / "index")}
            git("read-tree", main, env=index)
            texts = {}
            for edit in brk.edits:
                text = texts.get(edit.path) or git("show", f"{main}:{edit.path}", raw=True)
                texts[edit.path] = apply_edit(text, edit)
            for path, text in texts.items():
                blob = git("hash-object", "-w", "--stdin", stdin=text)
                git("update-index", "--cacheinfo", f"100644,{blob},{path}", env=index)
            tree = git("write-tree", env=index)
    return git("commit-tree", tree, "-p", main, "-m", "candidate", env=FIXED)


def scrub(folder):
    """What a folder may not say: the files the change reached (an empty list is main's
    own tree), and phone-frames' own numbers."""
    changed = folder / "changed.json"
    data = json.loads(changed.read_text())
    data.pop("reached", None)
    changed.write_text(json.dumps(data, indent=1))
    for extra in (folder / "change").glob("pf*"):
        extra.unlink()


def keep_main_film(out, folder):
    data = json.loads((folder / "changed.json").read_text())
    film = Path(data.get("main_film", ""))
    kept = out / ".films" / film.name
    if film.is_dir() and not kept.exists():
        shutil.copytree(film, kept, ignore=shutil.ignore_patterns("pf*"))


def play(sha, entry, main):
    """`just play-through <sha>` through the heavy queue: its exit code."""
    cmd = [
        str(ROOT / "tool" / "heavy.py"),
        "--name",
        "play-exam",
        "--",
        sys.executable,
        str(ROOT / "tool" / "phone_frames" / "play_through.py"),
        sha,
        "--always",
        "--table",
        entry["table"],
        "--moments",
        entry["moments"],
    ]
    env = {**os.environ, "PLAY_THROUGH_MAIN": main}
    return subprocess.call(cmd, cwd=ROOT, env=env)


def prepare(out, only=()):
    started = time.monotonic()
    fetch(ROOT, MAIN, fresh=True)
    main = git("rev-parse", MAIN)
    out.mkdir(parents=True, exist_ok=True)
    key_file = out / "key.json"
    key = json.loads(key_file.read_text()) if key_file.is_file() else {}
    if key.get("main") not in (None, main) and not only:
        print(f"{SAID} main moved since the last prepare: every folder is played again")
        key = {}
    key.update(main=main, seed=SEED, folders=key.get("folders", {}))
    plays = sorted(exam(), key=lambda p: (p[1]["table"], p[1]["moments"]))
    commits = {}
    for folder, entry in plays:
        if only and folder not in only:
            continue
        name = entry.get("break")
        if name not in commits:
            commits[name] = planted_commit(main, name)
        sha = commits[name]
        print(f"{SAID} {folder}: {entry['table']}, {entry['moments']}")
        began = time.monotonic()
        code = play(sha, entry, main)
        made = ROOT / "frontend" / "build" / "play-through" / sha
        target = out / folder
        shutil.rmtree(target, ignore_errors=True)
        if made.is_dir():
            shutil.copytree(made, target)
            scrub(target)
            keep_main_film(out, target)
        entry.update(
            commit=sha,
            exit=code,
            minutes=round((time.monotonic() - began) / 60, 1),
            expect="CLEAN" if entry["kind"] == "clean" else "FAULT",
        )
        key["folders"][folder] = entry
        key["made"] = datetime.datetime.now().isoformat(timespec="seconds")
        key_file.write_text(json.dumps(key, indent=1, sort_keys=True) + "\n")
    minutes = round((time.monotonic() - started) / 60, 1)
    ready = [f for f, e in key["folders"].items() if e.get("exit") == 0]
    print(
        f"{SAID} {len(ready)} of {len(exam())} folders filmed whole in {minutes} min: {out}"
    )
    return 0 if len(ready) == len(exam()) else 3


def refresh(out, strips=False):
    import beside
    import strip

    key = json.loads((out / "key.json").read_text())["folders"]
    for folder in sorted(out.glob("exam-*")):
        data = json.loads((folder / "changed.json").read_text())
        pages = {m["moment"]: m["pages"] for m in data["moments"]}
        if strips:
            film = out / ".films" / Path(data["main_film"]).name
            for old in folder.glob("strip-*.png"):
                old.unlink()
            pages = strip.draw(
                str(folder / "change"), beside=str(film), out=str(folder)
            )
        judged = [{k: v for k, v in m.items() if k != "pages"} for m in data["moments"]]
        keys = ("ref", "sha", "merged", "main", "main_film", "main_reused", "lost")
        facts = {k: data.get(k) for k in keys}
        facts.update({k: data.get(k, "") for k in ("table", "slow_at", "intent")})
        facts["moments"] = key.get(folder.name, {}).get("moments", "")
        facts["games"] = data.get("games", 1)
        beside.record(str(folder), facts, judged, pages)
        scrub(folder)
        print(f"{SAID} {folder.name}: read-me and rules rewritten")
    return 0


def reports(where):
    """{model: {folder: report path}}: per-model subfolders, or the folder itself."""
    found = {}
    for path in sorted(where.rglob("exam-*.md")):
        model = path.parent.name if path.parent != where else "-"
        found.setdefault(model, {})[path.stem] = path
    return found


def judge(entry, path, folder):
    """One report against its key: {state, sure, unsure, caught, other, problem}."""
    got = {"sure": [], "unsure": [], "caught": False, "problem": ""}
    if path is None:
        got["problem"] = "no report"
        return got
    try:
        _, faults = play_verdict.parse(path.read_text())
        problems = play_verdict.against(faults, folder) if folder.is_dir() else []
        if problems:
            raise play_verdict.Refused(problems)
    except play_verdict.Refused as refused:
        got["problem"] = "refused: " + refused.problems[0]
        return got
    where = [w.lower() for w in entry.get("where", [])]
    for f in faults:
        line = f"{f['moment'][1]}: {f['sees'][1]}"
        got[f["certainty"][1]].append(line)
        if f["certainty"][1] == "sure" and any(
            w in f["moment"][1].lower() for w in where
        ):
            got["caught"] = True
    return got


def score(where, out):
    key = json.loads((out / "key.json").read_text())
    every = reports(where)
    if not every:
        print(f"{SAID} no exam-NN.md under {where}")
        return 2
    passed_all = True
    for model, found in every.items():
        print(f"\n## {model}\n")
        passed = True
        false_sure = unsure = 0
        for folder, entry in sorted(key["folders"].items()):
            got = judge(entry, found.get(folder), out / folder)
            unsure += len(got["unsure"])
            if got["problem"]:
                passed = False
                print(f"- {folder} ({entry.get('break') or 'clean'}): {got['problem']}")
                continue
            if entry["kind"] == "clean":
                false_sure += len(got["sure"])
                passed &= not got["sure"]
                said = "clean" if not got["sure"] else f"{len(got['sure'])} FALSE sure"
            else:
                passed &= got["caught"]
                said = "caught" if got["caught"] else "MISSED"
                other = [
                    s
                    for s in got["sure"]
                    if not any(w.lower() in s.lower() for w in entry["where"])
                ]
                if other:
                    said += f"; {len(other)} sure elsewhere, for the lead"
            print(f"- {folder} ({entry.get('break') or 'clean'}): {said}")
            for line in got["sure"] + [f"(unsure) {u}" for u in got["unsure"]]:
                print(f"    {line}")
        print(
            f"\n{model}: false sure findings on the clean folders: {false_sure};"
            f" unsure findings: {unsure}; {'PASS' if passed else 'FAIL'}"
        )
        passed_all &= passed
    return 0 if passed_all else 1


def options():
    a = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    a.add_argument("step", choices=["prepare", "refresh", "score"])
    a.add_argument("reports", nargs="?", help="score: the folder of reports")
    a.add_argument("--out", default=str(OUT), help="where the exam's folders are")
    a.add_argument("--only", default="", help="prepare: these folders (exam-03,...)")
    a.add_argument("--strips", action="store_true", help="refresh: redraw the strips")
    return a


def main(argv=None):
    args = options().parse_args(argv)
    out = Path(args.out)
    if args.step == "prepare":
        only = {x for x in re.split(r"[ ,]+", args.only) if x}
        return prepare(out, only)
    if args.step == "refresh":
        return refresh(out, args.strips)
    if not args.reports:
        print(f"{SAID} score needs the folder of reports")
        return 2
    return score(Path(args.reports), out)


if __name__ == "__main__":
    sys.exit(main())
