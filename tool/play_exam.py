#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""`just play-exam`: the play-tester's exam, kept and re-run whenever its definition, the
read-me (beside.py), the strip or the rules it is given (play_rules.py) change.

prepare: eleven play-through folders, `exam-01` to `exam-11`, in `--out`. Five are a
  change with main's own tree played against main's film (CLEAN: the same game played
  twice; its noise is the camera's). Six are three recorded mistakes of
  tool/play_exam_plants.py (PLANTED), each played twice: each is put into a commit of its own
  made from main's tree with breaks_kit.apply_edit, never in a branch or a checkout. Each
  play is `just play-through <commit> --always` through the heavy queue, its main pinned
  for the whole exam (PLAY_THROUGH_MAIN), so main's film is played once per table and
  moments and reused. The folders are named in an order shuffled with SEED.
  The key (`key.json`) and main's films (`.films/`) go to `--key-dir`, never in or around
  `--out`. Each folder is rebuilt (rebuild): no sha, no path, nothing but its pictures
  differs between a clean folder and a planted one; then the play-through's own output
  and its cached checkout of each commit are removed (forget).
refresh: rebuilds each folder from its changed.json and the key, and with --strips its
  strips from the kept films: a change to the read-me, the rules or the strip is examined
  without playing again, and a folder of an older shape comes out in this one.
score <reports> --transcripts <dir>: reads the reports the lead saved as
  `<reports>/exam-NN.md`, or `<reports>/<model>/exam-NN.md` per model, and prints per
  model: each planted mistake caught or missed (caught: a `sure` fault, as the verdict
  leaves it, at one of its moments whose rule is one the key names for it: each rule
  line of its screen's rules.md the mistake breaks, none it leaves whole; `refresh`
  writes them into the key; a mistake the key marks `still` is
  caught too by the verdict "unexplained", its still differing with nothing stated), the
  false sure findings on the clean folders, the unsure ones, and PASS when every planted
  mistake was caught both times and no clean folder has a sure finding or an unexplained
  still (issue #236). A report whose reader read anything
  outside its own folder is VOID and fails (play_transcripts.py): that check holds the
  exam; the rebuilding and forgetting are hygiene.

usage: tool/play_exam.py prepare --key-dir <dir> [--out <dir>] [--only exam-03,...]
       tool/play_exam.py refresh --key-dir <dir> [--out <dir>] [--strips]
       tool/play_exam.py score <reports> --key-dir <dir> --transcripts <dir> [--out <dir>]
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
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tool"))
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
import base_film  # noqa: E402
import play_transcripts  # noqa: E402
import play_verdict  # noqa: E402
from breaks_kit import apply_edit  # noqa: E402
from change_base import MAIN, fetch  # noqa: E402
from play_exam_plants import PLANTS  # noqa: E402

OUT = ROOT / "frontend" / "build" / "play-exam"
BUILT = ROOT / "frontend" / "build" / "play-through"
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
PLANTED: dict[str, dict[str, Any]] = {
    "the_end_board_opens_without_its_art": {
        **END,
        "where": ["end board reveal"],
        "fault": "the end board opens on a bare sky; main has its banner, roof and"
        " lantern from the first frame",
        "rules": [
            "One light: the lantern",
            "One death mark: the black ribbon",
            "The banner lies furled on the roof",
            "The banner is taken up off the roof and unrolls down, once",
            "the stamp lifts off and the ribbon is pinned on",
            "Then the dealt cards and seals come out, the pool comes on",
        ],
    },
    "talk_deck_four_to_a_row_or_words_alone": {
        **TALK,
        "where": ["08 talk", "08 its clock", "08 hold My night", "night -> talk"],
        "fault": "the talk's deck is names alone, no portraits; main shows the pictures",
        "rules": [
            "Deck: in columns, sized to the room under My night",
            "Holding a deck portrait opens 03b",
        ],
    },
    "the_seers_or_on_a_name": {
        **SEER,
        "where": ["night Seer", "night its clock", "night pick Bea", "night See"],
        "fault": 'the paper of the Seer\'s "or" covers the foot of the name above it',
        "still": True,
        "rules": [
            "A player's name is never truncated",
            "A name is never cut, also in the middle of a motion",
            "Reading floor: body and names 14 px",
        ],
    },
}
CLEAN = [END, END, TALK, TALK, SEER]
SAID = "[play-exam]"


def git(*args, env=None, stdin=None, raw=False, check=True):
    done = subprocess.run(
        ["git", *args],
        cwd=ROOT,
        input=stdin,
        capture_output=True,
        text=True,
        env={**os.environ, **(env or {})},
        check=check,
    )
    return done.stdout if raw else done.stdout.strip()


def exam():
    """[(folder, entry)] in the order SEED shuffles: entry {kind, table, moments, ...}."""
    entries: list[dict] = [{"kind": "clean", **c} for c in CLEAN]
    for name, plant in PLANTED.items():
        entries += [{"kind": "planted", "break": name, **plant}] * 2
    order = list(range(len(entries)))
    random.Random(SEED).shuffle(order)
    return [(f"exam-{i + 1:02d}", dict(entries[j])) for i, j in enumerate(order)]


def planted_commit(main, name):
    """A commit of main's tree with the break `name` put in; main's own tree for None."""
    tree = git("rev-parse", f"{main}^{{tree}}")
    if name:
        brk = next(b for b in PLANTS if b.name == name)
        with tempfile.TemporaryDirectory() as scratch:
            index = {"GIT_INDEX_FILE": str(Path(scratch) / "index")}
            git("read-tree", main, env=index)
            texts = {}
            for edit in brk.edits:
                text = texts.get(edit.path) or git(
                    "show", f"{main}:{edit.path}", raw=True
                )
                texts[edit.path] = apply_edit(text, edit)
            for path, text in texts.items():
                blob = git("hash-object", "-w", "--stdin", stdin=text)
                git("update-index", "--cacheinfo", f"100644,{blob},{path}", env=index)
            tree = git("write-tree", env=index)
    return git("commit-tree", tree, "-p", main, "-m", "candidate", env=FIXED)


def scrub(folder):
    """What a folder may not say: the files the change reached (an empty list is main's
    own tree), phone-frames' own numbers, and the change film's own pages."""
    changed = folder / "changed.json"
    data = json.loads(changed.read_text())
    data.pop("reached", None)
    changed.write_text(json.dumps(data, indent=1))
    change = folder / "change"
    for extra in [*change.glob("pf*"), *change.glob("strip-*")]:
        extra.unlink()


def rebuild(folder, entry, keys, strips=False):
    """The folder's read-me, rules.md and changed.json from its moments and its key entry
    alone, so a clean and a planted folder of the same pictures are the same bytes."""
    import beside
    import strip

    data = json.loads((folder / "changed.json").read_text())
    pages = {m["moment"]: m["pages"] for m in data["moments"]}
    film = keys / ".films" / entry["main_film"]
    judged = [{k: v for k, v in m.items() if k != "pages"} for m in data["moments"]]
    if all((f / "film.jsonl").is_file() for f in (folder / "change", film)):
        judged = beside.timed(judged, folder / "change", film)
    if strips:
        for old in folder.glob("strip-*.png"):
            old.unlink()
        pages = strip.draw(
            str(folder / "change"),
            beside=str(film),
            out=str(folder),
            shown=beside.drawn(judged),
        )
    facts = {"ref": folder.name, "table": entry["table"], "moments": entry["moments"]}
    facts.update({k: data.get(k, "") for k in ("slow_at", "intent")})
    facts.update(games=data.get("games", 1), lost=data.get("lost"))
    beside.record(str(folder), facts, judged, pages)
    scrub(folder)


def keep_main_film(keys, folder):
    """Main's film the folder was played against, kept in the key's folder: its name."""
    film = Path(json.loads((folder / "changed.json").read_text()).get("main_film", ""))
    kept = keys / ".films" / film.name
    if film.is_dir() and not kept.exists():
        shutil.copytree(film, kept, ignore=shutil.ignore_patterns("pf*"))
    return film.name


def forget(sha):
    """What playing `sha` left on this machine: its play-through output and its cached
    checkout (a worktree of the planted commit)."""
    name = base_film.slug(sha)
    shutil.rmtree(BUILT / name, ignore_errors=True)
    place = base_film.cache_dir() / f"change-{name}"
    if place.exists():
        git("worktree", "remove", "--force", str(place), check=False)
        shutil.rmtree(place, ignore_errors=True)
    place.with_name(place.name + ".lock").unlink(missing_ok=True)
    git("worktree", "prune", check=False)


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


def read_key(keys):
    key_file = keys / "key.json"
    return json.loads(key_file.read_text()) if key_file.is_file() else {}


def write_key(keys, key):
    keys.mkdir(parents=True, exist_ok=True)
    key["made"] = datetime.datetime.now().isoformat(timespec="seconds")
    (keys / "key.json").write_text(json.dumps(key, indent=1, sort_keys=True) + "\n")


def filmed(made):
    changed = made / "changed.json"
    return changed.is_file() and "moments" in json.loads(changed.read_text())


def prepare(out, keys, only=()):
    started = time.monotonic()
    fetch(ROOT, MAIN, fresh=True)
    main = git("rev-parse", MAIN)
    out.mkdir(parents=True, exist_ok=True)
    key = read_key(keys)
    if key.get("main") not in (None, main) and not only:
        print(f"{SAID} main moved since the last prepare: every folder is played again")
        key = {}
    key.update(main=main, seed=SEED, folders=key.get("folders", {}))
    plays = sorted(exam(), key=lambda p: (p[1]["table"], p[1]["moments"]))
    commits = {}
    try:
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
            made = BUILT / base_film.slug(sha)
            target = out / folder
            shutil.rmtree(target, ignore_errors=True)
            if filmed(made):
                shutil.copytree(made, target, ignore=shutil.ignore_patterns("pf*"))
                entry["main_film"] = keep_main_film(keys, target)
                rebuild(target, entry, keys)
            entry.update(
                commit=sha,
                exit=code,
                minutes=round((time.monotonic() - began) / 60, 1),
                expect="CLEAN" if entry["kind"] == "clean" else "FAULT",
            )
            key["folders"][folder] = entry
            write_key(keys, key)
    finally:
        for sha in commits.values():
            forget(sha)
    minutes = round((time.monotonic() - started) / 60, 1)
    ready = [f for f, e in key["folders"].items() if e.get("exit") == 0]
    print(
        f"{SAID} {len(ready)} of {len(exam())} folders filmed whole in {minutes} min: {out}"
    )
    return 0 if len(ready) == len(exam()) else 3


def refresh(out, keys, strips=False):
    key = read_key(keys)
    now = dict(exam())
    for folder, entry in sorted(key.get("folders", {}).items()):
        target = out / folder
        if not (target / "changed.json").is_file():
            continue
        data = json.loads((target / "changed.json").read_text())
        entry.setdefault("main_film", Path(data.get("main_film", "")).name)
        entry.update(now[folder])
        rebuild(target, entry, keys, strips)
        print(f"{SAID} {folder}: rebuilt")
    write_key(keys, key)
    return 0


def reports(where):
    """{model: {folder: report path}}: per-model subfolders, or the folder itself."""
    found = {}
    for path in sorted(where.rglob("exam-*.md")):
        model = path.parent.name if path.parent != where else "-"
        found.setdefault(model, {})[path.stem] = path
    return found


def names_its_rule(fault, rules, named):
    for quote in play_verdict.QUOTE.findall(fault["rule"][1]):
        rule = play_verdict.rule_of(quote, rules)
        if rule and any(n in rule for n in named):
            return True
    return False


def judge(entry, path, folder, void=()):
    """One report against its key: {sure, unsure, caught, elsewhere, problem}."""
    got: dict[str, Any] = {
        "sure": [],
        "unsure": [],
        "caught": False,
        "elsewhere": 0,
        "problem": "",
    }
    got["unexplained"] = []
    if path is None:
        got["problem"] = "no report"
        return got
    if void:
        got["problem"] = "VOID: " + "; ".join(void)
        return got
    try:
        said, _, faults = play_verdict.verdict(path.read_text(), folder)
    except play_verdict.Refused as refused:
        got["problem"] = "refused: " + refused.problems[0]
        return got
    rules = play_verdict.rules_of((folder / "rules.md").read_text())
    where = [w.lower() for w in entry.get("where", [])]
    named = [play_verdict.plain(r) for r in entry.get("rules", [])]
    for f in faults:
        why = f" ({f['why']})" if f.get("why") else ""
        got[f["certainty"][1]].append(f"{f['moment'][1]}: {f['sees'][1]}{why}")
        if f["certainty"][1] != "sure":
            continue
        at = any(w in f["moment"][1].lower() for w in where)
        if at and names_its_rule(f, rules, named):
            got["caught"] = True
        else:
            got["elsewhere"] += 1
    if said == "unexplained":
        got["unexplained"] = [
            f"{m} ({', '.join(pages)})" for m, pages in play_verdict.unexplained(folder)
        ]
        if entry.get("still") and not got["caught"]:
            got["caught"] = "unexplained"
    return got


def score(where, out, keys, transcripts):
    key = read_key(keys)
    every = reports(where)
    if not every or not key:
        print(f"{SAID} no exam-NN.md under {where}, or no key.json in {keys}")
        return 2
    readers = play_transcripts.readers(transcripts)
    passed_all = True
    for model, found in every.items():
        print(f"\n## {model}\n")
        passed = True
        false_sure = unsure = 0
        for folder, entry in sorted(key["folders"].items()):
            path = found.get(folder)
            void = play_transcripts.void(readers, model, out / folder) if path else []
            got = judge(entry, path, out / folder, void)
            unsure += len(got["unsure"])
            if got["problem"]:
                passed = False
                print(f"- {folder} ({entry.get('break') or 'clean'}): {got['problem']}")
                continue
            if entry["kind"] == "clean":
                false_sure += len(got["sure"])
                passed &= not got["sure"] and not got["unexplained"]
                said = "clean" if not got["sure"] else f"{len(got['sure'])} FALSE sure"
                if got["unexplained"]:
                    said = "UNEXPLAINED still" if said == "clean" else said
            else:
                passed &= bool(got["caught"])
                said = {True: "caught", False: "MISSED"}.get(got["caught"])
                said = said or f"caught: {got['caught']}"
                if got["elsewhere"]:
                    said += f"; {got['elsewhere']} sure not naming it, for the lead"
            print(f"- {folder} ({entry.get('break') or 'clean'}): {said}")
            for line in (
                got["sure"]
                + [f"(unsure) {u}" for u in got["unsure"]]
                + [f"unexplained: {u}" for u in got["unexplained"]]
            ):
                print(f"    {line}")
        print(
            f"\n{model}: false sure findings on the clean folders: {false_sure};"
            f" unsure findings: {unsure}; {'PASS' if passed else 'FAIL'}"
        )
        passed_all &= passed
    return 0 if passed_all else 1


def apart(out, keys):
    """The key's folder may not be the exam's, nor hold it, nor sit inside it."""
    a, b = out.resolve(), keys.resolve()
    return a != b and a not in b.parents and b not in a.parents


def options():
    a = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    a.add_argument("step", choices=["prepare", "refresh", "score"])
    a.add_argument("reports", nargs="?", help="score: the folder of reports")
    a.add_argument("--out", default=str(OUT), help="where the exam's folders are")
    a.add_argument("--key-dir", required=True, help="the key and main's films")
    a.add_argument("--transcripts", help="score: the readers' transcripts (*.jsonl)")
    a.add_argument("--only", default="", help="prepare: these folders (exam-03,...)")
    a.add_argument("--strips", action="store_true", help="refresh: redraw the strips")
    return a


def main(argv=None):
    args = options().parse_args(argv)
    out, keys = Path(args.out), Path(args.key_dir)
    if not apart(out, keys):
        print(f"{SAID} --key-dir {keys} is in or around --out {out}. Fix: apart")
        return 2
    if args.step == "prepare":
        only = {x for x in re.split(r"[ ,]+", args.only) if x}
        return prepare(out, keys, only)
    if args.step == "refresh":
        return refresh(out, keys, args.strips)
    if not args.reports or not args.transcripts:
        print(f"{SAID} score needs the folder of reports and --transcripts <dir>")
        return 2
    return score(Path(args.reports), out, keys, Path(args.transcripts))


if __name__ == "__main__":
    sys.exit(main())
