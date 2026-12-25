#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""The one way to merge to main: one approved change, or up to four checked once together.

    just release 477 474          # join them on a branch and push it: GitHub checks it
    just release --merge 477 474  # once that is green: merge them, in the same order
    just release --merge 477      # one change; join it first when main moved since its checks

Each change keeps its own pull request and its own commit on main. After the last merge
main has exactly the tree that was checked, so the release job need not check it again
(tool/live_proof.py) and all of them go live in one deployment.

**Turns.** A newer merge replaces main's running checks, so merges in a steady stream would
leave main never checked and nothing would go live. Merging refuses while one of main's own
check runs is going or about to begin, or until the release run has ended: the live branches have
moved, Vercel has built them, and the live game is tried when a try is due. It says whose run
it is and about how long is left. A way back (`just revert-release`) after a failed live
check does not wait.

Joining refuses: more than four changes; one that is not open, ready, aimed at main and
green; two that do not merge cleanly in that order; **any migration**; any change to what the
required checks or the release run (it could vouch for itself and for the others); and a tool
beside a change that sends players something (tool/train.py). The first two merge one at a
time with `--merge`; tools go together. All of these wait for main's own checks.

One change that merges by itself, and was not checked with all of main, is first tried
together with main here (tool/joined_try.py, a minute or two): what breaks merges nothing.
A group is tried the same way while GitHub checks it, for three minutes at most.

When the joined checks are red nothing merges, and it says who steps out and how to go on.

Merging refuses unless the same join, made again from main and the pull requests as they
are now, is the very tree that was checked: a pull request that got a new commit, or a
main that moved, needs a new join. For a group it also refuses while main is red, or has not
finished checking what is live; one change alone may be what mends main, so it goes ahead,
the normal way. It stops at once if a merge leaves anything else than expected; main's own
checks then decide, as for any merge.
"""

import json
import statistics
import subprocess
import sys
import time
from collections.abc import Callable
from datetime import datetime

import joined_try
import promote_live
import train
from change_base import MAIN
from live_proof import LIVE_CHECK, RELEASE, Doubt, NotYet, Proof

REPO = "doodla/midnight-village"
MOST = 4
TRIES = 5  # GitHub needs a moment to see that main moved under the next pull request
STARTING = 120  # seconds GitHub may need to begin main's checks after a merge
WAY_BACK = "revert-"  # the branches tool/revert_release.py makes
sleep: Callable[[float], object] = time.sleep
clock: Callable[[], float] = time.time


class Refused(Exception):
    """Why nothing (more) was done, and what to do."""


def git(*args: str, check: bool = True) -> subprocess.CompletedProcess:
    return promote_live.git(*args, check=check)


def github(path: str, *more: str) -> object:
    """`gh api` of this repository; an answer that is not JSON or an error is a doubt."""
    done = subprocess.run(
        ["gh", "api", f"repos/{REPO}/{path}", *more], capture_output=True, text=True
    )
    if done.returncode != 0:
        raise Doubt(
            f"GitHub refused {path.split('?')[0]}: {(done.stdout + done.stderr).strip()[:300]}"
        )
    return json.loads(done.stdout)


def proof() -> Proof:
    return Proof(git, github, REPO, promote_live.required_checks())


def log_of(job: int) -> str:
    """A job's log; '' when GitHub does not give it."""
    done = subprocess.run(
        ["gh", "api", f"repos/{REPO}/actions/jobs/{job}/logs"],
        capture_output=True,
        text=True,
        errors="replace",
    )
    return done.stdout if done.returncode == 0 else ""


def the_slow_way(number: str, files: list[str]) -> str:
    """Why one change by itself waits for main's own checks; '' when it need not."""
    if why := train.why_alone(number, files):
        return why
    if name := train.tool_in(files):
        return f"#{number} changes a tool ({name})"
    return ""


def pull_of(number: str, proved: Proof, alone: bool = False) -> dict:
    """The pull request, when it may be merged this way; its head is fetched."""
    pull = github(f"pulls/{number}")
    if not isinstance(pull, dict):
        raise Refused(f"#{number}: GitHub did not answer with a pull request.")
    if pull["state"] != "open" or pull["draft"] or pull["base"]["ref"] != "main":
        raise Refused(f"#{number} is not an open, ready pull request into main.")
    head = pull["head"]["sha"]
    if not proved.fetched(f"refs/pull/{number}/head", head):
        raise Refused(f"#{number}: its head {head[:10]} cannot be fetched.")
    base = git("merge-base", MAIN, head).stdout.strip()
    files = proved.changed(base, head)
    if not alone and (why := train.why_alone(number, files)):
        raise Refused(f"{why}: just release --merge {number}")
    pull["files"], pull["slow"] = files, the_slow_way(number, files)
    proved.green(head, "pull_request", pull["head"]["ref"], first_try=False)
    return pull


def join(pulls: list[dict]) -> list[str]:
    """One commit per change on top of main, in order: what main will be after each merge.
    Made by git from the two trees, as GitHub makes a squash; no working copy is touched."""
    tip, made = git("rev-parse", MAIN).stdout.strip(), []
    for pull in pulls:
        merged = git(
            "merge-tree", "--write-tree", tip, pull["head"]["sha"], check=False
        )
        if merged.returncode != 0:
            raise Refused(
                f"#{pull['number']} does not merge cleanly after the ones before it: leave it"
                f" out, or join main into it first. git said:\n{merged.stdout.strip()[-400:]}"
            )
        tree = merged.stdout.split()[0]
        if tree == git("rev-parse", f"{tip}^{{tree}}").stdout.strip():
            raise Refused(f"#{pull['number']} changes nothing on top of the others.")
        title = f"{pull['title']} (#{pull['number']})"
        tip = git("commit-tree", tree, "-p", tip, "-m", title).stdout.strip()
        made.append(tip)
    return made


def branch_of(numbers: list[str]) -> str:
    main = git("rev-parse", "--short=10", MAIN).stdout.strip()
    return f"{RELEASE}{'-'.join(numbers)}-on-{main}"


def tree(commit: str) -> str:
    return git("rev-parse", f"{commit}^{{tree}}").stdout.strip()


def joined(
    numbers: list[str], merging: bool
) -> tuple[Proof, list[dict], list[str], str]:
    if not 1 <= len(set(numbers)) == len(numbers) <= MOST:
        raise Refused(f"a release is one to {MOST} different pull requests.")
    git("fetch", "-q", "origin", MAIN.split("/", 1)[1])
    proved = proof()
    alone = merging and len(numbers) == 1
    pulls = [pull_of(n, proved, alone) for n in numbers]
    if len(pulls) > 1 and (why := train.not_together(files_of(pulls))):
        raise Refused(f"{why}.")
    return proved, pulls, join(pulls), branch_of(numbers)


def files_of(pulls: list[dict]) -> dict[str, list[str]]:
    return {str(p["number"]): p["files"] for p in pulls}


def checked_by_itself(proved: Proof, pull: dict, merged: str) -> bool:
    """Its own checks ran on exactly what main will be."""
    head = pull["head"]["sha"]
    return proved.holds(MAIN, head) and tree(head) == tree(merged)


def start(numbers: list[str], say=print) -> None:
    proved, pulls, made, branch = joined(numbers, merging=False)
    if len(pulls) == 1 and pulls[0]["slow"]:
        raise Refused(
            f"{pulls[0]['slow']}: by itself it needs no join, main's own checks run on it"
            f" anyway: just release --merge {numbers[0]}"
        )
    if len(pulls) == 1 and checked_by_itself(proved, pulls[0], made[0]):
        say("Its own checks already ran on all of main: no need to join it.")
        say(f"Now: just release --merge {numbers[0]}")
        return
    there = git("ls-remote", "origin", f"refs/heads/{branch}").stdout.split()
    if there and proved.fetched(f"refs/heads/{branch}", there[0]):
        if tree(there[0]) == tree(made[-1]):
            # joining the same again would only be a second try under a new name
            say(f"Already joined, and nothing has changed since: {branch}.")
            say(f"Once green: just release --merge {' '.join(numbers)}")
            return
    # `+`: this branch is the tool's own; a new join replaces the old one
    git("push", "-q", "origin", f"+{made[-1]}:refs/heads/{branch}")
    say(f"Joined and pushed as {branch}. GitHub checks it now (about ten minutes).")
    say(f"Once green: just release --merge {' '.join(numbers)}")
    say("Until then nobody merges anything else, or it must be joined again.")
    try_joined(pulls, made, say)


def try_joined(pulls: list[dict], made: list[str], say) -> None:
    """The quick checks on the joined code, here, while GitHub runs all of them: a red they
    see is known minutes earlier. GitHub stays the judge: no answer here stops nothing."""
    say("The quick checks on the joined code run here meanwhile.")
    base, tip, within = f"{made[0]}^", made[-1], joined_try.GROUP_LIMIT
    try:
        broken = joined_try.what_breaks(promote_live.ROOT, base, tip, within)
    except (joined_try.NotJudged, OSError, subprocess.CalledProcessError) as late:
        say(f"They did not finish here, so GitHub alone says it: {late}")
        return
    if not broken:
        say("The quick checks pass on the joined code.")
        return
    named = train.named_in(broken, files_of(pulls))
    who = "; ".join(f"#{n} changed {name}" for n, name in named.items())
    raise Refused(
        "this group breaks when joined; do not wait for GitHub."
        f" {f'Look first at: {who}' if who else 'The checks name no file of theirs'}."
        " Who is at fault steps out, the rest go on: just release <the others>."
        f" The checks said:\n{broken}"
    )


def seconds(at: str) -> float:
    return datetime.fromisoformat(at).timestamp()


def in_the_way(proved: Proof) -> list[str]:
    """Main's own runs a merge now would cut off late: whose, and about how long is left."""
    found = []
    tip, merged = git("show", "-s", "--format=%H %ct", MAIN).stdout.split()
    for path in (*proved.workflows(MAIN), LIVE_CHECK):
        name = path.rsplit("/", 1)[-1]
        runs = proved.on_main(name)
        begun = {r["head_sha"] for r in runs if r["event"] == "push"}
        if clock() - int(merged) <= STARTING and tip not in begun:
            found.append(f"{name} of {tip[:10]}: about to begin")
        took = [
            seconds(r["updated_at"]) - seconds(r["run_started_at"])
            for r in runs
            if r["conclusion"] == "success"
        ]
        for run in runs:
            age = clock() - seconds(run["run_started_at"])
            # a pull request from main, or a copy's main, is not main's own run
            if (
                run["status"] == "completed"
                or run["event"] == "pull_request"
                or run["head_repository"]["full_name"] != REPO
            ):
                continue
            left = (statistics.median(took) if took else 600) - age
            found.append(
                f"{run['name']} of {run['head_sha'][:10]} ({run['display_title']}):"
                + (
                    f" about {left / 60:.0f} min left"
                    if left > 30
                    else " should end soon"
                )
            )
    return found


def is_way_back(proved: Proof, pulls: list[dict]) -> bool:
    """A revert, while the newest live check on main failed."""
    return (
        all(p["head"]["ref"].startswith(WAY_BACK) for p in pulls)
        and next(proved.tries(), (None, True))[1] is False
    )


def take_turn(proved: Proof, pulls: list[dict]) -> None:
    git("fetch", "-q", "origin", MAIN.split("/", 1)[1])  # someone may just have merged
    waiting = in_the_way(proved)
    if waiting and not is_way_back(proved, pulls):
        lines = "\n".join(f"  {line}" for line in waiting)
        raise Refused(
            "another merge is first: main is still checking it, and merging now would cut"
            f" that off.\n{lines}\nTry again then. Nothing was merged."
        )


def merge_one(pull: dict) -> None:
    """The squash merge of exactly the head that was joined."""
    last: Doubt | None = None
    for _ in range(TRIES):
        try:
            github(
                f"pulls/{pull['number']}/merge",
                *("-X", "PUT", "-f", "merge_method=squash"),
                *("-f", f"sha={pull['head']['sha']}"),
            )
            return
        except Doubt as refused:
            last = refused
            if "modified" not in str(refused):  # "Base branch was modified": ask again
                break
            sleep(3)
    raise Refused(f"GitHub did not merge #{pull['number']}: {last}")


def who_steps_out(proved: Proof, pulls: list[dict], tip: str, branch: str) -> str:
    """What to do about a red group, in words."""
    runs = [r for r in proved.runs_on(tip, "push") if r.get("head_branch") == branch]
    if any(r.get("status") != "completed" for r in runs):
        return "Its other checks still run: ask again when they have ended, to hear who steps out."
    jobs = [job for run in runs for job in proved.jobs_of(run)]
    red = [
        test
        for job in jobs
        if job.get("conclusion") == "failure"
        for test in train.red_files(log_of(job["id"]))
    ]
    cut_off = {"cancelled", "timed_out"} & {job.get("conclusion") for job in jobs}
    if not red and (cut_off or not any(j.get("conclusion") == "failure" for j in jobs)):
        return "No test failed, a job was cut off or never began: look at the run on GitHub."
    tracked = git("ls-tree", "-r", "--name-only", tip).stdout.splitlines()

    def text_of(test: str) -> str:
        paths = [p for p in tracked if p == test or p.endswith(f"/{test}")]
        return "\n".join(git("show", f"{tip}:{p}").stdout for p in paths)

    numbers = [str(p["number"]) for p in pulls]
    red = list(dict.fromkeys(red))
    out, why = train.steps_out(numbers, files_of(pulls), red, text_of)
    stay = [p for p in pulls if str(p["number"]) not in out]
    how = "--merge " if len(stay) == 1 and stay[0]["slow"] else ""
    return (
        f"{', '.join(f'#{n}' for n in out)} steps out: {why}.\nGo on with the rest:"
        f" just release {how}{' '.join(str(p['number']) for p in stay)}"
    )


def is_checked(
    proved: Proof, pulls: list[dict], made: list[str], branch: str, say
) -> bool:
    """Whether what main will be was checked: refuses a group that was not; one change
    alone may merge anyway, and then waits for main's own checks."""
    single = len(pulls) == 1
    if single and pulls[0]["slow"]:
        say(f"{pulls[0]['slow']}: it counts once main's own checks pass.")
        return False
    if single and checked_by_itself(proved, pulls[0], made[0]):
        return True
    again = " ".join(str(p["number"]) for p in pulls)
    remote = git("ls-remote", "origin", f"refs/heads/{branch}").stdout.split()
    if not remote or not proved.fetched(f"refs/heads/{branch}", remote[0]):
        if single:
            say(
                f"It was not checked with all of main, so it goes live once main's own checks"
                f" pass. (Sooner: just release {again} first.)"
            )
            return False
        raise Refused(
            f"there is no {branch}: main moved, or these were never joined in this order."
            f" Join them again: just release {again}"
        )
    if tree(remote[0]) != tree(made[-1]):
        raise Refused(
            "a pull request changed after it was joined: what was checked is not what would"
            f" be merged. Join them again: just release {again}"
        )
    try:
        proved.green(remote[0], "push", branch, first_try=False)
    except NotYet:
        raise
    except Doubt as red:
        if single:
            raise
        raise Refused(
            f"{red}. Nothing was merged.\n{who_steps_out(proved, pulls, remote[0], branch)}"
        ) from red
    if slow := next((p["slow"] for p in pulls if p["slow"]), ""):
        say(f"{slow}: the group counts once main's own checks pass.")
        return False
    try:
        proved.green(remote[0], "push", branch, first_try=True)
    except Doubt as again:
        say(f"{again}, so it goes live once main's own checks pass.")
        return False
    return True


def try_on_main(proved: Proof, pull: dict, merged: str, say) -> None:
    """One change nobody tried together with all of main: the quick checks, joined, first.
    A way back does not wait for them; nor does anything while main is red, or each half of
    its mend would be refused for the other's fault. Main's own checks judge those."""
    if checked_by_itself(proved, pull, merged) or is_way_back(proved, [pull]):
        return
    number, again = pull["number"], f"just release --merge {pull['number']}"
    try:
        proved.main_is_not_red(merged)
    except Doubt as red:
        if str(red).startswith("main is red"):  # a GitHub that did not answer says less
            say(f"#{number} goes on without the quick checks: {red}.")
            return
    say(f"#{number}: the quick checks on it together with main as it is now.")
    try:
        broken = joined_try.what_breaks(promote_live.ROOT, f"{merged}^", merged)
    except joined_try.NotJudged as late:
        raise Refused(
            f"the quick checks did not finish, so #{number} was not merged. Unless a fault is"
            f" named below, nothing is known against it: again when this machine is quieter:"
            f" {again}\n{late}"
        ) from late
    if broken:
        raise Refused(
            f"#{number} breaks main as it is now; nothing was merged. Join main into it,"
            f" mend it and push. The checks said:\n{broken}"
        )
    git("fetch", "-q", "origin", MAIN.split("/", 1)[1])
    if tree(MAIN) != tree(f"{merged}^"):
        raise Refused(f"main moved during the quick checks: {again}")


def finish(numbers: list[str], say=print) -> None:
    proved, pulls, made, branch = joined(numbers, merging=True)
    git("fetch", "-q", "origin", *promote_live_branches())
    if not is_checked(proved, pulls, made, branch, say) and len(pulls) == 1:
        try_on_main(proved, pulls[0], made[0], say)
    if len(pulls) > 1:
        proved.main_is_not_red(made[0])
        live = max(
            (promote_live.remote_head(b) for b in promote_live_branches()),
            key=lambda c: int(git("rev-list", "--count", c).stdout),
        )
        proved.caught_up(made[0], live)
    take_turn(proved, pulls)  # last: nothing slow between this and the merge
    for done, (pull, want) in enumerate(zip(pulls, made, strict=True)):
        merge_one(pull)
        git("fetch", "-q", "origin", MAIN.split("/", 1)[1])
        if tree(MAIN) != tree(want):
            left = ", ".join(f"#{p['number']}" for p in pulls[done + 1 :]) or "none"
            raise Refused(
                f"after #{pull['number']} main is not what was checked (somebody merged in"
                f" between?). Stopped; not merged: {left}. Main's own checks decide what goes live."
            )
        say(f"merged #{pull['number']}")
    say('On main. "Deployed Check" puts it live and says what the release carried.')


def promote_live_branches() -> list[str]:
    return [branch for branch, _, _ in promote_live.SIDES.values()]


def main(argv: list[str]) -> int:
    numbers = [a.removeprefix("#") for a in argv if not a.startswith("--")]
    flags = {a for a in argv if a.startswith("--")}
    if not numbers or not all(n.isdigit() for n in numbers) or flags - {"--merge"}:
        print((__doc__ or "").split("\n\n")[1])
        return 2
    try:
        (finish if flags else start)(numbers)
    except (Refused, Doubt) as why:
        print(f"REFUSED: {why}", file=sys.stderr)
        return 1
    except subprocess.CalledProcessError as failed:
        said = (failed.stderr or failed.stdout or "").strip()
        print(f"REFUSED: git {failed.cmd[3]} failed: {said}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
