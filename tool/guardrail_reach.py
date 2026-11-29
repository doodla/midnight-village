#!/usr/bin/env python3
"""The guardrail tests a commit can reach, run side by side: the commit gate's guardrail block.

The whole suite takes minutes and grows; a commit has 100 s (.claude/hooks/lib/gate.sh).
So a commit runs only the test files that can see what it changes, found as piece-check
finds the app's tests (`piece_check.distance`): a test sees a file when it, or a tool or
hook it uses, names it (by import, by file name, or for a file that is not code by its
folder), and for each changed file the nearest tests and one step further run. An edited
test file runs itself. A changed file no test names, or a change of very many files,
runs them all and says why. GitHub and `just test-guardrails` run every one.

They run a few at a time, the largest first. Still running when `--within` seconds are
up, the run stops and says plainly it is too slow and which files, before the gate's
own limit kills it with nothing said.

usage: tool/guardrail_reach.py [--list] [--within SECONDS] [--paths FILE]
  --paths   the changed paths, one per line (stdin without it); a FILE that is not
            there: every test
  --list    print what would run, run nothing
"""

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
from path_without import path_without  # noqa: E402
from piece_check import MANY_CHANGES as MANY  # noqa: E402
from piece_check import distance  # noqa: E402

PY_TESTS = ".claude/guardrails/tests"
SH_TESTS = ".claude/hooks"
# Where the tools and hooks a test uses live: names are followed through code here.
TRANSIT = (".claude/", "tool/")
CODE = (".py", ".sh")
WORKERS = min(4, os.cpu_count() or 1)
TOKEN = re.compile(r"\.?\w[\w.-]*(?:/[\w.-]+)*")
IMPORT = re.compile(r"^\s*(?:from\s+([\w.]+)\s+import|import\s+([\w., ]+))", re.M)
# `ROOT / ".claude" / "agents"` names the folder .claude/agents
JOINED = re.compile(r"""["']\s*/\s*["']""")


def tracked(root: Path) -> list[str]:
    out = subprocess.run(
        ["git", "-C", str(root), "ls-files", "-z"],
        capture_output=True,
        text=True,
        check=True,
    ).stdout
    return [p for p in out.split("\0") if p]


def test_files(names) -> list[str]:
    def is_test(n: str) -> bool:
        folder, _, base = n.rpartition("/")
        if not base.startswith("test_"):
            return False
        return (folder == PY_TESTS and base.endswith(".py")) or (
            folder == SH_TESTS and base.endswith(".sh")
        )

    return sorted(n for n in names if is_test(n))


def is_code(root: Path, name: str) -> bool:
    if name.endswith(CODE):
        return True
    if "." in Path(name).name:
        return False
    try:
        with open(root / name, "rb") as f:
            return f.read(2) == b"#!"
    except OSError:
        return False


class Names:
    """Which files each tool, hook or test names."""

    def __init__(self, root: Path, names):
        self.root = root
        self.by_base: dict[str, set[str]] = {}
        self.data_in: dict[str, set[str]] = {}
        for name in names:
            self.by_base.setdefault(Path(name).name, set()).add(name)
            if not is_code(root, name):
                self.data_in.setdefault(str(Path(name).parent), set()).add(name)

    def named_by(self, name: str) -> set[str]:
        if not name.startswith(TRANSIT) or not is_code(self.root, name):
            return set()
        try:
            text = JOINED.sub("/", (self.root / name).read_text(errors="replace"))
        except OSError:
            return set()
        tokens = set(TOKEN.findall(text))
        for found in IMPORT.findall(text):
            for module in ",".join(found).split(","):
                module = module.strip().split(" ")[0].split(".")[0]
                if module:
                    tokens.add(module + ".py")
        seen: set[str] = set()
        for token in tokens:
            seen |= self.by_base.get(token.rsplit("/", 1)[-1], set())
            seen |= self.data_in.get(token.rstrip("/"), set())
        seen.discard(name)
        return seen


def reach(root: Path, changed: list[str]) -> tuple[list[str], str]:
    """(the test files to run, why it is every one of them: empty when it is not)."""
    names = set(tracked(root))
    tests = test_files(names | {c for c in changed if (root / c).is_file()})
    if len(changed) > MANY:
        return tests, f"{len(changed)} files changed"
    edited = {c for c in changed if c in tests}
    graph = Names(root, names | set(changed))
    cache: dict = {}
    chosen = set(edited)
    for target in sorted(set(changed) - edited):
        far = {t: distance(t, graph.named_by, {target}, cache) for t in tests}
        far = {t: steps for t, steps in far.items() if steps is not None}
        if not far:
            return tests, f"no test names {target}"
        nearest = min(far.values())
        chosen |= {t for t, steps in far.items() if steps <= nearest + 1}
    return sorted(chosen), ""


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


def run(root: Path, tests: list[str], within: float, workers: int = WORKERS) -> int:
    """Runs the test files `workers` at a time, the largest first, as GitHub's backend job
    would (no Flutter or Dart on PATH). 0 when every one passed."""
    scratch = Path(tempfile.mkdtemp(prefix="guardrail-reach-"))
    try:
        return run_in(root, tests, within, workers, scratch)
    finally:
        shutil.rmtree(scratch, ignore_errors=True)


def run_in(root: Path, tests, within: float, workers: int, scratch: Path) -> int:
    path = path_without(["flutter", "dart"], os.environ.get("PATH", ""), scratch)
    env = dict(os.environ, PATH=path)
    waiting = sorted(tests, key=lambda t: -(root / t).stat().st_size)
    began = time.monotonic()
    running: dict[str, tuple[subprocess.Popen, float]] = {}
    took: dict[str, float] = {}
    failed: list[str] = []
    while waiting or running:
        while waiting and len(running) < workers:
            test = waiting.pop(0)
            with open(scratch / Path(test).name, "w") as log:
                process = subprocess.Popen(
                    command(test),
                    cwd=root,
                    env=env,
                    stdout=log,
                    stderr=subprocess.STDOUT,
                    start_new_session=True,
                )
            running[test] = (process, time.monotonic())
        for test, (process, started) in list(running.items()):
            if process.poll() is not None:
                took[test] = time.monotonic() - started
                del running[test]
                if process.returncode != 0:
                    failed.append(test)
        if running and time.monotonic() - began > within:
            return too_slow(running, waiting, took, within)
        time.sleep(0.05)
    for test in failed:
        said = (scratch / Path(test).name).read_text(errors="replace").splitlines()
        print(f"FAILED {test}:\n" + "\n".join(said[-25:]))
    slowest = sorted(took.items(), key=lambda item: -item[1])[:3]
    print(
        f"guardrails: {len(tests) - len(failed)} of {len(tests)} test files passed"
        f" in {time.monotonic() - began:.0f} s (slowest: "
        + ", ".join(f"{Path(t).name} {s:.0f} s" for t, s in slowest)
        + ")"
    )
    return 1 if failed else 0


def too_slow(running, waiting, took, within: float) -> int:
    now = time.monotonic()
    for process, _ in running.values():
        with_children_stopped(process)
    late = ", ".join(
        f"{Path(t).name} ({now - started:.0f} s so far)"
        for t, (_, started) in running.items()
    )
    slowest = sorted(took.items(), key=lambda item: -item[1])[:3]
    print(
        f"guardrails: TOO SLOW: the commit gate gives these tests {within:.0f} s and"
        f" {late} still ran"
        + (f", {len(waiting)} files not started" if waiting else "")
        + (
            "; the slowest that ended: "
            + ", ".join(f"{Path(t).name} {s:.0f} s" for t, s in slowest)
            if slowest
            else ""
        )
        + ". Fix: make the slow file fast (a real sleep or wait is the usual cause)."
    )
    return 3


def with_children_stopped(process: subprocess.Popen) -> None:
    try:
        os.killpg(process.pid, 9)
    except ProcessLookupError:
        pass
    process.wait()


def changed_paths(argv: list[str]) -> list[str] | None:
    """The changed paths, or None when the file named is not there (run every test)."""
    if "--paths" in argv:
        named = Path(argv[argv.index("--paths") + 1])
        if not named.is_file():
            return None
        text = named.read_text()
    else:
        text = sys.stdin.read()
    return [line for line in text.splitlines() if line.strip()]


def main(argv: list[str]) -> int:
    within = float(argv[argv.index("--within") + 1]) if "--within" in argv else 90.0
    changed = changed_paths(argv)
    if changed is None:
        tests, why = test_files(tracked(ROOT)), "no list of changed files"
    else:
        tests, why = reach(ROOT, changed)
    print(
        f"guardrails: {len(tests)} test files"
        + (f", every one ({why})" if why else " that can see the change")
        + "; GitHub runs them all"
    )
    if "--list" in argv:
        print("\n".join(f"  {t}" for t in tests))
        return 0
    return run(ROOT, tests, within) if tests else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
