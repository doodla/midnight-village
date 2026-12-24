#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""The queue every heavy command goes through, so a machine is never asked for more than it has.

    just heavy <command...>        run it when a slot is free (waits its turn)
    just heavy --status [<job>]    who holds a slot, since when, who waits; or one job
    just heavy --start <command...> | --ask [<job>] | --again <job> | --cancel <job>
                                  jobs (tool/jobs.py)
    tool/heavy.py [--name WORDS] [--alone] [--] <command...>

`--alone` takes every slot, for a job whose numbers another job beside it would skew (a
speed measurement: `just speed-verdict`, `just phone-frames`). It waits its turn like any
job, keeps the slots it has while the rest free, and while it waits or runs nothing
behind it starts. Inside a command that holds one slot it runs there, and says so.

A whole-suite Flutter test, a web build, the phone-frames run and the backend suite each
take gigabytes and every core. Five at once restarted the machine; one at a time (an
ad hoc `flock`) made forty-minute queues. This is a counting queue: SLOTS jobs run at
once (what the machine's memory carries: `DEFAULT_SLOTS`, measured; `HEAVY_SLOTS=n`
overrides), the rest wait in the order they came.

- A slot is a file lock held by this process alone. It is opened so that no child
  inherits it (a command that leaves a daemon behind can never hold a slot), and it is
  released on any exit, `kill -9` included.
- The command runs in its own process group. Ctrl-C and `kill` reach all of it. When it
  ends, anything it left running in that group is stopped, and said. If this process is
  killed outright the command's own process is killed with it.
- Waiting is never silent: where you stand is printed at once, and again every
  `REPORT` seconds with who holds the slots.
- A command run by another heavy command (a recipe calling a recipe) runs at once: it
  is inside its parent's slot (`HEAVY_SLOT` in the environment says so). On GitHub
  (`CI` set) one job has the whole machine, so nothing queues.
- Each run records its time and its peak memory (the sum over every process it
  started) in `history.jsonl`, and prints them at the end: that is how SLOTS is chosen.
- Two jobs that write one worktree's Flutter build folders never run at once (`clash`).

State lives in `HEAVY_DIR` (default /tmp/midnight-village-heavy), shared by every
checkout and session on the machine.
"""

import fcntl
import json
import os
import signal
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from heavy_uses import clash, command_of, uses, whole_machine

# One figure for every job: the largest peak in history.jsonl, 6,041 MB (11 Dec 2026, 15 GB:
# whole-suite Flutter runs 5.0 to 6.0 GB; five builds at once restarted the machine). A figure
# per kind of job would need slots that hold a size, not a count. Re-measure when a `last:` line
# of `just heavy --status` passes it. Slots: what fits after the headroom, never below 1.
JOB_PEAK_MB = 6100
HEADROOM_MB = 3000
MAX_SLOTS = 3
# Waiting says where it is this often (seconds), and a job's memory is sampled this often.
REPORT = float(os.environ.get("HEAVY_REPORT") or 30)
SAMPLE = float(os.environ.get("HEAVY_SAMPLE") or 2)
HISTORY_LINES = 200


def state_dir() -> Path:
    return Path(os.environ.get("HEAVY_DIR") or "/tmp/midnight-village-heavy")  # noqa: S108 (one queue for every checkout on the machine)


def memory_mb() -> int:
    for line in Path("/proc/meminfo").read_text().splitlines():
        if line.startswith("MemTotal:"):
            return int(line.split()[1]) // 1024
    return 0


def slot_count() -> int:
    """How many jobs run at once: set by HEAVY_SLOTS, else by the memory the machine has."""
    given = os.environ.get("HEAVY_SLOTS", "")
    if given.isdigit() and int(given) > 0:
        return int(given)
    fits = (memory_mb() - HEADROOM_MB) // JOB_PEAK_MB
    return max(1, min(MAX_SLOTS, fits))


def say(text: str) -> None:
    """A notice for whoever started this. A caller that keeps the command's output in a
    file passes a copy of its own stderr (`HEAVY_SAY_FD`), so the notice is not buried."""
    fd = os.environ.get("HEAVY_SAY_FD", "")
    try:
        os.write(int(fd) if fd.isdigit() else 2, (text + "\n").encode())
    except OSError:
        pass


def shorten(words: str, width: int = 70) -> str:
    return words if len(words) <= width else words[: width - 1] + "…"


def span(seconds: float) -> str:
    seconds = int(seconds)
    if seconds < 90:
        return f"{seconds} s"
    if seconds < 5400:
        return f"{seconds // 60} min {seconds % 60:02d} s"
    return f"{seconds // 3600} h {seconds % 3600 // 60:02d} min"


def open_lock(path: Path) -> int:
    """A lock file anyone may use. Not inheritable (Python's default): no child gets it."""
    fd = os.open(path, os.O_RDWR | os.O_CREAT, 0o666)
    try:
        os.chmod(path, 0o666)  # noqa: S103 (every user's runs share the queue)
    except OSError:
        pass  # another user's file: the mode is theirs, the lock still works
    return fd


def try_lock(fd: int) -> bool:
    """Takes the lock, False when a process holds it. A look (`is_held`) holds it shared
    for a moment and is waited out: a run that took it for a holder ended unrun."""
    while True:
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            return True
        except BlockingIOError:
            pass
        try:
            fcntl.flock(fd, fcntl.LOCK_SH | fcntl.LOCK_NB)
        except BlockingIOError:
            return False
        fcntl.flock(fd, fcntl.LOCK_UN)
        time.sleep(0.01)


def is_held(path: Path) -> bool:
    """True while some process holds the lock on this file. It looks with a shared lock,
    which no holder's exclusive one allows, so `try_lock` can tell a look from a holder."""
    if not path.exists():
        return False
    fd = open_lock(path)
    try:
        fcntl.flock(fd, fcntl.LOCK_SH | fcntl.LOCK_NB)
        return False
    except BlockingIOError:
        return True
    finally:
        os.close(fd)


def read_info(path: Path) -> dict:
    try:
        return json.loads(path.read_text())
    except OSError, ValueError:
        return {}


def write_info(fd: int, info: dict) -> None:
    os.ftruncate(fd, 0)
    os.pwrite(fd, json.dumps(info).encode(), 0)


# ---- the queue --------------------------------------------------------------------


class Queue:
    def __init__(self, root: Path, slots: int):
        self.root, self.slots = root, slots
        self.waiting = root / "waiting"
        self.waiting.mkdir(parents=True, exist_ok=True)
        try:
            os.chmod(root, 0o1777)  # noqa: S103 (every user's runs share the queue)
            os.chmod(self.waiting, 0o1777)  # noqa: S103 (every user's runs share the queue)
        except OSError:
            pass
        self.gate = open_lock(root / "gate.lock")

    def slot_path(self, number: int) -> Path:
        return self.root / f"slot-{number}.lock"

    def holders(self) -> list[tuple[int, dict]]:
        """(slot number, what holds it) for every slot that is held now."""
        found = []
        for number in range(1, max(self.slots, self.highest_slot()) + 1):
            path = self.slot_path(number)
            if is_held(path):
                found.append((number, read_info(path)))
        return found

    def highest_slot(self) -> int:
        numbers = [
            int(p.stem.split("-")[1])
            for p in self.root.glob("slot-*.lock")
            if p.stem.split("-")[1].isdigit()
        ]
        return max(numbers, default=0)

    def line(self, sweep: bool = False) -> list[tuple[Path, dict]]:
        """The waiters still alive, the one who came first first. A dead one is swept,
        but only by a caller holding the gate: a place being made looks dead until it
        is locked."""
        alive = []
        for path in sorted(self.waiting.glob("*.wait")):
            if is_held(path):
                alive.append((path, read_info(path)))
            elif sweep:
                try:
                    path.unlink()
                except OSError:
                    pass
        return alive

    def enter(self, info: dict) -> tuple[Path, int]:
        """Take a place at the end of the line. The place is a locked file: it is
        alive while this process is."""
        fcntl.flock(self.gate, fcntl.LOCK_EX)
        try:
            name = f"{time.time_ns():020d}-{os.getpid()}.wait"
            path = self.waiting / name
            fd = open_lock(path)
            fcntl.flock(fd, fcntl.LOCK_EX)
            write_info(fd, info)
            return path, fd
        finally:
            fcntl.flock(self.gate, fcntl.LOCK_UN)

    def try_take(self, place: Path, info: dict, held: dict[int, int]) -> bool:
        """Takes a free slot into `held` (slot number -> fd) when it is this waiter's
        turn: True once it has what it needs, one slot, or every slot when `info` says
        `alone`. An alone waiter keeps the slots it has while it waits for the rest,
        and stays first in line, so no job behind it takes a slot that frees."""
        fcntl.flock(self.gate, fcntl.LOCK_EX)
        try:
            taken = {
                use
                for number, holder in self.holders()
                if number not in held
                for use in holder.get("uses", [])
            }
            wants = set(info.get("uses", []))
            for path, waiter in self.line(sweep=True):
                theirs = waiter.get("uses", [])
                # One ahead holds this one back, unless all that keeps it waiting is a
                # thing only it needs (its worktree's build folders, held by a job).
                kept = clash(theirs, taken) and not clash(theirs, wants)
                if path.name < place.name and (waiter.get("alone") or not kept):
                    return False
            if clash(wants, taken):
                return False
            needs = self.slots if info.get("alone") else 1
            for number in range(1, self.slots + 1):
                if len(held) >= needs:
                    break
                if number in held:
                    continue
                fd = open_lock(self.slot_path(number))
                if try_lock(fd):
                    write_info(fd, {**info, "slot": number, "since": time.time()})
                    held[number] = fd
                else:
                    os.close(fd)
            return len(held) >= needs
        finally:
            fcntl.flock(self.gate, fcntl.LOCK_UN)

    def where(self, place: Path) -> tuple[int, list[tuple[int, dict]], int]:
        """(my place in the line, the slot holders, how many wait in all)."""
        line = [p for p, _ in self.line()]
        mine = line.index(place) + 1 if place in line else len(line) + 1
        return mine, self.holders(), len(line)


def who(info: dict) -> str:
    where = f" in {info['where']}" if info.get("where") else ""
    alone = ", alone: every slot" if info.get("alone") else ""
    return f"`{info.get('name', '?')}`{where} (pid {info.get('pid', '?')}{alone})"


def status_text(queue: Queue) -> str:
    now = time.time()
    held = queue.holders()
    waiting = queue.line()
    out = [
        f"heavy: {len(held)} of {queue.slots} slots busy, {len(waiting)} waiting"
        f" (this machine: {memory_mb() // 1024} GB, a job peaks at up to"
        f" {JOB_PEAK_MB / 1000:.0f} GB)"
    ]
    for number, info in held:
        out.append(
            f"  slot {number}: {who(info)}, held {span(now - info.get('since', now))}"
        )
    for place, (_path, info) in enumerate(waiting, 1):
        out.append(
            f"  waiting {place}: {who(info)}, for {span(now - info.get('queued', now))}"
        )
    recent = history(queue.root)[-3:]
    for row in recent:
        out.append(
            f"  last: `{row['name']}` {span(row['seconds'])}, peak {row['peak_mb'] / 1000:.1f} GB,"
            f" exit {row['exit']}"
        )
    return "\n".join(out)


# ---- running a command ---------------------------------------------------------------


def members(session: int) -> list[int]:
    """Every live process of the command's session (a zombie is not one). A command
    that gives a part of itself a group of its own (`set -m`) is still in its session."""
    found = []
    for entry in Path("/proc").iterdir():
        if not entry.name.isdigit():
            continue
        try:
            fields = (entry / "stat").read_text().rsplit(")", 1)[1].split()
            if int(fields[3]) == session and fields[0] != "Z":
                found.append(int(entry.name))
        except OSError, IndexError, ValueError:
            continue
    return found


def tree_memory_mb(session: int) -> int:
    """Memory of every process in the command's session, in MB (proportional set size
    where readable, so a library shared by ten processes counts once)."""
    total_kb = 0
    for pid in members(session):
        entry = Path("/proc") / str(pid)
        try:
            text = (entry / "smaps_rollup").read_text()
            total_kb += next(
                int(line.split()[1])
                for line in text.splitlines()
                if line.startswith("Pss:")
            )
        except OSError, StopIteration:
            try:
                fields = (entry / "stat").read_text().rsplit(")", 1)[1].split()
                total_kb += int(fields[21]) * (os.sysconf("SC_PAGE_SIZE") // 1024)
            except OSError, IndexError, ValueError:
                continue
    return total_kb // 1024


def signal_all(session: int, number: int) -> None:
    for pid in members(session):
        try:
            os.kill(pid, number)
        except ProcessLookupError, PermissionError:
            pass


def stop_session(session: int, grace: float = 3.0) -> int:
    """Stop what is left of a command; how many were left (0: nothing)."""
    left = len(members(session))
    if not left:
        return 0
    signal_all(session, signal.SIGTERM)
    end = time.monotonic() + grace
    while members(session) and time.monotonic() < end:
        time.sleep(0.1)
    signal_all(session, signal.SIGKILL)
    return left


def ended(child: subprocess.Popen, timeout: float) -> bool:
    """Waits at most `timeout` for the child to end, unreaped: its session is stopped by its
    number, which once reaped may be given to a stranger (another builder's job)."""
    end = time.monotonic() + timeout
    while child.returncode is None:
        if not hasattr(os, "waitid"):
            try:
                child.wait(timeout=max(0.0, end - time.monotonic()))
            except subprocess.TimeoutExpired:
                return False
            return True
        try:
            flags = os.WEXITED | os.WNOHANG | os.WNOWAIT
            if os.waitid(os.P_PID, child.pid, flags) is not None:
                return True
        except ChildProcessError:
            return True
        if time.monotonic() >= end:
            return False
        time.sleep(0.05)
    return True


def die_with_parent() -> None:
    """The command is killed if this process is (Linux): a slot freed by a crash must
    not leave its work running unqueued."""
    try:
        import ctypes

        ctypes.CDLL("libc.so.6", use_errno=True).prctl(
            1, signal.SIGKILL
        )  # PR_SET_PDEATHSIG
    except OSError, AttributeError:
        pass


def run_command(command: list[str], env: dict) -> tuple[int, int]:
    """Runs it, in a group of its own, until it ends: (exit code, peak MB). A signal is
    passed on even when it comes the moment the command starts (a busy machine)."""
    group, peak, early = 0, 0, []

    def forward(number, _frame):
        if group:
            signal_all(group, number)
        else:
            early.append(number)

    for number in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(number, forward)
    child = subprocess.Popen(
        command, env=env, start_new_session=True, preexec_fn=die_with_parent
    )
    group = child.pid
    for number in early:
        signal_all(group, number)
    while not ended(child, SAMPLE):
        peak = max(peak, tree_memory_mb(group))
    left = stop_session(group)
    code = child.wait()
    if left:
        say(
            f"heavy: the command ended and left {left} process{'es' if left > 1 else ''}"
            " running; stopped them."
        )
    return (128 - code if code < 0 else code), peak


def history(root: Path) -> list[dict]:
    rows = []
    try:
        for line in (root / "history.jsonl").read_text().splitlines():
            try:
                rows.append(json.loads(line))
            except ValueError:
                continue
    except OSError:
        pass
    return rows


def record(root: Path, row: dict) -> None:
    path = root / "history.jsonl"
    rows = [*history(root)[-(HISTORY_LINES - 1) :], row]
    try:
        path.write_text("".join(json.dumps(r) + "\n" for r in rows))
        os.chmod(path, 0o666)  # noqa: S103 (every user's runs share the queue)
    except OSError:
        pass  # a history that cannot be kept is no reason to fail a job


def passes_through(env) -> bool:
    return bool(env.get("HEAVY_SLOT")) or bool(env.get("CI"))


LIGHT = {
    *("check", "check-backend", "lint", "typecheck", "analyze", "format-check"),
    *("flutter-format-check", "test-guardrails", "guard-edits", "description-check"),
}


def wrap(command: list[str], name: str) -> list[str]:
    """The command, to be run through the queue unless it is a light one (a recipe
    that only reads or lints). Used by the tools that run steps themselves."""
    if command[:1] == ["just"] and len(command) > 1 and command[1] in LIGHT:
        return command
    return [
        sys.executable,
        str(Path(__file__).resolve()),
        "--name",
        name,
        "--",
        *command,
    ]


def wait_for_slot(queue: Queue, info: dict) -> tuple[list[int], float]:
    """Waits in line for a slot (every slot when `info` says `alone`), saying where it
    stands at once and every REPORT seconds: (the slots' fds, seconds waited)."""
    queued = time.monotonic()
    place, wait_fd = queue.enter(info)
    mine_held: dict[int, int] = {}
    got = queue.try_take(place, info, mine_held)
    last_said = None
    what = "every slot (alone: it holds {} of {})" if info.get("alone") else "a slot"
    while not got:
        if last_said is None or time.monotonic() - last_said >= REPORT:
            last_said = time.monotonic()
            mine, held, _ = queue.where(place)
            others = [(n, i) for n, i in held if n not in mine_held]
            running = ", ".join(
                f"{who(i)} for {span(time.time() - i.get('since', 0))}"
                for _, i in others
            )
            say(
                f"heavy: waiting for {what.format(len(mine_held), queue.slots)} ({len(held)} of {queue.slots} busy): number {mine}"
                f" in line, {span(time.monotonic() - queued)} so far."
                f" Running: {running or 'nothing (your turn soon)'}."
                "  `just heavy --status` shows it. Do not poll: `just heavy --start"
                " <command>` runs it as a job and `just heavy --ask` answers in pieces."
            )
        time.sleep(0.5)
        got = queue.try_take(place, info, mine_held)
    try:
        place.unlink()
    except OSError:
        pass
    os.close(wait_fd)
    return list(mine_held.values()), time.monotonic() - queued


def main(argv: list[str]) -> int:
    name = None
    alone = False
    args = list(argv)
    if args[:1] in (["--start"], ["--ask"], ["--again"], ["--cancel"]) or (
        args[:1] == ["--status"] and len(args) == 2
    ):
        import jobs

        return jobs.main(args)
    if args[:1] == ["--status"]:
        import jobs

        print(status_text(Queue(state_dir(), slot_count())))
        print("\n".join(jobs.listing()))
        return 0
    if args[:1] in (["--help"], ["-h"]):
        print(__doc__)
        return 0
    while args[:1] in (["--name"], ["--alone"]):
        if args[0] == "--alone":
            alone, args = True, args[1:]
        elif len(args) > 2:
            name, args = args[1], args[2:]
        else:
            break
    args, refused = command_of(args)
    if not args:
        say(refused or __doc__ or "")
        return 2
    alone = alone or whole_machine(args)
    if passes_through(os.environ):
        if alone and os.environ.get("HEAVY_SLOT", "alone") != "alone":
            say("heavy: NOT alone: this runs inside a command that holds one slot.")
        os.execvp(args[0], args)
    queue = Queue(state_dir(), slot_count())
    info = {
        "name": name or shorten(" ".join(args)),
        "pid": os.getpid(),
        "where": Path.cwd().name,
        "queued": time.time(),
        "user": os.environ.get("USER", ""),
        "uses": uses(args, Path.cwd()),
        **({"alone": True} if alone else {}),
    }
    slot_fds, waited = wait_for_slot(queue, info)
    if waited > 2:
        say(f"heavy: got a slot after {span(waited)}.")
    # The command is inside this slot: a recipe it calls runs at once (HEAVY_SLOT).
    env = {k: v for k, v in os.environ.items() if k != "HEAVY_SAY_FD"}
    env["HEAVY_SLOT"] = "alone" if alone else "1"
    started = time.monotonic()
    code, peak = run_command(args, env)
    took = time.monotonic() - started
    say(f"heavy: done in {span(took)}, exit {code}, peak memory {peak / 1000:.1f} GB.")
    record(
        queue.root,
        {
            "name": info["name"],
            "seconds": round(took),
            "peak_mb": peak,
            "exit": code,
            "at": time.strftime("%Y-%m-%d %H:%M"),
        },
    )
    for fd in slot_fds:
        os.close(fd)
    return code


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except KeyboardInterrupt:
        sys.exit(130)
