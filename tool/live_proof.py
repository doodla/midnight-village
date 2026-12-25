"""The proof that lets a merge go live without waiting for main to repeat its checks.

`tool/promote_live.py` asks here first. The answer is a proof or a doubt, and a doubt
means what it always meant: wait until main's own checks pass on the merged commit.
Nothing here moves anything, and the safe way is the default for everything unclear.

A proof holds only when ALL of this is true (each has a deliberate break in
.claude/guardrails/tests/test_live_proof.py):

1. **The same tree.** Some commit C has exactly the merged commit's git tree, and the
   checks ran on that tree. Two kinds of C count:
   - the merged pull request's own head, when it already held all of main before the
     merge: GitHub tests a pull request merged into main, and merging main into a branch
     that holds it changes nothing. A pull request that ever had another base does not
     count, nor a commit that heads two (its checks may have run on another merge);
   - the tip of a `release/...` branch (tool/release.py: up to four changes joined
     and checked once). A push is tested as it is.
2. **Every required check succeeded on C, at the first attempt.** Read from the jobs of
   this repository's own workflow runs, never from a check's name alone: anybody's
   workflow can post a check named "Widget Tests". Skipped and neutral are not success; a
   check that needed a second attempt is a doubt.
3. **Main is not red, and main has caught up.** The newest finished run of each workflow
   on main passed, and main's own checks passed in full on a commit at or after what is
   live. So at most one release is ever ahead of main's own checks, and a red main closes
   the short way until main is green again.
4. **It does not vouch for itself.** Nothing that decides which checks run, how, or what is
   built and released (`PROTECTED`: the libraries too, which can bring migrations) changed
   since that fully checked commit. A changed test is not in this: it is read in review.
5. **No migration** in any merge since what the server serves, not even one taken out
   again: those always wait.
6. **Every change carried came by a pull request** whose own "PR description" passed.
7. **Nothing new on a broken game.** The live game is not tried after every release
   (tool/live_due.py). The newest try passed, and at most `AT_MOST` changes went live after
   it. When it failed, only a way back is proved: a tree main had before that passed its
   live check, not older than the rollback floor, with no migration since. Anything else
   waits. A release whose try was not due, or was cut off, counts as no try, never as passed.
"""

import re
from collections.abc import Callable, Iterator

from change_base import MAIN

WORKFLOWS = ".github/workflows"
RELEASE = "release/"
LIVE_CHECK = "deployed-check.yml"
LIVE_JOB = "Live game works after the merge"  # the job of it that tries the live game
COULD_HAVE_MOVED = ("success", "failure", "timed_out")  # how such a release ends
MOVE_STEP = "Move the live branches"  # the step of its other job that puts main live
DUE_AFTER = 10  # changes on main since the last try, and the next is due
AT_MOST = 20  # changes without one; then a release waits for it
DESCRIPTION = "PR description"
# What decides which checks run, how, and what is built and goes live.
PROTECTED = re.compile(
    r"^(\.github/|\.claude/|(backend/|frontend/)?tool/|docs/dev/main-ruleset\.json$"
    r"|(.*/)?(justfile|vercel\.json|pyproject\.toml|uv\.lock|conftest\.py"
    r"|(ruff|ty|uv)\.toml|dart_test\.yaml|analysis_options\.yaml|pubspec\.yaml|pubspec\.lock)$|backend/tests/tiers\.py$)"
)
MIGRATION = re.compile(r"^backend/apps/[^/]+/migrations/")
LOOK_BACK = 30  # merges between what is live and the merge; more is a doubt


class Doubt(Exception):
    """Why the short way is not taken: main's own checks are waited for instead."""


class NotYet(Doubt):
    """A doubt that time may settle: main is still checking what is live."""


Api = Callable[[str], object]


def _list(body: object, key: str | None = None) -> list[dict]:
    rows = body.get(key) if key and isinstance(body, dict) else body
    if not isinstance(rows, list) or not all(isinstance(r, dict) for r in rows):
        raise Doubt("GitHub answered something this does not understand")
    if len(rows) >= 100:
        raise Doubt("GitHub's answer may be cut short (a full page)")
    return rows


def _text(row: object, *path: str) -> str:
    """A text field, or a doubt: a missing field never compares as equal to another."""
    for key in path:
        row = row.get(key) if isinstance(row, dict) else None
    if not isinstance(row, str) or not row:
        raise Doubt(f"GitHub's answer has no {'.'.join(path)}")
    return row


class Proof:
    """One question about one merged commit. `git` is promote_live's, `api` a GET."""

    def __init__(self, git: Callable, api: Api, repo: str, required: list[str]):
        self.git, self.api, self.repo = git, api, repo
        self.required = required

    # ---- git ----

    def out(self, *args: str) -> str:
        done = self.git(*args, check=False)
        if done.returncode != 0:
            raise Doubt(f"git {args[0]} failed: {done.stderr.strip()[:120]}")
        return done.stdout.strip()

    def tree(self, commit: str) -> str:
        tree = self.out("rev-parse", "--verify", f"{commit}^{{tree}}")
        if not re.fullmatch(r"[0-9a-f]{40,64}", tree):
            raise Doubt(f"no tree for {commit[:10]}")
        return tree

    def holds(self, older: str, newer: str) -> bool:
        return (
            self.git(
                "merge-base", "--is-ancestor", older, newer, check=False
            ).returncode
            == 0
        )

    def fetched(self, ref: str, commit: str) -> bool:
        self.git("fetch", "-q", "--no-tags", "origin", ref, check=False)
        return (
            self.git("cat-file", "-e", f"{commit}^{{commit}}", check=False).returncode
            == 0
        )

    def changed(self, older: str, newer: str) -> list[str]:
        return self.out(
            "-c",
            "core.quotePath=false",
            "diff",
            "--name-only",
            "--no-renames",
            older,
            newer,
        ).splitlines()

    def migrated(self, older: str, newer: str) -> bool:
        """Any merge between them touched a migration, even if a later one undid it."""
        names = self.out(
            *("-c", "core.quotePath=false", "log", "--first-parent", "-m"),
            *("--format=", "--name-only", "--no-renames", f"{older}..{newer}"),
        )
        return any(MIGRATION.match(name) for name in names.splitlines())

    # ---- what ran ----

    def workflows(self, commit: str) -> dict[str, list[str]]:
        """{workflow file: the required checks that are its jobs}, as `commit` has them."""
        homes: dict[str, list[str]] = {}
        names = self.out("ls-tree", "--name-only", commit, f"{WORKFLOWS}/").splitlines()
        found: list[str] = []
        for path in names:
            text = self.out("show", f"{commit}:{path}")
            jobs = re.findall(r"(?m)^    name:\s*(.+?)\s*$", text)
            jobs = [j.strip("\"'") for j in jobs]
            # a matrix job's name has a part GitHub fills in: `Screens strict at ${{ ... }}`
            shapes = [
                ".+".join(re.escape(p) for p in re.split(r"\$\{\{.*?\}\}", j))
                for j in jobs
            ]
            mine = [r for r in self.required if any(re.fullmatch(s, r) for s in shapes)]
            if mine:
                homes[path] = mine
                found += mine
        if sorted(found) != sorted(self.required):
            raise Doubt("a required check is not the job of exactly one workflow")
        return homes

    def runs_on(self, commit: str, event: str) -> list[dict]:
        return _list(
            self.api(
                f"actions/runs?head_sha={commit}&event={event}&exclude_pull_requests=true&per_page=100"
            ),
            "workflow_runs",
        )

    def own(
        self, runs: list[dict], path: str, commit: str, event: str, branch: str
    ) -> list[dict]:
        """Those of `runs` that are this repository's own, of the workflow at `path`, on
        exactly this commit."""
        return [
            r
            for r in runs
            if r.get("path", "").split("@")[0] == path
            and r.get("head_sha") == commit
            and r.get("event") == event
            and r.get("head_branch") == branch
            and _text(r, "repository", "full_name") == self.repo
            and _text(r, "head_repository", "full_name") == self.repo
        ]

    def jobs_of(self, run: dict) -> list[dict]:
        return _list(self.api(f"actions/runs/{run['id']}/jobs?per_page=100"), "jobs")

    def green(self, commit: str, event: str, branch: str, first_try: bool) -> None:
        """Every required check succeeded on `commit`, in this repository's own runs; with
        `first_try` (a proof) every such run did, at its first attempt."""
        runs = self.runs_on(commit, event)
        for path, wanted in self.workflows(commit).items():
            mine = self.own(runs, path, commit, event, branch)
            if mine and (not first_try or wanted == [DESCRIPTION]):
                # the newest decides, as on GitHub: a description is judged again when it
                # is edited, and a pull request closed and opened again leaves cut-off runs
                mine = [max(mine, key=lambda r: r["id"])]
            if not mine:
                raise NotYet(f"{path} has no run on {commit[:10]}")
            for run in mine:
                if run.get("status") != "completed":
                    raise NotYet(f"{path} is still running on {commit[:10]}")
                if run.get("conclusion") != "success":
                    raise Doubt(
                        f"{path} ended {run.get('conclusion')} on {commit[:10]}"
                    )
                if first_try and run.get("run_attempt") != 1:
                    raise Doubt(f"{path} needed a second attempt on {commit[:10]}")
            newest = max(mine, key=lambda r: r["id"])
            jobs = self.jobs_of(newest)
            for name in wanted:
                ended = [j.get("conclusion") for j in jobs if j.get("name") == name]
                if ended != ["success"]:
                    raise Doubt(f"{name} on {commit[:10]}: {ended or 'did not run'}")

    def on_main(self, workflow: str) -> list[dict]:
        return _list(
            self.api(
                f"actions/workflows/{workflow}/runs"
                "?branch=main&exclude_pull_requests=true&per_page=50"
            ),
            "workflow_runs",
        )

    def ended_on_main(self, workflow: str) -> list[dict]:
        """The finished runs of a workflow on main, newest first; one that a newer merge
        cut off says nothing."""
        runs = self.on_main(workflow)
        ended = [
            r
            for r in runs
            if r.get("status") == "completed" and r.get("conclusion") != "cancelled"
        ]
        if not ended:
            raise Doubt(f"no finished run of {workflow} on main")
        return sorted(ended, key=lambda r: r["id"], reverse=True)

    def tries(self) -> Iterator[tuple[dict, bool]]:
        """The finished live checks that say something of the live game, newest first, and
        whether each passed. One whose try was not due only moved the branches. One cut off
        or stepped aside says nothing, unless it was run again: a red run keeps its number
        then, and what it had found must not be forgotten with it."""
        for run in sorted(
            self.on_main(LIVE_CHECK), key=lambda r: r["id"], reverse=True
        ):
            if run.get("status") != "completed" or run["conclusion"] == "cancelled":
                if run.get("run_attempt") != 1:
                    yield run, False
            elif run["conclusion"] != "success":
                yield run, False
            elif run.get("event") == "push":  # by hand its waits may have been skipped
                ended = [
                    j.get("conclusion")
                    for j in self.jobs_of(run)
                    if j.get("name") == LIVE_JOB
                ]
                if ended == ["success"]:
                    yield run, True
                elif ended == ["skipped"] and run.get("run_attempt") != 1:
                    yield run, False
                elif ended != ["skipped"]:
                    raise Doubt(f"{LIVE_JOB}: {ended or 'did not run'}")

    def newer_release(self, run_id: str, ended: bool) -> dict | None:
        """The newest run of the release after `run_id`: one that waits or runs (not with
        `ended`), or one that ended (GitHub does not promise the order) and could have moved
        a branch: it may have undone what `run_id` carries."""
        newer = [
            r
            for r in self.on_main(LIVE_CHECK)
            if r["id"] > int(run_id)
            and (
                r.get("conclusion") in COULD_HAVE_MOVED
                if r.get("status") == "completed"
                else not ended
            )
        ]
        return max(newer, key=lambda r: r["id"], default=None)

    def since(self, older: str, newer: str) -> int:
        """How many changes main took after `older`, up to `newer`."""
        return int(
            self.out("rev-list", "--first-parent", "--count", f"{older}..{newer}")
        )

    # ---- the conditions ----

    def the_live_game_works(self, commit: str, live: str, floor: str) -> None:
        """What is live passed its live check, or `commit` brings back a tree that did."""
        tries = self.tries()
        newest = next(tries, None)
        if newest is None:
            raise Doubt("no live check to go by")
        tried = _text(newest[0], "head_sha")
        if newest[1] and (
            self.holds(live, tried)
            or (self.holds(tried, live) and self.since(tried, live) <= AT_MOST)
        ):
            return
        want = self.tree(commit)
        before = self.out(
            "rev-list", "--first-parent", f"--max-count={LOOK_BACK}", f"{commit}^"
        ).splitlines()
        # run again later it tests what is live then, not the tree it began with
        passed = {
            run.get("head_sha")
            for run, works in (newest, *tries)
            if works and run.get("run_attempt") == 1
        }
        for older in before:
            if older in passed and self.tree(older) == want:
                if not self.holds(floor, older):
                    raise Doubt(f"{older[:10]} is older than the rollback floor")
                if self.migrated(older, commit):
                    raise Doubt("the way back crosses a migration")
                return
        raise Doubt(
            "what is live has not passed its live check, and this is not a way back to a"
            " tree that did: nothing new goes the short way on a broken game"
        )

    def main_is_not_red(self, commit: str) -> None:
        for path in self.workflows(commit):
            ended = self.ended_on_main(path.rsplit("/", 1)[1])
            newest = next((r for r in ended if r.get("event") == "push"), {})
            if newest.get("conclusion") != "success":
                raise Doubt(
                    f"main is red ({path} ended {newest.get('conclusion')} on"
                    f" {str(newest.get('head_sha'))[:10]}): the short way is closed until it is green"
                )

    def caught_up(self, commit: str, live: str) -> str:
        """The newest commit before the merge, at or after what is live, that main's own
        checks passed on in full."""
        line = self.out(
            "rev-list", "--first-parent", f"--max-count={LOOK_BACK}", f"{commit}^"
        ).splitlines()
        if live not in line:
            raise Doubt(
                f"what is live ({live[:10]}) is not among main's last {LOOK_BACK} merges"
            )
        why: Doubt | None = None
        for older in line[: line.index(live) + 1]:
            try:
                self.green(older, "push", "main", first_try=False)
                return older
            except Doubt as doubt:
                # a run still going may settle it; an ended one will not
                why = doubt if why is None or isinstance(doubt, NotYet) else why
        assert why is not None
        raise type(why)(f"main has not finished checking what is live: {why}")

    def carried(self, live: str, commit: str) -> list[tuple[str, dict]]:
        """(merge, its pull request) of every merge after `live`, oldest first."""
        merges = self.out(
            "rev-list", "--first-parent", "--reverse", f"{live}..{commit}"
        ).splitlines()
        out = []
        for merge in merges:
            pulls = [
                p
                for p in _list(self.api(f"commits/{merge}/pulls?per_page=100"))
                if p.get("merge_commit_sha") == merge and p.get("merged_at")
            ]
            if len(pulls) != 1:
                raise Doubt(
                    f"{merge[:10]} is not the merge of exactly one pull request"
                )
            out.append((merge, pulls[0]))
        return out

    def described(self, pull: dict) -> None:
        head = _text(pull, "head", "sha")
        runs = _list(
            self.api(
                f"actions/runs?head_sha={head}&event=pull_request&exclude_pull_requests=true&per_page=100"
            ),
            "workflow_runs",
        )
        mine = [r for r in runs if r.get("path", "").endswith("/pr-description.yml")]
        if not mine or max(mine, key=lambda r: r["id"]).get("conclusion") != "success":
            raise Doubt(f'"{DESCRIPTION}" did not pass on #{pull.get("number")}')

    def by_its_own_checks(self, commit: str, pull: dict) -> str:
        """The merged pull request's head, when its checks ran on exactly this tree."""
        head, number = _text(pull, "head", "sha"), pull.get("number")
        if not self.fetched(f"refs/pull/{number}/head", head):
            raise Doubt(f"#{number}'s head is not here")
        if not self.holds(f"{commit}^", head):
            raise Doubt(f"#{number} was checked without all of main")
        if self.tree(head) != self.tree(commit):
            raise Doubt(f"#{number}'s head is not the merged tree")
        if _text(pull, "base", "ref") != "main":
            raise Doubt(f"#{number} was not aimed at main")
        branch = _text(pull, "head", "ref")
        owner = self.repo.split("/")[0]
        # closed ones too: checks run for another pull request may have met another base
        heads = [
            p
            for p in _list(
                self.api(f"pulls?state=all&head={owner}:{branch}&per_page=100")
            )
            if _text(p, "head", "sha") == head
        ]
        if [p.get("number") for p in heads] != [number]:
            raise Doubt(f"{head[:10]} heads more than #{number}")
        events = _list(self.api(f"issues/{number}/events?per_page=100"))
        if any(re.search("base_(ref|change)", _text(e, "event")) for e in events):
            raise Doubt(f"#{number} once had another base")
        self.green(head, "pull_request", branch, first_try=True)
        return f"#{number}'s own checks, on {head[:10]}"

    def by_a_joined_branch(self, commit: str) -> str:
        want, why = self.tree(commit), None
        for line in self.out(
            "ls-remote", "origin", f"refs/heads/{RELEASE}*"
        ).splitlines():
            tip, ref = line.split("\t")
            if not self.fetched(ref, tip) or self.tree(tip) != want:
                continue
            branch = ref.removeprefix("refs/heads/")
            try:
                self.green(tip, "push", branch, first_try=True)
                return f"the joined checks of {branch}, on {tip[:10]}"
            except Doubt as doubt:
                why = doubt
        raise why or Doubt("no joined branch has this tree")

    def prove(self, commit: str, live_server: str, live_app: str, floor: str) -> str:
        """What proves `commit`, in words; a Doubt says why nothing does."""
        if not live_server or not live_app:
            raise Doubt("a live branch does not exist yet")
        live = live_app if self.holds(live_server, live_app) else live_server
        if not (self.holds(live_server, live) and self.holds(live_app, live)):
            raise Doubt("the live branches are not on one line")
        remote, branch = MAIN.split("/", 1)
        tip = self.out("ls-remote", remote, f"refs/heads/{branch}").split()
        if tip[:1] != [commit]:
            raise Doubt("a newer merge is already on main")
        if self.migrated(live_server, commit):
            raise Doubt("it carries a migration: those wait for main's own checks")
        self.main_is_not_red(commit)
        checked = self.caught_up(commit, live)
        # after the waiting: it asks GitHub once for each release since the last try
        self.the_live_game_works(commit, live, floor)
        itself = [p for p in self.changed(checked, commit) if PROTECTED.match(p)]
        if itself:
            raise Doubt(f"it changes what checks or releases it ({itself[0]})")
        carried = self.carried(live, commit)
        for _, pull in carried:
            self.described(pull)
        try:
            return self.by_its_own_checks(commit, carried[-1][1])
        except Doubt as own:
            try:
                return self.by_a_joined_branch(commit)
            except Doubt as joined:
                raise Doubt(f"{own}; {joined}") from joined
