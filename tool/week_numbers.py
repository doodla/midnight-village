#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""The week's numbers for the owner's board: `just week-numbers`.

Reads GitHub only, with `gh api` (REST). A week is the 7 days ending on a date (today,
UTC, unless `--end YYYY-MM-DD`): the pull requests counted are the ones merged in it.

    Hours from opened to merged   each merged pull request, and the median.
    Rounds of fixes               pushes of new code that came after a push whose checks
                                  had all passed. GitHub records no review (no review,
                                  no comment, no request), so this stands in for "fixes
                                  after the first review": new code is a commit that is
                                  not a merge; a push is a commit the checks ran on.
                                  A push after a red or still running push is a fix of
                                  the checks, not counted. A draft runs only the fast
                                  checks, so those alone say whether its push passed.
    False alarms                  a job that failed, then passed on the same commit with
                                  no new code: a later attempt of the same workflow run,
                                  or a run started by hand. Counted on merged pull
                                  requests' branches and on main. Editing a description
                                  starts a new run of "PR Description", which is a fix,
                                  not a rerun: never counted. Nor is the check that is
                                  red on every draft on purpose.
    Check minutes                 each job's started-to-completed time, summed over every
                                  workflow run (every attempt) on a merged pull request's
                                  commits.

usage: tool/week_numbers.py [--end YYYY-MM-DD] [--json] [--repo OWNER/NAME]
"""

import argparse
import itertools
import json
import statistics
import subprocess
import sys
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, date, datetime, timedelta
from urllib.parse import urlencode

from live_proof import red_on_purpose

REPO = "doodla/midnight-village"
PAGE = 100
GREEN = ("success", "skipped", "neutral")
FAILED = ("failure", "timed_out")

COUNTS = {
    "hours": "Hours from a pull request being opened to its merge.",
    "rounds": (
        "Pushes of new code after a push whose checks had all passed (of a draft: the fast "
        "ones it runs). GitHub records no review, so this stands in for fixes after review."
    ),
    "false_alarms": (
        "A check that failed, then passed on the same commit with no new code: a rerun "
        "or a run started by hand."
    ),
    "check_minutes": (
        "Job time, started to completed, of every workflow run on a merged pull "
        "request's commits, reruns included."
    ),
}


class GitHub:
    def __init__(self, repo: str = REPO):
        self.repo = repo

    def get(self, path: str, **params):
        query = f"?{urlencode(params)}" if params else ""
        done = subprocess.run(
            ["gh", "api", f"repos/{self.repo}/{path}{query}"],
            capture_output=True,
            text=True,
        )
        if done.returncode != 0:
            sys.exit(f"gh api repos/{self.repo}/{path} failed: {done.stderr.strip()}")
        return json.loads(done.stdout)


def items(gh, path: str, key: str | None = None, **params):
    """Every item of a paged list, one page at a time (the caller may stop early)."""
    page = 1
    while True:
        got = gh.get(path, per_page=PAGE, page=page, **params)
        found = got[key] if key else got
        yield from found
        if len(found) < PAGE:
            return
        page += 1


def when(text: str) -> datetime:
    return datetime.fromisoformat(text.replace("Z", "+00:00"))


def stamp(moment: datetime) -> str:
    return moment.strftime("%Y-%m-%dT%H:%M:%SZ")


def window(end: date) -> tuple[datetime, datetime]:
    """[start, stop): the 7 days ending on `end`, midnight UTC to midnight UTC."""
    stop = datetime(end.year, end.month, end.day, tzinfo=UTC) + timedelta(days=1)
    return stop - timedelta(days=7), stop


def merged_pulls(gh, start: datetime, stop: datetime) -> list[dict]:
    found = []
    pulls = items(gh, "pulls", state="closed", sort="updated", direction="desc")
    for pull in pulls:
        if when(pull["updated_at"]) < start:
            break
        merged = pull.get("merged_at")
        if merged and start <= when(merged) < stop:
            found.append(pull)
    return sorted(found, key=lambda p: p["merged_at"])


def job_seconds(job: dict) -> float:
    if not (job.get("started_at") and job.get("completed_at")):
        return 0.0
    return max(
        0.0, (when(job["completed_at"]) - when(job["started_at"])).total_seconds()
    )


def jobs_of(gh, runs: list[dict]) -> dict[int, list[dict]]:
    def fetch(run):
        return list(
            items(gh, f"actions/runs/{run['id']}/jobs", key="jobs", filter="all")
        )

    with ThreadPoolExecutor(max_workers=8) as pool:
        return {
            run["id"]: jobs
            for run, jobs in zip(runs, pool.map(fetch, runs), strict=True)
        }


def false_alarms(runs: list[dict], jobs: dict[int, list[dict]]) -> list[dict]:
    """Each (commit, workflow, job) that failed and then passed with no new code."""
    tries = defaultdict(list)
    for run in runs:
        for job in jobs.get(run["id"], []):
            ended = job.get("completed_at") and job.get("conclusion")
            if ended and not red_on_purpose(job):
                key = (run["head_sha"], run["name"], job["name"])
                tries[key].append((when(job["completed_at"]), job["conclusion"], run))
    found = []
    for (sha, workflow, name), seen in sorted(tries.items()):
        seen.sort(key=lambda t: t[0])
        for at, conclusion, run in seen:
            if conclusion not in FAILED:
                continue
            later = [
                r
                for t, c, r in seen
                if c == "success"
                and t > at
                and (r["id"] == run["id"] or r["event"] == "workflow_dispatch")
            ]
            if later:
                found.append({"sha": sha[:9], "workflow": workflow, "job": name})
                break
    return found


def passed(run: dict, jobs: list[dict]) -> bool:
    """Every check the run made passed. A draft's run is red on purpose: its other jobs,
    each at its last attempt, say."""
    if run["status"] != "completed":
        return False
    if run["conclusion"] in GREEN:
        return True
    last = {j["name"]: j for j in sorted(jobs, key=lambda j: j["run_attempt"])}
    red = [j for j in last.values() if j["conclusion"] not in GREEN]
    return bool(red) and all(red_on_purpose(j) for j in red)


def rounds(
    commits: list[dict], runs: list[dict], jobs: dict[int, list[dict]]
) -> int | None:
    """Pushes of new code after a push whose checks had all passed; None with no pushes."""
    by_sha = defaultdict(list)
    for run in runs:
        by_sha[run["head_sha"]].append(run)
    if not by_sha:
        return None
    pushes = sorted(
        (min(when(r["created_at"]) for r in rs), rs) for rs in by_sha.values()
    )
    code = [
        when(c["commit"]["committer"]["date"])
        for c in commits
        if len(c.get("parents", [])) < 2
    ]
    count = 0
    for (before, earlier), (after, _) in itertools.pairwise(pushes):
        latest = {}
        for r in sorted(earlier, key=lambda r: r["created_at"]):
            if when(r["created_at"]) <= after:
                latest[r["name"]] = r
        green = all(
            passed(r, jobs.get(r["id"], [])) and when(r["updated_at"]) <= after
            for r in latest.values()
        )
        if green and any(before < at <= after for at in code):
            count += 1
    return count


def pull_facts(gh, pull: dict) -> dict:
    number = pull["number"]
    commits = list(items(gh, f"pulls/{number}/commits"))
    shas = {c["sha"] for c in commits} | {pull["head"]["sha"]}
    runs = [
        r
        for r in items(
            gh, "actions/runs", key="workflow_runs", branch=pull["head"]["ref"]
        )
        if r["head_sha"] in shas
    ]
    jobs = jobs_of(gh, runs)
    opened, merged = when(pull["created_at"]), when(pull["merged_at"])
    seconds = sum(job_seconds(j) for js in jobs.values() for j in js)
    return {
        "number": number,
        "title": pull["title"],
        "opened_at": pull["created_at"],
        "merged_at": pull["merged_at"],
        "hours": round((merged - opened).total_seconds() / 3600, 1),
        "rounds": rounds(commits, runs, jobs),
        "false_alarms": false_alarms(runs, jobs),
        "check_minutes": round(seconds / 60, 1),
    }


def main_false_alarms(gh, start: datetime, stop: datetime) -> list[dict]:
    runs = list(
        items(
            gh,
            "actions/runs",
            key="workflow_runs",
            branch="main",
            created=f"{stamp(start)}..{stamp(stop)}",
        )
    )
    odd = {
        r["head_sha"]
        for r in runs
        if r["run_attempt"] > 1 or r["event"] == "workflow_dispatch"
    }
    suspect = [r for r in runs if r["head_sha"] in odd]
    return false_alarms(suspect, jobs_of(gh, suspect))


def gather(gh, end: date) -> dict:
    start, stop = window(end)
    pulls = [pull_facts(gh, p) for p in merged_pulls(gh, start, stop)]
    on_main = main_false_alarms(gh, start, stop)
    hours = [p["hours"] for p in pulls]
    rounded = [p["rounds"] for p in pulls if p["rounds"] is not None]
    alarms = sum(len(p["false_alarms"]) for p in pulls)
    minutes = sum(p["check_minutes"] for p in pulls)
    return {
        "week": {"from": start.date().isoformat(), "to": end.isoformat()},
        "merged": len(pulls),
        "numbers": {
            "hours": {"median": round(statistics.median(hours), 1) if hours else None},
            "rounds": {
                "total": sum(rounded),
                "mean": round(sum(rounded) / len(rounded), 1) if rounded else None,
            },
            "false_alarms": {
                "total": alarms + len(on_main),
                "on_pull_requests": alarms,
                "on_main": len(on_main),
            },
            "check_minutes": {
                "total": round(minutes, 1),
                "mean": round(minutes / len(pulls), 1) if pulls else None,
            },
        },
        "counts": COUNTS,
        "pulls": pulls,
        "main_false_alarms": on_main,
    }


def shown(value, unit: str = "") -> str:
    return "-" if value is None else f"{value}{unit}"


def text(found: dict) -> str:
    n = found["numbers"]
    week = found["week"]
    lines = [f"Week {week['from']} to {week['to']} (UTC): {found['merged']} merged."]
    if not found["merged"]:
        lines.append("Nothing merged in this week.")
    rows = [
        (
            "Hours from opened to merged",
            f"median {shown(n['hours']['median'])}",
            "hours",
        ),
        (
            "Rounds of fixes",
            f"{n['rounds']['total']} in all, {shown(n['rounds']['mean'])} a piece",
            "rounds",
        ),
        (
            "False alarms",
            f"{n['false_alarms']['total']} ({n['false_alarms']['on_pull_requests']} on pull "
            f"requests, {n['false_alarms']['on_main']} on main)",
            "false_alarms",
        ),
        (
            "Check minutes",
            f"{n['check_minutes']['total']} in all, {shown(n['check_minutes']['mean'])} a merged pull request",
            "check_minutes",
        ),
    ]
    for name, value, key in rows:
        lines += ["", f"{name}: {value}", f"  {found['counts'][key]}"]
    if found["pulls"]:
        lines += ["", "     PR  Hours  Rounds  Alarms  Minutes  Title"]
        for p in found["pulls"]:
            lines.append(
                f"{'#' + str(p['number']):>7}  {p['hours']:>5}  {shown(p['rounds']):>6}  "
                f"{len(p['false_alarms']):>6}  {p['check_minutes']:>7}  {p['title']}"
            )
    for alarm in found["main_false_alarms"]:
        lines.append(
            f"False alarm on main: {alarm['workflow']} / {alarm['job']} ({alarm['sha']})"
        )
    return "\n".join(lines)


def main(argv: list[str] | None = None, gh=None) -> int:
    parser = argparse.ArgumentParser(description="The week's numbers from GitHub.")
    parser.add_argument(
        "--end", help="last day of the week, YYYY-MM-DD (default today, UTC)"
    )
    parser.add_argument("--json", action="store_true", help="print the numbers as JSON")
    parser.add_argument("--repo", default=REPO)
    args = parser.parse_args(argv)
    end = date.fromisoformat(args.end) if args.end else datetime.now(UTC).date()
    found = gather(gh or GitHub(args.repo), end)
    print(json.dumps(found, indent=2) if args.json else text(found))
    return 0


if __name__ == "__main__":
    sys.exit(main())
