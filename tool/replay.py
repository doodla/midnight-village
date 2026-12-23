#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Past incidents as pass/fail cases: does today's checks still catch each real fault?

    just replay                       every replayable case, each against only the narrow
                                      test or check that must fire; caught or missed
    just replay <id>...               only those
    just replay --list                every case, with what it asks (replayable or not)
    just replay --without <check>[,<check>]
                                      the ablation: a case is lost without those checks when
                                      they caught it and no other check did (check ids have
                                      no spaces; every run still runs, the baseline is the
                                      yardstick)
    just replay --kind bug|guard      only that kind

A case (tool/replay_cases.py) puts one fault into a scratch worktree made from the HEAD
of the checkout that runs it, by reversing the change that fixed it (its pull request's
commits are fetched from origin when missing) or by one small edit, then runs the named
checks. Each run is first made on the clean tree and must pass there, or the case is
broken. It is caught when a run then fails with the runner's own failure line naming the
expected test (pytest `FAILED file::test - assert ...` or `- AssertionError`, a crash is not one; flutter
`[E]`, a guard tool's own line); missed
when all pass; broken when one fails any other way, times out, or the fault no longer
applies. Runs use the tests' own throwaway databases and never the live server; fetching
pull requests and flutter resolving packages use the network. Exit 1 when a case is not
caught (with --without it only reports, exit 0), 2 when it is asked something it cannot
answer (an unknown flag, kind, case or check, or a flag with no value).

`just replay` runs through the heavy queue (a full run is longer than a foreground limit).
Each run is a process group of its own, so a timeout or a SIGTERM (the queue's kill) stops
all of it, drops the test databases it made (`test_replay_<pid>_*`), and removes the scratch
worktree; a run killed outright leaves them, and the next start removes those of a replay
that is gone (`replay-*` folders in the temp directory, each with the pid file it wrote).
"""

from __future__ import annotations

import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
from replay_cases import CASES, Case, Run  # noqa: E402

LIMIT = 900
TIMEOUT_CODE = 124
TIMED_OUT = "timed out after"
TERMINATED = 143
GRACE = 5
YOUNG = 60
SCRATCH = "replay-"
PID_FILE = "pid"
PYTEST_MARK = "FAILED"
FAILURE = re.compile(r" - (assert\b|AssertionError\b)")
WIDE = "1000"
CODE = re.compile(r"^(frontend/lib|backend/apps|backend/config)/.*\.(py|dart)$")


def git(cwd: Path, *args: str, stdin: str | None = None) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["git", "-C", str(cwd), *args],
        input=stdin,
        capture_output=True,
        text=True,
        errors="replace",
    )


def have_commit(sha: str) -> bool:
    return git(ROOT, "cat-file", "-e", f"{sha}^{{commit}}").returncode == 0


def fix_diff(case: Case) -> str:
    if not have_commit(case.fix):
        git(ROOT, "fetch", "-q", "origin", f"refs/pull/{case.pr}/head")
    if not have_commit(case.fix):
        raise LookupError(f"commit {case.fix} of #{case.pr} cannot be fetched")
    names = git(ROOT, "diff", "--name-only", f"{case.fix}^", case.fix).stdout.split()
    wanted = case.paths or [n for n in names if CODE.match(n)]
    if not wanted:
        raise LookupError(f"{case.fix} changes no code to reverse")
    return git(ROOT, "diff", f"{case.fix}^", case.fix, "--", *wanted).stdout


def put_fault(case: Case, scratch: Path) -> None:
    if case.fix:
        patch = fix_diff(case)
        done = git(scratch, "apply", "-R", "--whitespace=nowarn", "-", stdin=patch)
        if done.returncode:
            raise LookupError(
                f"the fix no longer reverses: {done.stderr.strip()[:200]}"
            )
    for path, old, new in case.edits:
        target = scratch / path
        text = target.read_text()
        if old not in text:
            raise LookupError(f"{path} no longer holds the text the fault edits")
        target.write_text(text.replace(old, new, 1))


def pg_env(scratch: Path | None = None) -> dict:
    """The server's address as the tests use it: the environment, else the scratch tree's
    backend/.env (a recipe writes it there)."""
    env = dict(os.environ)
    try:
        lines = (
            (scratch / "backend" / ".env").read_text().splitlines() if scratch else []
        )
    except OSError:
        lines = []
    for line in lines:
        key, _, value = line.partition("=")
        if key.strip() in {"DB_USER", "DB_PASSWORD", "DB_HOST", "DB_PORT"}:
            env.setdefault(key.strip(), value.strip().strip("\"'"))
    return env


def psql_args(env: dict) -> list[str]:
    args = ["-h", env.get("DB_HOST") or "localhost", "-p", env.get("DB_PORT") or "5432"]
    return args + (["-U", env["DB_USER"]] if env.get("DB_USER") else [])


def found_databases(env: dict, quiet: bool = False) -> list[str]:
    """The test databases of any replay; `quiet` for the look at the start, which is
    best effort (a machine with no server to look at is not a fault of this run)."""
    try:
        done = _psql(env)
        problem = done.stderr.strip()[:200] if done.returncode else ""
    except OSError as err:
        done, problem = None, str(err)
    if done is None or done.returncode:
        if not quiet:
            print(f"replay: cannot list test databases: {problem}", file=sys.stderr)
        return []
    return done.stdout.split()


def _psql(env: dict) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["psql", "-w", *psql_args(env), "-d", "postgres", "-Atc",
         "SELECT datname FROM pg_database WHERE datname LIKE 'test\\_replay\\_%'"],
        capture_output=True, text=True, errors="replace",
        env={**env, "PGPASSWORD": env.get("DB_PASSWORD", "")},
    )  # fmt: skip


def drop_databases(pid: int, scratch: Path | None = None) -> None:
    """Drop the test databases this replay's runs built (`test_replay_<pid>_<run's pid>`):
    a run that was stopped never drops its own, and no later run has this base to find it."""
    env = pg_env(scratch)
    for name in found_databases(env):
        if re.fullmatch(rf"test_replay_{pid}_\d+", name):
            try:
                done = subprocess.run(
                    ["dropdb", "-w", "--if-exists", "--force", *psql_args(env), name],
                    capture_output=True, text=True, errors="replace",
                    env={**env, "PGPASSWORD": env.get("DB_PASSWORD", "")},
                )  # fmt: skip
                problem = done.stderr.strip()[:200] if done.returncode else ""
            except OSError as err:
                problem = str(err)
            if problem:
                print(f"replay: left {name}: {problem}", file=sys.stderr)


def stop_group(proc: subprocess.Popen) -> None:
    """End a run and everything it started: ask, then insist."""
    for sig in (signal.SIGTERM, signal.SIGKILL):
        try:
            os.killpg(proc.pid, sig)
        except ProcessLookupError:
            return
        try:
            proc.wait(GRACE)
            return
        except subprocess.TimeoutExpired:
            continue


# A stop that comes while a run is starting waits for `release`: the run is alive before
# Popen returns it, and a stop in between would leave it running with nothing to end it.
START = {"held": False, "stop": 0}


def run_one(run: Run, scratch: Path) -> tuple[int, str]:
    env = {**os.environ, "DB_NAME": f"replay_{os.getpid()}", "GITHUB_EVENT_NAME": ""}
    env.setdefault("COLUMNS", WIDE)
    env.update(run.env)
    env.pop("VIRTUAL_ENV", None)
    started = time.monotonic()
    START.update(held=True, stop=0)
    try:
        proc = subprocess.Popen(
            run.cmd,
            cwd=scratch / run.cwd,
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            errors="replace",
            start_new_session=True,
        )
    except BaseException:
        release()
        raise
    try:
        release()
        out, err = proc.communicate(timeout=LIMIT)
        text, code = out + err, proc.returncode
    except subprocess.TimeoutExpired:
        stop_group(proc)
        out, err = proc.communicate()
        text, code = f"{TIMED_OUT} {LIMIT} s\n{out}{err}", TIMEOUT_CODE
        drop_databases(os.getpid(), scratch)
    except BaseException:
        stop_group(proc)
        for pipe in (proc.stdout, proc.stderr):
            if pipe:
                pipe.close()
        raise
    return code, f"[{time.monotonic() - started:.0f} s] " + text


def is_assertion(line: str) -> bool:
    """A pytest summary line is a catch only when the test failed on an assertion: its
    reason reads `assert 403 == 409` (a plain assert) or `AssertionError: ...` (a raised
    one, or unittest's). A crash (AttributeError, ...) names the test too, and so does a
    line whose reason was cut off."""
    return bool(FAILURE.search(line))


def judge(run: Run, code: int, out: str) -> str:
    """passed; fired (red, and the runner's own failure line names the expected test);
    broken (red for any other reason, or timed out)."""
    if code == 0:
        return "passed"
    if code == TIMEOUT_CODE:
        return "broken"
    for line in out.splitlines():
        if run.expect in line and (not run.mark or run.mark in line):
            if run.mark != PYTEST_MARK or is_assertion(line):
                return "fired"
    return "broken"


def reset(scratch: Path) -> None:
    git(scratch, "checkout", "-q", "--", ".")
    git(scratch, "clean", "-fdq", "-e", ".env", "-e", ".venv")


def replay(case: Case, scratch: Path, clean: dict) -> dict:
    started = time.monotonic()
    result = {"id": case.id, "kind": case.kind, "caught_by": [], "tail": ""}
    reset(scratch)
    for run in case.runs:
        key = (tuple(run.cmd), run.cwd, tuple(sorted(run.env.items())))
        if key not in clean:
            clean[key] = run_one(run, scratch)
        code, out = clean[key]
        if code:
            tail = "\n".join(out.splitlines()[-8:])
            note = f"{run.check} fails on the clean tree\n{tail}"
            return {**result, "status": "broken", "tail": note, "secs": 0}
    try:
        put_fault(case, scratch)
    except LookupError as err:
        return {**result, "status": "broken", "tail": str(err), "secs": 0}
    seen = {}
    for run in case.runs:
        code, out = run_one(run, scratch)
        seen[run.check] = judge(run, code, out)
        if seen[run.check] == "fired":
            result["caught_by"].append(run.check)
        elif seen[run.check] == "broken":
            result["tail"] = "\n".join(out.splitlines()[-12:])
    if result["caught_by"]:
        status = "caught"
    elif "broken" in seen.values():
        status = "broken"
    else:
        status = "missed"
    return {**result, "status": status, "secs": round(time.monotonic() - started)}


def make_scratch() -> Path:
    folder = Path(tempfile.mkdtemp(prefix=SCRATCH))
    (folder / PID_FILE).write_text(f"{os.getpid()}\n")
    scratch = folder / "tree"
    done = git(ROOT, "worktree", "add", "-q", "--detach", str(scratch), "HEAD")
    if done.returncode:
        raise SystemExit(f"replay: no scratch worktree: {done.stderr.strip()}")
    return scratch


def drop_scratch(scratch: Path) -> None:
    git(ROOT, "worktree", "remove", "--force", str(scratch))
    shutil.rmtree(scratch.parent, ignore_errors=True)


def is_alive(pid: int) -> bool:
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    return True


def is_stale(folder: Path, now: float) -> bool:
    """A scratch folder whose replay is gone: its pid file names a dead process; one with
    no pid file is old only when it has lain for a minute (it may be one being made)."""
    try:
        return not is_alive(int((folder / PID_FILE).read_text()))
    except OSError, ValueError:
        try:
            return now - folder.stat().st_mtime > YOUNG
        except OSError:
            return False


def stale_scratches(now: float | None = None) -> list[Path]:
    root = Path(tempfile.gettempdir())
    when = time.time() if now is None else now
    return sorted(
        p for p in root.glob(f"{SCRATCH}*") if p.is_dir() and is_stale(p, when)
    )


def clear_stale() -> None:
    """A replay killed outright leaves its worktree and test databases: remove those of
    replays that are gone, never a live one's."""
    for folder in stale_scratches():
        git(ROOT, "worktree", "remove", "--force", str(folder / "tree"))
        shutil.rmtree(folder, ignore_errors=True)
        print(
            f"replay: removed {folder}, left by a replay that is gone", file=sys.stderr
        )
    git(ROOT, "worktree", "prune")
    env = pg_env()
    for name in found_databases(env, quiet=True):
        found = re.fullmatch(r"test_replay_(\d+)_\d+", name)
        if found and not is_alive(int(found[1])):
            drop_databases(int(found[1]))


def terminate(signum: int, frame) -> None:
    if START["held"]:
        START["stop"] = signum
        return
    raise SystemExit(128 + signum)


def release() -> None:
    """The run is held now: stop here if a stop came while it was starting."""
    START["held"], stop = False, START["stop"]
    if stop:
        raise SystemExit(128 + stop)


def show_list(cases: list[Case]) -> None:
    for c in cases:
        how = "replay" if c.runs else "asks  "
        print(f"{c.id:<28} {c.kind:<9} #{c.pr:<4} {how}  {c.title}")
        if not c.runs:
            print(f"{'':<28} yes/no: {c.question}")


def report(results: list[dict], off: set[str], total: float) -> int:
    for r in results:
        by = ", ".join(r["caught_by"]) or "-"
        print(f"{r['status'].upper():<7} {r['id']:<28} {r['secs']:>4} s  by: {by}")
        if r["status"] in {"missed", "broken"} and r["tail"]:
            print("        " + r["tail"].replace("\n", "\n        "))
    caught = sum(r["status"] == "caught" for r in results)
    print(f"\nreplay: {caught} of {len(results)} caught in {total:.0f} s")
    if not off:
        return 0 if caught == len(results) else 1
    lost = [r["id"] for r in results if r["caught_by"] and set(r["caught_by"]) <= off]
    print(f"without {', '.join(sorted(off))}: {len(lost)} lost")
    for name in lost:
        print(f"  only they catch {name}")
    return 0


def take(args: list[str], flag: str) -> str | None:
    """Remove `flag value` from args and return the value; None when the flag is absent;
    ValueError when it has no value (it is last, or the next word is another flag)."""
    if flag not in args:
        return None
    i = args.index(flag)
    if i + 1 >= len(args) or args[i + 1].startswith("--"):
        raise ValueError(f"{flag} needs a value (see the top of tool/replay.py)")
    value = args[i + 1]
    del args[i : i + 2]
    return value


def main(argv: list[str]) -> int:
    args = list(argv)
    try:
        without = take(args, "--without")
        kind = take(args, "--kind")
    except ValueError as err:
        print(f"replay: {err}", file=sys.stderr)
        return 2
    off = set(without.split(",")) if without else set()
    if kind is not None and kind not in {c.kind for c in CASES}:
        kinds = ", ".join(sorted({c.kind for c in CASES}))
        print(f"replay: no kind {kind}; those are: {kinds}", file=sys.stderr)
        return 2
    listing = "--list" in args
    names = [a for a in args if not a.startswith("--")]
    unknown = [a for a in args if a.startswith("--") and a != "--list"]
    if unknown:
        print(f"replay: unknown flag {unknown[0]}", file=sys.stderr)
        return 2
    cases = [
        c for c in CASES if (not names or c.id in names) and kind in (None, c.kind)
    ]
    if bad := [n for n in names if n not in {c.id for c in CASES}]:
        print(f"replay: no case named {bad[0]} (just replay --list)", file=sys.stderr)
        return 2
    if listing:
        show_list(cases)
        return 0
    cases = [c for c in cases if c.runs]
    known = {run.check for c in cases for run in c.runs}
    if bad := sorted(off - known):
        print(
            f"replay: no check named {bad[0]}; those are: {', '.join(sorted(known))}",
            file=sys.stderr,
        )
        return 2
    signal.signal(signal.SIGTERM, terminate)
    clear_stale()
    scratch = make_scratch()
    started = time.monotonic()
    results = []
    clean: dict = {}
    try:
        for case in cases:
            results.append(replay(case, scratch, clean))
            print(f"... {results[-1]['status']} {case.id}", file=sys.stderr, flush=True)
    finally:
        drop_databases(os.getpid(), scratch)
        drop_scratch(scratch)
    return report(results, off, time.monotonic() - started)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
