"""The hand-over's background run, in the order that answers soonest (tool/handover.py's
`every_step`): the fast steps cheapest first (they run in the foreground), then the
frontend test files, dealt into as many parts as the heavy queue has slots and run side
by side as GitHub runs its three, then the rest cheapest first.

A failing widget test is then heard in minutes, not after the pictures (#409: 45
minutes). Steps side by side share a `together` (tool/job_run.py's `run_steps`); a plain
`flutter test` shares the worktree's build folders (tool/heavy_uses.py), so the parts do
not wait for each other in the queue. `just piece-check` keeps one step, cheapest first.
"""

import re

PART = re.compile(r", part \d+ of \d+$")
# Fewer files than this in a part: the build each part starts with costs more than it saves.
FILES_A_PART = 20
TESTS = "frontend test files"


def together(what: str) -> str:
    """The name the steps that run side by side share; "" for a step that runs alone."""
    return TESTS if TESTS in what and PART.search(what) else ""


def in_parts(steps, slots: int):
    """`steps` [(what, folder, command)] with the selected frontend test files dealt into
    up to `slots` parts, each file once, the flags kept; every other step as it is."""
    out = []
    for what, folder, command in steps:
        files = [w for w in command if w.endswith("_test.dart")]
        count = min(slots, len(files) // FILES_A_PART)
        if TESTS not in what or count < 2:
            out.append((what, folder, command))
            continue
        flags = [w for w in command if not w.endswith("_test.dart")]
        tail = what.split(" ", 1)[1]
        for number in range(count):
            mine = files[number::count]
            named = f"{len(mine)} {tail}, part {number + 1} of {count}"
            out.append((named, folder, [*flags, *mine]))
    return out


def ordered(steps, fast, cost):
    """The fast steps cheapest first, then the parts (and all the frontend tests, when
    the change cannot be mapped), then the rest cheapest first."""

    def first(step) -> bool:
        return bool(together(step[0])) or step[0].startswith("all frontend tests")

    def key(step):
        return (not fast(step[2]), not first(step), cost(step))

    return sorted(steps, key=key)
