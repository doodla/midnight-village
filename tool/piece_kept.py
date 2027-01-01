"""What `just piece-check` already proved on these files (tool/piece_check.py, #431).

Each step that passed is recorded with what it could see. A rerun skips a step only when
nothing the step can see has changed since it passed: a failure at step 4 fixed where
steps 1 to 3 cannot look runs step 4 and the steps after it, not 1 to 3. In doubt it
runs: `--again` runs every step.

- What a step sees (`sees`): every file at the top of the worktree, always; a step run
  in a folder, that folder and every top-level folder its files name; analyze and format
  of the app (`ONLY_ITS_FOLDER`), the frontend alone; a step run at the top, everything.
- The files are the worktree as it is, committed or not, untracked ones counted, what
  .gitignore names excepted (git's own hash of them: `tree`), and which of them git
  tracks (`tracked`): a check that lists tracked files passes without looking at a new
  one, so adding or committing it runs the steps that see it again.
- A pass is recorded only when the files are the same when it ends as when it began, and
  a failure forgets the step. The record is the worktree's own, in its git folder
  (`piece-check-passed.json`), so no commit carries it.
"""

import contextlib
import hashlib
import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

ONLY_ITS_FOLDER = (
    ("frontend", ("just", "analyze")),
    ("frontend", ("just", "flutter-format-check")),
)
RECORD = "piece-check-passed.json"


def git(root: Path, *args: str, env: dict | None = None) -> str:
    try:
        done = subprocess.run(
            ["git", "-C", str(root), *args],
            capture_output=True,
            text=True,
            env=env,
        )
    except OSError:
        return ""
    return done.stdout.strip() if done.returncode == 0 else ""


def tree(root: Path) -> str:
    """git's hash of the worktree's files as they are now; "" when it cannot tell. The
    index is copied with its time, so git still reads again a file changed within the
    second the index was written (same size, same time: it would look unchanged)."""
    index = git(root, "rev-parse", "--path-format=absolute", "--git-path", "index")
    if not index:
        return ""
    with tempfile.TemporaryDirectory() as tmp:
        copy = Path(tmp) / "index"
        if Path(index).is_file():
            shutil.copy2(index, copy)
        env = {**os.environ, "GIT_INDEX_FILE": str(copy)}
        if subprocess.run(
            ["git", "-C", str(root), "add", "-A"], capture_output=True, env=env
        ).returncode:
            return ""
        return git(root, "write-tree", env=env)


def sees(root: Path, folder: str, command: list[str]) -> set[str] | None:
    """The top-level folders a step can see (the files at the top always too); None for
    everything."""
    top = folder.strip("/") or "."
    if top == "." or "/" in top:
        return None
    if (top, tuple(command)) in ONLY_ITS_FOLDER:
        return {top}
    seen = {top}
    for name in git(root, "ls-tree", "-d", "--name-only", "HEAD").splitlines():
        found = git(root, "grep", "-l", "-F", "--untracked", name, "--", top)
        if name != top and found:
            seen.add(name)
    return seen


def tracked(root: Path, seen: set[str] | None) -> list[str]:
    """The mode and name of each file git tracks that a step sees."""
    out = []
    for line in git(root, "ls-files", "--stage").splitlines():
        info, name = line.split("\t", 1)
        # a quoted name (an accent, say) keeps its quote: not part of the folder's name
        folder, slash, _ = name.lstrip('"').partition("/")
        if seen is None or not slash or folder in seen:
            out.append(f"{info.split(' ', 1)[0]} {name}")
    return out


def view(root: Path, files: str, seen: set[str] | None) -> str:
    """A hash of what a step sees of the files `files` (a `tree`)."""
    lines = [
        line
        for line in git(root, "ls-tree", files).splitlines()
        if seen is None
        or line.split(" ", 2)[1] != "tree"
        or line.split("\t", 1)[1] in seen
    ]
    text = "\n".join([*lines, *tracked(root, seen)]).encode()
    return hashlib.sha1(text, usedforsecurity=False).hexdigest()


class Kept:
    """`before(folder, command)` says whether a step can be kept, and gives what `after`
    records once it ended."""

    def __init__(self, root: Path, again: bool = False):
        self.root, self.again = Path(root), again
        found = git(
            self.root, "rev-parse", "--path-format=absolute", "--git-path", RECORD
        )
        self.path = Path(found) if found else None
        self.skipped = 0

    def record(self) -> dict:
        try:
            return json.loads(self.path.read_text()) if self.path else {}
        except OSError, ValueError:
            return {}

    def before(self, folder: str, command: list[str]) -> tuple[bool, dict]:
        files = tree(self.root)
        key = f"{folder}: {json.dumps(command)}"
        seen = view(self.root, files, sees(self.root, folder, command)) if files else ""
        token = {"root": str(self.root), "key": key, "tree": files, "view": seen}
        held = bool(seen) and not self.again and self.record().get(key) == seen
        return held, token

    def now(self, number: int, what: str, folder: str, command: list[str]):
        """What `after` needs once the step ended, or None: it is kept, and says so."""
        held, token = self.before(folder, command)
        if held:
            self.skipped += 1
            print(f"== {number} kept (passed; nothing it sees changed since): {what}")
        return None if held else token

    def closing(self, total: int) -> str:
        """The last line of a run that passed: what ran and what was kept, of `total` steps."""
        later = " GitHub runs the whole suite on the pull request."
        if not self.skipped:
            return "\nThis is the fast check:" + later
        every = "All" if self.skipped == total else f"{self.skipped} of"
        rest = "" if self.skipped == total else " The rest ran."
        return (
            f"\n{every} {total} steps were kept, not run again: each passed earlier and"
            f" nothing it sees has changed since.{rest}" + later
        )

    def after(self, token: dict, ok: bool) -> None:
        if self.path is None or not token.get("view"):
            return
        record = self.record()
        if ok and tree(self.root) == token["tree"]:
            record[token["key"]] = token["view"]
        else:
            record.pop(token["key"], None)
        self.path.write_text(json.dumps(record, indent=1))


def after_job(steps: list[dict]) -> None:
    """Records, once, each step a job ran (tool/jobs.py) that ended and carries `kept_as`:
    before the job's state says so, or a rerun in between would run it again. What cannot
    be recorded runs again: it never stops the job."""
    for step in steps:
        if "kept_as" in step and step.get("status") in ("passed", "FAILED"):
            token = step["kept_as"]
            with contextlib.suppress(OSError):
                Kept(Path(token["root"])).after(token, step["status"] == "passed")
            del step["kept_as"]
