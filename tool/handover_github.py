"""GitHub's part of a hand-over: READY means every required check is green there, on exactly
this commit. The last step of every hand-over (`WALL`) waits for them; it never runs here.

- **The pull request** is opened by the hand-over as a DRAFT, from the title and
  description its author wrote (`--draft <file>`, held to GitHub's own rules for them
  first), once the fast steps here passed. On a draft GitHub runs only its fast checks:
  they are no answer (`Proof.of_a_draft`), neither a pass nor a red, and nothing is asked.
  Read and played, it is marked ready: GitHub's full round takes 74 minutes of its machines.
- **What GitHub runs is not run here too** (`CHECKS`), but for a change to GitHub's own
  jobs (.github/): a job emptied there is green, so that runs whole here as well. Which
  checks are required is read from the branch it goes into, never from the piece.
- **A pass is one thing only**: each required check completed with success, in this
  repository's own pull_request run, on exactly the tip's commit, read through
  tool/live_proof.py's `Proof` as a release reads it. Skipped, cancelled, neutral, missing,
  another commit's: not a pass.
- **A red one fails the hand-over at once**, with its name and the address of its log. It
  is asked for again as long as steps run, after each of them, and at every `just handover` on the commit, a
  pass too: an edited description is judged again.
- **The wait ends**: no run or no answer for `SILENT` seconds, or no result after `LONG`,
  fails it and says why; `just handover <file>` asks again.
"""

import json
import subprocess
import time
from collections.abc import Callable
from pathlib import Path

import commit_msg
import promote_live
from handover_file import FAILED, PASSED, RUNNING, WAITING, WALL, asked
from live_proof import DESCRIPTION, Doubt, Proof, red_on_purpose
from release import REPO

ROOT = Path(__file__).resolve().parents[1]
# The step's first two words: the required checks that run at least what it runs.
CHECKS = {
    ("just", "test-fast"): ("Backend Checks",),
    ("just", "test-backend"): ("Backend Checks",),
    ("just", "test-privacy-wide"): ("Backend Checks",),
    ("just", "test-migrations"): ("Backend Checks",),
    ("just", "test-guardrails"): ("Backend Checks",),
    ("just", "gen-check"): ("Analyze and Format",),
    ("just", "test-harness"): ("End-to-end Harness",),
    ("flutter", "test"): ("Widget Tests", "Golden Tests"),
    ("tool/piece_screens.py",): ("Screens strict at 360", "Screens strict at 390"),
}
# A check that only sums up other jobs ends after the last of them: a red job whose name
# starts so is its red, minutes earlier, and has the log worth reading. Red without a red
# part means a part was cut off: no failure of the change, and no pass either.
PARTS = {"Widget Tests": "Widget Tests part ", "Backend Checks": "Backend "}
RED = ("failure", "timed_out")
EVENT = "pull_request"
EVERY = 30  # seconds between two askings (about five requests each)
SILENT = 180  # GitHub lists a run within seconds of the push
LONG = 90 * 60  # the usual is 11 to 13 minutes, 35 when GitHub's machines are full
# A pull request that can prove nothing any more: a new commit alone does not cure it.
ANEW = (
    ", so its checks prove nothing. Fix: close it, `git switch -c <new branch>`, commit"
    " what is left to do, push, and hand that over with `--draft <words>`"
)
clock: Callable[[], float] = time.monotonic


def checks_for(command: list[str]) -> tuple[str, ...]:
    return CHECKS.get(tuple(command[:2])) or CHECKS.get(tuple(command[:1])) or ()


class NoPull(Doubt):
    """This branch has no open pull request yet."""


def api(path: str, send: dict | None = None) -> object:
    """A GET of this repository, or a POST of `send`; anything but an answer in JSON is a
    doubt."""
    try:
        done = subprocess.run(
            ["gh", "api", f"repos/{REPO}/{path}", *(["--input", "-"] if send else [])],
            capture_output=True,
            text=True,
            timeout=15,
            input=json.dumps(send) if send else "",
        )
        if done.returncode == 0:
            return json.loads(done.stdout)
    except (OSError, subprocess.TimeoutExpired, ValueError) as error:
        raise Doubt(f"GitHub did not answer ({type(error).__name__})") from error
    raise Doubt(f"GitHub refused {path.split('?')[0]}: {refusal(done)}")


def refusal(done: subprocess.CompletedProcess) -> str:
    """GitHub's own words: gh prints its answer on stdout and the status on stderr."""
    try:
        said = json.loads(done.stdout)
        more = [e.get("message") or e.get("code") for e in said.get("errors", [])]
        return "; ".join(str(m) for m in [said["message"], *more] if m)
    except ValueError, KeyError, TypeError, AttributeError:
        return done.stderr.strip()[:200] or "no reason given"


def in_words(error: Exception) -> str:
    if isinstance(error, (Doubt, promote_live.Refused)):
        return str(error)
    return f"its answer could not be read ({error!r})"


def required(onto: str) -> list[str]:
    """The checks required to go into `onto`, as that branch has them now."""
    held = promote_live.git("show", f"{onto}:{promote_live.RULESET}", check=False)
    if held.returncode:
        raise Doubt(f"{onto} has no {promote_live.RULESET}")
    return promote_live.required_checks(held.stdout)


def proof(onto: str) -> Proof:
    return Proof(promote_live.git, api, REPO, required(onto))


def pull_request(branch: str, base: str, head: str, get=api) -> tuple[int, bool]:
    """The one open pull request of this branch into `base`, and whether it is a draft. GitHub tests a
    commit merged into its pull request's base and does not test again when the base
    changes: one that ever had another base, or a commit of two, proves nothing."""
    owner = REPO.split("/")[0]
    every = get(f"pulls?state=all&head={owner}:{branch}&per_page=100")
    if not isinstance(every, list) or len(every) >= 100:
        raise Doubt("GitHub answered something this does not understand")
    pulls = [p for p in every if p["state"] == "open"]
    ended = [p["number"] for p in every if p["head"]["sha"] == head]
    if not pulls and ended:
        raise Doubt(
            f"#{ended[0]} had this commit and is closed. Fix: reopen it (merged? it is in main)"
        )
    if not pulls:
        raise NoPull("this branch has no open pull request")
    if len(pulls) > 1 or pulls[0]["base"]["ref"] != base:
        raise Doubt(
            f"this branch has {len(pulls)} open pull requests, or its one is not into"
            f" {base}. Fix: close all but one into {base}"
        )
    number = pulls[0]["number"]
    if any(p["head"]["sha"] == head and p["number"] != number for p in every):
        raise Doubt(f"another pull request than #{number} had this commit too{ANEW}")
    if pulls[0]["head"]["sha"] != head:
        raise Doubt(f"#{number} is at {pulls[0]['head']['sha'][:9]}, not at {head[:9]}")
    events = get(f"issues/{number}/events?per_page=100")
    if not isinstance(events, list) or len(events) >= 100:
        raise Doubt(f"GitHub did not list what happened to #{number}")
    if any(e["event"].startswith(("base_ref", "automatic_base")) for e in events):
        raise Doubt(f"#{number} once had another base{ANEW}")
    return number, bool(pulls[0]["draft"])


def words(file: Path) -> tuple[str, str]:
    """(title, description) of a pull request to open, from the file its author wrote: the
    title is its first line. A doubt says what GitHub would refuse, before it is opened."""
    try:
        title, _, body = file.read_text().partition("\n")
    except (OSError, UnicodeDecodeError) as error:
        raise Doubt(f"{file} could not be read ({type(error).__name__})") from error
    if wrong := commit_msg.wrong_with(title, commit_msg.TITLE_OK):
        raise Doubt(f"{file}: its first line is the title, and that {wrong}")
    if not body.strip():
        raise Doubt(
            f"{file}: under the title, say what a player notices, how it was checked and"
            " what could go wrong"
        )
    asked = subprocess.run(
        ["just", "description-check", str(file.resolve())],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    if asked.returncode:
        said = (asked.stdout + asked.stderr).strip()
        raise Doubt(f"{file} lacks a line GitHub asks for:\n{said}")
    return title, body.strip() + "\n"


def open_draft(state: dict, title: str, body: str, ask=api) -> int:
    base = state["onto"].split("/", 1)[1]
    sent = {"title": title, "body": body, "head": state["branch"], "base": base}
    pull = ask("pulls", {**sent, "draft": True})
    if not isinstance(pull, dict) or not isinstance(pull.get("number"), int):
        raise Doubt("GitHub did not say the number of the pull request it opened")
    return pull["number"]


def here(steps: list, changed: list[str]) -> list:
    """The steps [(what, folder, command)] this machine runs, then the wall."""
    itself = any(c.startswith(".github/") for c in changed)
    mine = [s for s in steps if itself or not checks_for(s[2])]
    return [*mine, (WALL, ".", ["GitHub"])]


def mark(state: dict) -> None:
    """The wall is asked of GitHub, whatever the state says of it: it has no command."""
    for step in state["steps"]:
        if step["what"] == WALL:
            step.pop("kept", None)
            step.update(github=required(state["onto"]), status=WAITING)


def read(proved: Proof, commit: str, branch: str, names: set[str], runs: list) -> dict:
    """{check: (what it says, more)} on exactly `commit`: "passed" with when its run began;
    "red" with its job and log; "waiting" (more: whether GitHub has a run at all); "no" with why it never will."""
    said = {}
    homes = proved.workflows(commit)
    for name in names - {n for held in homes.values() for n in held}:
        said[name] = ("no", f"{name} is not a required check")
    for path, held in homes.items():
        wanted = names & set(held)
        if not wanted:
            continue
        mine = proved.own(runs, path, commit, EVENT, branch)
        mine = [r for r in mine if not proved.of_a_draft(r)]
        if not mine:
            said |= dict.fromkeys(wanted, ("waiting", False))
            continue
        newest = max(mine, key=lambda r: r["id"])
        jobs, over = proved.jobs_of(newest), newest.get("status") == "completed"
        if any(red_on_purpose(j) for j in jobs):  # a draft's, not ended yet
            said |= dict.fromkeys(wanted, ("waiting", False))
            continue
        for name in wanted:
            what, more = one(name, jobs, over)
            said[name] = (what, newest["created_at"] if what == "passed" else more)
    return said


def one(name: str, jobs: list[dict], over: bool) -> tuple[str, object]:
    mine = [j for j in jobs if j.get("name") == name]
    parts = [
        j
        for j in jobs
        if name in PARTS and j["name"] != name and j["name"].startswith(PARTS[name])
    ]
    for job in parts if name in PARTS else mine:
        if job.get("status") == "completed" and job.get("conclusion") in RED:
            return "red", f"GitHub: {job['name']} is red: {job.get('html_url')}"
    if len(mine) > 1:
        return "no", f"GitHub has {len(mine)} jobs named {name}"
    if mine and mine[0].get("status") == "completed":
        ended = mine[0].get("conclusion")
        if ended == "success":
            return "passed", ""
        return "no", f"{name} ended {ended} on GitHub"
    return ("no", f"{name} did not run on GitHub") if over else ("waiting", True)


class Asking:
    """Asks for a run's marked steps, at most every EVERY seconds: each call is quick when
    there is nothing to ask. True when a step changed or the pull request was turned into
    a draft or marked ready (`draft` in the state). On a draft only that is asked, while
    other steps run; once it is ready the wait for GitHub's checks begins."""

    def __init__(self, proved: Proof | None = None):
        self.proved = proved
        self.began, self.asked, self.heard = clock(), 0.0, clock()

    def __call__(self, state: dict) -> bool:
        mine = [s for s in state["steps"] if waits(s)] if state.get("pull") else []
        now = clock()
        if not mine:  # nobody is asked: that is no silence
            self.heard = now
        # the run ends on a draft once nothing else is left: then it is asked at once
        ends = not asked(state) and not any(
            s["status"] in (WAITING, RUNNING) and not s.get("github")
            for s in state["steps"]
        )
        if not mine or (self.asked and now - self.asked < EVERY and not ends):
            return False
        self.asked, why = now, ""
        said: dict = {}
        if not asked(state):
            return self.marked_ready(state, now)
        try:
            self.proved = self.proved or proof(state["onto"])
            names = {n for s in mine for n in s["github"]}
            runs = self.proved.runs_on(state["head"], EVENT)
            heard = read(self.proved, state["head"], state["branch"], names, runs)
            # what was one pull request into this base, marked ready, may not be any more
            base = state["onto"].split("/", 1)[1]
            try:
                _, state["draft"] = pull_request(
                    state["branch"], base, state["head"], self.proved.api
                )
            except Doubt:
                if not any(what == "red" for what, _ in heard.values()):
                    raise
            if state.get("draft"):  # a red on it is no answer either
                for step in mine:
                    step["status"] = WAITING
                    step.pop("first_failure", None)
                return True
            if all(what == "passed" for what, _ in heard.values()):
                # GitHub tests the piece joined with main as main was when the runs began;
                # the description's reads no code, and may be older than "ready"
                began = {n: at for n, (_, at) in heard.items() if n != DESCRIPTION}
                state["tested"] = min((began or dict(heard.values())).values())
                self.proved.git("fetch", "-q", "--no-tags", "origin", base, check=False)
            said = heard
        except Exception as doubt:  # noqa: BLE001 (an unread answer never ends the run)
            why = in_words(doubt)
        # one check with no run at all is silence, whatever the others say
        if said and all(what != "waiting" or more for what, more in said.values()):
            self.heard = now
        settled = [self.settle(s, said, why, now) for s in mine]
        return any(settled)

    def marked_ready(self, state: dict, now: float) -> bool:
        try:
            base = state["onto"].split("/", 1)[1]
            self.proved = self.proved or proof(state["onto"])
            state["pull"], state["draft"] = pull_request(
                state["branch"], base, state["head"], self.proved.api
            )
        except Exception:  # noqa: BLE001 (no answer: it stays the draft it was)
            return False
        self.began = self.heard = now
        return not state["draft"]

    def settle(self, step: dict, said: dict, why: str, now: float) -> bool:
        answers = [said.get(n, ("waiting", False)) for n in step["github"]]
        took = round(now - self.began)
        red = next((more for what, more in answers if what == "red"), None)
        if red and step.get("first_failure") == red:
            return False
        if red:
            step.update(status=FAILED, seconds=took, first_failure=red)
            step["log"] = red.rsplit(" ", 1)[1]
        elif all(what == "passed" for what, _ in answers):
            step.update(status=PASSED, seconds=took)
        else:
            no = next((more for what, more in answers if what == "no"), None)
            if not no and now - self.heard >= SILENT:
                no = why or f"GitHub has no full run on this commit after {SILENT} s"
            if not no and said and now - self.began >= LONG:
                no = f"GitHub was not done after {LONG // 60} minutes"
            if step.get("first_failure") == (no or None):
                return False
            for key in ("log", "first_failure"):
                step.pop(key, None)
            step["status"] = WAITING
            if no:
                step.update(status=FAILED, seconds=took, first_failure=no)
        return True


def waits(step: dict) -> bool:
    """Whether GitHub is asked for it: also once it failed there. A pass waits again once
    a step here ended after it (tool/job_run.py) and at the next `just handover`."""
    return step["status"] in (WAITING, FAILED) and bool(step.get("github"))
