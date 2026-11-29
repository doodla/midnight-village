#!/usr/bin/env python3
"""Jobs: a command that can take longer than tool/foreground.py's bound runs as one, so a
helper never waits on it past its prompt cache and never writes a loop to poll it.

    just heavy --start [--name N] <command...>   start any command as a job; returns at once
    just heavy --ask [<job>]       what has finished and the first failure; waits for the
                                   end at most the bound (exit 0 passed, 1 failed or failing,
                                   3 still running: ask again). No job: this worktree's newest.
    just heavy --status [<job>]    at once: queued behind how many, running which step, done
    just heavy --again <job>       runs a job's commands again, in the asker's environment
    tool/jobs.py front <name> [--queue] -- <command...>   a long recipe's one line (below)

A long recipe (`just screens`, `just test`, `just gate-full`, ...) is `front`. It runs the
command here, in the foreground as it always did (`foreground_reason`), when:
- `CI` is set: GitHub runs every recipe in the foreground, its machine whole;
- `HEAVY_SLOT` or `HEAVY_JOB` is set: it is a step of a job or a heavy command already (the
  hand-over's steps, piece-check's, gate-full's blocks, a recipe calling a recipe);
- `CLAUDECODE` is not set: a person at a terminal, not a helper;
- `JOB_FOREGROUND=1` is set, or it was asked for a list or a plan (`--list`, `--plan`).
Else (a helper's shell) the command starts as a job, and `front` returns at once.

A job is a folder `<HEAVY_DIR>/jobs/<job>/`: `state.json`, a log per step, and `result.md`,
the one file its result is in, rewritten as each step starts and ends and while it runs;
its first line says QUEUED, RUNNING, PASSED, FAILED or STOPPED. The run is
tool/job_run.py's, the hand-over's own: steps through the heavy queue, the first failure
heard as it is printed, a warden that cleans up a run killed outright.

A job's answer is for exactly what was asked. A start joins the job that runs it only on
the same commands in the same folders, the same files (`fingerprint`) and the same
environment (`environment`: every variable but those a shell sets for itself); a running
job of the same commands on files that changed since is stopped, and a new one starts. A
finished job's result is never handed to a new start: ask it by name.
"""

import fcntl
import hashlib
import json
import os
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import foreground
import heavy
import job_run
from change_base import MAIN
from job_run import FAILED, PASSED, RUNNING, SKIPPED, WAITING, load, save

KEEP = 80
SHELL_OWN = frozenset({"PWD", "OLDPWD", "SHLVL", "_", "HEAVY_SAY_FD"})
QUICK = {"--list", "--plan", "--help", "-h"}
ENTRY = Path(__file__).resolve()


def foreground_reason(env=None, args=()) -> str:
    """Why a long command runs here, in the foreground; "" when it is to be a job."""
    env = os.environ if env is None else env
    if env.get("CI"):
        return "on GitHub (CI)"
    if env.get("HEAVY_SLOT") or env.get("HEAVY_JOB"):
        return "inside a job or a heavy command"
    if not env.get("CLAUDECODE"):
        return "at a terminal, not a helper's shell"
    if env.get("JOB_FOREGROUND") or QUICK & set(args):
        return "asked for here"
    return ""


def jobs_dir() -> Path:
    return heavy.state_dir() / "jobs"


def git(root: Path, *args: str) -> str:
    return subprocess.run(
        ["git", "-C", str(root), *args],
        capture_output=True,
        text=True,
        errors="replace",
    ).stdout


def worktree(cwd: Path) -> Path:
    return Path(git(cwd, "rev-parse", "--show-toplevel").strip() or cwd)


def fingerprint(root: Path) -> str:
    """The files a job ran on: the commit and main's (a play-through films main too), what
    differs from it, and every untracked file (by name, size and time), so the same command
    on the same files is known."""
    seen = hashlib.sha1(git(root, "rev-parse", "HEAD", MAIN).encode())
    seen.update(git(root, "diff", "HEAD", "--binary").encode())
    for name in git(root, "ls-files", "--others", "--exclude-standard").splitlines():
        try:
            info = (root / name).stat()
            seen.update(f"{name}:{info.st_size}:{info.st_mtime_ns}".encode())
        except OSError:
            continue
    return seen.hexdigest()


def environment(env=None) -> str:
    """The environment a job runs with: a recipe can read any variable (`TLA2TOOLS`,
    `TAP_HOLD_BREAK`), so every one counts but those a shell sets for itself."""
    env = os.environ if env is None else env
    kept = sorted((k, v) for k, v in env.items() if k not in SHELL_OWN)
    return hashlib.sha1(json.dumps(kept).encode()).hexdigest()


def key_of(steps: list[dict]) -> str:
    return hashlib.sha1(
        json.dumps([[s["folder"], s["command"]] for s in steps]).encode()
    ).hexdigest()


def lock_of(path: Path) -> Path:
    return path.parent / "run.lock"


def result_of(path: Path) -> Path:
    return path.parent / "result.md"


def alive(path: Path) -> bool:
    return job_run.holder(lock_of(path)) is not None


def verdict(state: dict) -> str:
    statuses = [s["status"] for s in state["steps"]]
    if FAILED in statuses:
        return FAILED
    if all(s == PASSED for s in statuses):
        return "PASSED"
    if (state.get("run") or {}).get("stopped"):
        return "STOPPED"
    if (state.get("place") or "").startswith("queued") or not state.get("run"):
        return "QUEUED"
    return "RUNNING"


def took(state: dict) -> str:
    run = state.get("run") or {}
    end = run.get("ended") or time.time()
    return heavy.span(end - run.get("started", state["created"]))


def describe(state: dict, path: Path) -> list[str]:
    """What a job has done so far and where it stands, in a few lines."""
    said = verdict(state)
    inside = os.path.relpath(state["cwd"], state["root"])
    where = Path(state["root"]).name + ("" if inside == "." else f"/{inside}")
    out = [
        f"job {state['job']}: {said} after {took(state)}: `{state['what']}` in {where}"
    ]
    total = len(state["steps"])
    for number, step in enumerate(state["steps"], 1):
        if step["status"] in (PASSED, FAILED):
            out.append(f"  {step['status']} in {step['seconds']} s: {step['what']}")
            if step["status"] == FAILED:
                out.append(f"    first failure: {step.get('first_failure')}")
                out.append(f"    all of it: {step.get('log')}")
        elif step["status"] == RUNNING:
            here = state.get("place") or "starting"
            out.append(f"  now step {number} of {total}, {step['what']}: {here}")
            pieces = step.get("pieces", [])
            for piece in pieces[-8:]:
                out.append(f"    {piece}")
            if len(pieces) > 8:
                out.append(f"    ({len(pieces) - 8} pieces before these)")
            if step.get("failing"):
                out.append(f"    FAILING (it goes on): {step['failing']}")
            if step.get("last"):
                out.append(f"    last line: {step['last']}")
            out.append(f"    its output so far: {step.get('log')}")
    left = sum(1 for s in state["steps"] if s["status"] in (WAITING, SKIPPED))
    if left:
        out.append(f"  {left} more steps not run yet")
    stopped = (state.get("run") or {}).get("stopped")
    if stopped:
        out.append(f"  stopped: {stopped}")
    out.append(f"  result: {result_of(path)}")
    return out


def write_result(state: dict, path: Path) -> None:
    said = verdict(state)
    lines = [
        f"**{said}**: job {state['job']}, `{state['what']}`, after {took(state)}.",
        "",
        *describe(state, path)[1:],
        "",
        f"Ask: `just heavy --ask {state['job']}` (answers within"
        f" {foreground.FOREGROUND_SECONDS} s). Run again: `just heavy --again {state['job']}`.",
    ]
    part = path.with_name(".result.md.part")
    part.write_text("\n".join(lines) + "\n")
    part.replace(result_of(path))


def publish(state: dict, path: Path) -> str:
    for step in state["steps"]:
        step.pop("unseen", None)
    if not any(s["status"] == RUNNING for s in state["steps"]):
        state.pop("place", None)
    save(state, path)
    write_result(state, path)
    return ""


def progress(state: dict, path: Path) -> None:
    now = next((s for s in state["steps"] if s["status"] == RUNNING), None)
    if now is not None:
        state["place"] = job_run.place(now.get("pid"), state["run"].get("mark", ""))
    publish(state, path)


def named(name: str) -> Path:
    """A new job's folder: `<name>-<n>`, n one more than any before it."""
    root = jobs_dir()
    root.mkdir(parents=True, exist_ok=True)
    gate = heavy.open_lock(root / "names.lock")
    fcntl.flock(gate, fcntl.LOCK_EX)
    try:
        word = "".join(c if c.isalnum() or c in "-_" else "-" for c in name)[:30]
        numbers = [
            int(p.name.rsplit("-", 1)[1])
            for p in root.glob(f"{word}-*")
            if p.name.rsplit("-", 1)[1].isdigit()
        ]
        folder = root / f"{word}-{max(numbers, default=0) + 1}"
        folder.mkdir()
        return folder / "state.json"
    finally:
        os.close(gate)


def tidy() -> None:
    """Keeps the newest KEEP job folders that have ended."""
    folders = sorted(
        (p for p in jobs_dir().glob("*/state.json")), key=lambda p: p.stat().st_mtime
    )
    for path in folders[:-KEEP]:
        if not alive(path):
            for item in sorted(path.parent.rglob("*"), reverse=True):
                item.unlink() if item.is_file() else item.rmdir()
            path.parent.rmdir()


def running(steps: list[dict], root: Path) -> list[tuple[Path, dict]]:
    """The jobs of the same steps in the same worktree that run now, newest first."""
    key, found = key_of(steps), []
    for path in sorted(
        jobs_dir().glob("*/state.json"), key=lambda p: -p.stat().st_mtime
    ):
        state = load(path)
        if state and state.get("key") == key and state.get("root") == str(root):
            if alive(path):
                found.append((path, state))
    return found


def supersede(path: Path, by: str) -> None:
    """Stops a job whose files changed since it started: nobody can use its answer."""
    info = job_run.holder(lock_of(path))
    if info:
        job_run.stop(info, lock_of(path))
    state = load(path)
    if state and verdict(state) not in ("PASSED", FAILED):
        state.setdefault("run", {})["stopped"] = f"the files changed: job {by} runs on them"
        state["run"].setdefault("ended", time.time())
        publish(state, path)


def create(
    name: str, steps: list[tuple], cwd: Path, queue: bool, again: bool = False
) -> tuple[Path, str]:
    """Starts a job of `steps` [(what, folder, command)], or joins the one that runs them
    now on these files in this environment: (its state, "started" or "running")."""
    root = worktree(cwd)
    rows = [
        {"what": w, "folder": str(Path(f).resolve()), "command": c, "queue": queue}
        for w, f, c in steps
    ]
    files, env = fingerprint(root), environment()
    others = running(rows, root)
    for path, state in [] if again else others:
        if state.get("files") == files and state.get("env") == env:
            return path, "running"
    tidy()
    path = named(name)
    for old, state in others:
        if state.get("files") != files:
            supersede(old, path.parent.name)
    for row in rows:
        row["status"] = WAITING
    state = {
        "job": path.parent.name,
        "what": heavy.shorten(" ".join(steps[0][2]).replace("\n", " "), 100)
        if len(steps) == 1
        else f"{name}, {len(steps)} steps",
        "root": str(root),
        "cwd": str(Path(cwd).resolve()),
        "key": key_of(rows),
        "files": files,
        "env": env,
        "created": time.time(),
        "steps": rows,
    }
    publish(state, path)
    job_run.start(ENTRY, path, lock_of(path), path.parent / "run.log")
    return path, "started"


def started_text(path: Path, how: str) -> str:
    state = load(path)
    job = state["job"]
    head = (
        f"job {job} {'is already running this' if how == 'running' else 'started'}:"
        f" `{state['what']}`."
    )
    tail = " Carry on with other work and ask once at the end."
    return (
        f"{head}{tail}\n  ask: `just heavy --ask {job}` (answers within"
        f" {foreground.FOREGROUND_SECONDS} s; exit 0 passed, 1 failed, 3 still running)\n"
        f"  result: {result_of(path)}"
    )


def held(path: Path, what: str, began: float) -> None:
    """Records how long an answer held the helper in the foreground (tool/foreground.py)."""
    with (path.parent / "foreground.jsonl").open("a") as out:
        out.write(
            json.dumps({"what": what, "seconds": round(time.monotonic() - began, 1)})
            + "\n"
        )


def stretches(path: Path) -> list[dict]:
    try:
        rows = (path.parent / "foreground.jsonl").read_text().splitlines()
    except OSError:
        return []
    return [json.loads(row) for row in rows if row.strip()]


def find(job: str | None) -> Path | None:
    if job:
        path = jobs_dir() / job / "state.json"
        return path if path.is_file() else None
    root = str(worktree(Path.cwd()))
    mine = [
        p
        for p in jobs_dir().glob("*/state.json")
        if (load(p) or {}).get("root") == root
    ]
    return max(mine, key=lambda p: p.stat().st_mtime, default=None)


def settle(state: dict, path: Path) -> dict:
    """A job that says it is queued or running but whose run is gone says STOPPED: one that
    ended without writing so, or one that never started (given job_run.start's time)."""
    run = state.get("run") or {}
    if alive(path) or run.get("ended") or verdict(state) not in ("RUNNING", "QUEUED"):
        return state
    if not run and time.time() - state["created"] < job_run.STARTING:
        return state
    state["run"] = {
        **run,
        "stopped": "the run is gone" if run else "the run never started",
        "ended": time.time(),
    }
    publish(state, path)
    return state


def ask(job: str | None) -> int:
    began = time.monotonic()
    path = find(job)
    if path is None:
        print(f"heavy: no job {job or 'started from this worktree'}.", file=sys.stderr)
        return 2
    told = job_run.told_of(path)
    print(
        f"heavy: asking {path.parent.name}, at most {foreground.FOREGROUND_SECONDS} s:",
        flush=True,
    )
    said = job_run.follow(
        path,
        began,
        verdict,
        lambda: alive(path),
        lambda line: print(line, flush=True),
        told,
        failing_ends=True,
    )
    job_run.keep_told(path, told)
    held(path, "`just heavy --ask`", began)
    state = settle(load(path), path)
    print("\n".join(describe(state, path)))
    said = verdict(state) if said != "FAILING" else said
    if said in ("RUNNING", "QUEUED"):
        print(
            f"heavy: still {said.lower()}: ask again (`just heavy --ask {state['job']}`)."
        )
        return 3
    return 0 if said == "PASSED" else 1


def status(job: str | None) -> int:
    path = find(job)
    if path is None:
        print(f"heavy: no job {job or 'started from this worktree'}.", file=sys.stderr)
        return 2
    state = settle(load(path), path)
    if alive(path):
        progress(state, path)
    print("\n".join(describe(state, path)))
    return 0


def listing(limit: int = 8) -> list[str]:
    """The jobs that run now, for `just heavy --status`."""
    out = []
    for path in sorted(
        jobs_dir().glob("*/state.json"), key=lambda p: -p.stat().st_mtime
    ):
        if len(out) >= limit:
            break
        state = load(path)
        if state and alive(path):
            out.append(
                f"  job {state['job']} in {Path(state['root']).name}: {verdict(state)}"
                f" for {took(state)}, `{state['what'][:60]}`"
            )
    return out


def start(argv: list[str], front: bool = False) -> int:
    """`--start [--name N] [--no-queue] -- cmd` and `front <name> [--queue] -- cmd`."""
    began = time.monotonic()
    args, name, queue = list(argv), None, not front
    if front:
        name, args = args[0], args[1:]
    while args and args[0] in ("--name", "--queue", "--no-queue"):
        if args[0] == "--name" and len(args) > 1:
            name, args = args[1], args[2:]
        else:
            queue, args = args[0] == "--queue", args[1:]
    if args[:1] == ["--"]:
        args = args[1:]
    if not args:
        print(__doc__, file=sys.stderr)
        return 2
    if front and foreground_reason(os.environ, args):
        os.execvp(args[0], args)
    name = name or Path(args[0]).name
    path, how = create(name, [(name, Path.cwd(), args)], Path.cwd(), queue)
    held(path, f"starting `{name}`", began)
    print(started_text(path, how))
    return 0


def again(job: str) -> int:
    path = find(job)
    if path is None:
        print(f"heavy: no job {job}.", file=sys.stderr)
        return 2
    state = load(path)
    steps = [(s["what"], s["folder"], s["command"]) for s in state["steps"]]
    name = state["job"].rsplit("-", 1)[0]
    queue = state["steps"][0].get("queue", True)
    new, how = create(name, steps, Path(state["cwd"]), queue, again=True)
    print(started_text(new, how))
    return 0


def run(path: Path) -> int:
    state = load(path)
    return job_run.run_steps(state, path, lock_of(path), ENTRY, publish, progress)


def main(argv: list[str]) -> int:
    word, rest = (argv[0], argv[1:]) if argv else ("", [])
    if word in ("--run", "--warden") and len(rest) == 1:
        job_run.daemon(argv)
        path = Path(rest[0])
        if word == "--run":
            return run(path)
        return job_run.warden(path, lock_of(path), publish)
    if word == "front" and len(rest) > 1:
        return start(rest, front=True)
    if word == "--start":
        return start(rest)
    if word == "--ask" and len(rest) <= 1:
        return ask(rest[0] if rest else None)
    if word == "--status" and len(rest) <= 1:
        return status(rest[0] if rest else None)
    if word == "--again" and len(rest) == 1:
        return again(rest[0])
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
