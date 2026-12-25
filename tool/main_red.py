#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Says when main is red, in one place, and takes it back when main is green.

A merge is checked again on main itself unless the same files already passed
(tool/main_round.py), and the recorded breaks run once a week.
Two pull requests that were each green can still break main between them, and
until now nobody was told: the next builder met the failure as if it were theirs.

Run by .github/workflows/main-red.yml after each of main's own runs:
- a run failed and no issue is open: open ONE issue, "main is red", naming the
  check, the run and the merge it ran on (that merge, or one since the last green
  run: a newer merge replaces an older one's run), and whether these same files had
  passed before they were merged;
- a run failed and the issue is open: add a line to it;
- the newest "Deployed Check" was cancelled: told in the same issue, for older ones may have
  stepped aside for it, and what they carried may not be live;
- a run passed and the issue is open: when the newest run of every watched
  workflow on main has passed, close it.

usage: tool/main_red.py     (reads the run from the workflow's environment; needs `gh`)
"""

import json
import os
import subprocess
import sys

import promote_live
from live_proof import Doubt, skipped

TITLE = "main is red"
WATCHED = (
    "Backend Tests",
    "Flutter Tests",
    "PR Description",
    "Deployed Check",
    "Guards bite",
)
WEEKLY = "Guards bite"
LIVE = "Deployed Check"
ROUNDS = ("Backend Tests", "Flutter Tests")  # may be skipped (tool/main_round.py)


def decide(
    conclusion: str, issue_open: bool, others_green: bool, weekly: bool = False
) -> str:
    """What to do about one finished run on main: open, add, close or nothing. A weekly
    run that was cut short is red too: GitHub calls one past its limit cancelled, and the
    next is a week away."""
    if conclusion in ("failure", "timed_out") or (weekly and conclusion == "cancelled"):
        return "add" if issue_open else "open"
    if conclusion == "success" and issue_open and others_green:
        return "close"
    return "nothing"


def opening(weekly: bool) -> str:
    """What a new issue says broke main. No merge runs the breaks, so any merge since the
    last green weekly run may have."""
    if weekly:
        return (
            "Any merge since the last green weekly run may have broken it. Pull requests"
            " do not run it.\n\nAfter the fix merges, start it by hand (Actions,"
            f' "{WEEKLY}", Run workflow): this issue closes itself once that passes.'
        )
    return (
        "This is the first failing run on main: the merge named above broke it, or one since"
        " main's last green run (a newer merge replaces an older one's run: `git log`"
        " between the two). Pull requests opened or re-run since then"
        " show the same failure and it is not theirs.\n\nThis issue closes itself when"
        " main's newest runs have all passed."
    )


def newest_release(url: str) -> bool:
    """Whether no later release carries what the one at `url` did; also when GitHub lists
    none: better told once too often."""
    asks = ("--branch", "main", "--workflow", LIVE, "--limit", "1", "--json", "url")
    runs = json.loads(gh("run", "list", *asks))
    return not runs or runs[0]["url"] == url


def gh(*args: str) -> str:
    return subprocess.run(
        ["gh", *args], capture_output=True, text=True, check=True
    ).stdout


def open_issue() -> int | None:
    found = json.loads(
        gh(
            "issue",
            "list",
            "--state",
            "open",
            "--search",
            f'"{TITLE}" in:title',
            "--json",
            "number,title",
        )
    )
    return next((i["number"] for i in found if i["title"].startswith(TITLE)), None)


def newest_passed(workflow: str) -> bool:
    """Its newest run on main itself passed, or none of those listed is main's own. An empty
    list is no answer, so not passed; that cannot last: each watched workflow runs at every
    merge or every week, and the end of its first run asks again. A pull request's branch
    in someone's copy can be called main too. A run by hand counts for the weekly breaks
    alone: "Flutter Tests" by hand can redraw the pictures it then compares. A round main
    skipped is no pass: the newest that ran decides."""
    started = {"push", "schedule"} | (
        {"workflow_dispatch"} if workflow == WEEKLY else set()
    )
    runs = json.loads(
        gh(
            "run",
            "list",
            "--branch",
            "main",
            "--workflow",
            workflow,
            "--limit",
            "50",  # more than the merges between two full rounds
            "--json",
            "databaseId,conclusion,status,event",
        )
    )
    if not runs:
        print(f"GitHub lists no run of {workflow}; the next run on main asks again")
        return False
    # the next try of the live game may be ten changes away, so one by hand that did not pass
    # counts, and so does one that waits or was cancelled: the run it overtook ends green
    # without a try
    try:
        own = next(
            (
                r
                for r in runs
                if (r["event"] in started and not was_skipped(workflow, r))
                or (workflow == LIVE and r["conclusion"] != "success")
            ),
            None,
        )
    except Doubt as doubt:
        print(f"{workflow}: {doubt}; the next run on main asks again")
        return False
    if own is None:
        return not any(r["event"] in started for r in runs)
    return (own["status"], own["conclusion"]) == ("completed", "success")


def was_skipped(workflow: str, run: dict) -> bool:
    if workflow not in ROUNDS or run["conclusion"] != "success":
        return False
    seen = gh("run", "view", str(run["databaseId"]), "--json", "jobs")
    return skipped(json.loads(seen)["jobs"])


def passed_before(sha: str) -> str:
    """The run in which exactly these files had passed every check, or ''."""
    try:
        return promote_live.proof().before_the_merge(sha)
    except Exception as trouble:  # noqa: BLE001 (whatever it is, the issue must open)
        print(f"where these files had passed is not known: {trouble!r}")
        return ""


def main() -> int:
    conclusion = os.environ["RUN_CONCLUSION"]
    workflow, url = os.environ["RUN_WORKFLOW"], os.environ["RUN_URL"]
    sha, title = (
        os.environ["RUN_SHA"][:9],
        os.environ.get("RUN_COMMIT", "").splitlines()[0:1],
    )
    merge = f"{sha} ({title[0]})" if title else sha
    number = open_issue()
    cut_off = workflow == LIVE and conclusion == "cancelled" and newest_release(url)
    action = decide(
        conclusion,
        number is not None,
        number is not None
        and conclusion == "success"
        and all(newest_passed(w) for w in WATCHED),
        weekly=workflow == WEEKLY or cut_off,
    )
    line = f"**{workflow}** failed on main at {merge}: {url}"
    why = opening(weekly=workflow == WEEKLY)
    if cut_off:
        line = f"**{workflow}** was cancelled at {merge}: {url}"
        why = (
            "What it carries, with the releases that stepped aside for it, may not be live."
            ' To put it live, open that same run and press "Re-run all jobs", or merge'
            " something: the next merge takes it along. This issue closes itself once either"
            " has passed and main's other newest runs have too; a new one started by hand"
            " does not close it."
        )
    elif workflow == LIVE:  # the live game is tried once in ten changes or more
        line += " (the run's summary lists every change since the last try that passed)"
    elif action in ("open", "add") and workflow in ROUNDS:
        if how := passed_before(os.environ["RUN_SHA"]):
            line = (
                f"**{workflow}** passed in {how}, failed here: {url}, main at {merge}"
            )
    if action == "open":
        gh(
            "issue",
            "create",
            "--title",
            f"{TITLE}: {workflow}",
            "--body",
            f"{line}\n\n{why}",
        )
        print(f"main is red: opened an issue for {workflow} at {merge}")
    elif action == "add":
        gh("issue", "comment", str(number), "--body", line)
        print(f"main is red: added {workflow} at {merge} to #{number}")
    elif action == "close":
        gh(
            "issue",
            "close",
            str(number),
            "--comment",
            f"main is green again at {merge}: {url}",
        )
        print(f"main is green: closed #{number}")
    else:
        print(f"main: {workflow} {conclusion} at {merge}; nothing to say")
    return 0


if __name__ == "__main__":
    sys.exit(main())
