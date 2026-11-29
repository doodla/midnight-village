#!/usr/bin/env python3
"""The hand-over's steps, run once per tip: the fast ones while the builder waits, the slow
ones in the background (tool/handover.py starts them; `just handover` is how).

- One tip's state is `frontend/build/handover/tips/<tip>/state.json`: each step's status
  (passed, FAILED, running, not yet started, not run), time, log and first failing line.
  Every change to it rewrites the hand-over file (tool/handover_file.py).
- The fast part runs cheapest first and stops at the first failure. It never holds the
  builder past tool/foreground.py's bound: a step still running then is stopped and moves,
  with the rest, to the background.
- One background run per worktree: it holds `frontend/build/handover/background.lock` for
  its life, so two runs never share the build folders. A second `just handover` on the same
  tip attaches to it, or returns its result; a new tip stops the old run first.
- The run is a session of its own (it outlives the helper that started it) and each step a
  session of its own, stopped whole when it ends: nothing is left running.
- Every verdict is decided in `publish`, after a look at the worktree (`look`): a step's
  result counts for the tip only once a look after it found exactly the tip's files, and
  READY needs that of the last look too. A look that finds the branch moved, a file edited
  or a file git does not know drops the results since the last good one and stops the run.
  Only what .gitignore names is excepted (build folders, caches, installed packages): the
  steps write and need those, and no commit carries them.

    tool/handover_run.py --run <state.json>    the background run itself
"""

import json
import os
import re
import signal
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import foreground  # noqa: E402
import handover_file  # noqa: E402
import heavy  # noqa: E402
from handover_file import FAILED, PASSED, RUNNING, SKIPPED, WAITING  # noqa: E402

POLL = 2.0
HEARTBEAT = 30
NAMED = re.compile(r"^(FAIL|ERROR):|^FAILED\b|\bFAILED \S|^\[E\]|✗")
FILE_LINE = re.compile(r"^[\w./-]+\.\w+:\d+")
FAILING = re.compile(r"FAILED|FAIL\b|Error|error:|Traceback|failed")
NOT_FAILING = re.compile(r"\b0 (errors?|failed|failures)\b|^heavy: |Warning\b")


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


def load(path: Path) -> dict | None:
    try:
        return json.loads(path.read_text())
    except (OSError, ValueError):
        return None


def targets(path: Path) -> list[Path]:
    try:
        names = (path.parent / "targets.txt").read_text().splitlines()
    except OSError:
        return []
    return [Path(n) for n in dict.fromkeys(n for n in names if n)]


def add_target(path: Path, target: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with (path.parent / "targets.txt").open("a") as out:
        out.write(f"{target}\n")


def publish(state: dict, path: Path, checks=None) -> str:
    """Looks at the worktree, saves the state whole and rewrites every file that asked for
    it; the verdict. The one place a verdict is decided."""
    look(state)
    drawn(state, path)
    path.parent.mkdir(parents=True, exist_ok=True)
    part = path.with_name(".state.json.part")
    part.write_text(json.dumps(state, indent=1))
    part.replace(path)
    return handover_file.write(
        {**state, "foreground": stretches(path)}, targets(path), checks
    )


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


def first_failure(text: str) -> str:
    """The line most likely to say what failed: a test named as failing, else a
    file:line, else a failing word, else the last line."""
    lines = [line.strip() for line in text.splitlines() if line.strip()]
    lines = [line for line in lines if not NOT_FAILING.search(line)]
    for pattern in (NAMED, FILE_LINE, FAILING):
        found = next((line for line in lines if pattern.search(line)), None)
        if found:
            return found[:200]
    return lines[-1][:200] if lines else "(it printed nothing)"


def steps_state(steps, fast, before: dict | None, again: bool) -> list[dict]:
    """The tip's steps in the order they run: `steps` [(what, folder, command)], each
    marked fast or slow by `fast`. What already passed on this tip is kept; a slow step
    that failed is kept too unless `again`, so a second run returns its result."""
    was = {" ".join(s["command"]): s for s in (before or {}).get("steps", [])}
    out = []
    for what, folder, command in steps:
        old = was.get(" ".join(command))
        part = "fast" if fast(command) else "slow"
        step = {"what": what, "folder": folder, "command": command, "part": part}
        if old and old["status"] == PASSED:
            step.update(status=PASSED, seconds=old["seconds"], kept=True)
        elif old and old["status"] == FAILED and part == "slow" and not again:
            step.update(
                {k: old[k] for k in ("status", "seconds", "log", "first_failure")}
            )
        else:
            step["status"] = WAITING
        out.append(step)
    return out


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


def look(state: dict) -> None:
    """Holds every result to the tip's files: a step that ended since the last look counts
    only if this look finds them; else it goes back to not yet started (a failure stays,
    unless the branch moved), and so does a step about to start."""
    why = at_tip(state["head"])
    state["tree"] = why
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
    """Runs one step, its output in `log`, in a session of its own that is stopped whole
    when it ends: True passed, False failed, None stopped at `until`."""
    log.parent.mkdir(parents=True, exist_ok=True)
    command = heavy.wrap(step["command"], step["what"])
    env = {k: v for k, v in os.environ.items() if k != "HEAVY_SAY_FD"}
    # Only the queue reads the notice fd, and it keeps it from what it runs: a light step
    # given it would pass its number on to processes where it is another file.
    say = os.dup(2) if command != step["command"] else None
    if say is not None:
        env["HEAVY_SAY_FD"] = str(say)
    started = time.monotonic()
    with log.open("w") as out:
        process = subprocess.Popen(
            command,
            cwd=ROOT / step["folder"],
            stdout=out,
            stderr=subprocess.STDOUT,
            stdin=subprocess.DEVNULL,
            pass_fds=() if say is None else (say,),
            env=env,
            start_new_session=True,
            preexec_fn=heavy.die_with_parent,
        )
        if say is not None:
            os.close(say)
        try:
            while True:
                limit = (
                    HEARTBEAT
                    if until is None
                    else min(HEARTBEAT, until - time.monotonic())
                )
                try:
                    code = process.wait(timeout=max(0.05, limit))
                    break
                except subprocess.TimeoutExpired:
                    if until is not None and time.monotonic() >= until:
                        heavy.stop_session(process.pid)
                        process.wait()
                        return None
                    if aloud:
                        print(
                            f"   ... still running after {time.monotonic() - started:.0f} s: {step['what']}",
                            flush=True,
                        )
        finally:
            heavy.stop_session(process.pid)
    return code == 0


def ended(step: dict, ok: bool, took: float, log: Path) -> None:
    """Records a step's result, which counts once `look` finds the tip's files after it."""
    step.update(status=PASSED if ok else FAILED, seconds=round(took), unseen=True)
    step.pop("since", None)
    if ok:
        step.pop("log", None)
    else:
        step["log"] = str(log)
        step["first_failure"] = first_failure(log.read_text(errors="replace"))


def log_of(path: Path, number: int, step: dict) -> Path:
    words = step["what"].split()
    return path.parent / "logs" / f"{number}-{words[0]}-{words[-1]}.log"


# ---- the background run ------------------------------------------------------------


def holder() -> dict | None:
    """What holds this worktree's background lock ({"pid", "head", "since"}), or None."""
    path = lock_path()
    if not heavy.is_held(path):
        return None
    return heavy.read_info(path) or {"pid": 0, "head": ""}


def start(path: Path) -> None:
    """Starts the background run of the state at `path`: a process that leaves at once,
    after starting the run in a session of its own, so nobody's child is left behind."""
    log = path.parent / "background.log"
    with log.open("a") as out:
        subprocess.run(
            [sys.executable, str(Path(__file__).resolve()), "--run", str(path)],
            cwd=ROOT,
            stdin=subprocess.DEVNULL,
            stdout=out,
            stderr=subprocess.STDOUT,
            start_new_session=True,
            close_fds=True,
            check=True,
        )
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline and not holder():
        time.sleep(0.05)


def stop(info: dict, grace: float = 10.0) -> None:
    """Stops a background run (another tip's) and waits for it to let go of the lock."""
    try:
        pid = int(info.get("pid") or 0)
    except (TypeError, ValueError):
        pid = 0
    # 0 or less names the caller's own group: an unreadable lock must never stop us.
    if pid > 0:
        try:
            os.killpg(pid, signal.SIGTERM)
        except (ProcessLookupError, PermissionError, OSError):
            pass
    end = time.monotonic() + grace
    while holder() and time.monotonic() < end:
        time.sleep(0.1)


def background(path: Path) -> int:
    global ROOT
    state = load(path)
    ROOT = Path(state["root"])
    lock = heavy.open_lock(lock_path())
    if not heavy.try_lock(lock):
        print("handover: another background run holds this worktree; this one ends.")
        return 0
    heavy.write_info(
        lock, {"pid": os.getpid(), "head": state["head"], "since": time.time()}
    )
    gh = handover_file.tool("github_checks")
    checks = gh.required_checks(ROOT) if (ROOT / ".github").is_dir() else None
    stopped = {"why": ""}

    def on_signal(number, _frame):
        stopped["why"] = f"stopped by signal {number}"
        raise KeyboardInterrupt

    for number in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
        signal.signal(number, on_signal)
    state["run"] = {"pid": os.getpid(), "started": time.time(), "stopped": ""}
    state["log"] = str(path.parent / "background.log")
    try:
        for number, step in enumerate(state["steps"], 1):
            if step["status"] == PASSED:
                continue
            log, began = log_of(path, number, step), time.monotonic()
            step.update(status=RUNNING, since=time.time(), log=str(log))
            publish(state, path, checks)
            if state["tree"]:
                state["run"]["stopped"] = state["tree"]
                break
            print(f"== {number}/{len(state['steps'])} {step['what']}", flush=True)
            ended(step, run_step(step, log), time.monotonic() - began, log)
            print(
                f"== {step['status']} in {step['seconds']} s: {step['what']}",
                flush=True,
            )
            publish(state, path, checks)
            if step["status"] == FAILED:
                for later in state["steps"][number:]:
                    if later["status"] == WAITING:
                        later["status"] = SKIPPED
                break
            if state["tree"]:
                state["run"]["stopped"] = state["tree"]
                break
    except KeyboardInterrupt:
        for step in state["steps"]:
            if step["status"] == RUNNING:
                step.update(status=WAITING)
        state["run"]["stopped"] = stopped["why"] or "interrupted"
    state["run"]["ended"] = time.time()
    said = publish(state, path, checks)
    print(f"handover: the background run ended: {said}", flush=True)
    os.close(lock)
    return 0


# ---- the foreground ----------------------------------------------------------------


def fast_part(state: dict, path: Path, started: float, checks=None) -> str:
    """Runs the fast steps not yet passed, cheapest first, until the first failure or the
    foreground's bound: "passed", "failed", "moved" (the bound came first) or "stopped"
    (a look after a step did not find the tip's files)."""
    said = fast_steps(state, path, started, checks)
    held(path, "the fast steps", started)
    return said


def fast_steps(state: dict, path: Path, started: float, checks) -> str:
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
        publish(state, path, checks)
        if step["status"] == FAILED:
            for later in state["steps"][number:]:
                if later["status"] != PASSED:
                    later["status"] = SKIPPED
            return "failed"
        if state["tree"]:
            return "stopped"
    return "passed"


def wait(path: Path, started: float, checks=None) -> str:
    """Waits for the tip's run until it ends or the foreground's bound is near, saying each
    step as it ends: the verdict (RUNNING when the bound came first)."""
    said = waiting(path, started, checks)
    held(path, "`just handover --wait`", started)
    state = load(path)
    handover_file.write({**state, "foreground": stretches(path)}, targets(path), checks)
    return said


def waiting(path: Path, started: float, checks=None) -> str:
    said: set[str] = set()
    while True:
        state = load(path)
        for step in state["steps"]:
            if step["status"] in (PASSED, FAILED) and step["what"] not in said:
                said.add(step["what"])
                print(
                    f"   {step['status']} in {step['seconds']} s: {step['what']}",
                    flush=True,
                )
        if handover_file.finished(state):
            return handover_file.verdict(state)
        if not holder():
            state = load(path)
            if handover_file.finished(state):
                return handover_file.verdict(state)
            state.setdefault("run", {})["stopped"] = "the background run is gone"
            publish(state, path, checks)
            return "STOPPED"
        if foreground.left(started) <= POLL:
            return "RUNNING"
        time.sleep(POLL)


if __name__ == "__main__":
    if sys.argv[1:2] == ["--run"] and len(sys.argv) == 3:
        if os.fork():
            os._exit(0)
        os.setsid()
        sys.exit(background(Path(sys.argv[2])))
    print(
        "usage: tool/handover_run.py --run <state.json>   (`just handover` starts it)",
        file=sys.stderr,
    )
    sys.exit(2)
