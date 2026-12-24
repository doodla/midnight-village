#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""The watch between merges (.github/workflows/live-watch.yml): looks, and says so.

`look` runs the live-game check (tool/deployed_check.py, deep, with sockets). When it
fails it waits PAUSE seconds and runs it once more. The verdict: `ok`; `hiccup` (failed,
then passed); `down` (failed twice, a red run). It hands on the verdict and which parts
failed, in the words of PARTS only.

`say` keeps the issues (the one job that may write them):
- down: opens ONE issue, "the live game may be down", with nobody on it;
- still down at the next watch, or a part only the owner can mend (OWNERS: a plan used
  up, a paused project): the owner is put on it, once;
- the second look passed, or the first: closes it;
- a hiccup, or more than LATE hours since the watch before: a line in the text of the
  closed issue "live watch: hiccups" (a changed text notifies nobody). A hiccup can be
  a real fault that comes and goes, so it is kept, not dropped.
The issues are public: they hold the parts' words, a time and the run's address, never
what a server answered.

`--rehearse <verdict>` touches no live address, uses issues of its own ("rehearsal: ...")
and puts nobody on them.

usage: tool/live_watch.py look --api <origin> --app <origin> [--rehearse ok|hiccup|down]
       tool/live_watch.py say [--rehearse ...]   (reads the job's environment; needs `gh`)
"""

import argparse
import json
import os
import re
import signal
import subprocess
import sys
import time
from datetime import UTC, datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import by_path

PAUSE = 120  # seconds between the two looks: a sleeping database is awake by then
LATE = 12  # hours without a watch worth a line
KEPT = 100  # lines the hiccups' issue keeps
DOWN = "the live game may be down"
HICCUPS = "live watch: hiccups"
HICCUPS_TEXT = (
    "Failed once and passed two minutes later, or a watch that came late. Newest first."
    " Nothing to do here; the same part again and again is a real fault."
)
WATCH = "the watch itself"
VERCEL = "Vercel (paused)"
# the check's steps -> the word an issue may say
PARTS = {
    "the server's health": "the server",
    "the app and its server": "the app",
    "Start and Join": "Start and Join",
    "a deal and a restart are heard on the socket": "a deal heard on the socket",
}
DEEP = "its database and Redis answer"
OWNERS = {
    "the database": "Neon's console: is the month's compute used up?",
    "Redis": "Upstash's console: are the month's commands used up?",
    VERCEL: "Vercel's dashboard: is a project paused?",
}
WORDS = {*PARTS.values(), *OWNERS, "the server's deep check", WATCH}


def parts_of(failures: list[str]) -> list[str]:
    """The closed words for what the check said ("<step>: <what happened>")."""
    words = []
    for failure in failures:
        step, _, said = failure.partition(": ")
        if re.search(r"DEPLOYMENT_PAUSED|answered 402", said):
            words.append(VERCEL)
        elif step == DEEP:
            broken = [
                word
                for mark, word in (
                    ("database failed", "the database"),
                    ("redis failed", "Redis"),
                )
                if mark in said
            ]
            words += broken or ["the server's deep check"]
        else:
            words.append(PARTS.get(step, WATCH))
    return list(dict.fromkeys(words))


def look(check, sleep=time.sleep) -> tuple[str, list[str]]:
    """(verdict, parts) of one watch. `check()` returns the check's failures."""
    first = parts_of(check())
    if not first:
        return "ok", []
    print(f"\nFailed. Looking once more in {PAUSE} s.\n", flush=True)
    sleep(PAUSE)
    second = parts_of(check())
    return ("down", second) if second else ("hiccup", first)


class GitHub:
    """This repository's issues and the watch's runs, through `gh api`."""

    def __init__(self, repo: str):
        self.repo = repo

    def call(self, *args: str, body: dict | None = None):
        sent = ["--input", "-"] if body is not None else []
        out = subprocess.run(
            ["gh", "api", *args, *sent],
            input=json.dumps(body) if body is not None else None,
            capture_output=True,
            text=True,
            check=True,
        ).stdout
        return json.loads(out) if out.strip() else None

    def find(self, title: str, state: str) -> dict | None:
        """The newest issue of ours called `title`: nobody else's counts."""
        found = self.call(
            f"repos/{self.repo}/issues?creator=github-actions%5Bbot%5D"
            f"&state={state}&sort=updated&per_page=100"
        )
        return next((i for i in found if i["title"] == title), None)

    def open(self, title: str, text: str) -> int:
        made = self.call(
            f"repos/{self.repo}/issues", body={"title": title, "body": text}
        )
        return made["number"]

    def change(self, number: int, **fields) -> None:
        self.call("-X", "PATCH", f"repos/{self.repo}/issues/{number}", body=fields)

    def comment(self, number: int, text: str) -> None:
        self.call(f"repos/{self.repo}/issues/{number}/comments", body={"body": text})

    def assign(self, number: int, who: str) -> None:
        self.call(
            f"repos/{self.repo}/issues/{number}/assignees", body={"assignees": [who]}
        )

    def last_watch(self, this_run: str) -> datetime | None:
        """When the watch before this one started."""
        runs = self.call(
            f"repos/{self.repo}/actions/workflows/live-watch.yml/runs"
            "?branch=main&per_page=5"
        )["workflow_runs"]
        before = [r["created_at"] for r in runs if str(r["id"]) != this_run]
        return datetime.fromisoformat(max(before)) if before else None


def keep_line(github, title: str, line: str) -> None:
    """`line` on top of the closed standing issue, made the first time."""
    issue = github.find(title, "all")
    if issue is None:
        number, lines = github.open(title, HICCUPS_TEXT), []
    else:
        number = issue["number"]
        lines = [x for x in (issue["body"] or "").splitlines() if x.startswith("- ")]
    text = "\n".join([HICCUPS_TEXT, "", f"- {line}", *lines[: KEPT - 1]])
    github.change(number, body=text, state="closed")


def say(github, verdict, parts, *, url, owner, now, before=None, rehearsal=False):
    """What one finished watch does to the issues."""
    mark = "rehearsal: " if rehearsal else ""
    at = f"{now:%d %b %Y %H:%M} UTC"
    named = ", ".join(parts)
    issue = github.find(mark + DOWN, "open")
    if verdict == "down":
        theirs = [OWNERS[p] for p in parts if p in OWNERS]
        line = f"{at}, failed twice, two minutes apart: **{named}**. {url}"
        if theirs:
            line += "\n\nLook here first: " + " ".join(theirs)
        if issue is None:
            number = github.open(
                mark + DOWN,
                f"{line}\n\nThis closes itself when a watch passes"
                ' (docs/dev/deploy-vercel.md, "The watch between merges").',
            )
        else:
            number = issue["number"]
            github.comment(number, line)
        if issue is not None or theirs:
            if rehearsal:
                print("rehearsal: the owner would be put on it now")
            elif not (issue or {}).get("assignees"):
                github.assign(number, owner)
    elif issue is not None:
        github.comment(issue["number"], f"{at}: the live game works again. {url}")
        github.change(issue["number"], state="closed")
    if verdict == "hiccup":
        keep_line(github, mark + HICCUPS, f"{at}: {named}, once. {url}")
    if before and (hours := (now - before).total_seconds() / 3600) > LATE:
        keep_line(
            github, mark + HICCUPS, f"{at}: no watch for {hours:.0f} hours. {url}"
        )


def heard(result: str, verdict: str, parts: str) -> tuple[str, list[str]]:
    """What the looking job handed on; with no verdict, the watch itself broke."""
    words = [p for p in parts.split("|") if p in WORDS]
    if verdict in ("ok", "hiccup", "down"):
        return verdict, words
    print(f"the looking job ended as {result} with no verdict")
    return "down", [WATCH]


REHEARSED = {
    "ok": [[]],
    "hiccup": [["Start and Join: rehearsed"], []],
    "down": [["Start and Join: rehearsed"], ["Start and Join: rehearsed"]],
}


def main(argv=None) -> int:
    p = argparse.ArgumentParser(description=(__doc__ or "").split("\n")[0])
    p.add_argument("what", choices=("look", "say"))
    p.add_argument("--api")
    p.add_argument("--app")
    p.add_argument("--rehearse", choices=("", *REHEARSED), default="")
    args = p.parse_args(argv)
    if args.what == "look":
        if args.rehearse:
            answers = iter(REHEARSED[args.rehearse])
            verdict, parts = look(lambda: next(answers), sleep=lambda _s: None)
        else:
            check = by_path.load(Path(__file__).resolve().parent / "deployed_check.py")
            signal.signal(signal.SIGTERM, check.stop_like_ctrl_c)
            verdict, parts = look(
                lambda: check.run(args.api, args.app, sockets=True, deep=True)
            )
        print(f"\nverdict: {verdict}{': ' if parts else ''}{', '.join(parts)}")
        if out := os.environ.get("GITHUB_OUTPUT"):
            with open(out, "a") as f:
                f.write(f"verdict={verdict}\nparts={'|'.join(parts)}\n")
        return 1 if verdict == "down" else 0
    env = os.environ
    github = GitHub(env["GITHUB_REPOSITORY"])
    verdict, parts = heard(env["RESULT"], env["VERDICT"], env["PARTS"])
    say(
        github,
        verdict,
        parts,
        url=f"{env['GITHUB_SERVER_URL']}/{env['GITHUB_REPOSITORY']}/actions/runs/{env['GITHUB_RUN_ID']}",
        owner=env["GITHUB_REPOSITORY_OWNER"],
        now=datetime.now(UTC),
        before=None if args.rehearse else github.last_watch(env["GITHUB_RUN_ID"]),
        rehearsal=bool(args.rehearse),
    )
    print(f"said: {verdict} {', '.join(parts)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
