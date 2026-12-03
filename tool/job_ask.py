"""`just heavy --ask [<job>]`: a job's answer, or with no job every job of this worktree's.

One job: what it has done and where it stands, waiting for its end at most the bound
(tool/foreground.py). Exit 0 passed, 1 failed or failing, 3 still running (ask again),
4 stopped or 5 its files changed since (start it again), 2 no such job.

No job: the newest job of each name started from this worktree, one line each (and a
failure's first line under it), in one reply within the same bound. One exit code for all,
the one that asks most of the asker: failed (1) wins over stopped (4), stopped over still
running (3), still running over passed (0). A job whose files changed since (5) is listed
as out of date and does not count: it may be one the builder no longer needs, so it never
hides the others' answer. Exit 5 only when every job is out of date (start the one you need
again). A failure already known ends the wait at once.
"""

import sys
import time
from pathlib import Path

import foreground
import job_run
import jobs
from job_run import RUNNING, load

WORST_FIRST = (1, jobs.STOPPED_EXIT, 3, 0)


def wait(path: Path, began: float, say=print) -> str:
    told = job_run.told_of(path)
    say(f"heavy: asking {path.parent.name}, at most {foreground.FOREGROUND_SECONDS} s:")
    said = job_run.follow(
        path,
        began,
        jobs.verdict,
        lambda: jobs.alive(path),
        say,
        told,
        failing_ends=True,
    )
    job_run.keep_told(path, told)
    return said


def failing(state: dict) -> bool:
    return any(s["status"] == RUNNING and s.get("failing") for s in state["steps"])


def answer(path: Path, began: float, waiting: bool = True, say=print):
    """(state, files changed since, what it says, exit code) for one job."""
    state, live = jobs.look(path)
    changed, said = jobs.changes(state), ""
    if not changed and waiting:
        said = wait(path, began, say)
        state, live = jobs.look(path)
        changed = jobs.changes(state)
    if not live:
        jobs.write_result(state, path, changed)
    said = "FAILING" if said == "FAILING" or failing(state) else jobs.verdict(state)
    if said == "STOPPED":
        code = jobs.STOPPED_EXIT
    elif changed:
        code = jobs.OLDER_EXIT
    elif said in ("RUNNING", "QUEUED"):
        code = 3
    else:
        code = 0 if said == "PASSED" else 1
    return state, changed, said, code


def ending(code: int, job: str, asked: str) -> str:
    again = f"start it again (its `just` command, or `just heavy --again {job}`)"
    if code == jobs.STOPPED_EXIT:
        return f"heavy: stopped, so no answer: {again}."
    if code == jobs.OLDER_EXIT:
        return f"heavy: no answer for the files as they are now: {again}."
    if code == 3:
        return f"heavy: still running: ask again (`{asked}`)."
    return ""


def ask(job: str | None) -> int:
    if job is None:
        return ask_all()
    began = time.monotonic()
    path = jobs.find(job)
    if path is None:
        print(f"heavy: no job {job}.", file=sys.stderr)
        return 2
    state, changed, said, code = answer(
        path, began, say=lambda line: print(line, flush=True)
    )
    print("\n".join(jobs.describe(state, path, changed)))
    if code == 3:
        print(f"heavy: still {said.lower()}: ask again (`just heavy --ask {job}`).")
    elif ending(code, job, ""):
        print(ending(code, job, ""))
    return code


def newest_each(root: str) -> list[Path]:
    newest = {}
    for path in jobs.jobs_dir().glob("*/state.json"):
        state = load(path) or {}
        if state.get("root") != root:
            continue
        name = state["job"].rsplit("-", 1)[0]
        if name not in newest or state["created"] > newest[name][0]:
            newest[name] = (state["created"], path)
    return [path for _, path in sorted(newest.values())]


def ask_all() -> int:
    began = time.monotonic()
    paths = newest_each(str(jobs.worktree(Path.cwd())))
    if not paths:
        print("heavy: no job started from this worktree.", file=sys.stderr)
        return 2
    print(
        f"heavy: asking {len(paths)} jobs of this worktree, at most {foreground.FOREGROUND_SECONDS} s:",
        flush=True,
    )
    found = [answer(p, began, waiting=False) for p in paths]
    for i, (path, (_, _, _, code)) in enumerate(zip(paths, found, strict=False)):
        if code == 3 and 1 not in (f[3] for f in found):
            found[i] = answer(path, began, say=lambda _line: None)
    for path, (state, changed, _, _) in zip(paths, found, strict=False):
        lines = jobs.describe(state, path, changed)
        print(lines[0])
        for line in lines[1:]:
            if "first failure:" in line or "FAILING (it goes on)" in line:
                print(line)
    old = [f[0]["job"] for f in found if f[3] == jobs.OLDER_EXIT]
    counted = {f[3] for f in found} - {jobs.OLDER_EXIT}
    if old and counted:
        print(f"heavy: out of date, not counted in the answer: {', '.join(old)}.")
    code = next((c for c in WORST_FIRST if c in counted), jobs.OLDER_EXIT)
    first = next(f[0]["job"] for f in found if f[3] == code)
    if ending(code, first, "just heavy --ask"):
        print(ending(code, first, "just heavy --ask"))
    return code
