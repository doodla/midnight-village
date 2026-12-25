"""What GitHub already answers for a hand-over: the slow tests it runs on the pull request
are not run a second time here (tool/handover.py marks them, tool/handover_run.py asks while
the steps only this machine can do run).

- **A pass is one thing only**: the required check named in `CHECKS` completed with success,
  in this repository's own pull_request run, on exactly the tip's commit, read through
  tool/live_proof.py's `Proof` as a release reads it. Skipped, cancelled, neutral, missing,
  another commit's, a draft's run (only the fast checks): not a pass, and the step runs
  here.
- **While the pull request is a draft these steps are held**, here and there: the others
  run, then the hand-over ends saying what to do, never READY (`Draft`, kept in the state's
  `draft`). Turned back into one during the wait: the same; marked ready: the wait begins.
- **A red one fails the hand-over at once**, with its name and the address of its log.
- **The wait ends**: no run or no answer for `SILENT` seconds, or no result after `LONG`:
  the step runs here, and the file says why.
- **No change vouches for itself**: one that touches what decides which checks run, how, or
  what is released (`PROTECTED`, tool/protected.py: all of tool/ and .claude/ in it) runs whole here.
"""

import json
import subprocess
import time
from collections.abc import Callable

import promote_live
from handover_file import FAILED, GITHUB, PASSED, WAITING
from live_proof import Doubt, Proof
from protected import PROTECTED
from release import REPO

# The step's first two words: the required checks that run at least what it runs.
CHECKS = {
    ("just", "test-fast"): ("Backend Checks",),
    ("just", "test-privacy-wide"): ("Backend Checks",),
    ("just", "test-migrations"): ("Backend Checks",),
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
EVERY = 30  # seconds between two askings (about four requests each)
SILENT = 180  # GitHub lists a run within seconds of the push
LONG = 20 * 60  # the usual is 11 to 13 minutes
clock: Callable[[], float] = time.monotonic


class Draft(Doubt):
    """The branch's pull request is a draft."""


def checks_for(command: list[str]) -> tuple[str, ...]:
    return CHECKS.get(tuple(command[:2])) or CHECKS.get(tuple(command[:1])) or ()


def api(path: str) -> object:
    """A GET of this repository; anything but an answer in JSON is a doubt."""
    try:
        done = subprocess.run(
            ["gh", "api", f"repos/{REPO}/{path}"],
            capture_output=True,
            text=True,
            timeout=15,
            stdin=subprocess.DEVNULL,
        )
        if done.returncode == 0:
            return json.loads(done.stdout)
    except (OSError, subprocess.TimeoutExpired, ValueError) as error:
        raise Doubt(f"GitHub did not answer ({type(error).__name__})") from error
    raise Doubt(f"GitHub refused {path.split('?')[0]}")


def in_words(error: Exception) -> str:
    if isinstance(error, (Doubt, promote_live.Refused)):
        return str(error)
    return f"its answer could not be read ({error!r})"


def proof() -> Proof:
    return Proof(promote_live.git, api, REPO, promote_live.required_checks())


def pull_requests(branch: str, get=api) -> tuple[list[dict], list[dict]]:
    """Every pull request of this branch, and the open ones; `Draft` when its one open one
    is a draft."""
    owner = REPO.split("/")[0]
    every = get(f"pulls?state=all&head={owner}:{branch}&per_page=100")
    if not isinstance(every, list) or len(every) >= 100:
        raise Doubt("GitHub answered something this does not understand")
    pulls = [p for p in every if p["state"] == "open"]
    if len(pulls) == 1 and pulls[0]["draft"]:
        raise Draft(
            f"#{pulls[0]['number']} is a draft: read it, then mark it ready: GitHub then"
            " runs the full round"
        )
    return every, pulls


def pull_request(branch: str, base: str, head: str, get=api) -> int:
    """The one open pull request of this branch, marked ready, into `base`. GitHub tests a
    commit merged into its pull request's base and does not test again when the base
    changes: one that ever had another base, or a commit of two, proves nothing."""
    every, pulls = pull_requests(branch, get)
    if not pulls:
        raise Doubt(
            "no open pull request for this branch (open it and mark it ready first:"
            " GitHub then runs the slow tests, not this machine)"
        )
    if len(pulls) > 1 or pulls[0]["base"]["ref"] != base:
        raise Doubt(f"this branch's pull request is not one, into {base}")
    number = pulls[0]["number"]
    if any(p["head"]["sha"] == head and p["number"] != number for p in every):
        raise Doubt(f"another pull request than #{number} had this commit too")
    events = get(f"issues/{number}/events?per_page=100")
    if not isinstance(events, list) or len(events) >= 100:
        raise Doubt(f"GitHub did not list what happened to #{number}")
    if any(e["event"].startswith(("base_ref", "automatic_base")) for e in events):
        raise Doubt(f"#{number} once had another base")
    return number


def mark(state: dict, get=api) -> str:
    """Marks each slow step GitHub answers (`github`: the checks it waits for); what the
    file says about it, "" when no step is one GitHub could answer. On a draft it leaves
    `draft` in the state: what the hand-over ends with, whatever its steps say."""
    slow = [s for s in state["steps"] if s["status"] == WAITING and s["part"] == "slow"]
    asked, why = "once its pull request is ready", ""
    try:
        base = state["onto"].split("/", 1)[1]
        number = pull_request(state["branch"], base, state["head"], get)
        asked = f"on pull request #{number}"
    except Draft as draft:
        state["draft"] = str(draft)
    except (Doubt, KeyError, TypeError, AttributeError) as doubt:
        why = f"GitHub was not asked: {in_words(doubt)}"
    mine = [s for s in slow if checks_for(s["command"])]
    if not mine:
        return ""
    itself = next((c for c in state["changed"] if PROTECTED.match(c)), "")
    if itself:
        return (
            f"GitHub was not asked: `{itself}` is part of what checks or releases the"
            " game, and a change to that runs whole here"
        )
    if why:
        return why
    for step in mine:
        step["github"] = list(checks_for(step["command"]))
    return f"GitHub answers for {len(mine)} of the steps, {asked}"


def read(proved: Proof, commit: str, branch: str, names: set[str]) -> dict:
    """{check: (what it says, more)} on exactly `commit`: "passed"; "red" with its job and
    log; "waiting" (more: whether GitHub has a run at all); "no" with why it never will."""
    runs, said = proved.runs_on(commit, EVENT), {}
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
        said |= {name: one(name, jobs, over) for name in wanted}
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
    there is nothing to ask. True when a step changed, or whether it is a draft."""

    def __init__(self, proved: Proof | None = None):
        self.proved = proved
        self.began, self.asked, self.heard = clock(), 0.0, clock()

    def __call__(self, state: dict) -> bool:
        mine = [s for s in state["steps"] if waits(s)]
        now = clock()
        if not mine or (self.asked and now - self.asked < EVERY):
            return False
        self.asked, why, was = now, "", state.get("draft", "")
        said: dict = {}
        try:
            self.proved = self.proved or proof()
            pull_requests(state["branch"], self.proved.api)
            state["draft"] = ""
            names = {n for s in mine for n in s["github"]}
            heard = read(self.proved, state["head"], state["branch"], names)
            if any(what == "passed" for what, _ in heard.values()):
                # what was one pull request into this base may not be any more
                base = state["onto"].split("/", 1)[1]
                pull_request(state["branch"], base, state["head"], self.proved.api)
            said = heard
        except Draft as draft:
            state["draft"] = str(draft)
        except Exception as doubt:  # noqa: BLE001 (an unread answer never ends the run)
            why = in_words(doubt)
        if state.get("draft"):
            self.began = self.heard = now
            return state["draft"] != was
        if any(what != "waiting" or more for what, more in said.values()):
            self.heard = now
        settled = [self.settle(s, said, why, now) for s in mine]
        return any(settled) or bool(was)

    def settle(self, step: dict, said: dict, why: str, now: float) -> bool:
        answers = [said.get(n, ("waiting", False)) for n in step["github"]]
        took = round(now - self.began)
        red = next((more for what, more in answers if what == "red"), None)
        if red:
            step.update(status=FAILED, by=GITHUB, seconds=took, first_failure=red)
            step["log"] = red.rsplit(" ", 1)[1]
        elif all(what == "passed" for what, _ in answers):
            step.update(status=PASSED, by=GITHUB, seconds=took)
        else:
            no = next((more for what, more in answers if what == "no"), None)
            if not no and now - self.heard >= SILENT:
                no = why or f"GitHub has no full run on this commit after {SILENT} s"
            if not no and now - self.began >= LONG:
                no = f"GitHub was not done after {LONG // 60} minutes"
            if not no:
                return False
            step["here"] = no
        del step["github"]
        return True


def waits(step: dict) -> bool:
    return step["status"] == WAITING and bool(step.get("github"))
