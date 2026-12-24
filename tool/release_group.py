#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Up to four approved changes, checked once together and released as one.

    just release-group 477 474          # join them on a branch and push it: GitHub checks it
    just release-group --merge 477 474  # once that is green: merge them, in the same order

Each change keeps its own pull request and its own commit on main. After the last merge
main has exactly the tree that was checked, so the release job need not check it again
(tool/live_proof.py) and all of them go live in one deployment.

Joining refuses: fewer than two or more than four changes; one that is not open, ready,
aimed at main and green; two that do not merge cleanly in that order; **any migration**
(it goes alone); and any change to what checks or releases the game (it could vouch for
itself, so it goes alone, the slow way).

Merging refuses unless the same join, made again from main and the pull requests as they
are now, is the very tree that was checked: a pull request that got a new commit, or a
main that moved, needs a new join. It also refuses while main is red, or has not finished
checking what is live. It stops at once if a merge leaves anything else than expected;
main's own checks then decide, as for any merge.
"""

import json
import subprocess
import sys
import time

import promote_live
from change_base import MAIN
from live_proof import MIGRATION, PROTECTED, RELEASE, Doubt, Proof

REPO = "doodla/midnight-village"
MOST = 4
TRIES = 5  # GitHub needs a moment to see that main moved under the next pull request
sleep = time.sleep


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


def pull_of(number: str, proved: Proof) -> dict:
    """The pull request, when it may be in a group; its head is fetched."""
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
    for name in files:
        if MIGRATION.match(name):
            raise Refused(
                f"#{number} has a migration ({name}). A migration goes alone, once live is"
                " level with main (docs/dev/deploy-vercel.md)."
            )
        if PROTECTED.match(name):
            raise Refused(
                f"#{number} changes what checks or releases the game ({name}): it goes alone."
            )
    proved.green(head, "pull_request", pull["head"]["ref"], first_try=False)
    proved.described(pull)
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


def joined(numbers: list[str]) -> tuple[Proof, list[dict], list[str], str]:
    if not 2 <= len(set(numbers)) == len(numbers) <= MOST:
        raise Refused(f"a group is two to {MOST} different pull requests.")
    git("fetch", "-q", "origin", MAIN.split("/", 1)[1])
    proved = proof()
    pulls = [pull_of(n, proved) for n in numbers]
    return proved, pulls, join(pulls), branch_of(numbers)


def start(numbers: list[str], say=print) -> None:
    _, _, made, branch = joined(numbers)
    git("push", "-q", "origin", f"{made[-1]}:refs/heads/{branch}")
    say(f"Joined and pushed as {branch}. GitHub checks it now (about ten minutes).")
    say(f"Once green: just release-group --merge {' '.join(numbers)}")
    say("Until then nobody merges anything else, or it must be joined again.")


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


def finish(numbers: list[str], say=print) -> None:
    proved, pulls, made, branch = joined(numbers)
    git("fetch", "-q", "origin", *promote_live_branches())
    remote = git("ls-remote", "origin", f"refs/heads/{branch}").stdout.split()
    if not remote or not proved.fetched(f"refs/heads/{branch}", remote[0]):
        raise Refused(
            f"there is no {branch}: main moved, or these were never joined in this order."
            f" Join them again: just release-group {' '.join(numbers)}"
        )
    if tree(remote[0]) != tree(made[-1]):
        raise Refused(
            "a pull request changed after it was joined: what was checked is not what would"
            f" be merged. Join them again: just release-group {' '.join(numbers)}"
        )
    proved.green(remote[0], "push", branch, first_try=True)
    proved.main_is_not_red(made[0])
    live = max(
        (promote_live.remote_head(b) for b in promote_live_branches()),
        key=lambda c: int(git("rev-list", "--count", c).stdout),
    )
    proved.caught_up(made[0], live)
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
    say(
        f'All {len(pulls)} are on main. "Deployed Check" puts them live as one and names them.'
    )
    say(f"Once it is green, delete the branch: git push origin --delete {branch}")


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
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
