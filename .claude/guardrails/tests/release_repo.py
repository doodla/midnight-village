"""A throwaway main with real workflows, live branches and pull requests, and a GitHub that
answers from it: what test_live_proof.py and test_release.py try to fool."""

import json
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from datetime import UTC, datetime
from pathlib import Path
from unittest import mock
from urllib.parse import parse_qs, urlsplit

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
import github_checks  # noqa: E402
import live_proof  # noqa: E402
import promote_live  # noqa: E402

NAME = "doodla/midnight-village"
RULESET = "docs/dev/main-ruleset.json"
FILES = [
    f".github/workflows/{n}.yml"
    for n in ("backend-tests", "flutter-tests", "pr-description")
]


READ: dict[tuple[str, ...], subprocess.CompletedProcess] = {}
ASKS = {"show", "ls-tree", "merge-base", "diff", "log", "rev-list", "rev-parse"}
OF_COMMITS = re.compile(r"[0-9a-f]{40}(\^\{tree\}|\^|:.+|\.\.[0-9a-f]{40})?")


def heads(remote: Path, pattern: str) -> str:
    """What `git ls-remote <remote> <pattern>` prints, read from the bare repository's own
    files: each push writes one (nothing packs them here), and no process has to start."""
    found = sorted(p for p in remote.glob(pattern) if p.is_file())
    return "".join(
        f"{p.read_text().strip()}\t{p.relative_to(remote).as_posix()}\n" for p in found
    )


def read_once(git, remote: Path):
    """promote_live's git without the processes that tell nothing new: what never changes
    (a question about commits named in full) is asked once, and a branch of the throwaway
    remote is read from its file. The proof asks both again for each commit it looks at."""

    def asking(*args: str, check: bool = True) -> subprocess.CompletedProcess:
        if args[:2] == ("ls-remote", "origin") and len(args) == 3:
            return subprocess.CompletedProcess(args, 0, heads(remote, args[2]), "")
        words = args[2:] if args[0] == "-c" else args
        # ls-tree's last word is the folder
        named = words[1:-1] if words[0] == "ls-tree" else words[1:]
        named = [w for w in named if not w.startswith("-")]
        fixed = words[0] in ASKS and named and all(map(OF_COMMITS.fullmatch, named))
        if fixed and args in READ:
            return READ[args]
        done = git(*args, check=check)
        # 1 is merge-base's "no"; anything else may be a commit not fetched yet
        if fixed and done.returncode in (0, 1 if words[0] == "merge-base" else 0):
            READ[args] = done
        return done

    return asking


def may_skip(path: str) -> bool:
    return not path.endswith("pr-description.yml")


# How GitHub writes the draft expression in the name of a job it skipped (recorded).
UNFILLED = "${{ ((github.event.pull_request.draft && ' (not on a draft)') || '') }}"
# A draft's round as GitHub recorded it: each job's name, and how it ended.
DRAFT_ROUND = {
    FILES[0]: {
        "Backend lint, format and types": "success",
        "Backend privacy cases": "success",
        f"Backend tests{UNFILLED}": "skipped",
        "Backend Checks": "failure",
    },
    FILES[1]: {
        "Analyze and Format": "success",
        "Widget Tests": "failure",
        f"Integration Tests{UNFILLED}": "skipped",
        f"Widget Tests part ${{{{ matrix.part }}}} of 5{UNFILLED}": "skipped",
        f"Android build{UNFILLED}": "skipped",
        f"Web page smoke{UNFILLED}": "skipped",
        f"Release has no debug toolbar{UNFILLED}": "skipped",
        f"End-to-end Harness{UNFILLED}": "skipped",
        f"Screens strict at ${{{{ matrix.width }}}}{UNFILLED}": "skipped",
        f"Golden Tests{UNFILLED}": "skipped",
    },
}


def with_draft_names(path: str, text: str) -> str:
    """A workflow file with the draft expression on the name of each job a draft leaves out."""
    for name in DRAFT_ROUND.get(path, {}):
        if name.endswith(UNFILLED):
            line = f"    name: {name.removesuffix(UNFILLED)}"
            text = text.replace(f"{line}\n", f"{line}{github_checks.NOT_ON_A_DRAFT}\n")
    return text


class GitHub:
    """Runs, jobs, pull requests and their events, as the API gives them."""

    def __init__(self, repo: "ReleaseRepo"):
        self.repo = repo
        self.runs: list[dict] = []
        self.jobs: dict[int, list[dict]] = {}
        self.pulls: list[dict] = []
        self.events: dict[int, list[dict]] = {}
        self.asked: list[str] = []
        self.issues: object = []  # the open ones, odd answers too

    def check(self, commit: str, event: str, branch: str, **over) -> list[dict]:
        """The three workflows ran on `commit` and passed."""
        made = []
        for path in FILES:
            number = max((r["id"] for r in self.runs), default=0) + 1
            run = {
                "id": number,
                "check_suite_id": number,
                "path": path,
                "head_sha": commit,
                "head_branch": branch,
                "event": event,
                "status": "completed",
                "conclusion": "success",
                "run_attempt": 1,
                "name": path.rsplit("/", 1)[1],
                "display_title": f"the merge at {commit[:10]}",
                "run_started_at": "2026-01-01T00:00:00Z",
                "updated_at": "2026-01-01T00:10:00Z",
                "html_url": f"https://github.com/{NAME}/actions/runs/{number}",
                "repository": {"full_name": NAME},
                "head_repository": {"full_name": NAME},
                **over,
            }
            self.runs.append(run)
            ours = (event, branch) == ("push", "main")
            first = {"conclusion": "success" if ours else "skipped"}
            self.jobs[number] = [
                *({"name": n, "conclusion": "success"} for n in self.repo.names[path]),
                *([{"name": f"Some {live_proof.FIRST_JOB}", **first}] * may_skip(path)),
            ]
            made.append(run)
        return made

    def skipped_round(self, commit: str) -> list[dict]:
        """A round main skipped, as GitHub shows it: each run a success, its checks skipped. A
        skipped matrix job's name is never filled in: "Screens strict at 360" is not there."""
        runs = self.check(commit, "push", "main")
        for run in runs[:2]:
            self.skip(run)
        return runs

    def skip(self, run: dict) -> None:
        *rest, first = self.jobs[run["id"]]
        names = {re.sub(r"\d+$", "${{ matrix.width }}", job["name"]) for job in rest}
        self.jobs[run["id"]] = [
            {**first, "conclusion": "success"},
            *({"name": name, "conclusion": "skipped"} for name in sorted(names)),
        ]

    def draft_round(self, commit: str, branch: str) -> list[dict]:
        """The three workflows ran on a draft's commit: what a draft leaves out is skipped,
        the sum is red by the step that says so."""
        runs = self.check(commit, "pull_request", branch)
        for run in runs[:2]:
            first = self.jobs[run["id"]][-1]
            steps = [
                {"name": github_checks.DRAFT_STEP, "conclusion": "failure"},
                {"name": "Every part ran and passed", "conclusion": "skipped"},
            ]
            self.jobs[run["id"]] = [
                first,
                *(
                    {
                        "name": name,
                        "conclusion": ended,
                        "steps": steps if ended == "failure" else [],
                    }
                    for name, ended in DRAFT_ROUND[run["path"]].items()
                ),
            ]
            run["conclusion"] = "failure"
        return runs

    def live_check(
        self, commit: str, conclusion: str = "success", tried: str = "success"
    ) -> dict:
        """Deployed Check ran on main at `commit`; `tried`: how its try of the game ended."""
        (run, *others) = self.check(commit, "push", "main")
        for other in others:
            self.runs.remove(other)
        path = ".github/workflows/deployed-check.yml"
        run.update(path=path, name="deployed-check.yml", conclusion=conclusion)
        self.jobs[run["id"]] = [
            {"name": "Put main live", "conclusion": "success"},
            {"name": "Live game works after the merge", "conclusion": tried},
        ]
        return run

    def __call__(self, path: str, *more: str) -> object:
        self.asked.append(path)
        if path.startswith("issues?"):
            return self.issues
        url = urlsplit(path)
        q = {k: v[0] for k, v in parse_qs(url.query).items()}
        if m := re.fullmatch(r"actions/runs/(\d+)/jobs", url.path):
            return {"jobs": self.jobs[int(m[1])]}
        if url.path == "actions/runs":
            # whatever the question filters by, the proof must look for itself
            rows = [r for r in self.runs if r["head_sha"] == q["head_sha"]]
            return {"workflow_runs": rows}
        if m := re.fullmatch(r"actions/workflows/(.+)/runs", url.path):
            rows = [
                r
                for r in self.runs
                if r["path"].endswith("/" + m[1])
                and r["head_branch"] == q["branch"]
                and q.get("status", r["conclusion"]) == r["conclusion"]
                and q.get("event", r["event"]) == r["event"]
            ]
            rows.reverse()  # newest first, as GitHub answers
            return {"workflow_runs": rows}
        if m := re.fullmatch(r"commits/(\w+)/pulls", url.path):
            return [p for p in self.pulls if m[1] in (p["merge_commit_sha"],)]
        if url.path == "pulls":
            branch = q["head"].split(":", 1)[1]
            return [p for p in self.pulls if p["head"]["ref"] == branch]
        if m := re.fullmatch(r"issues/(\d+)/events", url.path):
            return self.events.get(int(m[1]), [])
        if m := re.fullmatch(r"pulls/(\d+)", url.path):
            return next(p for p in self.pulls if p["number"] == int(m[1]))
        if m := re.fullmatch(r"pulls/(\d+)/merge", url.path):
            pull = next(p for p in self.pulls if p["number"] == int(m[1]))
            assert f"sha={pull['head']['sha']}" in more, "merges any head"
            self.repo.squash(pull)
            return {"merged": True}
        raise AssertionError(f"unexpected question {path}")


class ReleaseRepo(unittest.TestCase):
    """`root` is where the others work: it holds every commit. The tools judge from `seen`,
    a clone that holds only what a real one would, so a step that forgets to fetch shows."""

    start: tempfile.TemporaryDirectory | None = None

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        base = Path(self.tmp.name)
        self.remote, self.root = base / "remote.git", base / "work"
        shutil.copytree(self.template(), base, dirs_exist_ok=True)
        self.seen = base / "seen"
        for clone in (self.root, self.seen):
            self.sh("remote", "set-url", "origin", str(self.remote), at=clone)
        self.first = self.sh("rev-parse", "HEAD")
        ruleset = json.loads((REPO / RULESET).read_text())
        self.required = [
            c["context"]
            for r in ruleset["rules"]
            if r["type"] == "required_status_checks"
            for c in r["parameters"]["required_status_checks"]
        ]
        flutter = [
            n for n in self.required if n not in ("Backend Checks", "PR description")
        ]
        self.names = dict(
            zip(FILES, (["Backend Checks"], flutter, ["PR description"]), strict=True)
        )
        self.github = GitHub(self)
        self.github.check(self.first, "push", "main")
        self.github.live_check(self.first)
        self.day = datetime(2026, 1, 1, 12, tzinfo=UTC)  # the runs began at midnight
        self.enterContext(mock.patch.object(live_proof, "now", lambda: self.day))
        self.addCleanup(setattr, promote_live, "ROOT", promote_live.ROOT)
        promote_live.ROOT = self.seen
        self.addCleanup(setattr, promote_live, "git", promote_live.git)
        promote_live.git = read_once(promote_live.git, self.remote)
        READ.clear()  # what another test's clone held says nothing about this one's

    def template(self) -> str:
        """The start of every test, made once: a main with the real workflows, live."""
        if ReleaseRepo.start is None:
            ReleaseRepo.start = tempfile.TemporaryDirectory()
            base, kept = Path(ReleaseRepo.start.name), (self.remote, self.root)
            self.remote, self.root = base / "remote.git", base / "work"
            self.sh("init", "-q", "--bare", "-b", "main", str(self.remote), at=base)
            self.sh("clone", "-q", str(self.remote), str(self.root), at=base)
            self.sh("config", "user.email", "t@t")
            self.sh("config", "user.name", "t")
            for name in (RULESET, *FILES):
                (self.root / name).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(REPO / name, self.root / name)
            self.write({"backend/apps/a.py": "1\n", "frontend/lib/a.dart": "1\n"})
            first = self.commit("the start")
            self.sh("push", "-q", "origin", "HEAD:main")
            self.go_live(first)
            self.sh("clone", "-q", str(self.remote), str(base / "seen"), at=base)
            for name, value in (("user.email", "t@t"), ("user.name", "t")):
                self.sh("config", name, value, at=base / "seen")
            self.remote, self.root = kept
        return ReleaseRepo.start.name

    def sh(self, *args: str, at: Path | None = None) -> str:
        done = subprocess.run(
            ["git", "-C", str(at or self.root), *args], capture_output=True, text=True
        )
        assert done.returncode == 0, f"git {args}: {done.stdout}{done.stderr}"
        return done.stdout.strip()

    def write(self, files: dict) -> None:
        """Each file with its text; None takes it away."""
        for name, text in files.items():
            path = self.root / name
            if text is None:
                path.unlink()
                continue
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)

    def commit(self, subject: str) -> str:
        self.sh("add", "-A")
        self.sh("commit", "-q", "-m", subject)
        return self.sh("rev-parse", "HEAD")

    def go_live(self, commit: str, *sides: str) -> None:
        for side in sides or ("server", "app"):
            self.sh("push", "-q", "origin", f"{commit}:refs/heads/live-{side}")

    def checkout(self, commit: str = "origin/main") -> None:
        """What the release job starts with (actions/checkout, `fetch-depth: 0`): every
        branch as it is now, no pull request's own commits."""
        self.sh("fetch", "-q", "origin", at=self.seen)
        self.sh("switch", "-q", "--detach", commit, at=self.seen)

    def main(self) -> str:
        return heads(self.remote, "refs/heads/main").split()[0]

    def pull(
        self, number: int, files: dict, on: str | None = None, checked=True
    ) -> dict:
        """An open pull request, cut from main (or `on`), its checks green."""
        self.sh("switch", "-q", "--detach", on or "origin/main")
        self.write(files)
        head = self.commit(f"work on {number}")
        self.sh("push", "-q", "origin", f"+{head}:refs/pull/{number}/head")
        pull = {
            "number": number,
            "title": f"feat: change {number}",
            "state": "open",
            "draft": False,
            "merged_at": None,
            "merge_commit_sha": None,
            "head": {"sha": head, "ref": f"b{number}"},
            "base": {"ref": "main"},
        }
        self.github.pulls.append(pull)
        if checked:
            self.github.check(head, "pull_request", f"b{number}")
        return pull

    def squash(self, pull: dict) -> str:
        """What GitHub's squash merge does to main."""
        self.sh("switch", "-q", "--detach", "origin/main")
        self.sh("merge", "-q", "--squash", pull["head"]["sha"])
        merge = self.commit(f"{pull['title']} (#{pull['number']})")
        self.sh("push", "-q", "origin", "HEAD:main")
        pull.update(state="closed", merged_at="now", merge_commit_sha=merge)
        return merge
