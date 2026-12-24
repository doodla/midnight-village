"""Main's film, made once per main commit, and a change played merged with main.

"Main" here is the branch the change is built on (tool/change_base.py): origin/main, or
for a ticket of a spec branch that spec branch, so the ticket is seen beside it alone.

`just play-through [<branch>]` (play_through.py) comes here. The change is played as it
will be on main: the tree `git merge-tree --write-tree <main> <branch>` gives, as a
commit of its own, checked out in a cached worktree (one per branch name, reused, so its
web build and its server's packages are kept). Main is played from a cached worktree of
origin/main, and its film is kept there, in
`frontend/build/play-through/main-<commit>-<key>/`: `<key>` names what was played (the
table, the moments, the slowed ones, the games, and the tool that plays: run.sh and
every file phone_frames.py imports), so asking again for the same commit plays nothing
and says "main's film reused". Every caller on this machine shares it (the worktree is
under ~/.cache), and a lock lets one make it while the others wait.

Both films are played by THIS tree's tool (one instrument, as `just speed-verdict`).
The strips then put main's beside the change's, and beside.py writes READ-ME-FIRST.md
and changed.json. Before anything is played:
- a change that reaches no file the game is built or served from (`frontend/` as
  run.sh builds it, `backend/` but its tests and words) says "nothing a player sees
  changed" and plays nothing (`--always` plays it anyway: main against main);
- a change whose merge with main has conflicts says so and plays nothing.

PLAY_THROUGH_MAIN=<ref> plays that commit as main (a change to the tool or the server
it plays, played against itself before it is on main: main against main, its way).
"""

import ast
import contextlib
import datetime
import fcntl
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent))
import beside  # noqa: E402
import change_base  # noqa: E402
import designed  # noqa: E402
from speed_verdict import port_for  # noqa: E402

# The branches' worktrees (about 300 MB each, with their builds) and main's films kept:
# the ones played least lately go.
KEEP = 6
SAID = "[play-through]"
# A commit made of a merged tree is the same commit every time for the same tree.
FIXED = {
    "GIT_AUTHOR_NAME": "play-through",
    "GIT_AUTHOR_EMAIL": "play-through@localhost",
    "GIT_AUTHOR_DATE": "2000-01-01T00:00:00Z",
    "GIT_COMMITTER_NAME": "play-through",
    "GIT_COMMITTER_EMAIL": "play-through@localhost",
    "GIT_COMMITTER_DATE": "2000-01-01T00:00:00Z",
}


class Stop(Exception):
    """Nothing is played: the line to say and the exit code."""

    def __init__(self, line, code):
        super().__init__(line)
        self.line, self.code = line, code


def git(*args, cwd=None, env=None):
    done = subprocess.run(
        ["git", *args],
        cwd=cwd or ROOT,
        capture_output=True,
        text=True,
        env={**os.environ, **(env or {})},
    )
    if done.returncode:
        raise subprocess.CalledProcessError(
            done.returncode, ["git", *args], done.stdout, done.stderr
        )
    return done.stdout.strip()


def commit(ref):
    try:
        return git("rev-parse", "--verify", f"{ref}^{{commit}}")
    except subprocess.CalledProcessError:
        raise Stop(f"{SAID} {ref!r} is not a commit here (git fetch?)", 2) from None


def built_from(run_sh=HERE / "run.sh"):
    """What run.sh builds the app from (its `inputs=(...)`), as paths under frontend/."""
    found = re.search(r"^inputs=\(([^)]*)\)", run_sh.read_text(), re.M)
    if not found:
        raise SystemExit(f"{run_sh}: no inputs=(...) line to read what it builds from")
    return tuple(
        "frontend/" + p + ("" if "." in p else "/") for p in found.group(1).split()
    )


def reaches(files, inputs):
    """The changed files a player can see: what the app is built from, and the server
    (but its tests and its words)."""
    out = []
    for f in files:
        if f.startswith(inputs):
            out.append(f)
        elif (
            f.startswith("backend/")
            and not f.startswith("backend/tests/")
            and not f.endswith(".md")
        ):
            out.append(f)
    return out


def changed_files(main, sha):
    base = git("merge-base", main, sha)
    return [f for f in git("diff", "--name-only", base, sha).splitlines() if f]


def merged_tree(main, sha):
    """(tree, []) or (None, the files in conflict)."""
    done = subprocess.run(
        [
            "git",
            "merge-tree",
            "--write-tree",
            "--name-only",
            "--no-messages",
            main,
            sha,
        ],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    lines = [x for x in done.stdout.splitlines() if x.strip()]
    if done.returncode == 0:
        return lines[0], []
    if done.returncode == 1:
        return None, lines[1:]
    raise Stop(f"{SAID} git merge-tree failed: {done.stderr.strip()}", 2)


def merge_commit(tree, main, sha):
    parents = ["-p", main] + (["-p", sha] if sha != main else [])
    message = f"play-through: {sha[:12]} merged with main {main[:12]}"
    return git("commit-tree", tree, *parents, "-m", message, env=FIXED)


def cache_dir():
    return Path(
        os.environ.get("PLAY_THROUGH_DIR")
        or Path.home() / ".cache" / "midnight-village" / "play-through"
    )


def slug(ref):
    return re.sub(r"[^A-Za-z0-9._-]+", "-", ref).strip("-") or "head"


def checkout(place, sha):
    """`place` as a worktree at `sha`, reused when it is one (its builds are kept)."""
    if (place / ".git").exists():
        try:
            if git("rev-parse", "HEAD", cwd=place) != sha:
                git("checkout", "-q", "--detach", "--force", sha, cwd=place)
                git("clean", "-fdq", cwd=place)
            return place
        except subprocess.CalledProcessError:
            git("worktree", "remove", "--force", str(place))
    shutil.rmtree(place, ignore_errors=True)
    place.parent.mkdir(parents=True, exist_ok=True)
    git("worktree", "prune")
    git("worktree", "add", "-q", "--detach", "--force", str(place), sha)
    return place


@contextlib.contextmanager
def locked(path):
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(f, fcntl.LOCK_UN)


def local_imports(start):
    """`start` and every file of its folder it imports, at any depth."""
    seen, todo = set(), [start]
    while todo:
        path = todo.pop()
        if path in seen or not path.exists():
            continue
        seen.add(path)
        for node in ast.walk(ast.parse(path.read_text())):
            names = []
            if isinstance(node, ast.Import):
                names = [a.name for a in node.names]
            elif isinstance(node, ast.ImportFrom) and node.module and not node.level:
                names = [node.module]
            for name in names:
                todo.append(path.parent / (name.split(".")[0] + ".py"))
    return sorted(seen)


BUILD_SETTINGS = tuple(
    f"PHONE_FRAMES_{name}" for name in ("BUILD", "FLAGS", "HEADERS", "DEFINES")
)


def instrument():
    """The tool that plays, by content: run.sh, the build it is asked for, and what
    phone_frames.py imports."""
    h = hashlib.sha1(usedforsecurity=False)
    for name in BUILD_SETTINGS:
        h.update(f"{name}={os.environ.get(name)}\0".encode())
    for path in [*sorted(HERE.glob("*.sh")), *local_imports(HERE / "phone_frames.py")]:
        h.update(path.name.encode() + b"\0" + path.read_bytes())
    return h.hexdigest()[:12]


def key(args, main, tool):
    """What main's film is of: the same key, the same film."""
    return {
        "main": main,
        "tool": tool,
        "table": args.table,
        "moments": args.moments,
        "slow_at": args.slow_at,
        "driven": getattr(args, "driven", False),
        "games": args.games,
    }


def film_name(k):
    digest = hashlib.sha1(
        json.dumps(k, sort_keys=True).encode(), usedforsecurity=False
    ).hexdigest()[:8]
    return f"main-{k['main'][:12]}-{digest}"


def kept(folder, k):
    """Main's film in `folder` is whole and of `k`."""
    try:
        made = json.loads((folder / "made.json").read_text())
    except OSError, ValueError:
        return False
    return made.get("key") == k and made.get("code") == 0


def play(place, out, args, command):
    """This tree's tool plays `place`'s app and server, filmed into `out`."""
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    env = {
        **os.environ,
        "PHONE_FRAMES_FRONTEND": str(place / "frontend"),
        "PHONE_FRAMES_BACKEND": str(place),
        "PHONE_FRAMES_PORT": str(port_for(place)),
    }
    return subprocess.call(command(args, out), cwd=ROOT, env=env)


def main_film(args, main, command, say=print):
    """(main's film folder, reused or not, exit code of its play)."""
    k = key(args, main, instrument())
    place = cache_dir() / "main"
    with locked(cache_dir() / "main.lock"):
        folder = place / "frontend" / "build" / "play-through" / film_name(k)
        if kept(folder, k):
            os.utime(folder)
            say(f"{SAID} main's film reused: {folder}")
            return folder, True, 0
        say(f"{SAID} main ({main[:12]}): playing its film once, into {folder}")
        checkout(place, main)
        code = play(place, folder, args, command)
        made = {"key": k, "code": code, "made": datetime.datetime.now().isoformat()}
        (folder / "made.json").write_text(json.dumps(made, indent=1) + "\n")
        return folder, False, code


def prepare(ref, always=False, fetch=True):
    """What is to be played, or Stop: {ref, sha, main, merged, reached}."""
    onto = os.environ.get("PLAY_THROUGH_MAIN") or change_base.base_ref(ROOT, ref)
    if fetch:
        change_base.fetch(ROOT, onto, fresh=True)
    main = commit(onto)
    sha = commit(ref)
    reached = reaches(changed_files(main, sha), built_from())
    facts = {"ref": ref, "sha": sha, "main": main, "onto": onto, "reached": reached}
    if not reached and not always:
        raise Stop(
            f"{SAID} nothing a player sees changed: {ref} reaches no file under"
            " frontend/ or backend/ that the game is built or served from",
            0,
        )
    tree, conflicts = merged_tree(main, sha)
    if tree is None:
        raise Stop(
            f"{SAID} {ref} does not merge with {onto} ({main[:12]}): conflicts in "
            + ", ".join(conflicts)
            + ". Merge main into it first; nothing was played.",
            2,
        )
    facts["merged"] = merge_commit(tree, main, sha)
    return facts


def stale(paths, keep=KEEP):
    """All but the `keep` of `paths` used most lately."""
    return sorted(paths, key=lambda p: p.stat().st_mtime, reverse=True)[keep:]


def tidy(keep=KEEP):
    """Keep the cache to `keep` branches' worktrees and `keep` of main's films."""
    root = cache_dir()
    for lock in stale(list(root.glob("change-*.lock")), keep):
        with open(lock, "w") as f:
            try:
                fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                continue
            place = lock.with_suffix("")
            if (place / ".git").exists():
                subprocess.run(
                    ["git", "worktree", "remove", "--force", str(place)],
                    cwd=ROOT,
                    capture_output=True,
                )
            shutil.rmtree(place, ignore_errors=True)
            lock.unlink()
    films = root / "main" / "frontend" / "build" / "play-through"
    for folder in stale(list(films.glob("main-*")), keep):
        shutil.rmtree(folder, ignore_errors=True)


def run(args, command):
    """`just play-through [<branch>]`: exit 0 filmed (or nothing to film), 3 a moment
    lost, 2 not played."""
    ref = args.ref or "HEAD"
    if not args.ref and git("status", "--porcelain", "--", "frontend", "backend"):
        print(f"{SAID} uncommitted changes are not played (commit them): HEAD is")
    out = ROOT / "frontend" / "build" / "play-through" / slug(ref)
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    try:
        facts = prepare(ref, args.always)
    except Stop as stop:
        print(stop.line, file=sys.stderr if stop.code else sys.stdout)
        beside.write_stopped(out, ref, stop.line)
        return stop.code
    facts.update(table=args.table, moments=args.moments, slow_at=args.slow_at)
    facts["intent"] = getattr(args, "intent", "")
    facts["games"] = args.games
    main_folder, reused, main_code = main_film(args, facts["main"], command)
    facts["main_film"], facts["main_reused"] = str(main_folder), reused
    tidy()
    if main_code not in (0, 3):
        print(f"{SAID} main's film could not be played (exit {main_code})")
        return 2
    print(f"{SAID} {ref} merged with main ({facts['merged'][:12]}): playing it")
    with locked(cache_dir() / f"change-{slug(ref)}.lock"):
        place = checkout(cache_dir() / f"change-{slug(ref)}", facts["merged"])
        code = play(place, out / "change", args, command)
    if code not in (0, 3):
        print(f"{SAID} {ref} could not be played (exit {code})")
        return 2
    facts["lost"] = {"change": code == 3, "main": main_code == 3}
    beside.write(out, out / "change", main_folder, facts)
    if getattr(args, "driven", False):
        designed.write(out, out / "change", main_folder, args.moments)
    print(f"{SAID} filmed beside main: {out / 'READ-ME-FIRST.md'}")
    return code or main_code
