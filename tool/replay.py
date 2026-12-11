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
                                      the ablation: those checks are not run; a case that
                                      only they catch is listed as lost
    just replay --kind bug|guard      only that kind

A case (tool/replay_cases.py) puts one fault into a scratch worktree of this checkout, by
reversing the change that fixed it or by one small edit, then runs the named checks. It is
caught when one of them fails with the named test in its output; missed when all pass;
broken when one fails without it or the fault no longer applies. Every run is local: no
network, no live server, the tests' own throwaway databases. A scratch worktree is made
once, cleaned between cases and removed at the end. Exit 1 when a case is not caught (or,
with --without, when nothing was lost: nothing to learn is not an error, so exit 0).
"""

from __future__ import annotations

import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
from replay_cases import CASES, Case, Run  # noqa: E402

LIMIT = 900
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


def run_one(run: Run, scratch: Path) -> tuple[bool, str]:
    env = {**os.environ, "DB_NAME": f"replay_{os.getpid()}", "GITHUB_EVENT_NAME": ""}
    env.update(run.env)
    env.pop("VIRTUAL_ENV", None)
    started = time.monotonic()
    try:
        done = subprocess.run(
            run.cmd,
            cwd=scratch / run.cwd,
            env=env,
            capture_output=True,
            text=True,
            errors="replace",
            timeout=LIMIT,
        )
        out, code = done.stdout + done.stderr, done.returncode
    except subprocess.TimeoutExpired as err:
        out, code = f"timed out after {LIMIT} s\n{err.stdout or ''}", 124
    out = f"[{time.monotonic() - started:.0f} s] " + out
    return code != 0, out


def judge(run: Run, failed: bool, out: str) -> str:
    if not failed:
        return "passed"
    return "fired" if run.expect in out else "broken"


def reset(scratch: Path) -> None:
    git(scratch, "checkout", "-q", "--", ".")
    git(scratch, "clean", "-fdq", "-e", ".env", "-e", ".venv")


def replay(case: Case, scratch: Path, off: set[str]) -> dict:
    started = time.monotonic()
    result = {
        "id": case.id,
        "kind": case.kind,
        "caught_by": [],
        "skipped": [],
        "tail": "",
    }
    reset(scratch)
    try:
        put_fault(case, scratch)
    except LookupError as err:
        return {**result, "status": "broken", "tail": str(err), "secs": 0}
    seen = {}
    for run in case.runs:
        if run.check in off:
            result["skipped"].append(run.check)
            continue
        failed, out = run_one(run, scratch)
        seen[run.check] = judge(run, failed, out)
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
    folder = Path(tempfile.mkdtemp(prefix="replay-"))
    scratch = folder / "tree"
    done = git(ROOT, "worktree", "add", "-q", "--detach", str(scratch), "HEAD")
    if done.returncode:
        raise SystemExit(f"replay: no scratch worktree: {done.stderr.strip()}")
    return scratch


def drop_scratch(scratch: Path) -> None:
    git(ROOT, "worktree", "remove", "--force", str(scratch))
    shutil.rmtree(scratch.parent, ignore_errors=True)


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
    lost = [r["id"] for r in results if r["skipped"] and not r["caught_by"]]
    print(f"without {', '.join(sorted(off))}: {len(lost)} lost")
    for name in lost:
        print(f"  only they catch {name}")
    return 0


def main(argv: list[str]) -> int:
    args = list(argv)
    off: set[str] = set()
    kind = None
    if "--without" in args:
        i = args.index("--without")
        off = set(args[i + 1].split(","))
        del args[i : i + 2]
    if "--kind" in args:
        i = args.index("--kind")
        kind = args[i + 1]
        del args[i : i + 2]
    listing = "--list" in args
    names = [a for a in args if not a.startswith("--")]
    unknown = [a for a in args if a.startswith("--")] if not listing else []
    unknown = [a for a in unknown if a not in {"--list"}]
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
        print(f"replay: no check named {bad[0]}; those are: {', '.join(sorted(known))}")
        return 2
    scratch = make_scratch()
    started = time.monotonic()
    results = []
    try:
        for case in cases:
            results.append(replay(case, scratch, off))
            print(f"... {results[-1]['status']} {case.id}", file=sys.stderr, flush=True)
    finally:
        drop_scratch(scratch)
    return report(results, off, time.monotonic() - started)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
