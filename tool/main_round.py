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
   merge after that runs in full. A red one is a doubt.
3. **Nothing that decides what is checked or built changed since it** (`PROTECTED`), and no
   migration: those go live only after main's own round.
4. **Nobody has to look first.** The first red round opens the issue `SWITCH`. While it is
   open every round is full. No tool closes it: a person does, after looking.

Whoever asks whether main's checks passed on a commit asks `main_passed`: a skipped check is
neither a pass nor a failure, so the proof is read again.
"""

import datetime
import json
import os
import sys
from collections.abc import Callable, Mapping

import promote_live
from live_proof import (
    PROTECTED,
    WORKFLOWS,
    Doubt,
    NotYet,
    Proof,
    _list,
    _text,
)
from main_red import gh

ROUND_DUE_AFTER = 25  # changes on main since the last full round: this one runs in full
ROUND_DUE_AFTER_HOURS = 26  # a day, and two hours to spare
SWITCH = "Every merge is checked in full until somebody looks"
FIRST_JOB = "files already passed"  # how the name of each workflow's first job ends
WATCHED = ("Backend Tests", "Flutter Tests")


def last_full(proof: Proof, workflow: str, commit: str, now: datetime.datetime) -> dict:
    """The run of the last full round of `workflow` on main, or a doubt when it is red, too
    old or too many changes back."""
    path = f"{WORKFLOWS}/{workflow}"
    wanted = proof.workflows(commit)[path]
    line = proof.out(
        "rev-list", "--first-parent", f"--max-count={ROUND_DUE_AFTER}", commit
    ).splitlines()
    for run in proof.ended_on_main(workflow):
        sha, event = str(run.get("head_sha")), str(run.get("event"))
        if event not in ("push", "schedule"):
            continue
        if not proof.own([run], path, sha, event, "main"):
            continue
        if run.get("conclusion") != "success":
            raise Doubt(f"{workflow} is red on main ({sha[:10]})")
        if run.get("run_attempt") != 1:
            raise Doubt(f"{workflow} needed a second attempt on main ({sha[:10]})")
        ended = {j.get("name"): j.get("conclusion") for j in proof.jobs_of(run)}
        if any(ended.get(name) != "success" for name in wanted):
            continue  # a skipped round says nothing new
        if sha not in line:
            raise Doubt(f"{ROUND_DUE_AFTER} changes since the last full round")
        age = now - datetime.datetime.fromisoformat(_text(run, "run_started_at"))
        if age > datetime.timedelta(hours=ROUND_DUE_AFTER_HOURS):
            raise Doubt(
                f"the last full round is over {ROUND_DUE_AFTER_HOURS} hours old"
            )
        return run
    raise Doubt(f"no full round of {workflow} among its newest runs on main")


def passed_before(proof: Proof, commit: str) -> tuple[str, str, str, str]:
    """(in words, the commit, the event, the branch) of the checks that passed on exactly
    `commit`'s files before it was merged."""
    ((_, pull),) = proof.carried(f"{commit}^", commit)
    try:
        how = proof.by_its_own_checks(commit, pull)
        return how, pull["head"]["sha"], "pull_request", pull["head"]["ref"]
    except Doubt as own:
        try:
            how = proof.by_a_joined_branch(commit)
        except Doubt as joined:
            raise Doubt(f"{own}; {joined}") from joined
    # "the joined checks of <branch>, on <commit>"
    branch, short = how.removeprefix("the joined checks of ").split(", on ")
    return how, proof.out("rev-parse", "--verify", short), "push", branch


def may_skip(
    proof: Proof, workflow: str, commit: str, now: datetime.datetime
) -> tuple[str, str]:
    """(what proves these files, the link of `workflow`'s run there), or a doubt."""
    issues = _list(proof.api("issues?state=open&per_page=100"))
    if any(_text(issue, "title").startswith(SWITCH) for issue in issues):
        raise Doubt(f'the issue "{SWITCH}" is open: full rounds until somebody looks')
    full = last_full(proof, workflow, commit, now)["head_sha"]
    itself = [p for p in proof.changed(full, commit) if PROTECTED.match(p)]
    if itself:
        raise Doubt(
            f"what checks or builds changed since the last full round ({itself[0]})"
        )
    if proof.migrated(full, commit):
        raise Doubt("a migration since the last full round")
    how, ran, event, branch = passed_before(proof, commit)
    path = f"{WORKFLOWS}/{workflow}"
    runs = proof.own(proof.runs_on(ran, event), path, ran, event, branch)
    return how, _text(max(runs, key=lambda r: r["id"]), "html_url")


def main_passed(proof: Proof, commit: str) -> str:
    """What says main's checks passed on `commit`: its own round, or, where that was skipped,
    the proof. NotYet while it may still come, a Doubt when it did not pass."""
    runs, skipped = proof.runs_on(commit, "push"), False
    for path, wanted in proof.workflows(commit).items():
        mine = proof.own(runs, path, commit, "push", "main")
        newest = max(mine, key=lambda r: r["id"], default={})
        if newest.get("status") != "completed":
            raise NotYet(f"{path} has not finished on {commit[:10]}")
        if newest.get("conclusion") != "success":
            raise Doubt(f"{path} ended {newest.get('conclusion')} on {commit[:10]}")
        jobs = {_text(j, "name"): j.get("conclusion") for j in proof.jobs_of(newest)}
        first = [ended for name, ended in jobs.items() if name.endswith(FIRST_JOB)]
        rest = {ended for name, ended in jobs.items() if not name.endswith(FIRST_JOB)}
        # by every job, not by the checks' names: GitHub never fills in a skipped matrix job's
        if first == ["success"] and rest == {"skipped"}:
            skipped = True
        elif {jobs.get(name) for name in wanted} != {"success"}:
            raise Doubt(f"{path} did not pass in full on {commit[:10]}")
    return passed_before(proof, commit)[0] if skipped else "main's own round"


def answer(
    workflow: str, proof: Proof, env: Mapping[str, str], now: datetime.datetime
) -> None:
    """For the jobs that wait: `proved=true` on a clear yes, and in the run's summary why."""
    try:
        how, link = may_skip(proof, workflow, env["GITHUB_SHA"], now)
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
    if workflow not in WATCHED or env["RUN_CONCLUSION"] not in ("failure", "timed_out"):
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


def proof_here() -> Proof:
    def get(path: str) -> object:
        status, body = promote_live.ask_github(path)
        if status != 200:
            raise Doubt(f"GitHub answered {status} to {path.split('?')[0]}")
        return body

    return Proof(
        promote_live.git,
        get,
        os.environ["GITHUB_REPOSITORY"],
        promote_live.required_checks(),
    )


def main(argv: list[str]) -> int:
    if argv == ["--red"]:
        turn_off(os.environ)
        return 0
    (workflow,) = argv
    answer(workflow, proof_here(), os.environ, datetime.datetime.now(datetime.UTC))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
