#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""The last thing a builder runs, and the only way to hand a piece over. It answers on the
fast checks within a minute or so, and runs the slow steps without the builder waiting.

    just handover <file> --draft <words>   the same, and once the fast steps passed it opens
                                   the pull request, as a draft, with the title and
                                   description in <words>
    just handover <file>           the fast steps now, then the slow ones in the background;
                                   <file> is the file the hand-over writes (a new file in
                                   the scratchpad: never one git tracks, never one that is
                                   already there and is not an earlier hand-over)
    just handover --wait <file>    the same, then waits for the slow ones, in pieces
    just handover --again <file>   also runs again a slow step that failed on this commit
    just handover --plan <file>    what it would run and what that costs; runs nothing

Reviews kept bouncing on things a tool can know: work left uncommitted or unpushed, checks
"still running" or never run, a screen nobody looked at at a phone's size, a guard line or
a spec section forgotten. This finds those out and writes them down, so the reader starts
from facts, not from a summary.

1. Refuses unless everything is committed, the branch is pushed, and it merges with main
   without a conflict (it says the command that fixes each).
2. Plans what of `just piece-check` GitHub does not run too (a change to GitHub's own
   jobs: all of it), and the reached screen states drawn beside main at 412x915 and
   360x640 on contact sheets (tool/handover_pictures.py: none when the change touched
   nothing they are drawn from, both sides kept on this machine by what they are drawn
   from, several drawn at once). A step piece-check passed while everything it can see was
   as it is now is kept, not run again (tool/piece_kept.py).
3. Runs the fast steps (the ones that only read and lint: tool/piece_check.py's
   `is_fast`) now and stops at the first failure, naming the step, its first failing line
   and how to run it alone. They hold the builder at most tool/foreground.py's bound.
4. Starts the slow steps ONCE for this commit, in the background through the heavy queue
   (tool/handover_run.py), and returns at once saying what still runs and where. The file
   is rewritten as each step ends; its first line says READY only when every step passed
   on the commit it names (tool/handover_file.py). A second `just handover` on the same
   commit attaches to the run, or returns its result.
5. `--draft <words>` opens the pull request as a DRAFT (tool/handover_github.py) once the
   fast steps passed. While it is a draft the last step, GitHub's required checks on
   exactly this commit, is not waited for: once every step here passed the file says REVIEW
   NOW. Read, played and mended in one push, the pull request is marked ready: GitHub runs
   the full round, and `just handover <file>` says READY on its green.
6. The file also gives the "Guards changed" and "Words added" lines the pull request
   needs, the words that changed, and whether a spec file was touched.

Exit 0 only when READY, 1 when FAILED or STOPPED, 4 at REVIEW NOW (a draft, or no pull request), 3
while the slow steps still run in the background (hand back on 3 and 4). `just handover --wait <file>` answers within the
bound: run it again on exit 3.
"""

import contextlib
import os
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import app_tests  # noqa: E402
import by_path  # noqa: E402
import clashes  # noqa: E402
import foreground  # noqa: E402
import handover_file  # noqa: E402
import handover_github  # noqa: E402
import handover_pictures  # noqa: E402
import handover_run  # noqa: E402
import handover_target  # noqa: E402
import piece_kept  # noqa: E402
from change_base import base_ref, change_base, fetch  # noqa: E402
from handover_file import FAILED, PASSED, SKIPPED, WAITING  # noqa: E402


def tool(name: str):
    module = by_path.load(ROOT / "tool" / f"{name}.py")
    module.ROOT = ROOT
    return module


def git(*args: str, check: bool = True) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["git", "-C", str(ROOT), *args],
        capture_output=True,
        text=True,
        errors="replace",
        check=check,
    )


# ---- 1. is it ready to hand over at all ------------------------------------------


def not_ready() -> list[str]:
    """Why this cannot be handed over yet, each with the command that fixes it."""
    problems = []
    dirty = git("status", "--porcelain").stdout.splitlines()
    if dirty:
        shown = "\n".join(f"      {line}" for line in dirty[:12])
        more = f"\n      ... and {len(dirty) - 12} more" if len(dirty) > 12 else ""
        problems.append(
            f"{len(dirty)} files are not committed:\n{shown}{more}\n"
            "    fix: commit what belongs to the piece (`git add -A && git commit`),"
            " remove what does not."
        )
    branch = git("rev-parse", "--abbrev-ref", "HEAD").stdout.strip()
    if branch in ("HEAD", "main"):
        problems.append(
            f"this checkout is on '{branch}', not on the piece's branch.\n"
            "    fix: `git switch -c <branch>` (a piece is handed over on its own branch)."
        )
        return problems
    onto = base_ref(ROOT)
    fetch(ROOT, onto, fresh=True)
    git("fetch", "--quiet", "--no-tags", "origin", branch, check=False)
    head = git("rev-parse", "HEAD").stdout.strip()
    pushed = git(
        "rev-parse", "-q", "--verify", f"origin/{branch}", check=False
    ).stdout.strip()
    if pushed != head:
        ahead = (
            "the branch is not on the remote"
            if not pushed
            else "the remote branch is at another commit"
        )
        problems.append(
            f"{ahead} (here: {head[:9]}, remote: {pushed[:9] or 'none'}).\n"
            f"    fix: `git push -u origin {branch}`. A reviewer can only read what is pushed."
        )
    merged = git("merge-tree", "--write-tree", "--name-only", onto, "HEAD", check=False)
    if merged.returncode == 1:
        files = [line for line in merged.stdout.splitlines()[1:] if line.strip()]
        files = files[: files.index("")] if "" in files else files
        shown = "\n".join(f"      {name}" for name in files[:12])
        problems.append(
            f"{onto} has moved and this branch conflicts with it in:\n{shown}\n"
            f"    fix: `git fetch origin {onto.split('/', 1)[1]} && git merge {onto}`, resolve those"
            f" files, commit, `git push origin {branch}`."
        )
    return problems


# ---- 2. the checks ---------------------------------------------------------------


def guess(what: str, command: list[str], piece) -> int:
    if what == handover_file.PICTURES:
        return handover_pictures.seconds(command[6:], command[4], command[5])
    return piece.guess(what, command)


def every_step(changed, piece, states, base, head) -> list[tuple[str, str, list[str]]]:
    """What of piece-check's steps runs here and the pictures: the fast ones first, each
    part cheapest first; last GitHub's checks."""
    steps = piece.plan(list(changed))
    if states:
        shots = handover_run.state_path(head).parent / "pictures.json"
        draw = [sys.executable, "tool/handover_pictures.py", "--json", str(shots)]
        steps.append((handover_file.PICTURES, ".", [*draw, base, head, *states]))
    steps.sort(key=lambda s: (not piece.is_fast(s[2]), guess(s[0], s[2], piece)))
    return handover_github.here(steps, changed)


def plan_text(state: dict, piece) -> list[str]:
    todo = [s for s in state["steps"] if s["status"] != PASSED and not s.get("github")]
    asked = [s for s in state["steps"] if s.get("github")]

    def cost(part: str) -> str:
        mine = [s for s in todo if s["part"] == part]
        took = sum(guess(s["what"], s["command"], piece) for s in mine)
        return f"{len(mine)} {part} step{'' if len(mine) == 1 else 's'}" + (
            f" (about {piece.minutes(took)})" if mine else ""
        )

    out = [
        f"handover: {state['branch']} at {state['head'][:9]}, {len(state['changed'])} changed"
        f" files, {state['behind']} commits behind {state['onto']}.",
        f"handover: {cost('fast')} now, stopping at the first failure; then {cost('slow')}"
        f" in the background; {len(asked)} on GitHub;"
        f" {len(state['steps']) - len(todo) - len(asked)} passed already.",
    ]
    for number, step in enumerate(state["steps"], 1):
        where = "now" if step["part"] == "fast" else "background"
        took = piece.minutes(guess(step["what"], step["command"], piece))
        how = f"{where}, about {took}" if step in todo else "passed already"
        if step.get("github"):
            how = f"waited for, about {took}"
        out.append(f"  {number}. {step['what']}  ({how})")
    return [*out, *(f"  {line}" for line in state["left_out"])]


def tip_state(argv: list[str], piece) -> tuple[dict, Path]:
    """This tip's state: its steps, with what already passed on its files kept (and a slow
    step that failed on it, unless `--again`), and the facts the file says."""
    screens, shots_of = tool("piece_screens"), tool("handover_pictures")
    onto, base = base_ref(ROOT), change_base(ROOT) or "HEAD"
    head = git("rev-parse", "HEAD").stdout.strip()
    changed = piece.changed_files(base)
    states, why_all = shots_of.reached_states(changed, screens, base)
    steps = every_step(changed, piece, states, base, head)
    path = handover_run.state_path(head)
    state = {
        "root": str(ROOT),
        "branch": git("rev-parse", "--abbrev-ref", "HEAD").stdout.strip(),
        "head": head,
        "onto": onto,
        "behind": int(git("rev-list", "--count", f"HEAD..{onto}").stdout or 0),
        "changed": changed,
        "left_out": app_tests.left_out(ROOT, changed),
        "states": states,
        "why_all": why_all,
        "not_drawable": shots_of.seen_not_drawn(changed, screens, base),
        "bound": foreground.FOREGROUND_SECONDS,
        "foreground": [],
        "pictures": None,
    }
    before, again = handover_run.load(path), "--again" in argv
    kept = piece_kept.Kept(ROOT)
    state["steps"] = handover_run.steps_state(steps, piece.is_fast, before, again, kept)
    handover_run.drawn(state, path)
    handover_github.mark(state)
    if "--plan" not in argv:
        state["found"] = handover_file.facts(changed, base)
        state["clashes"] = clashes.others(ROOT).clashes
    return state, path


def report(state: dict, path: Path, target: Path, said: str) -> int:
    """What the builder reads: the verdict, what still runs and where the answer lands.
    Exit 0 READY, 1 FAILED or STOPPED, 3 still running in the background, 4 REVIEW NOW."""
    print(f"\nhandover: wrote {target}")
    for line in state.get("clashes") or []:
        print(f"handover: {line}")
    for sheet in (state.get("pictures") or {}).get("sheets") or []:
        print(f"handover: look at {sheet}")
    if said == "FAILING":
        bad = next((s for s in state["steps"] if s.get("failing")), None) or {}
        print(
            f"handover: NOT READY: `{bad.get('what')}` is failing (the run goes on):\n"
            f"   {bad.get('failing')}\n   (all of it so far: {bad.get('log')})\n"
            "   Fix it, commit, push, then `just handover` again (it stops this run);"
            f" `just handover --wait {target}` waits for the rest."
        )
        return 1
    if said == "RUNNING":
        left = [s["what"] for s in handover_file.to_run(state)]
        ends = (
            f"READY only when all have passed on {state['head'][:9]}"
            if handover_file.asked(state)
            else "REVIEW NOW when all have passed: then it is a reviewer's"
        )
        print(
            f"handover: NOT READY yet, {len(left)} steps still to run in the background:"
        )
        print("\n".join(f"  - {what}" for what in left))
        print(
            f"handover: {target} fills in as each ends and says {ends}. The run's log: {path.parent / 'background.log'}."
            f" To block: `just handover --wait {target}` (answers within"
            f" {foreground.FOREGROUND_SECONDS} s, so give the Bash tool timeout {foreground.CALL_LIMIT_MS};"
            " exit 3 means still running: run it again)."
        )
        return 3
    print(f"handover: {handover_file.first_line(state).split('**: ', 1)[-1]}")
    return {"READY": 0, "REVIEW": 4}.get(said, 1)


def fast_failure(state: dict) -> None:
    bad = next(s for s in state["steps"] if s["status"] == FAILED)
    folder = "" if bad["folder"] == "." else f"cd {bad['folder']} && "
    print(
        f"\nhandover: stopped at the first failure, `{bad['what']}`:\n"
        f"   {bad['first_failure']}\n   (all of it: {bad['log']})\n"
        f"   Fix: run it alone (`{folder}{' '.join(bad['command'])}`), fix what it names,"
        " commit, push, then `just handover` again. The slow steps did not start."
    )


def pull_words(state: dict, draft: str) -> tuple[str, str] | None:
    """Finds the branch's pull request (`state["pull"]`), or the (title, description) to
    open one with. A doubt says what is missing."""
    try:
        base = state["onto"].split("/", 1)[1]
        state["pull"], state["draft"] = handover_github.pull_request(
            state["branch"], base, state["head"]
        )
        return None
    except handover_github.NoPull:
        state["pull"] = state["draft"] = None
        return handover_github.words(Path(draft)) if draft else None


def open_draft(state: dict, draft: tuple[str, str]) -> bool:
    """Opens it once every step that is fast by its command passed, wherever it ran: one
    moved to the background at the bound has not passed yet."""
    fast = tool("piece_check").is_fast
    steps = [s for s in state["steps"] if fast(s["command"]) and not s.get("github")]
    if state.get("tree") or any(s["status"] != PASSED for s in steps):
        print("\nhandover: no draft yet: a fast step has not passed. `--draft` again.")
        return False
    state["pull"] = handover_github.open_draft(state, *draft)
    state["draft"] = True
    print(
        f"\nhandover: opened pull request #{state['pull']}, a draft. Subscribe to it"
        " (subscribe_pr_activity) to hear of a red check. Read, played and mended in one"
        " push, mark it ready: GitHub then runs the full round."
    )
    return True


def run(state: dict, path: Path, started: float, draft=None) -> str | None:
    """The fast steps now, then the slow ones in the background: the verdict when it is
    known already, else None (the background run has started)."""
    said = handover_file.verdict(state)
    if said == "REVIEW" and not draft:
        return handover_run.publish(state, path)
    if said in ("READY", "FAILED"):
        print(f"\nhandover: every step has its result on this commit already ({said}).")
        for step in state["steps"]:
            if step["status"] == WAITING:
                step["status"] = SKIPPED
        return handover_run.publish(state, path)
    state["front"] = handover_run.me()
    handover_run.publish(state, path)
    fast = handover_run.fast_part(state, path, started)
    said = handover_run.publish(state, path)
    if fast == "failed":
        fast_failure(state)
    if said not in ("RUNNING", "REVIEW") or (said == "REVIEW" and not draft):
        return said
    if draft:
        try:
            opened = open_draft(state, draft)
        except handover_github.Doubt as doubt:
            why = f"the pull request was not opened: {doubt}; `--draft <words>` again"
            state["run"] = {"stopped": why}
            return handover_run.publish(state, path)
        if opened and handover_run.publish(state, path) == "REVIEW":
            return "REVIEW"
    handover_run.start(path)
    return None


class Heard:
    """Standard output that outlives its reader: `just handover ... | head` closes it after
    a few lines, and the hand-over must still start its background run."""

    def __init__(self, out):
        self.out = out

    def write(self, text: str) -> int:
        with contextlib.suppress(BrokenPipeError):
            self.out.write(text)
        return len(text)

    def flush(self) -> None:
        try:
            self.out.flush()
        except BrokenPipeError:
            os.dup2(os.open(os.devnull, os.O_WRONLY), self.out.fileno())

    def __getattr__(self, name: str):
        return getattr(self.out, name)


def main(argv: list[str]) -> int:
    started = time.monotonic()
    draft = ""
    if "--draft" in argv[:-1]:
        at = argv.index("--draft")
        draft, argv = argv[at + 1], argv[:at] + argv[at + 2 :]
    names = [a for a in argv if not a.startswith("--")]
    if len(names) != 1 or "--draft" in argv:
        print(USAGE, file=sys.stderr)
        return 2
    why = handover_target.refusal(Path(names[0]))
    if why:
        print(handover_target.refused_line(why), file=sys.stderr)
        return 2
    problems = not_ready()
    if problems:
        print("handover: not yet. Nothing was run.\n", file=sys.stderr)
        for number, problem in enumerate(problems, 1):
            print(f" {number}. {problem}\n", file=sys.stderr)
        handover_file.take_back(Path(names[0]), problems[0].splitlines()[0])
        return 1
    piece = tool("piece_check")
    try:
        state, path = tip_state(argv, piece)
        print("\n".join(plan_text(state, piece)))
        if "--plan" in argv:
            return 0
        opens = pull_words(state, draft)
    except handover_github.Doubt as doubt:
        print(f"handover: not yet. Nothing was run.\n\n {doubt}.", file=sys.stderr)
        handover_file.take_back(Path(names[0]), f"{doubt}.")
        return 1
    if draft and state["pull"]:
        print(f"handover: #{state['pull']} is open already: {draft} was not used.")
    target = Path(names[0]).resolve()
    handover_run.add_target(path, target)
    running = handover_run.holder()
    if not running:
        handover_run.catch_up(state, path, "--again" in argv)
        if not opens:
            handover_github.Asking()(state)
    if running and running.get("head") == state["head"]:
        print(
            f"\nhandover: attached to the background run on this commit (pid {running['pid']})."
        )
        now = {"pull": state["pull"], "draft": state["draft"]}
        held = handover_run.load(path) or state
        state = held | now
        if opens:
            try:
                open_draft(state, opens)
            except handover_github.Doubt as doubt:
                print(f"\nhandover: the pull request was not opened: {doubt}.")
        if any(state[k] != held.get(k) for k in now):
            print(
                "\nhandover: that run began before the pull request was as it is now:"
                f" once it ends, `just handover {target}` again."
            )
        handover_file.write(state, [target])
    else:
        if running:
            # A run killed outright is held by its warden, which has no commit.
            older = running.get("head", "")[:9] or "killed, still being tidied up"
            print(f"\nhandover: stopping the run of an older commit ({older}).")
            handover_run.stop(running)
        said = run(state, path, started, opens)
        if said is not None:
            return report(state, path, target, said)
    if "--wait" in argv:
        print(
            f"\nhandover: waiting, at most {foreground.left(started):.0f} s more in this call:"
        )
        said = handover_run.wait(path, started)
        state = handover_run.load(path) or state
        return report(state, path, target, said)
    state = handover_run.load(path) or state
    return report(state, path, target, handover_file.verdict(state))


USAGE = f"""usage: just handover <file> [--draft <words>] [--wait] [--again] [--plan]
  <file>   the file the hand-over writes: a new one (in your scratchpad), or an earlier
           hand-over file; never a file git tracks or any other that is already there
  --draft <words>   opens its pull request as a draft once the fast steps passed; the
           first line of the file <words> is its title, the rest its description
  --wait   block until the slow steps end, answering within {foreground.FOREGROUND_SECONDS} s
           (exit 3: still running, run it again; 4: REVIEW NOW)
  --again  run again a slow step that failed on this commit
  --plan   print what it would run and run nothing"""


if __name__ == "__main__":
    sys.stdout = Heard(sys.stdout)
    sys.exit(main(sys.argv[1:]))
