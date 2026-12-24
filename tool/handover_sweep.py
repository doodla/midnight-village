#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""The screen sweep of a hand-over (tool/handover.py): the states whose pictures the change
altered, held to the sweep's rules (frontend/test/screen_cases/sweep_run.dart) here, before
GitHub's whole sweep. It runs after the pictures, which say what changed.

- At most MOST states, about 5 s each: those main has not, then the changed ones, spread
  over the screens. The hand-over file says how many are left to GitHub.
- The kit's pages (`c-`) are not in the sweep. A state drawn at a larger text size is not
  either, but its twin is, at every size, and is swept in its place.
- Pictures that failed are no list of what changed, and no test under these names is no
  pass: both fail the step.
"""

import json
import re
import subprocess
import sys
from itertools import zip_longest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MOST = 25
# How the catalogue names a state drawn at a larger text size.
LARGER = r"-(?:text-|x)[\d.]+"


def altered(shots: dict) -> list[str]:
    """The states the sweep has whose pictures are new or changed, the new ones first."""
    twins = [
        re.sub(f"{LARGER}$", "", s)
        for s in [*shots["new"], *shots["changed"]]
        if not s.startswith("c-")
    ]
    return list(dict.fromkeys(twins))


def chosen(shots: dict) -> list[str]:
    """At most MOST of them: the new, then the changed, one of each screen in turn."""
    out = []
    every = altered(shots)
    new = altered({**shots, "changed": []})
    for part in (new, [s for s in every if s not in new]):
        screens: dict[str, list[str]] = {}
        for state in part:
            screens.setdefault(state.split("-")[0], []).append(state)
        out += [s for turn in zip_longest(*screens.values()) for s in turn if s]
    return out[:MOST]


def command(states: list[str]) -> list[str]:
    names = "|".join(map(re.escape, states))
    return [
        "flutter",
        "test",
        "test/screen_cases/sweep_all.dart",
        "--reporter",
        "failures-only",
        "--name",
        f"^({names})({LARGER})?( at rest| held .*)?$",
    ]


def main(argv: list[str]) -> int:
    try:
        shots = json.loads(Path(argv[0]).read_text())
    except OSError, ValueError, IndexError:
        print("Failed: the pictures did not say which states changed", file=sys.stderr)
        return 1
    if shots["missing"]:
        print("Failed: some states were not drawn, so not swept", file=sys.stderr)
        return 1
    states = chosen(shots)
    if not states:
        print("no state of the sweep looks different")
        return 0
    print(f"{len(states)} of {len(altered(shots))}: {', '.join(states)}", flush=True)
    done = subprocess.run(command(states), cwd=ROOT / "frontend").returncode
    if done == 79:
        print("Failed: the sweep has no test under these names", file=sys.stderr)
    return done


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
