#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""`just models [model...]`: the TLA+ model checks of docs/dev/models/, each model's own
run script in turn (night2 has none: its Night2.cfg is checked as its README says).

Each run script prints `== <run> (<s>s): <verdict>` as each of its runs ends, and an
`UNEXPECTED` verdict when one ends otherwise than recorded: a job hears that line as it
is printed (tool/job_run.py), so a helper asking learns of it before the rest have run.
Exit 1 when any model ended otherwise than recorded, 2 when TLA2TOOLS is not set.

usage: tool/models.py [night2 phone/day phone/night phone/seat phone/lobby]
"""

import os
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MODELS = ROOT / "docs" / "dev" / "models"


def runs() -> dict[str, list[str]]:
    """{model: the command that checks it}, from the folders: a model is a folder with a
    `run*.sh` (never `rerun.sh`, which repeats one run), or night2's one configuration."""
    found = {}
    for script in sorted(MODELS.rglob("run*.sh")):
        if script.name != "rerun.sh":
            found[str(script.parent.relative_to(MODELS))] = ["sh", str(script)]
    jar = os.environ.get("TLA2TOOLS", "")
    found["night2"] = [
        *("java", "-XX:+UseParallelGC", "-cp", jar, "tlc2.TLC", "-noGenerateSpecTE"),
        *("-workers", "3", "-config", "Night2.cfg", "Night2.tla"),
    ]
    return found


def main(argv: list[str]) -> int:
    every = runs()
    names = argv or list(every)
    unknown = [n for n in names if n not in every]
    if unknown:
        print(f"models: no model {', '.join(unknown)}; there are: {', '.join(every)}")
        return 2
    if not os.environ.get("TLA2TOOLS"):
        print(
            "models: set TLA2TOOLS to the path of tla2tools.jar (not in the repository)."
        )
        return 2
    bad = []
    for name in names:
        print(f"== {name}: checking", flush=True)
        began = time.monotonic()
        done = subprocess.run(every[name], cwd=MODELS / name)
        verdict = "ok" if done.returncode == 0 else "UNEXPECTED (see above)"
        print(f"== {name} ({time.monotonic() - began:.0f}s): {verdict}", flush=True)
        if done.returncode:
            bad.append(name)
    print(f"models: {len(names) - len(bad)} of {len(names)} ended as recorded.")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
