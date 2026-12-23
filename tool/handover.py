#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""The last thing a builder runs, and the only way to hand a piece over. It answers on the
fast checks within a minute or so, and runs the slow steps without the builder waiting.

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
2. Plans every step this change reaches, each once: `just piece-check`'s
   plan at both widths with every test file the change can reach, the end-to-end harness
   when the app or the server changed, the golden tests and every test that scans all of
   `lib/` (tool/lib_scans.py) when the app's code or assets changed, and the reached
   screen states drawn beside main at 412x915 and 360x640 on contact sheets
   (tool/handover_pictures.py: none when the change touched nothing they are drawn from,
   main's side kept on this machine, several drawn at once). Never the deliberate breaks:
   GitHub runs them once a week, and `just prove-guards` on demand. The fast steps come cheapest
   first, then the frontend test files in parts side by side, then the rest cheapest
   first (tool/handover_parts.py): a failing test is heard before the pictures end.
3. Runs the fast steps (the ones that only read and lint: tool/piece_check.py's
   `is_fast`) now and stops at the first failure, naming the step, its first failing line
   and how to run it alone. They hold the builder at most tool/foreground.py's bound.
4. Starts the slow steps ONCE for this commit, in the background through the heavy queue
   (tool/handover_run.py), and returns at once saying what still runs and where. The file
   is rewritten as each step ends; its first line says READY only when every step passed
   on the commit it names (tool/handover_file.py). A second `just handover` on the same
   commit attaches to the run, or returns its result.
5. The file also says which of GitHub's required checks ran here (tool/github_checks.py):
   READY is never "GitHub will pass"; the "Guards changed" and "Words added" lines the pull
   request needs; the words that changed; whether a spec or the owner's feedback file was
   touched.

Exit 0 only when READY, 1 when FAILED or STOPPED, 3 while the slow steps still run in the
background (hand back; a reviewer starts from the file once it says READY, or from
`just handover --wait <file>`, which answers within the bound: run it again on exit 3).
"""

import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import by_path  # noqa: E402
import foreground  # noqa: E402
import handover_file  # noqa: E402
import handover_parts  # noqa: E402
import handover_pictures  # noqa: E402
import handover_run  # noqa: E402
import handover_target  # noqa: E402
import heavy  # noqa: E402
import pub_flag  # noqa: E402
from change_base import base_ref, change_base, fetch  # noqa: E402
from handover_file import FAILED, RUNNING, SKIPPED, WAITING  # noqa: E402

# What the harness and the golden tests cost, in seconds (the medians of 37 hand-overs,
# 22-29 Nov 2026; the pictures: handover_pictures.seconds): said before anything runs,
# and the order.
HARNESS_SECONDS = 220
GOLDEN_SECONDS = 120
HARNESS_FOR = ("frontend/lib/", "backend/apps/", "backend/config/", "contract_samples/")
# A change under these can change a golden picture or fail a scan of all of lib/.
APP_CODE = ("frontend/lib/", "frontend/assets/")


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


def steps_for(changed: list[str], piece) -> list[tuple[str, str, list[str]]]:
    # every test file the change can reach, however far: READY says they all ran
    steps = piece.plan(changed, everything=True, screens=True, both_widths=True)
    if any(name.startswith(HARNESS_FOR) for name in changed):
        steps.append(("the end-to-end harness", ".", ["just", "test-harness"]))
    # Imports do not lead to every picture test or to a scan of all of lib/, and
    # GitHub runs both: a change to the app's code or assets runs them here too.
    all_tests = ("frontend", ["just", "flutter-test"])
    everything = any((folder, cmd) == all_tests for _, folder, cmd in steps)
    if any(name.startswith(APP_CODE) for name in changed) and not everything:
        steps.append(("the golden tests", "frontend", ["just", "flutter-test-golden"]))
        scans = tool("lib_scans").whole_lib_tests(ROOT)
        if scans:
            steps.append(
                (
                    f"{len(scans)} tests that scan all of lib/",
                    "frontend",
                    scan_command(scans),
                )
            )
    return steps


SCAN_FLAGS = [
    "--dart-define=ENV=dev",
    "--exclude-tags",
    "e2e",
    "--reporter",
    "failures-only",
    # packages already fetched: no second `pub get` and its "newer versions" lines
    *pub_flag.no_pub_flags(),
]


def scan_command(files: list[str]) -> list[str]:
    return ["flutter", "test", *SCAN_FLAGS, *files]


def guess(what: str, command: list[str], piece) -> int:
    if "harness" in what:
        return HARNESS_SECONDS
    if "tests that scan" in what:
        files = len(command) - 2 - len(SCAN_FLAGS)
        return piece.FRONTEND_START + piece.FRONTEND_FILE * files
    if what == handover_file.PICTURES:
        return handover_pictures.seconds(command[6:], command[4])
    return GOLDEN_SECONDS if "golden" in what else piece.guess(what, command)


def every_step(
    changed, piece, states, base, head, slots: int | None = None
) -> list[tuple[str, str, list[str]]]:
    """Every step the hand-over runs, each once; the pictures are a step. The frontend
    test files come in up to `slots` parts (the heavy queue's), ordered first after the
    fast steps (tool/handover_parts.py)."""
    steps = steps_for(changed, piece)
    if states:
        shots = handover_run.state_path(head).parent / "pictures.json"
        draw = [sys.executable, "tool/handover_pictures.py", "--json", str(shots)]
        steps.append((handover_file.PICTURES, ".", [*draw, base, head, *states]))
    once = {" ".join(c): (what, folder, c) for what, folder, c in steps}
    dealt = handover_parts.in_parts(list(once.values()), slots or heavy.slot_count())
    return handover_parts.ordered(
        dealt, piece.is_fast, lambda s: guess(s[0], s[2], piece)
    )


def plan_text(state: dict, steps, piece) -> list[str]:
    fast = [s for s in steps if piece.is_fast(s[2])]
    slow = [s for s in steps if not piece.is_fast(s[2])]

    def cost(part) -> str:
        return piece.minutes(sum(guess(w, c, piece) for w, _, c in part))

    out = [
        f"handover: {state['branch']} at {state['head'][:9]}, {len(state['changed'])} changed"
        f" files, {state['behind']} commits behind {state['onto']}.",
        f"handover: {len(fast)} fast steps now (about {cost(fast)}), cheapest first, stopping at"
        f" the first failure; then {len(slow)} slow steps in the background (about {cost(slow)}).",
    ]
    for number, (what, _, command) in enumerate(steps, 1):
        where = "now" if piece.is_fast(command) else "background"
        took = piece.minutes(guess(what, command, piece))
        out.append(f"  {number}. {what}  ({where}, about {took})")
    return out


def tip_state(argv: list[str], piece) -> tuple[dict, Path, list]:
    """This tip's state: its steps, with what already passed on it kept (and a slow step
    that failed on it, unless `--again`), and the facts the file says."""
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
        "states": states,
        "why_all": why_all,
        "not_drawable": shots_of.seen_not_drawn(changed, screens, base),
        "bound": foreground.FOREGROUND_SECONDS,
        "foreground": [],
        "pictures": None,
    }
    before, again = handover_run.load(path), "--again" in argv
    state["steps"] = handover_run.steps_state(steps, piece.is_fast, before, again)
    handover_run.drawn(state, path)
    if "--plan" not in argv:
        state["found"] = handover_file.facts(changed, base)
    return state, path, steps


def report(state: dict, path: Path, target: Path, said: str) -> int:
    """What the builder reads: the verdict, what still runs and where the answer lands.
    Exit 0 READY, 1 FAILED or STOPPED, 3 still running in the background."""
    print(f"\nhandover: wrote {target}")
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
        left = [s["what"] for s in state["steps"] if s["status"] in (RUNNING, WAITING)]
        print(
            f"handover: NOT READY yet, {len(left)} steps still to run in the background:"
        )
        print("\n".join(f"  - {what}" for what in left))
        print(
            f"handover: {target} fills in as each ends and says READY only when all have"
            f" passed on {state['head'][:9]}. The run's log: {path.parent / 'background.log'}."
            f" To block: `just handover --wait {target}` (answers within"
            f" {foreground.FOREGROUND_SECONDS} s, so give the Bash tool timeout 300000;"
            " exit 3 means still running: run it again)."
        )
        return 3
    print(f"handover: {handover_file.first_line(state, None).split('**: ', 1)[-1]}")
    return 0 if said == "READY" else 1


def fast_failure(state: dict) -> None:
    bad = next(s for s in state["steps"] if s["status"] == FAILED)
    folder = "" if bad["folder"] == "." else f"cd {bad['folder']} && "
    print(
        f"\nhandover: stopped at the first failure, `{bad['what']}`:\n"
        f"   {bad['first_failure']}\n   (all of it: {bad['log']})\n"
        f"   Fix: run it alone (`{folder}{' '.join(bad['command'])}`), fix what it names,"
        " commit, push, then `just handover` again. The slow steps did not start."
    )


def run(state: dict, path: Path, checks, started: float) -> str | None:
    """The fast steps now, then the slow ones in the background: the verdict when it is
    known already, else None (the background run has started)."""
    said = handover_file.verdict(state)
    if said in ("READY", "FAILED"):
        print(f"\nhandover: every step has its result on this commit already ({said}).")
        for step in state["steps"]:
            if step["status"] == WAITING:
                step["status"] = SKIPPED
        return handover_run.publish(state, path, checks)
    handover_run.publish(state, path, checks)
    fast = handover_run.fast_part(state, path, started, checks)
    said = handover_run.publish(state, path, checks)
    if fast == "failed":
        fast_failure(state)
    if said != "RUNNING":
        return said
    handover_run.start(path)
    return None


def main(argv: list[str]) -> int:
    started = time.monotonic()
    names = [a for a in argv if not a.startswith("--")]
    if len(names) != 1:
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
        return 1
    piece = tool("piece_check")
    state, path, steps = tip_state(argv, piece)
    print("\n".join(plan_text(state, steps, piece)))
    gh = tool("github_checks")
    checks = gh.required_checks(ROOT)
    if "--plan" in argv:
        would = [{"ok": True, "folder": f, "command": c} for _, f, c in steps]
        print("\nhandover: if every step passes, of GitHub's required checks:")
        print("\n".join(gh.table(gh.judge(checks, would))))
        return 0
    target = Path(names[0]).resolve()
    handover_run.add_target(path, target)
    running = handover_run.holder()
    if running and running.get("head") == state["head"]:
        print(
            f"\nhandover: attached to the background run on this commit (pid {running['pid']})."
        )
        state = handover_run.load(path) or state
        handover_file.write(state, [target], checks)
    else:
        if running:
            print(
                f"\nhandover: stopping the run of an older commit ({running['head'][:9]})."
            )
            handover_run.stop(running)
        said = run(state, path, checks, started)
        if said is not None:
            return report(state, path, target, said)
    if "--wait" in argv:
        print(
            f"\nhandover: waiting, at most {foreground.left(started):.0f} s more in this call:"
        )
        said = handover_run.wait(path, started, checks)
        state = handover_run.load(path) or state
        return report(state, path, target, said)
    state = handover_run.load(path) or state
    return report(state, path, target, handover_file.verdict(state))


USAGE = f"""usage: just handover <file> [--wait] [--again] [--plan]
  <file>   the file the hand-over writes: a new one (in your scratchpad), or an earlier
           hand-over file; never a file git tracks or any other that is already there
  --wait   block until the slow steps end, answering within {foreground.FOREGROUND_SECONDS} s
           (exit 3: still running, run it again)
  --again  run again a slow step that failed on this commit
  --plan   print what it would run and run nothing"""


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
