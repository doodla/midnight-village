"""The one way a long run goes, in the background: steps one after another, each through
the heavy queue, a state file that fills in as they go, and answers in pieces within
tool/foreground.py's bound. `just handover`'s slow steps (tool/handover_run.py) and every
job (tool/jobs.py, `just heavy --start`) are runs of this.

- A run is a session of its own (it outlives the helper that started it) and holds its
  lock file for its life; each step is a session of its own, stopped whole when it ends.
- Every process of a run carries `JOB_RUN=<run>` in its environment. When the run itself
  is killed outright (`kill -9`, the machine's memory killer), its warden (a process of
  its own, waiting on the run's lock) gets the lock, stops every process still carrying
  the mark and writes the state down as stopped: nothing is left running and nothing
  says "running" for ever.
- A step's output is read as it comes: a line that names a failure is the step's
  `failing` at once, so whoever asks hears of it before the step ends.
"""

import json
import os
import re
import signal
import subprocess
import sys
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import foreground
import heavy

PASSED, FAILED, RUNNING, WAITING, SKIPPED = (
    "passed",
    "FAILED",
    "running",
    "not yet started",
    "not run: an earlier step failed",
)
MARK = "JOB_RUN"
POLL = 1.0
STARTING = 10
NAMING = 5
HEARTBEAT = 30
NAMED = re.compile(r"^(FAIL|ERROR):|^FAILED\b|\bFAILED \S|^\[E\]|✗")
FILE_LINE = re.compile(r"^[\w./-]+\.\w+:\d+")
FAILING = re.compile(r"FAILED|FAIL\b|Error|error:|Traceback|failed")
NOT_FAILING = re.compile(r"\b0 (errors?|failed|failures)\b|^heavy: |Warning\b")
# A line that says, while the step still runs, that something in it failed: a test named
# as failing (pytest, unittest, flutter's `[E]`), a model run that ended otherwise than
# recorded, a block of `just gate-full` that failed.
FAILING_NOW = re.compile(NAMED.pattern + r"|\[E\]\s*$|\bUNEXPECTED\b|^FAIL\s+\w")
# A line that says a piece of a step ended: piece-check's and the models' `== ...`, the
# `ok   <block>` and `FAIL <block>` of `just gate-full`.
PIECE = re.compile(r"^== |^(ok|FAIL)\s+\w")
PIECES = 30
ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")


def load(path: Path) -> dict | None:
    try:
        return json.loads(path.read_text())
    except OSError, ValueError:
        return None


def whole(path: Path, text: str) -> None:
    """Writes the file whole: a reader never sees half of it, and two writers at once never
    share a part file (one's rename would take the other's, which then fails)."""
    path.parent.mkdir(parents=True, exist_ok=True)
    part = path.with_name(f".{path.name}.{os.getpid()}-{threading.get_ident()}.part")
    try:
        part.write_text(text)
        os.replace(part, path)
    finally:
        part.unlink(missing_ok=True)


def state_at(path: Path) -> dict:
    """A run's state that must be there: a missing or broken file fails saying which."""
    return a_state(load(path), path)


def a_state(state: dict | list | None, path: Path) -> dict:
    """`state`, read from `path`, as a run's state, or a failure that names the file."""
    if not isinstance(state, dict):
        raise FileNotFoundError(f"{path}: no run state to read")
    return state


def save(state: dict | list, path: Path) -> None:
    whole(path, json.dumps(state, indent=1))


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


def clean(line: str) -> str:
    return ANSI.sub("", line).strip()


def log_of(home: Path, number: int, step: dict) -> Path:
    words = step["what"].split()
    tail = re.sub(r"[^\w.-]", "_", f"{words[0]}-{words[-1]}")[:60]
    return home / "logs" / f"{number}-{tail}.log"


class Reader:
    """Reads a log as it grows: the lines added since the last read (a line still being
    written waits for its end; a progress line rewritten with \\r counts as its last)."""

    def __init__(self, log: Path):
        self.log, self.at, self.rest = log, 0, ""

    def lines(self) -> list[str]:
        try:
            with self.log.open("rb") as text:
                text.seek(self.at)
                new = text.read()
        except OSError:
            return []
        self.at += len(new)
        whole = (self.rest + new.decode(errors="replace")).split("\n")
        self.rest = whole.pop()
        return [clean(line.split("\r")[-1]) for line in whole if line.strip()]


def heard(step: dict, lines: list[str]) -> bool:
    """Takes in what a running step printed: its first failing line, the pieces that
    ended and its last line. True when the step's first failure was heard just now."""
    new = False
    for line in lines:
        if not line:
            continue
        step["last"] = line[:200]
        if PIECE.search(line):
            step["pieces"] = [*step.get("pieces", []), line[:200]][-PIECES:]
        if "failing" not in step and FAILING_NOW.search(line):
            step["failing"], new = line[:200], True
    return new


def run_step(
    step: dict,
    log: Path,
    until: float | None = None,
    aloud: bool = False,
    mark: str = "",
    queue: bool = True,
    on_output=None,
    cwd: Path | None = None,
):
    """Runs one step, its output in `log`, in a session of its own that is stopped whole
    when it ends: True passed, False failed, None stopped at `until`. `on_output(lines)`
    hears what it prints, as it prints it."""
    log.parent.mkdir(parents=True, exist_ok=True)
    command = heavy.wrap(step["command"], step["what"]) if queue else step["command"]
    env = {k: v for k, v in os.environ.items() if k != "HEAVY_SAY_FD"}
    if mark:
        # the mark, and the word that tells a long recipe inside it to run here
        env[MARK] = env["HEAVY_JOB"] = mark
    # Only the queue reads the notice fd, and it keeps it from what it runs: a light step
    # given it would pass its number on to processes where it is another file.
    say = os.dup(2) if command != step["command"] else None
    if say is not None:
        env["HEAVY_SAY_FD"] = str(say)
    started = last_beat = time.monotonic()
    reader = Reader(log)
    with log.open("w") as out:
        process = subprocess.Popen(
            command,
            cwd=cwd or step["folder"],
            stdout=out,
            stderr=subprocess.STDOUT,
            stdin=subprocess.DEVNULL,
            pass_fds=() if say is None else (say,),
            env=env,
            start_new_session=True,
            preexec_fn=heavy.die_with_parent,
        )
        step["pid"] = process.pid
        if say is not None:
            os.close(say)
        try:
            while True:
                limit = POLL if until is None else min(POLL, until - time.monotonic())
                if heavy.ended(process, max(0.05, limit)):
                    break
                if on_output is not None:
                    on_output(reader.lines())
                if until is not None and time.monotonic() >= until:
                    return None
                if aloud and time.monotonic() - last_beat >= HEARTBEAT:
                    last_beat = time.monotonic()
                    print(
                        f"   ... still running after {last_beat - started:.0f} s: {step['what']}",
                        flush=True,
                    )
        finally:
            heavy.stop_session(process.pid)
            process.wait()
    if on_output is not None:
        on_output(reader.lines())
    return process.returncode == 0


def ended(step: dict, ok: bool, took: float, log: Path) -> None:
    """Records a step's result (`unseen` until the hand-over's look finds the tip's files
    after it, tool/handover_run.py)."""
    step.update(status=PASSED if ok else FAILED, seconds=round(took), unseen=True)
    for key in ("since", "pid"):
        step.pop(key, None)
    if ok:
        step.pop("log", None)
        step.pop("failing", None)
    else:
        step["log"] = str(log)
        step["first_failure"] = step.get("failing") or first_failure(
            log.read_text(errors="replace")
        )


def holder(lock: Path) -> dict | None:
    """What holds a run's lock ({"pid", ...}), or None. A run takes its lock and then
    writes who it is: a look in between waits for the name, at most `NAMING` seconds
    (then {"pid": 0}). A run that ends takes its name out (`let_go`), so the next one is
    never taken for it."""
    deadline = time.monotonic() + NAMING
    while heavy.is_held(lock):
        info = heavy.read_info(lock)
        if info or time.monotonic() >= deadline:
            return info or {"pid": 0}
        time.sleep(0.01)
    return None


def let_go(fd: int) -> None:
    """Lets go of a run's lock, its name taken out first."""
    os.ftruncate(fd, 0)
    os.close(fd)


def start(entry: Path, path: Path, lock: Path, log: Path) -> None:
    """Starts `entry --run <state>` (a run of this file's shape): a process that leaves at
    once, after starting the run in a session of its own, so nobody's child is left."""
    log.parent.mkdir(parents=True, exist_ok=True)
    with log.open("a") as out:
        subprocess.run(
            [sys.executable, str(entry), "--run", str(path)],
            stdin=subprocess.DEVNULL,
            stdout=out,
            stderr=subprocess.STDOUT,
            start_new_session=True,
            close_fds=True,
            check=True,
        )
    deadline = time.monotonic() + STARTING
    while time.monotonic() < deadline and not holder(lock):
        time.sleep(0.05)


def stop(info: dict, lock: Path, grace: float = 10.0) -> None:
    """Stops a run and waits for it to let go of its lock."""
    try:
        pid = int(info.get("pid") or 0)
    except TypeError, ValueError:
        pid = 0
    # 0 or less names the caller's own group: an unreadable lock must never stop us.
    if pid > 0:
        try:
            os.killpg(pid, signal.SIGTERM)
        except ProcessLookupError, PermissionError, OSError:
            pass
    end = time.monotonic() + grace
    while holder(lock) and time.monotonic() < end:
        time.sleep(0.1)


def daemon(argv: list[str]) -> None:
    """Becomes a process of its own (`--run`, `--warden`): forks, the parent leaves."""
    if os.fork():
        os._exit(0)
    os.setsid()


def marked(mark: str) -> list[int]:
    """Every live process whose environment carries this run's mark."""
    found, needle = [], f"{MARK}={mark}".encode()
    for entry in Path("/proc").iterdir():
        if not entry.name.isdigit() or int(entry.name) == os.getpid():
            continue
        try:
            if needle in (entry / "environ").read_bytes().split(b"\0"):
                stat = (entry / "stat").read_text().rsplit(")", 1)[1].split()
                if stat[0] != "Z":
                    found.append(int(entry.name))
        except OSError, IndexError:
            continue
    return found


def stop_marked(mark: str, grace: float = 3.0) -> int:
    """Stops every process still carrying the mark; how many there were."""
    left = marked(mark)
    for number in (signal.SIGTERM, signal.SIGKILL):
        for pid in marked(mark):
            try:
                os.kill(pid, number)
            except ProcessLookupError, PermissionError:
                pass
        end = time.monotonic() + grace
        while number == signal.SIGTERM and marked(mark) and time.monotonic() < end:
            time.sleep(0.1)
    return len(left)


def watch(entry: Path, path: Path) -> None:
    """Starts the run's warden: `entry --warden <state>`, in a session of its own."""
    subprocess.Popen(
        [sys.executable, str(entry), "--warden", str(path)],
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
        close_fds=True,
    ).wait()


def warden(path: Path, lock: Path, publish) -> int:
    """Waits for the run to let go of its lock, however it ends. A run that ended as it
    should has written `ended`; one killed outright has not: its marked processes are
    stopped, its running step goes back to not yet started, and `publish` writes it down."""
    fd = heavy.open_lock(lock)
    for number in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
        signal.signal(number, signal.SIG_IGN)
    import fcntl

    fcntl.flock(fd, fcntl.LOCK_EX)
    state = load(path) or {}
    run = state.get("run") or {}
    if run.get("ended") or not run.get("mark"):
        os.close(fd)
        return 0
    heavy.write_info(fd, {"pid": os.getpid(), "warden": True, "since": time.time()})
    left = stop_marked(run["mark"])
    for step in state.get("steps", []):
        if step["status"] == RUNNING:
            for key in ("since", "pid", "failing", "last", "pieces"):
                step.pop(key, None)
            step["status"] = WAITING
    run["stopped"] = "the run was killed outright" + (
        f"; its warden stopped {left} processes it left" if left else ""
    )
    run["ended"] = time.time()
    publish(state, path)
    let_go(fd)
    return 0


def run_steps(
    state: dict,
    path: Path,
    lock: Path,
    entry: Path,
    publish,
    progress,
    go_on=False,
    ask=None,
):
    """The background run: each step not yet passed, in order, until one fails (with
    `go_on` the rest still run, none needing another's, unless the failed one left the
    files changed) or `publish` (which saves the state and says why it must stop, or "")
    stops it. `progress` saves what a running step printed (its first failing line at once).
    Each step's `at` is when it began. A step marked `github` is not run: `ask(state)`,
    called while the others run and then until none is left, records its result, or takes
    the mark away and it runs here (`by`: another answered it;
    tool/handover_github.py)."""
    fd = heavy.open_lock(lock)
    if not heavy.try_lock(fd):
        print("run: another run holds this lock; this one ends.")
        return 0
    # The run before this one may have ended since `state` was read: its steps count.
    state.update(load(path) or {})
    mark = f"{os.getpid()}-{time.time_ns()}"
    heavy.write_info(
        fd,
        {"pid": os.getpid(), "head": state.get("head", ""), "since": time.time()},
    )
    stopped = {"why": ""}

    def on_signal(number, _frame):
        stopped["why"] = f"stopped by signal {number}"
        raise KeyboardInterrupt

    for number in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
        signal.signal(number, on_signal)
    state["run"] = {
        "pid": os.getpid(),
        "started": time.time(),
        "stopped": "",
        "mark": mark,
    }
    save(state, path)
    watch(entry, path)
    steps = state["steps"]
    begun: set[int] = set()

    def following() -> tuple[int, dict] | None:
        return next(
            (
                (n, s)
                for n, s in enumerate(steps, 1)
                if n not in begun
                and s["status"] != PASSED
                and not s.get("github")
                and not s.get("by")
            ),
            None,
        )

    try:
        while True:
            if ask is not None and ask(state):
                why = publish(state, path)
                if why:
                    state["run"]["stopped"] = why
                    break
            found = following()
            if found is None:
                if ask is None or not any(
                    s.get("github") and s["status"] == WAITING for s in steps
                ):
                    break
                time.sleep(POLL)
                continue
            number, step = found
            begun.add(number)
            log, began = log_of(path.parent, number, step), time.monotonic()
            step.update(
                status=RUNNING,
                since=time.time(),
                at=round(time.time() - state["run"]["started"]),
                log=str(log),
                pid=None,
            )
            why = publish(state, path)
            if why:
                state["run"]["stopped"] = why
                break
            print(f"== {number}/{len(steps)} {step['what']}", flush=True)
            said = {"at": 0.0}

            def on_output(lines, step=step, said=said):
                answered = ask is not None and ask(state)
                if heard(step, lines) or answered or time.monotonic() - said["at"] >= 5:
                    said["at"] = time.monotonic()
                    progress(state, path)

            ok = run_step(
                step,
                log,
                mark=mark,
                queue=step.get("queue", True),
                on_output=on_output,
                cwd=Path(state["root"]) / step["folder"],
            )
            ended(step, ok, time.monotonic() - began, log)
            print(
                f"== {step['status']} in {step['seconds']} s: {step['what']}",
                flush=True,
            )
            why = publish(state, path)
            if step["status"] == FAILED and (why or not go_on):
                for later in steps[number:]:
                    if later["status"] == WAITING:
                        later["status"] = SKIPPED
                break
            if why:
                state["run"]["stopped"] = why
                break
    except KeyboardInterrupt:
        for step in steps:
            if step["status"] == RUNNING:
                for key in ("since", "pid", "failing", "last", "pieces"):
                    step.pop(key, None)
                step["status"] = WAITING
        state["run"]["stopped"] = stopped["why"] or "interrupted"
    stop_marked(mark)
    state["run"]["ended"] = time.time()
    publish(state, path)
    let_go(fd)
    return 0


def told_of(path: Path) -> set[str]:
    """What the askers of this run were told already (a failure is said once)."""
    return set(load(path.parent / "told.json") or [])


def keep_told(path: Path, told: set[str]) -> None:
    save(sorted(told), path.parent / "told.json")


_QUEUE: list = []


def place(pid: int | None, mark: str = "") -> str:
    """Where a running step stands in the heavy queue, said in a line: queued behind how
    many, or in a slot. A step's pid is its own queue entry; a recipe that queues itself
    is found by the run's mark on its queue entry."""
    if not _QUEUE or _QUEUE[0].root != heavy.state_dir():
        _QUEUE[:] = [heavy.Queue(heavy.state_dir(), heavy.slot_count())]
    queue = _QUEUE[0]
    held, line = queue.holders(), queue.line()
    mine = {pid, *(marked(mark) if mark else [])}

    def ours(info: dict) -> bool:
        return info.get("pid") in mine

    busy = f"{len(held)} of {queue.slots} slots busy"
    for at, (_path, info) in enumerate(line, 1):
        if ours(info):
            return f"queued: number {at} in line ({at - 1} ahead of it), {busy}"
    for number, info in held:
        if ours(info):
            return f"in slot {number} of the heavy queue ({busy}, {len(line)} waiting)"
    return f"not waiting for the queue ({busy}, {len(line)} waiting)"


def follow(
    path: Path,
    started: float,
    verdict,
    alive,
    say,
    told: set,
    poll: float = POLL,
    failing_ends: bool = False,
) -> str:
    """Waits on a run until it ends, a failure is heard, or the foreground's bound is
    near, saying each step as it ends and where it stands in the queue: the verdict, or
    FAILING (a step failed and the run goes on) or RUNNING (the bound came first). A
    failure is said once; with `failing_ends` one said before ends the wait too."""
    where = ""
    while True:
        state = load(path) or {"steps": []}
        for step in state["steps"]:
            key = f"{step['what']}:{step['status']}"
            if step["status"] in (PASSED, FAILED) and key not in told:
                told.add(key)
                took = "already" if step.get("kept") else f"in {step['seconds']} s"
                say(f"   {step['status']} {took}: {step['what']}")
            for piece in step.get("pieces", []) if step["status"] == RUNNING else []:
                if f"piece:{piece}" not in told:
                    told.add(f"piece:{piece}")
                    say(f"   {piece}")
            if step["status"] == RUNNING and step.get("failing"):
                key = f"{step['what']}:failing"
                if key not in told:
                    told.add(key)
                    say(f"   FAILING (it goes on): {step['what']}: {step['failing']}")
                    return "FAILING"
                if failing_ends:
                    return "FAILING"
        said = verdict(state)
        if said not in ("RUNNING", "QUEUED"):
            return said
        if not alive():
            return verdict(load(path) or state)
        now = next((s for s in state["steps"] if s["status"] == RUNNING), None)
        here = (
            place(now.get("pid"), (state.get("run") or {}).get("mark", ""))
            if now
            else ""
        )
        if now and here and f"{now['what']}: {here.split(' (')[0]}" != where:
            where = f"{now['what']}: {here.split(' (')[0]}"
            say(f"   {now['what']}: {here}")
        if foreground.left(started) <= poll * 2:
            return "RUNNING"
        time.sleep(poll)
