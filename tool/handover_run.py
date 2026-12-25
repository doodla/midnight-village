#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""The hand-over's steps, run once per tip: the fast ones while the builder waits, the slow
ones in the background (tool/handover.py starts them; `just handover` is how).

- One tip's state is `frontend/build/handover/tips/<tip>/state.json`: each step's status
  (passed, FAILED, running, not yet started, not run), time, log and first failing line.
  Every change to it rewrites the hand-over file (tool/handover_file.py).
- The fast part runs cheapest first and stops at the first failure. It never holds the
  builder past tool/foreground.py's bound: a step still running then is stopped and moves,
  with the rest, to the background. There every step runs and says its result, a failure
  or not: none needs another's (the file says FAILED at the first, and fills in).
- GitHub's required checks are asked for (tool/handover_github.py) while the steps only
  this machine can do run.
- One background run per worktree: it holds `frontend/build/handover/background.lock` for
  its life, so two runs never share the build folders. A second `just handover` on the same
  tip attaches to it, or returns its result; a new tip stops the old run first.
- The run is tool/job_run.py's, as every job's is: a session of its own (it outlives the
  helper that started it), each step a session of its own, stopped whole when it ends, and
  a warden that cleans up after a run killed outright: nothing is left running.
- Every verdict is decided in `publish`, after a look at the worktree (`look`): a step's
  result counts for the tip only once a look after it found exactly the tip's files, and
  READY needs that of the last look too. A look that finds the branch moved, a file edited
  or a file git does not know drops the results since the last good one and stops the run.
  Only what .gitignore names is excepted (build folders, caches, installed packages): the
  steps write and need those, and no commit carries them.

    tool/handover_run.py --run <state.json>      the background run itself
    tool/handover_run.py --warden <state.json>   its warden (the run starts it)
"""

import json
import os
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import foreground  # noqa: E402
import handover_file  # noqa: E402
import handover_github  # noqa: E402
import handover_target  # noqa: E402
import job_run  # noqa: E402
import piece_kept  # noqa: E402
from handover_file import FAILED, PASSED, RUNNING, SKIPPED, WAITING  # noqa: E402
from job_run import (  # noqa: E402,F401 (its tests read first_failure here)
    first_failure,
    load,
    state_at,
)

POLL = 2.0
HEARTBEAT = job_run.HEARTBEAT
ended = job_run.ended


def home() -> Path:
    return ROOT / "frontend" / "build" / "handover"


def state_path(head: str) -> Path:
    return home() / "tips" / head[:12] / "state.json"


def lock_path() -> Path:
    return home() / "background.lock"


def git(*args: str) -> str:
    return subprocess.run(
        ["git", "-C", str(ROOT), *args],
        capture_output=True,
        text=True,
        errors="replace",
    ).stdout


def me() -> dict:
    """This process, so that `alive` can tell it from a later one of the same number."""
    return {"pid": os.getpid(), "began": began(os.getpid())}


def began(pid: int) -> str:
    try:
        return Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()[19]
    except OSError, IndexError:
        return ""


def alive(who: dict | None) -> bool:
    return bool(who and who["began"] and began(who["pid"]) == who["began"])


def targets(path: Path) -> list[Path]:
    try:
        names = (path.parent / "targets.txt").read_text().splitlines()
    except OSError:
        return []
    saved = [Path(n) for n in dict.fromkeys(n for n in names if n)]
    return [p for p in saved if handover_target.refusal(p) is None]


def add_target(path: Path, target: Path) -> None:
    """Saves a place the file is written to on every later step; never one that is no
    place for it (tool/handover_target.py). A file speaks for the last tip handed over to
    it: an older tip's run, or what tidies up after it, writes there no more."""
    if handover_target.refusal(target):
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    for older in home().glob("tips/*/targets.txt"):
        names = older.read_text().splitlines()
        if older.parent != path.parent and str(target) in names:
            left = [n for n in names if n != str(target)]
            job_run.whole(older, "".join(f"{n}\n" for n in left))
    with (path.parent / "targets.txt").open("a") as out:
        out.write(f"{target}\n")


def publish(state: dict, path: Path) -> str:
    """Looks at the worktree, saves the state whole and rewrites every file that asked for
    it; the verdict. The one place a verdict is decided."""
    look(state)
    drawn(state, path)
    job_run.save(state, path)
    return handover_file.write({**state, "foreground": stretches(path)}, targets(path))


def held(path: Path, what: str, started: float) -> None:
    """Records how long a foreground stretch begun at `started` held the builder: the file
    says it, and tool/foreground.py's bound is what it is held to."""
    took = round(time.monotonic() - started, 1)
    with (path.parent / "foreground.jsonl").open("a") as out:
        out.write(json.dumps({"what": what, "seconds": took}) + "\n")


def stretches(path: Path) -> list[dict]:
    try:
        lines = (path.parent / "foreground.jsonl").read_text().splitlines()
    except OSError:
        return []
    return [json.loads(line) for line in lines if line.strip()]


def steps_state(steps, fast, before: dict | None, again: bool, kept=None) -> list[dict]:
    """The tip's steps in the order they run: `steps` [(what, folder, command)], each
    marked fast or slow by `fast`. What already passed on this tip is kept, and what
    `just piece-check` passed on what it sees of these files (`kept`: tool/piece_kept.py);
    a slow step that failed is kept too unless `again`, so a second run returns its
    result."""
    was = {" ".join(s["command"]): s for s in (before or {}).get("steps", [])}
    out = []
    for what, folder, command in steps:
        old = was.get(" ".join(command))
        part = "fast" if fast(command) else "slow"
        step = {"what": what, "folder": folder, "command": command, "part": part}
        if old and old["status"] == PASSED:
            step.update(
                status=PASSED, seconds=old["seconds"], kept=old.get("kept", True)
            )
        elif old and old["status"] == FAILED and part == "slow" and not again:
            step.update(
                {
                    k: old[k]
                    for k in ("status", "seconds", "log", "first_failure")
                    if k in old
                }
            )
        elif kept and in_piece_check(kept, folder, command):
            step.update(status=PASSED, seconds=0, kept=handover_file.IN_PIECE_CHECK)
        else:
            step["status"] = WAITING
        out.append(step)
    return out


def catch_up(state: dict, path: Path, again: bool) -> None:
    """Takes what a run of this tip ended between the plan's reading and now, so that no
    step it finished runs again. Call it when no run holds the lock."""
    ended_ = {" ".join(s["command"]): s for s in (load(path) or {}).get("steps", [])}
    for n, step in enumerate(state["steps"]):
        then = ended_.get(" ".join(step["command"]), {})
        failed = then.get("status") == FAILED and step["part"] == "slow" and not again
        if step.get("github"):
            continue
        if step["status"] == WAITING and (then.get("status") == PASSED or failed):
            state["steps"][n] = then
    drawn(state, path)


def in_piece_check(kept, folder: str, command: list[str]) -> bool:
    """Whether piece-check passed this step on what it sees of the committed files."""
    held, token = kept.before(folder, command)
    return held and token["tree"] == piece_kept.git(
        kept.root, "rev-parse", "HEAD^{tree}"
    )


def at_tip(head: str) -> str:
    """Empty while the worktree holds exactly the files of commit `head`, untracked ones
    counted (what .gitignore names excepted); else how it differs."""
    now = git("rev-parse", "HEAD").strip()
    if now != head:
        return f"the branch moved to {now[:9]}"
    differ = git("status", "--porcelain", "--untracked-files=all").splitlines()
    if differ:
        more = f" and {len(differ) - 1} more" if len(differ) > 1 else ""
        return f"the worktree differs from {head[:9]}: `{differ[0]}`{more}"
    return ""


def moved_since(state: dict) -> str:
    """Which of the piece's files main changed since GitHub joined the two and tested them
    (`tested`: when that began), in words; empty when none did."""
    if not state.get("tested"):
        return ""
    onto, first = state["onto"], ("rev-list", "-1", "--first-parent")
    then = git(*first, f"--before={state['tested']}", onto).strip()
    since = git("diff", "--name-only", "--no-renames", then, onto)
    both = sorted(set(since.splitlines()) & set(state["changed"]))
    if not both:
        return ""
    more = f" and {len(both) - 1} more" if len(both) > 1 else ""
    return (
        f"{onto} changed `{both[0]}`{more} too. Fix: `git fetch origin && git merge"
        f" {onto}`, push, then `just handover <file>` again."
    )


def look(state: dict) -> None:
    """Holds every result to the tip's files: a step that ended since the last look counts
    only if this look finds them; else it goes back to not yet started (a failure stays,
    unless the branch moved), and so does a step about to start."""
    why = at_tip(state["head"])
    state["tree"], state["moved"] = why, moved_since(state)
    moved = why.startswith("the branch moved")
    for step in state["steps"]:
        unseen = step.pop("unseen", False)
        if not why:
            continue
        if step["status"] == RUNNING or (
            unseen and (step["status"] == PASSED or moved)
        ):
            for key in ("since", "seconds", "kept", "log", "first_failure"):
                step.pop(key, None)
            step["status"] = WAITING


def drawn(state: dict, path: Path) -> None:
    """The pictures, read from the file their step writes (pictures.json), the one owner:
    a step kept from an earlier run keeps them, and a passed step whose file or sheets are
    gone runs again, so READY never describes sheets that are not there."""
    step = next(
        (s for s in state["steps"] if s["what"] == handover_file.PICTURES), None
    )
    ended = step is not None and step["status"] in (PASSED, FAILED)
    shots = load(path.parent / "pictures.json") if ended else None
    if ended and step["status"] == PASSED:
        sheets = (shots or {}).get("sheets") or []
        if shots is None or not all(Path(s).is_file() for s in sheets):
            step.pop("kept", None)
            step["status"], shots = WAITING, None
    state["pictures"] = shots


def run_step(step: dict, log: Path, until: float | None = None, aloud: bool = False):
    """Runs one step of the tip in the worktree (tool/job_run.py's run_step)."""
    return job_run.run_step(step, log, until, aloud, cwd=ROOT / step["folder"])


def log_of(path: Path, number: int, step: dict) -> Path:
    return job_run.log_of(path.parent, number, step)


def progress(state: dict, path: Path) -> None:
    """What a running step printed so far (its first failing line), saved without a look."""
    job_run.save(state, path)
    handover_file.write({**state, "foreground": stretches(path)}, targets(path))


# ---- the background run ------------------------------------------------------------


def holder() -> dict | None:
    """What holds this worktree's background lock ({"pid", "head", "since"}), or None."""
    return job_run.holder(lock_path())


def start(path: Path) -> None:
    """Starts the background run of the state at `path` (tool/job_run.py's start)."""
    job_run.start(
        Path(__file__).resolve(), path, lock_path(), path.parent / "background.log"
    )


def stop(info: dict, grace: float = 10.0) -> None:
    """Stops a background run (another tip's) and waits for it to let go of the lock."""
    job_run.stop(info, lock_path(), grace)


def background(path: Path) -> int:
    global ROOT
    state = state_at(path)
    ROOT = Path(state["root"])
    state["log"] = str(path.parent / "background.log")

    def publish_(state: dict, path: Path) -> str:
        publish(state, path)
        return state["tree"]

    job_run.run_steps(
        state,
        path,
        lock_path(),
        Path(__file__).resolve(),
        publish_,
        progress,
        go_on=True,
        ask=handover_github.Asking(),
    )
    said = handover_file.verdict(load(path) or state)
    print(f"handover: the background run ended: {said}", flush=True)
    return 0


def warden(path: Path) -> int:
    """Cleans up after a run killed outright (tool/job_run.py's warden)."""
    global ROOT
    ROOT = Path((load(path) or {}).get("root") or ROOT)
    return job_run.warden(path, lock_path(), publish)


# ---- the foreground ----------------------------------------------------------------


def fast_part(state: dict, path: Path, started: float) -> str:
    """Runs the fast steps not yet passed, cheapest first, until the first failure or the
    foreground's bound: "passed", "failed", "moved" (the bound came first) or "stopped"
    (a look after a step did not find the tip's files)."""
    said = fast_steps(state, path, started)
    held(path, "the fast steps", started)
    return said


def fast_steps(state: dict, path: Path, started: float) -> str:
    until = foreground.deadline(started)
    for number, step in enumerate(state["steps"], 1):
        if step["part"] != "fast" or step["status"] == PASSED:
            continue
        print(f"== {number}/{len(state['steps'])} {step['what']}", flush=True)
        log, began = log_of(path, number, step), time.monotonic()
        ok = run_step(step, log, until, aloud=True)
        if ok is None:
            for later in state["steps"][number - 1 :]:
                if later["part"] == "fast" and later["status"] != PASSED:
                    later.update(part="slow", status=WAITING)
            print(
                f"== moved to the background at the bound ({foreground.FOREGROUND_SECONDS} s,"
                f" tool/foreground.py): {step['what']} and the fast steps after it"
            )
            return "moved"
        ended(step, ok, time.monotonic() - began, log)
        print(f"== {step['status']} in {step['seconds']} s: {step['what']}", flush=True)
        publish(state, path)
        if step["status"] == FAILED:
            for later in state["steps"][number:]:
                if later["status"] != PASSED:
                    later["status"] = SKIPPED
            return "failed"
        if state["tree"]:
            return "stopped"
    return "passed"


def wait(path: Path, started: float) -> str:
    """Waits for the tip's run until it ends or the foreground's bound is near, saying each
    step as it ends: the verdict (RUNNING when the bound came first). It rewrites the file
    only once the run let go: while it lives only the run writes it (tool/jobs.py, `look`)."""
    said = waiting(path, started)
    held(path, "`just handover --wait`", started)
    if holder() is None:
        state = state_at(path)
        handover_file.write({**state, "foreground": stretches(path)}, targets(path))
    return said


def waiting(path: Path, started: float) -> str:
    told = job_run.told_of(path)
    said = job_run.follow(
        path,
        started,
        lambda state: handover_file.verdict(state) if state.get("steps") else "RUNNING",
        lambda: holder() is not None,
        lambda line: print(line, flush=True),
        told,
        POLL,
    )
    job_run.keep_told(path, told)
    if said != "RUNNING" or holder():
        return said
    state = state_at(path)
    if handover_file.finished(state):
        return handover_file.verdict(state)
    state.setdefault("run", {})["stopped"] = "the background run is gone"
    publish(state, path)
    return "STOPPED"


if __name__ == "__main__":
    if sys.argv[1:2] in (["--run"], ["--warden"]) and len(sys.argv) == 3:
        job_run.daemon(sys.argv)
        entry = background if sys.argv[1] == "--run" else warden
        sys.exit(entry(Path(sys.argv[2])))
    print(
        "usage: tool/handover_run.py --run <state.json>   (`just handover` starts it)",
        file=sys.stderr,
    )
    sys.exit(2)
