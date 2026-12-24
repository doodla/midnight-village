#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""May main's round of checks be skipped for a merge? Only when every required check already
passed on exactly its files. At any doubt the round runs in full.

    tool/main_round.py <workflow file>   the first job of backend-tests.yml and
                                         flutter-tests.yml, on a push to main
    tool/main_round.py --red             after a run on main (main-red.yml): the first red
                                         round turns the skipping off

A yes needs ALL of this (each has a deliberate break in
.claude/guardrails/tests/test_main_round.py):

1. **The same files.** tool/live_proof.py's own comparison: the merged pull request's head,
   or the tip of a `release/...` branch, has exactly the merge's git tree, and every required
   check succeeded there at the first attempt. One step only, to runs that ran: a skipped
   check is not a success, so a skipped round never proves another.
2. **A full round not long ago.** One that ran on main, passed at the first attempt, fewer
   than `ROUND_DUE_AFTER` changes back and at most `ROUND_DUE_AFTER_HOURS` old: the first
   merge after that runs in full. A red one is a doubt; so is one since then that did not
   end: GitHub calls a job past its time cancelled, like one a newer merge cut off.
3. **Nothing that decides what is checked or built changed since it** (`PROTECTED`), and no
   migration: those go live only after main's own round.
4. **Nobody has to look first.** The first red round opens the issue `SWITCH`. While it is
   open every round is full. No tool closes it: a person does, after looking.

Whoever asks whether main's checks passed on a commit asks `main_passed` (tool/live_proof.py):
a skipped check is neither a pass nor a failure, so what proved it is read again.
"""

import json
import os
import sys
from collections.abc import Callable, Mapping

import promote_live
from live_proof import PROTECTED, WORKFLOWS, Doubt, Proof, _list, _text
from main_red import ROUNDS, gh

SWITCH = "Every merge is checked in full until somebody looks"


def may_skip(proof: Proof, workflow: str, commit: str) -> tuple[str, str]:
    """(what proves these files, the link of `workflow`'s run there), or a doubt."""
    issues = _list(proof.api("issues?state=open&per_page=100"))
    if any(_text(issue, "title").startswith(SWITCH) for issue in issues):
        raise Doubt(f'the issue "{SWITCH}" is open: full rounds until somebody looks')
    path = f"{WORKFLOWS}/{workflow}"
    last = proof.last_full(path, commit)
    full = _text(last, "head_sha")
    if last.get("run_attempt") != 1:
        raise Doubt(f"the last full round needed a second attempt ({full[:10]})")
    for run in proof.on_main(workflow):
        sha, event = _text(run, "head_sha"), _text(run, "event")
        since = run["id"] > last["id"] and event in ("push", "schedule")
        if not since or not proof.own([run], path, sha, event, "main"):
            continue
        if sha != commit and run.get("conclusion") != "success":
            raise Doubt(
                f"the round at {sha[:10]} did not end well: cut off, or still going"
            )
    itself = [p for p in proof.changed(full, commit) if PROTECTED.match(p)]
    if itself:
        raise Doubt(
            f"what checks or builds changed since the last full round ({itself[0]})"
        )
    if proof.migrated(full, commit):
        raise Doubt("a migration since the last full round")
    ((_, pull),) = proof.carried(f"{commit}^", commit)
    how = proof.before_the_merge(commit, pull)
    ran = proof.out("rev-parse", "--verify", how.rsplit(", on ", 1)[1])
    runs = [
        r
        for event in ("pull_request", "push")
        for r in proof.runs_on(ran, event)
        if _text(r, "path").split("@")[0] == path
        and _text(r, "head_repository", "full_name") == proof.repo
        and r.get("conclusion") == "success"
    ]
    return how, _text(max(runs, key=lambda r: r["id"]), "html_url")


def answer(workflow: str, proof: Proof, env: Mapping[str, str]) -> None:
    """For the jobs that wait: `proved=true` on a clear yes, and in the run's summary why."""
    try:
        how, link = may_skip(proof, workflow, env["GITHUB_SHA"])
        out, why = f"by={link}\nproved=true\n", f"proved by {link} ({how})"
    except Doubt as doubt:
        out, why = "proved=false\n", f"the full round runs: {doubt}"
    print(why)
    with open(env["GITHUB_STEP_SUMMARY"], "a") as summary:
        summary.write(f"{why}\n")
    with open(env["GITHUB_OUTPUT"], "a") as output:
        output.write(out)


def turn_off(env: Mapping[str, str], gh: Callable[..., str] = gh) -> None:
    """A red round on main: open the issue `SWITCH`, once."""
    workflow = env["RUN_WORKFLOW"]
    if workflow not in ROUNDS or env["RUN_CONCLUSION"] not in ("failure", "timed_out"):
        return
    listed = gh("issue", "list", "--state", "open", "--limit", "100", "--json", "title")
    if any(i["title"].startswith(SWITCH) for i in json.loads(listed)):
        return
    body = (
        f"**{workflow}** failed on main at {env['RUN_SHA'][:9]}: {env['RUN_URL']}\n\n"
        "Main skips its round of checks for a merge whose files already passed them. This red"
        " round may mean that let something through, so main now checks every merge in full.\n\n"
        "Look at the run: did these files pass before they were merged? If so, find out why it"
        " failed here. Then close this issue by hand: that turns the skipping on again. No tool"
        " closes it."
    )
    gh("issue", "create", "--title", f"{SWITCH}: {workflow}", "--body", body)
    print(f"{workflow} is red on main: every merge is checked in full from now on")


def main(argv: list[str]) -> int:
    if argv == ["--red"]:
        turn_off(os.environ)
        return 0
    (workflow,) = argv
    answer(workflow, promote_live.proof(), os.environ)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
