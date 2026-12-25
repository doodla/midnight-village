#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Every guardrail test file, run side by side: `just test-guardrails` (GitHub, gate-full,
the hand-over) and the commit gate's guardrail block run this same thing.

The files are what `unittest discover` finds in .claude/guardrails/tests, plus the hook
tests .claude/hooks/test_*.sh, read from disk: a file deleted is not run, a new one is.
They run a few at a time, the slowest first, without Flutter or Dart on PATH (as GitHub's
backend job has none), so a test that fails only beside another fails everywhere.

Each test file gets a temporary folder and a heavy queue (`HEAVY_DIR`) of its own inside
the runner's: no test waits in or fills the machine's queue, nor another run's. What a test
left in its session is killed as it ends; stopped (SIGTERM, SIGINT, SIGHUP) or done, every
process a test started is killed, also one that left its session, and the folder is
removed: nothing is left behind, and nothing of another's is killed.

With --within SECONDS (the commit gate), a run still going then stops and says it is too
slow and which files, before the gate's own limit kills it with nothing said. The next
commit runs only what had not passed yet (`Memory`): nothing else ever leaves a file out.

usage: tool/guardrail_run.py [--within SECONDS] [--list]
  --list    print the test files, run nothing
"""

import contextlib
import fnmatch
import hashlib
import json
import os
import re
import secrets
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest.loader
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import heavy  # noqa: E402
import piece_kept  # noqa: E402
from change_base import MAIN, SPECS  # noqa: E402
from path_without import path_without  # noqa: E402

PY_TESTS = ".claude/guardrails/tests"
SH_TESTS = ".claude/hooks"
DISCOVER = "test*.py"
# one more than the processors, up to five: several of the longest files mostly wait
WORKERS = min(4, os.cpu_count() or 1) + 1
SIGNALS = (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)


def test_files(root: Path) -> list[str]:
    """As `unittest discover -s PY_TESTS` picks them (its pattern and module-name rule),
    then the hook tests."""
    found = [
        f"{PY_TESTS}/{p.name}"
        for p in (root / PY_TESTS).iterdir()
        if p.is_file()
        and fnmatch.fnmatch(p.name, DISCOVER)
        and unittest.loader.VALID_MODULE_NAME.match(p.name)
    ]
    found += [f"{SH_TESTS}/{p.name}" for p in (root / SH_TESTS).glob("test_*.sh")]
    return sorted(found)


def command(test: str) -> list[str]:
    if test.endswith(".sh"):
        return ["bash", test]
    return [
        sys.executable,
        "-m",
        "unittest",
        "discover",
        "-s",
        PY_TESTS,
        "-p",
        Path(test).name,
    ]


BRIEF = re.compile(r"\bbrief\b")


def ignored(root: Path) -> str:
    """The files git ignores, and those right in a folder it ignores (backend/.env,
    .claude/lead/): the small ones by content (`flutter analyze` writes one anew with the
    same words), others by size and time. Not what builds and caches write all the time."""
    names = piece_kept.git(
        root, *("ls-files", "-o", "-i", "--exclude-standard", "--directory")
    )
    out = []
    for name in names.splitlines():
        path = root / name
        for each in sorted(path.iterdir()) if path.is_dir() else [path]:
            if re.search(r"cache|/build(/|$)", f"{name}{each.name}"):
                continue
            with contextlib.suppress(OSError):  # gone since it was listed, or a folder
                stat = each.stat()
                small = stat.st_size < 100_000 and each.is_file()
                kept = each.read_bytes() if small else stat.st_mtime_ns
                out.append(f"{each} {stat.st_size} {kept!r}")
    return "\n".join(out)


class Memory:
    """Which test files passed on exactly this, and how long each took: this worktree's own,
    in its git folder. "This" is all a test here may read beside its own temporary folder:
    every file of the tree, what .gitignore names (`ignored`), git's index, its HEAD and branch, main and the spec branches (a
    trace of git over all the tests: they read no others, but for those that run the brief,
    which reads every branch: never kept, `BRIEF`), this Python and, for what goes by the
    clock, the hour. Only a pass is kept, not one with a skipped test (what it lacked may
    come), none when anything of it moved while the
    tests ran, and only the commit gate leaves a file out for it: GitHub, `just
    test-guardrails` and the hand-over run every file."""

    def __init__(self, root: Path):
        self.root = root
        name = "guardrails-passed.json"
        ask = ("rev-parse", "--path-format=absolute", "--git-path", name)
        self.path = piece_kept.git(root, *ask)
        self.key, held = self.now(), {}
        try:
            held = json.loads(Path(self.path).read_text()) if self.path else {}
        except OSError, ValueError:
            pass
        self.took: dict[str, float] = held.get("took", {})
        same = bool(self.key) and held.get("key") == self.key
        self.passed: set[str] = set(held["passed"]) if same else set()

    def now(self) -> str:
        tree = piece_kept.tree(self.root) if self.path else ""
        if not tree:
            return ""
        asked = (
            ("ls-files", "--stage"),
            ("rev-parse", "HEAD"),
            ("rev-parse", "--symbolic-full-name", "HEAD"),
            (
                "for-each-ref",
                "--format=%(objectname) %(refname)",
                f"refs/remotes/{MAIN}",
                SPECS,
            ),
        )
        read = [piece_kept.git(self.root, *a) for a in asked]
        seen = [
            tree,
            ignored(self.root),
            *read,
            sys.version,
            time.strftime("%Y-%m-%d %H"),
        ]
        return hashlib.sha256("\0".join(seen).encode()).hexdigest()

    def keep(self, took: dict[str, float], unproven: list[str]) -> None:
        if not self.path:
            return
        self.took.update(took)
        passed = (self.passed | took.keys()) - set(unproven)
        if not self.key or self.now() != self.key:
            passed = set()
        passed = {t for t in passed if not BRIEF.search((self.root / t).read_text())}
        held = {"key": self.key, "passed": sorted(passed), "took": self.took}
        whole = Path(f"{self.path}.{os.getpid()}")
        whole.write_text(json.dumps(held))
        whole.replace(self.path)


class Stopped(Exception):
    def __init__(self, number: int):
        super().__init__(number)
        self.number = number


def stop_on_signals() -> None:
    def stop(number, _frame):
        for each in SIGNALS:
            signal.signal(each, signal.SIG_IGN)
        raise Stopped(number)

    for number in SIGNALS:
        signal.signal(number, stop)


def git_config(file: Path) -> str:
    """The person's own git settings, without what only costs time in a repository a test
    throws away: signing each commit (80 ms in a cloud session), tidying up after it, and
    asking twice before a push. Only the tests read it: real commits are signed as ever."""
    given = os.environ.get("GIT_CONFIG_GLOBAL")
    own = [given] if given else [Path.home() / ".config/git/config"]
    own += [] if given else [Path.home() / ".gitconfig"]
    includes = "".join(
        f"[include]\n\tpath = {json.dumps(str(p), ensure_ascii=False)}\n" for p in own
    )
    file.write_text(
        f"{includes}[commit]\n\tgpgSign = false\n[tag]\n\tgpgSign = false\n"
        "[maintenance]\n\tauto = false\n[gc]\n\tauto = 0\n[push]\n\tnegotiate = false\n"
    )
    return str(file)


class Run:
    """The test processes of one run: each in a session of its own, each carrying the
    run's mark in its environment, so what it starts is found too."""

    def __init__(self, root: Path, scratch: Path):
        self.root = root
        self.scratch = scratch
        self.mark = f"GUARDRAIL_RUN_{secrets.token_hex(6)}"
        path = path_without(["flutter", "dart"], os.environ.get("PATH", ""), scratch)
        config = git_config(scratch / "gitconfig")
        self.env = dict(
            os.environ, PATH=path, GIT_CONFIG_GLOBAL=config, **{self.mark: "1"}
        )
        self.running: dict[str, tuple[subprocess.Popen, float]] = {}

    def start(self, test: str) -> None:
        tmp = self.scratch / "tmp" / Path(test).stem
        tmp.mkdir(parents=True)
        with open(self.log(test), "w") as log:
            process = subprocess.Popen(
                command(test),
                cwd=self.root,
                env=dict(self.env, TMPDIR=str(tmp), HEAVY_DIR=str(tmp / "heavy")),
                stdout=log,
                stderr=subprocess.STDOUT,
                start_new_session=True,
            )
        self.running[test] = (process, time.monotonic())

    def log(self, test: str) -> Path:
        return self.scratch / f"{Path(test).name}.log"

    def ended(self, test: str) -> bool:
        """True once the test process ended. What its session left is stopped before it is
        reaped: until then no other process can be given its number as a session's."""
        process, _ = self.running[test]
        if process.returncode is not None:
            return True
        if not heavy.ended(process, 0):
            return False
        self.kill({process.pid}, marked=False)
        process.wait()
        return True

    def left(self, sessions: set[int], marked: bool = True) -> list[int]:
        """Every live process in these sessions or carrying the run's mark (Linux reads
        /proc; elsewhere the sessions). A session is only one of a test not yet reaped: a
        reaped test's number may be a stranger's session by now (another builder's job)."""
        found = []
        proc = Path("/proc")
        if not proc.is_dir():
            return sorted(sessions)
        mark = f"\0{self.mark}=1\0".encode()
        for entry in proc.iterdir():
            if not entry.name.isdigit() or int(entry.name) == os.getpid():
                continue
            try:
                stat = (entry / "stat").read_text().rsplit(")", 1)[1].split()
                if stat[0] == "Z":
                    continue
                environ = b"\0" + (entry / "environ").read_bytes()
            except OSError, IndexError:
                continue
            if int(stat[3]) in sessions or (marked and mark in environ):
                found.append(int(entry.name))
        return found

    def kill(self, sessions: set[int], marked: bool = True) -> None:
        for _ in range(50):
            pids = self.left(sessions, marked)
            if not pids:
                break
            for pid in pids:
                for kill in (os.killpg, os.kill):
                    try:
                        kill(pid, signal.SIGKILL)
                    except ProcessLookupError, PermissionError:
                        pass
            time.sleep(0.02)

    def stop_all(self) -> None:
        live = {p.pid for p, _ in self.running.values() if p.returncode is None}
        self.kill(live)
        for process, _ in self.running.values():
            try:
                process.wait(timeout=1)
            except subprocess.TimeoutExpired:
                pass


def run(
    root: Path, tests: list[str], within: float | None, workers: int = WORKERS
) -> int:
    """Runs the test files `workers` at a time, the slowest first. 0 when every one
    passed; 3 when too slow; 128 + the signal when stopped."""
    scratch = Path(tempfile.mkdtemp(prefix="guardrail-run-"))
    each = Run(root, scratch)
    try:
        return run_in(each, tests, within, workers)
    except Stopped as stop:
        print(f"guardrails: stopped by signal {stop.number}; no test is left running")
        return 128 + stop.number
    finally:
        each.stop_all()
        shutil.rmtree(scratch, ignore_errors=True)


def run_in(each: Run, tests: list[str], within: float | None, workers: int) -> int:
    memory = Memory(each.root)
    known = memory.passed & set(tests) if within is not None else set()
    size = {t: (each.root / t).stat().st_size for t in tests if t not in known}
    # one never timed goes first: it may be the slowest
    waiting = sorted(size, key=lambda t: (-memory.took.get(t, float("inf")), -size[t]))
    began = time.monotonic()
    took: dict[str, float] = {}
    failed: list[str] = []
    skipping: list[str] = []
    ended: set[str] = set()
    while len(ended) < len(size):
        live = [t for t in each.running if t not in ended]
        while waiting and len(live) < workers:
            test = waiting.pop(0)
            each.start(test)
            live.append(test)
        for test in live:
            process, started = each.running[test]
            if each.ended(test):
                took[test] = time.monotonic() - started
                ended.add(test)
                if process.returncode != 0:
                    failed.append(test)
                elif "skipped=" in each.log(test).read_text(errors="replace"):
                    skipping.append(test)
        if within is not None and time.monotonic() - began > within:
            memory.keep(took, failed + skipping)
            late = {t: each.running[t][1] for t in each.running if t not in ended}
            return too_slow(late, waiting, took, within)
        time.sleep(0.05)
    memory.keep(took, failed + skipping)
    for test in failed:
        print(f"FAILED {test}:\n" + each.log(test).read_text(errors="replace"))
    slowest = sorted(took.items(), key=lambda item: -item[1])[:3]
    print(
        f"guardrails: {len(tests) - len(failed)} of {len(tests)} test files passed"
        f" in {time.monotonic() - began:.0f} s, {workers} at a time (slowest: "
        + ", ".join(f"{Path(t).name} {s:.0f} s" for t, s in slowest)
        + ")"
        + (f"; {len(known)} passed on exactly this before, not run" if known else "")
        + ("; FAILED " + ", ".join(Path(t).name for t in failed) if failed else "")
    )
    return 1 if failed else 0


def too_slow(late: dict[str, float], waiting, took, within: float) -> int:
    now = time.monotonic()
    running = ", ".join(
        f"{Path(t).name} ({now - s:.0f} s so far)" for t, s in late.items()
    )
    slowest = sorted(took.items(), key=lambda item: -item[1])[:3]
    print(
        f"guardrails: TOO SLOW: the commit gate gives every guardrail test {within:.0f} s"
        f" and {running} still ran"
        + (f", {len(waiting)} files not started" if waiting else "")
        + (
            "; the slowest that ended: "
            + ", ".join(f"{Path(t).name} {s:.0f} s" for t, s in slowest)
            if slowest
            else ""
        )
        + ". Fix: commit again, unchanged: what passed is not run again, so only the rest"
        " needs the time. Too slow alone on a quiet machine: make the slow file fast (a real sleep or wait is the usual cause)."
    )
    return 3


def main(argv: list[str]) -> int:
    within = float(argv[argv.index("--within") + 1]) if "--within" in argv else None
    tests = test_files(ROOT)
    if "--list" in argv:
        print("\n".join(tests))
        return 0
    stop_on_signals()
    return run(ROOT, tests, within)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
