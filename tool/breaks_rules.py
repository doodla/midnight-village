"""The rules on the list of breaks itself (tool/prove_guards.py), checked before anything
runs.

- Every file marked `Guard file` is a killer of some break, or is on `NOT_YET_PROVED`;
  none is a tool or a tool's test (guard_edits.NO_GUARDS).
- A break's killers are its test files, a helper those tests import (`two_deals.py`), or,
  for a command break, the command's own file. Naming a guard proves nothing by itself:
  the run must also see a test in it fail (`proved`, below).
- Compared with main: `NOT_YET_PROVED` and the set of known survivors only shrink, and no
  break disappears, unless the pull request's description names it under
  "Guards changed" (`- <name>: <why>`). On a pull request's run that is a failure; where
  there is no description (a builder's machine, a push to main or a spec branch, whose pull
  requests were read) it is said, never failed (`description_rule`).
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

from breaks_kit import PROMISES
from guard_edits import NO_GUARDS, description, explained, is_guard

ROOT = Path(__file__).resolve().parents[1]
LIST_FILES = ("breaks_kit.py", "breaks_server.py", "breaks_tools.py", "breaks_app.py")
READ_LISTS = """
import json, sys
sys.path.insert(0, sys.argv[1])
from breaks_server import SERVER
from breaks_tools import TOOLS, NOT_YET_PROVED
from breaks_app import APP
breaks = SERVER + TOOLS + APP
print(json.dumps({"names": [b.name for b in breaks],
                  "survives": [b.name for b in breaks if b.survives],
                  "debt": sorted(NOT_YET_PROVED)}))
"""


def git(root: Path, *args: str) -> str:
    return subprocess.run(
        ["git", "-C", str(root), *args], capture_output=True, text=True, check=True
    ).stdout


def guard_files(root: Path = ROOT) -> list[str]:
    names = git(root, "ls-files", "-z", "--cached", "--others", "--exclude-standard")
    found = []
    for name in sorted(set(filter(None, names.split("\0")))):
        path = root / name
        if path.suffix in (".py", ".dart", ".sh") and path.is_file():
            if is_guard(path.read_text(errors="replace")):
                found.append(name)
    return found


def imports(test_text: str, helper: str) -> bool:
    """Whether a test file's own imports name the helper module (Python or Dart)."""
    stem = Path(helper).stem
    pattern = rf"^\s*(from\s+[\w.]*\b{stem}\b|import\s+[\w., ]*\b{stem}\b|import\s+'[^']*{re.escape(Path(helper).name)}')"
    return bool(re.search(pattern, test_text, re.M))


def library_of(root: Path, helper: str) -> str:
    """The Dart library a `part of` file belongs to (the helper itself otherwise): a
    test brings a part in by importing its library."""
    path = root / helper
    if path.suffix != ".dart" or not path.is_file():
        return helper
    found = re.search(r"^part of '([^']+)';", path.read_text(errors="replace"), re.M)
    return (Path(helper).parent / found.group(1)).as_posix() if found else helper


def reads(root: Path, test: str, helper: str) -> bool:
    """Whether a test file brings the helper in: its own imports, or those of a
    conftest.py above it (pytest runs a conftest's autouse fixtures for every test
    below it); a Dart part, through its library."""
    path = root / test
    if not path.is_file():
        return False
    above = [d / "conftest.py" for d in path.parents if d.is_relative_to(root)]
    return any(
        imports(f.read_text(errors="replace"), library_of(root, helper))
        for f in [path, *above]
        if f.is_file()
    )


def helper_problems(m, root: Path) -> list[str]:
    tests = {t.split("::")[0] for t in m.tests}
    problems = []
    for killer in m.guards:
        if killer in tests or (m.command and killer == m.command[0]):
            continue
        if not any(reads(root, t, killer) for t in tests):
            problems.append(
                f"{m.name}: guards= names {killer}, which is not its command's file nor a"
                " helper its tests import: a guard counts only where a test of it runs"
            )
    return problems


def list_problems(breaks, guards: list[str], debt, was_guard=None, root: Path = ROOT):
    """What is wrong with the list, before anything runs. `was_guard(path)` says whether
    a path was a guard on the main this change left (None: not known)."""
    problems = []
    names = [m.name for m in breaks]
    for name in sorted({n for n in names if names.count(n) > 1}):
        problems.append(f"two breaks are named {name}")
    for m in breaks:
        if m.promise not in PROMISES:
            problems.append(
                f"{m.name}: no promise named {m.promise!r} (breaks_kit.PROMISES)"
            )
        if not (m.tests or m.command):
            problems.append(f"{m.name}: names no tests and no command")
        if m.command and not m.expect:
            problems.append(
                f"{m.name}: a command break says what its guard prints (expect=)"
            )
        named = all("::" in t for t in m.tests)
        if (
            m.tests
            and m.runner() == "backend"
            and not (m.expect or named or m.survives)
        ):
            problems.append(
                f"{m.name}: a backend break names the failure that kills it: expect="
                " (words its failing assertion says) or its tests as path::test"
            )
        for path in m.files():
            if not (root / path).exists():
                problems.append(f"{m.name}: {path} does not exist: update the break")
        problems += helper_problems(m, root)
    bitten = {
        k for m in breaks if not (m.survives or m.proves_nothing) for k in m.killers()
    }
    for guard in guards:
        if guard.startswith(NO_GUARDS):
            problems.append(
                f"{guard}: a tool is no guard: take its `Guard file` line off"
            )
        elif guard not in bitten and guard not in debt:
            problems.append(
                f"{guard} is a guard with no recorded break: add a break it kills"
                " (tool/breaks_*.py), so it is proved to bite"
            )
    for path in sorted(debt):
        if path in bitten:
            problems.append(f"{path} now kills a break: take it off NOT_YET_PROVED")
        elif path not in guards:
            problems.append(f"{path} is no guard now: take it off NOT_YET_PROVED")
        elif was_guard is not None and not was_guard(path):
            problems.append(
                f"{path} is a new guard: it arrives with its break, NOT_YET_PROVED only shrinks"
            )
    return problems


def was_guard_on(base: str | None):
    if base is None:
        return None

    def check(path: str) -> bool:
        try:
            return is_guard(git(ROOT, "show", f"{base}:{path}"))
        except subprocess.CalledProcessError:
            return False

    return check


def lists_at(base: str | None, root: Path = ROOT) -> dict | None:
    """The break names, known survivors and NOT_YET_PROVED on the base (None: none there)."""
    if base is None:
        return None
    with tempfile.TemporaryDirectory() as folder:
        listed = git(root, "ls-tree", "--name-only", base, "tool/").split()
        wanted = [n for n in listed if Path(n).name.startswith("breaks_")]
        if not all(f"tool/{name}" in wanted for name in LIST_FILES):
            return None
        # laid out as in the repository: a list may read a file beside the tool folder
        # (breaks_workflows.py reads the Flutter pin from frontend/pubspec.yaml)
        for name in [
            *wanted,
            "tool/guard_edits.py",
            "tool/change_base.py",
            "frontend/pubspec.yaml",
        ]:
            try:
                text = git(root, "show", f"{base}:{name}")
            except subprocess.CalledProcessError:
                continue
            (Path(folder) / name).parent.mkdir(parents=True, exist_ok=True)
            (Path(folder) / name).write_text(text)
        done = subprocess.run(
            [sys.executable, "-I", "-c", READ_LISTS, str(Path(folder) / "tool")],
            capture_output=True,
            text=True,
            env={**os.environ, "PYTHONDONTWRITEBYTECODE": "1"},
        )
        if done.returncode != 0:
            return {"error": done.stderr.strip().splitlines()[-1:]}
        return json.loads(done.stdout)


def shrink_moves(now: dict, before: dict | None) -> list[tuple[str, str]]:
    """(name, what moved) for each addition to NOT_YET_PROVED, new known survivor and
    break gone since the base: what the description must name."""
    if not before or "error" in before:
        return []
    return [
        *(
            (n, f"{n} was added to NOT_YET_PROVED")
            for n in sorted(set(now["debt"]) - set(before["debt"]))
        ),
        *(
            (n, f"{n} is a new known survivor")
            for n in sorted(set(now["survives"]) - set(before["survives"]))
        ),
        *(
            (n, f"{n} is gone")
            for n in sorted(set(before["names"]) - set(now["names"]))
        ),
    ]


def shrink_problems(now: dict, before: dict | None, body: str | None) -> list[str]:
    """What grew or went since the base, and is not named in the description."""
    if before and "error" in before:
        return [f"the base's list of breaks cannot be read: {before['error']}"]
    hint = (
        ""
        if body is not None
        else ' (a pull request\'s "PR description" check fails without the line)'
    )
    return [
        f"{move}: the description needs '- {Path(name).name}: <why>'{hint}"
        for name, move in shrink_moves(now, before)
        if body is None or not explained(name, body)
    ]


def description_rule(
    now: dict, before: dict | None, env
) -> tuple[list[str], list[str]]:
    """(what fails, what is only said). An unreadable base is a fault of the tools and
    always fails. A missing line fails only where there is a description to read
    (guard_edits.description), saying what kept it from the step."""
    if before and "error" in before:
        return shrink_problems(now, before, ""), []
    body, unread = description(env)
    found = shrink_problems(now, before, body)
    if body is None:
        return [], found
    return [f"{f}; {unread}" if unread else f for f in found], []


def judge_description(now: dict, before: dict | None, env) -> int:
    """`prove_guards.py --description`: only the list's shrink against the pull request's
    description (guard_edits.description decides who fails); no break runs. Seconds."""
    fails, says = description_rule(now, before, env)
    for line in says:
        print(f"prove-guards: {line}")
    for line in fails:
        print(f"prove-guards: FAIL {line}")
    if not (fails or says):
        print("prove-guards: every line the list of breaks needs is there.")
    return 1 if fails else 0


def proved(breaks, results, root: Path = ROOT) -> set[str]:
    """The guard files a run saw bite: a killer test that failed, and the helper guards
    that test (or a conftest above it) imports."""
    by_name = {m.name: m for m in breaks}
    seen: set[str] = set()
    for result in results:
        m = by_name[result["name"]]
        if result["status"] != "killed" or m.survives or m.proves_nothing:
            continue
        seen |= result["failed"]
        for helper in m.guards:
            if (
                helper in result["failed"]
                or any(reads(root, f, helper) for f in result["failed"])
                or (m.command and helper == m.command[0] and result["failed"])
            ):
                seen.add(helper)
    return seen


def unproved(breaks, ran: set[str], seen: set[str], guards: set[str]) -> list[str]:
    """Guard files every break of which ran, and none of which saw it bite."""
    out = []
    biting = [m for m in breaks if not (m.survives or m.proves_nothing)]
    named = {k for m in biting for k in m.killers()}
    for guard in sorted(named & guards):
        naming = [m for m in biting if guard in m.killers()]
        if all(m.name in ran for m in naming) and guard not in seen:
            out.append(f"{guard}: its breaks ran and no test in it was seen to fail")
    return out
