#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Several real phones (Chromium, with touch) and bots at one table, for any branch.

    just phones up <branch|sha> [main]   its worktree, release web app, server, database, phones
    just phones [<run>] <command ...>    a phone's command; README.md beside this has them all
    just phones                          what is up
    just phones down [<run> ...]         stops what this checkout started, or the runs named

A run is named after its branch (`claude/new-end` is `new_end`). Everything of it is in
RUNS/<run> and carries the run's mark in its environment (tool/job_run.py), so `down` stops
its processes and no others. The server is only ever the local harness (`just harness-serve`)
on a database of the run's own. A run whose processes died is cleaned at the next `up`.
Builds (the newest KEEP) and pictures stay after `down`, under TEMP.

Remove this tool when, over the next 20 changes players feel that are played with it, fewer
than 5 have a fault worth mending that the code reader missed.
"""

import fcntl
import hashlib
import json
import os
import re
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tool"))
import heavy  # noqa: E402
from job_run import MARK, load, marked, stop_marked, whole  # noqa: E402

HERE, FRAMES = REPO / "tool" / "phones", REPO / "tool" / "phone_frames"
TEMP = Path(tempfile.gettempdir()) / "midnight-village-phones"
RUNS = TEMP / "runs"
# Runs under another TEMP may bear the same names: each TEMP has databases of its own.
DATABASE = hashlib.sha256(str(TEMP).encode()).hexdigest()[:6]
DATABASE = f"midnight_village_harness_phones_{DATABASE}_"
KEEP = 4
FIRST_PORT, TRIOS = 20000, 2000  # below the ports the system hands out by itself
# This machine's Postgres, whatever the environment says.
LOGIN = {"DB_HOST": "localhost", "DB_PORT": "5432", "DB_USER": "postgres"}
LOGIN |= {"DB_PASSWORD": "postgres"}
# What a run's own processes must not inherit: the job they were started from (it stops
# whatever carries its mark when it ends).
NOT_THEIRS = {"HEAVY_JOB", "HEAVY_SLOT", "HEAVY_SAY_FD", "DB_NAME", "VIRTUAL_ENV"}


class Refused(Exception):
    """What went wrong, in words for whoever typed the command."""


def git(*args) -> str:
    done = subprocess.run(
        ["git", "-C", str(REPO), *map(str, args)], capture_output=True, text=True
    )
    return done.stdout.strip() if done.returncode == 0 else ""


def name_of(ref: str) -> str:
    """The run's name: short to type, and safe in a path and a database's name."""
    if not re.fullmatch(r"\w[\w./-]*", ref, re.ASCII):
        raise Refused(f"{ref!r} is not a branch or a commit")
    if re.fullmatch(r"[0-9a-f]{7,40}", ref):
        return ref[:9]
    return re.sub(r"\W", "_", ref.rstrip("/").split("/")[-1].lower())[:24]


def commit_of(ref: str) -> str:
    """origin's commit of a branch, or the one here when it is ahead of origin's."""
    branch = ref.removeprefix("origin/")
    # Not into origin/<branch>: a job elsewhere on this machine is stopped when main moves.
    asked = git("fetch", "--refmap=", "--porcelain", "-v", "origin", branch)
    fetched = asked.split()[-2:-1] or [f"origin/{branch}"]
    theirs = git("rev-parse", "-q", "--verify", f"{fetched[0]}^{{commit}}")
    ours = git("rev-parse", "-q", "--verify", f"{ref}^{{commit}}")
    if not (ours or theirs):
        raise Refused(f"no branch or commit {ref!r}, here or on origin")
    if not asked:
        print(f"origin did not answer for {branch!r}: playing the commit known here")
    ahead = ours and theirs and git("merge-base", ours, theirs) == theirs
    return ours if ahead or not theirs else theirs


def free(port: int) -> bool:
    with socket.socket() as s:
        s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        try:
            s.bind(("127.0.0.1", port))
        except OSError:
            return False
    return True


def ports_for(sha: str, taken: set[int]) -> list[int]:
    """Server, app, phones: a commit's own three, so that its kept build (which names its
    server) fits the next time; the next free three when they are in use."""
    for i in range(TRIOS):
        first = FIRST_PORT + (int(sha[:8], 16) + i) % TRIOS * 3
        trio = [first, first + 1, first + 2]
        if not taken & set(trio) and all(map(free, trio)):
            return trio
    raise Refused("no three free ports")


def standing(run: Path) -> str:
    if heavy.is_held(run / "lock"):
        return "coming up"
    state = load(run / "state.json") or {}
    alive = state.get("ready") and set(state["pids"]) <= set(marked(state["mark"]))
    return "up" if alive else "dead"


def known() -> dict[str, dict]:
    found = {p.name: load(p / "state.json") or {} for p in sorted(RUNS.glob("*/"))}
    return {n: {**s, "is": standing(RUNS / n)} for n, s in found.items()}


def env_of(mark: str, **more) -> dict:
    kept = {k: v for k, v in os.environ.items() if k not in NOT_THEIRS}
    # PG...: Postgres's own names for where it is, stronger than LOGIN's.
    kept = {k: v for k, v in kept.items() if not k.startswith(("PHONE_FRAMES_", "PG"))}
    return kept | LOGIN | {MARK: mark} | more


def drop(name: str) -> str:
    """Drops the run's database; what Postgres said when it would not."""
    words = ["dropdb", "--if-exists", "--force", "-h", LOGIN["DB_HOST"]]
    words += ["-p", LOGIN["DB_PORT"], "-U", LOGIN["DB_USER"], DATABASE + name]
    env = env_of("", PGPASSWORD=LOGIN["DB_PASSWORD"])
    done = subprocess.run(words, env=env, capture_output=True, text=True)
    return "" if done.returncode == 0 else done.stderr.strip()


def clean(run: Path) -> None:
    if mark := (load(run / "state.json") or {}).get("mark"):
        stop_marked(mark)
    if said := drop(run.name):
        raise Refused(f"{run.name} is stopped, but its database stays: {said}")
    git("worktree", "remove", "--force", run / "tree")
    shutil.rmtree(run)


def send(state: dict, *words) -> str:
    body = json.dumps(words).encode()
    url = f"http://127.0.0.1:{state['ports'][2]}"
    with urllib.request.urlopen(url, body, timeout=200) as answer:
        said = answer.read().decode()
    if said.startswith("ERROR"):
        raise Refused(said)
    return said


def failed(what: str, log: Path) -> Refused:
    end = log.read_text(errors="replace").splitlines()[-15:] if log.is_file() else []
    return Refused("\n".join([f"{what}. The end of {log.name}:", *end]))


def answers(run: Path, state: dict, what: str, address: str, seconds=180) -> None:
    end = time.monotonic() + seconds
    while time.monotonic() < end and set(state["pids"]) <= set(marked(state["mark"])):
        try:
            with urllib.request.urlopen(f"http://127.0.0.1:{address}", timeout=5):
                return
        except OSError:
            time.sleep(0.5)
    raise failed(f"the {what} does not answer", run / f"{what}.log")


def build(run: Path, state: dict) -> Path:
    """The run's web app: the kept build of the same commit, makers and ports, or a new one."""
    makers = (HERE / "build.sh", FRAMES / "build_kind.sh", FRAMES / "pack.cjs")
    made_of = f"{state['sha']} {state['ports']}".encode()
    made_of += b"".join(p.read_bytes() for p in makers)
    out = TEMP / "builds" / hashlib.sha256(made_of).hexdigest()[:12]
    if not (out / "headers").is_file():
        shutil.rmtree(out, ignore_errors=True)
        out.mkdir(parents=True)
        print(f"{run.name}: building the web app (about 2 minutes, after its turn)")
        words = [REPO / "tool" / "heavy.py", "--name", f"phones build {run.name}", "--"]
        words += [HERE / "build.sh", run / "tree", out, *map(str, state["ports"][:2])]
        env = {k: v for k, v in os.environ.items() if not k.startswith("PHONE_FRAMES_")}
        env = {MARK: state["mark"], **env}
        if subprocess.run(words, cwd=run / "tree" / "frontend", env=env).returncode:
            raise failed("the web app was not built", out / "build.log")
    os.utime(out)
    state["build"] = out.name
    used = {s.get("build") for s in known().values()} | {out.name}
    kept = sorted(out.parent.iterdir(), key=lambda p: p.stat().st_mtime)
    for old in kept[:-KEEP]:
        if old.name not in used:
            shutil.rmtree(old)
    return out


def start(run: Path, state: dict) -> None:
    """Brings a claimed run up; returns once a phone opened the app and the server answered it."""
    api, app, control = map(str, state["ports"])

    def service(what, words, cwd, **more):
        with (run / f"{what}.log").open("w") as log:
            process = subprocess.Popen(
                words, cwd=cwd, env=env_of(state["mark"], **more),
                stdin=subprocess.DEVNULL, stdout=log, stderr=log, start_new_session=True,
            )  # fmt: skip
        state["pids"].append(process.pid)
        whole(run / "state.json", json.dumps(state))

    tree = run / "tree"
    git("worktree", "add", "-q", "--detach", tree, state["sha"])
    if not (tree / "backend").is_dir():
        raise Refused(f"no game at {state['sha'][:9]}, or git could not make {tree}")
    own = {"HARNESS_PORT": api, "HARNESS_DB_NAME": DATABASE + run.name}
    service("server", ["just", "harness-serve"], tree, **own)
    out = build(run, state)
    serve = [sys.executable, "-I", FRAMES / "app_server.py", "serve", out / "packed"]
    service("app", [*serve, app, (out / "headers").read_text()], REPO)
    pictures = TEMP / "pictures" / f"{run.name}-{state['sha'][:7]}"
    pictures.mkdir(parents=True, exist_ok=True)
    service("phones", ["node", HERE / "phones.cjs", pictures, api, app, control], REPO)
    answers(run, state, "server", f"{api}/api/health/")
    answers(run, state, "app", f"{app}/")
    answers(run, state, "phones", f"{control}/")
    try:
        for word in ("new", "open", "drawn", "close"):
            send(state, word, "probe")
    except (Refused, OSError) as e:
        raise failed(f"a phone could not open the app: {e}", run / "server.log") from e


def up(ref: str) -> None:
    began, name = time.monotonic(), name_of(ref.removeprefix("origin/"))
    sha = commit_of(ref)
    run, gate = RUNS / name, heavy.open_lock(TEMP / "lock")
    fcntl.flock(gate, fcntl.LOCK_EX)
    for other, state in known().items():
        if state["is"] == "dead":
            print(f"{other}: cleaning what a run that died left")
            clean(RUNS / other)
    runs = known()
    if name in runs:
        at = runs[name].get("sha", "")
        if at == sha and runs[name]["is"] == "up":
            print(f"{name} is already up at {sha[:9]}: `just phones {name} see`")
            return
        raise Refused(
            f"{name} is {runs[name]['is']} at {at[:9]}, started from {runs[name].get('from')}."
            f" If that is yours: `just phones down {name}` first; else play a commit's sha"
        )
    taken = {p for s in runs.values() for p in s.get("ports", [])}
    state = {"sha": sha, "mark": f"phones-{name}-{time.time_ns()}", "pids": [],
             "ports": ports_for(sha, taken), "from": str(REPO)}  # fmt: skip
    run.mkdir()
    held = heavy.open_lock(run / "lock")
    fcntl.flock(held, fcntl.LOCK_EX)
    whole(run / "state.json", json.dumps(state))
    os.close(gate)
    try:
        start(run, state)
    except BaseException:
        clean(run)
        raise
    whole(run / "state.json", json.dumps(state | {"ready": True}))
    os.close(held)
    said = git("log", "-1", "--format=%h %s", sha)
    print(f"READY after {time.monotonic() - began:.0f} s: {name} at {said}\n"
          f"  a phone opened its app and its server answered. Next: `just phones {name} new A`")  # fmt: skip


def down(names: list[str]) -> None:
    gate = heavy.open_lock(TEMP / "lock")
    fcntl.flock(gate, fcntl.LOCK_EX)
    runs = known()
    for name in names or [n for n, s in runs.items() if s.get("from") == str(REPO)]:
        if name not in runs:
            raise Refused(f"no run {name!r}. Up: {', '.join(runs) or 'nothing'}")
        if runs[name]["is"] == "coming up":
            raise Refused(
                f"{name} is still coming up: `just heavy --cancel <job>`, then this again"
            )
        clean(RUNS / name)
        print(f"{name}: stopped; its database, worktree and folder are gone")


def pick(
    words: list[str], runs: dict[str, dict], here=str(REPO)
) -> tuple[str, list[str]]:
    """The run a command is for: the one it names, else this checkout's (never `main` when
    it has another)."""
    if words[0] in runs:
        return words[0], words[1:]
    mine = [n for n, s in runs.items() if s.get("from") == here]
    mine = [n for n in mine if n != "main"] or mine
    if len(mine) != 1:
        raise Refused(
            f"say which run: `just phones <run> ...`. Up: {', '.join(runs) or 'nothing'}"
        )
    return mine[0], words


def main(argv: list[str]) -> int:
    RUNS.mkdir(parents=True, exist_ok=True)
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(143))
    try:
        if not argv:
            for name, state in known().items():
                print(f"{name}: {state['is']} at {state.get('sha', '')[:9]}")
            print(f"Commands: {HERE / 'README.md'}")
        elif argv[0] == "up" and argv[1:]:
            for ref in argv[1:]:
                up(ref)
        elif argv[0] == "down":
            down(argv[1:])
        elif argv[0] in ("up", "-h", "--help"):
            print(__doc__)
            return 2
        else:
            runs = known()
            name, words = pick(argv, runs)
            if runs[name]["is"] != "up":
                raise Refused(f"{name} is {runs[name]['is']}")
            print(send(runs[name], *words))
    except (Refused, OSError) as e:
        print(f"phones: {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
