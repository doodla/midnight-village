#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""The watch between merges (.github/workflows/live-watch.yml): looks, and says so.

`ask` decides whether a start by the schedule looks at all: not when the newest look passed
and started under EVERY ago, or is still going, or was the second in a row to fail. When
GitHub cannot say, or `ask` breaks, only the start of every third hour looks (the workflow
knows it by its cron line), so the database's free hours last, and `say` keeps a line.

`look` runs the live-game check (tool/deployed_check.py, deep, with sockets). When it
fails it waits PAUSE seconds and runs it once more. The verdict: `ok`; `hiccup` (failed,
then passed); `down` (failed twice, a red run). It hands on the verdict and which parts
failed, in the words of PARTS only.

`say` keeps the issues (the one job that may write them):
- down: opens ONE issue, "the live game may be down", with nobody on it;
- still down at the next watch, or a part only the owner can mend (OWNERS: a plan used
  up, a paused project): the owner is put on it, once, and hears no more from the issue
  until it works: each further look that fails is a line in its text (a changed text
  notifies nobody);
- the second look passed, or the first: closes it;
- a hiccup, or more than LATE hours since the watch before: a line in the text of the
  closed issue "live watch: hiccups". A hiccup can be a real fault that comes and
  goes, so it is kept, not dropped.
The issues are public: they hold the parts' words, a time and the run's address, never
what a server answered.

`--rehearse <verdict>` touches no live address, uses issues of its own ("rehearsal: ...")
and puts nobody on them.

usage: tool/live_watch.py ask    (reads the job's environment; needs `gh`)
       tool/live_watch.py look --api <origin> --app <origin> [--rehearse ok|hiccup|down]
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
from collections.abc import Iterable, Iterator
from datetime import UTC, datetime, timedelta
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import by_path

PAUSE = 120  # seconds between the two looks: a sleeping database is awake by then
EVERY = timedelta(hours=2.5)  # from one good look's start to the next look
GOING = timedelta(minutes=45)  # the look job's limit: one "going" for longer hangs
LATE = 12  # hours without a watch worth a line
UNANSWERED = (
    "GitHub did not say when the last look was. Until it does, the watch looks every"
    " 3 hours at most: if this line comes back, mend `ask` in tool/live_watch.py."
)
LOOK = "Live game works right now"  # the look job; skipped when a run stops early
REHEARSAL = "Live Watch (rehearsal)"  # the title of a run that touches no live address
NEVER = (None, None, None)  # no look found: its run, start and end
# Runs asked for their jobs, one call each until two looks are found. About six stop early
# between two looks (two starts an hour for EVERY).
ASKED = 14
TRIES = 3  # of each call to GitHub, ten seconds apart
ANSWER = 30  # seconds one such call may take
KEPT = 100  # lines the hiccups' issue keeps
AGAIN = "\n\nStill down since, newest first:\n\n"
AGAIN_KEPT = 20  # lines of it
DOWN = "the live game may be down"
HICCUPS = "live watch: hiccups"
HICCUPS_TEXT = (
    "Failed once and passed two minutes later, or a watch that came late. Newest first."
    " Nothing to do unless a line says so; the same part again and again is a real fault."
)
WATCH = "the watch itself"
TIMERS = "the timers"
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
WORDS = {*PARTS.values(), *OWNERS, TIMERS, "the server's deep check", WATCH}


def parts_of(failures: list[str]) -> list[str]:
    """The closed words for what the check said ("<step>: <what happened>")."""
    words = []
    for failure in failures:
        step, _, said = failure.partition(": ")
        if re.search(r"DEPLOYMENT_(PAUSED|DISABLED)|answered 402", said):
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
        elif step in PARTS and "did not end by itself" in said:
            words.append(TIMERS)
        else:
            words.append(PARTS.get(step, WATCH))
    return list(dict.fromkeys(words))


def look(check, sleep=time.sleep, hand_on=lambda _p: None) -> tuple[str, list[str]]:
    """(verdict, parts) of one watch. `check()` returns the check's failures.
    `hand_on` gets the first look's parts at once: a watch cut off later still names them."""
    first = parts_of(check())
    if not first:
        return "ok", []
    hand_on(first)
    print(f"\nFailed. Looking once more in {PAUSE} s.\n", flush=True)
    sleep(PAUSE)
    second = parts_of(check())
    return ("down", second) if second else ("hiccup", first)


class NoAnswer(Exception):
    """GitHub did not do what was asked, TRIES times."""


class GitHub:
    """This repository's issues and the watch's runs, through `gh api`."""

    def __init__(self, repo: str):
        self.repo = repo

    def call(self, *args: str, body: dict | None = None, tries: int = TRIES):
        """GitHub's answer; asked up to `tries` times, ANSWER seconds each."""
        sent = ["--input", "-"] if body is not None else []
        for left in reversed(range(tries)):
            try:
                done = subprocess.run(
                    ["gh", "api", *args, *sent],
                    input=json.dumps(body) if body is not None else None,
                    capture_output=True,
                    text=True,
                    timeout=ANSWER,
                )
            except subprocess.TimeoutExpired:
                said = f"no answer in {ANSWER} s"
            else:
                if done.returncode == 0:
                    return json.loads(done.stdout) if done.stdout.strip() else None
                said = done.stderr.strip()
            print(f"gh api {args[-1]}: {said}", flush=True)
            if left:
                time.sleep(10)
        raise NoAnswer(args[-1])

    def find(self, title: str, state: str) -> dict | None:
        """The newest issue of ours called `title`: nobody else's counts."""
        found = self.call(
            f"repos/{self.repo}/issues?creator=github-actions%5Bbot%5D"
            f"&state={state}&sort=updated&per_page=100"
        )
        return next((i for i in found if i["title"] == title), None)

    def open(self, title: str, text: str) -> int:
        """The new issue's number. One whose answer was lost is looked for first, so
        a second try does not open a second issue."""
        for left in reversed(range(TRIES)):
            try:
                made = self.call(
                    f"repos/{self.repo}/issues",
                    body={"title": title, "body": text},
                    tries=1,
                )
            except NoAnswer:
                if not left:
                    raise
                time.sleep(10)
                made = self.find(title, "open")
            if made:
                return made["number"]
        raise NoAnswer(title)

    def change(self, number: int, **fields) -> None:
        self.call("-X", "PATCH", f"repos/{self.repo}/issues/{number}", body=fields)

    def comment(self, number: int, text: str) -> None:
        self.call(f"repos/{self.repo}/issues/{number}/comments", body={"body": text})

    def assign(self, number: int, who: str) -> None:
        self.call(
            f"repos/{self.repo}/issues/{number}/assignees", body={"assignees": [who]}
        )

    def looks(self, this_run: str) -> Iterator[tuple[int, datetime, str | None]]:
        """The other runs that really looked, newest first: (run, the look's start, how it
        ended; None: going). A run's own colour says nothing: stopped early is green."""
        runs = self.call(
            f"repos/{self.repo}/actions/workflows/live-watch.yml/runs"
            "?branch=main&per_page=20"
        )["workflow_runs"]
        others = [
            r["id"]
            for r in runs
            if str(r["id"]) != this_run and r["display_title"] != REHEARSAL
        ]
        for run in others[:ASKED]:
            for job in self.call(f"repos/{self.repo}/actions/runs/{run}/jobs")["jobs"]:
                ended = job["conclusion"]
                never_began = ended == "cancelled" and not job["steps"]
                if job["name"] == LOOK and ended != "skipped" and not never_began:
                    yield run, datetime.fromisoformat(job["started_at"]), ended

    def last_watch(self, this_run: str) -> datetime | None:
        """When the look before this run's started, however it ended."""
        looks = self.looks(this_run)
        return next((at for run, at, _ in looks if run < int(this_run)), None)


class Unsure(Exception):
    """GitHub's runs do not say when the last look was."""


def nothing_due(looks: Iterable[tuple], now: datetime) -> str | None:
    """What a start that looks at nothing says; None: a look is due. Only the newest look
    counts, so after one that failed the next start looks again. After two in a row the
    owner has been told: looks go back to EVERY, or each start would be one more red run,
    and GitHub may mail those. Any "due" must end with the look it brings: what could stay
    due for ever is Unsure."""
    looks = iter(looks)
    _, started, ended = next(looks, NEVER)
    if started is None:
        raise Unsure("no look among the last runs")
    age = now - started
    if age < timedelta(0) or (ended is None and age >= GOING):
        raise Unsure(f"a look that started {started} and ended {ended}")
    if ended is None:
        good = next((at for _, at, how in looks if how == "success"), None)
    elif age >= EVERY:
        return None
    elif ended == "success":
        good = started
    else:
        before = next(looks, NEVER)[2]
        if ended == before == "failure":
            return (
                "Nothing was looked at. The last two looks failed, the newest"
                f" {started:%H:%M} UTC: the open issue says so."
            )
        if ended != "failure" and before not in ("success", "failure"):
            raise Unsure(f"the last two looks ended {ended} and {before}")
        return None
    last = f"started {good:%d %b %Y %H:%M} UTC" if good else "is not in the last runs"
    going = "" if ended else " One is going now."
    return f"Nothing was looked at.{going} The last good look {last}."


def ask(github, this_run: str, now: datetime) -> tuple[str, str]:
    """`due` ("yes", "no" or "unknown", from GitHub's own runs) and what the run says."""
    try:
        nothing = nothing_due(github.looks(this_run), now)
    except (
        NoAnswer,
        Unsure,
        AttributeError,
        KeyError,
        TypeError,
        ValueError,
    ) as error:
        print(f"::warning::{UNANSWERED} ({error!r})")
        return "unknown", UNANSWERED
    return ("no", nothing) if nothing else ("yes", "")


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


def say(github, verdict, parts, *, url, owner, now, rehearsal=False, cut=False):
    """What one finished watch does to the issues."""
    mark = "rehearsal: " if rehearsal else ""
    at = f"{now:%d %b %Y %H:%M} UTC"
    named = ", ".join(parts)
    issue = github.find(mark + DOWN, "open")
    if verdict == "down":
        theirs = [OWNERS[p] for p in parts if p in OWNERS]
        how = "the watch could not finish" if cut else "failed twice, two minutes apart"
        line = f"{at}, {how}: **{named}**. {url}"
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
        if issue is not None or theirs:
            if rehearsal:
                print("rehearsal: the owner would be put on it now")
            elif not (issue or {}).get("assignees"):
                github.assign(number, owner)
        if issue is not None:  # last: a line lost must not cost the owner's name
            first, *since = (issue["body"] or "").split(AGAIN)
            lines = [x for x in "".join(since).splitlines() if x.startswith("- ")]
            lines = [f"- {' '.join(line.split())}", *lines[: AGAIN_KEPT - 1]]
            github.change(number, body=first + AGAIN + "\n".join(lines))
    elif issue is not None:
        github.comment(issue["number"], f"{at}: the live game works again. {url}")
        github.change(issue["number"], state="closed")
    if verdict == "hiccup":
        keep_line(github, mark + HICCUPS, f"{at}: {named}, once. {url}")


def say_if_late(github, before: datetime | None, *, url, now) -> None:
    """A line when the watch before this one was more than LATE hours ago."""
    if before and (hours := (now - before).total_seconds() / 3600) > LATE:
        line = f"{now:%d %b %Y %H:%M} UTC: no watch for {hours:.0f} hours. {url}"
        keep_line(github, HICCUPS, line)


def heard(result: str, verdict: str, parts: str) -> tuple[str, list[str]]:
    """What the looking job handed on; with no verdict it broke or was cut off, and
    the parts are its first look's, if it got that far."""
    words = [p for p in parts.split("|") if p in WORDS]
    if verdict in ("ok", "hiccup", "down"):
        return verdict, words
    print(f"the looking job ended as {result} with no verdict")
    return "down", words or [WATCH]


REHEARSED = {
    "ok": [[]],
    "hiccup": [["Start and Join: rehearsed"], []],
    "down": [["Start and Join: rehearsed"], ["Start and Join: rehearsed"]],
}


def main(argv=None) -> int:
    p = argparse.ArgumentParser(description=(__doc__ or "").split("\n")[0])
    p.add_argument("what", choices=("ask", "look", "say"))
    p.add_argument("--api")
    p.add_argument("--app")
    p.add_argument("--rehearse", choices=("", *REHEARSED), default="")
    args = p.parse_args(argv)
    if args.what == "look":

        def hand_on(parts, verdict=""):
            if out := os.environ.get("GITHUB_OUTPUT"):
                with open(out, "a") as f:
                    f.write(f"verdict={verdict}\nparts={'|'.join(parts)}\n")

        if args.rehearse:
            answers = iter(REHEARSED[args.rehearse])
            verdict, parts = look(
                lambda: next(answers), sleep=lambda _s: None, hand_on=hand_on
            )
        else:
            check = by_path.load(Path(__file__).resolve().parent / "deployed_check.py")
            signal.signal(signal.SIGTERM, check.stop_like_ctrl_c)
            verdict, parts = look(
                lambda: check.run(
                    args.api, args.app, sockets=True, deep=True, timers=True
                ),
                hand_on=hand_on,
            )
        print(f"\nverdict: {verdict}{': ' if parts else ''}{', '.join(parts)}")
        hand_on(parts, verdict)
        return 1 if verdict == "down" else 0
    env = os.environ
    github = GitHub(env["GITHUB_REPOSITORY"])
    if args.what == "ask":
        due, said = ask(github, env["GITHUB_RUN_ID"], datetime.now(UTC))
        with open(env["GITHUB_OUTPUT"], "a") as f:
            f.write(f"due={due}\n")
        if said:
            print(f"::notice::{said}")
            with open(env["GITHUB_STEP_SUMMARY"], "a") as f:
                f.write(f"{said}\n")
        return 0
    verdict, parts = heard(env["RESULT"], env["VERDICT"], env["PARTS"])
    repo, run = env["GITHUB_REPOSITORY"], env["GITHUB_RUN_ID"]
    url = f"{env['GITHUB_SERVER_URL']}/{repo}/actions/runs/{run}"
    now = datetime.now(UTC)
    say(
        github,
        verdict,
        parts,
        url=url,
        owner=env["GITHUB_REPOSITORY_OWNER"],
        now=now,
        rehearsal=bool(args.rehearse),
        cut=not env["VERDICT"],
    )
    print(f"said: {verdict} {', '.join(parts)}")
    if not args.rehearse:  # after the alarm: a failure here can no longer stop it
        if env["UNANSWERED"] == "true":
            keep_line(github, HICCUPS, f"{now:%d %b %Y %H:%M} UTC: {UNANSWERED} {url}")
        say_if_late(github, github.last_watch(run), url=url, now=now)
    return 0


if __name__ == "__main__":
    sys.exit(main())
