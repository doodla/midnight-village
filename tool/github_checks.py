#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""What GitHub requires before a merge, read from the workflow files and the ruleset, so
the list cannot drift; and which of it has passed on a commit (`check_state`).

    tool/github_checks.py            the required checks and the `just` recipes each runs

A check is required when `docs/dev/main-ruleset.json` names it. Each is a job of a
workflow (a matrix job once for each value; a job that `needs` others also holds what
they run). The recipes a job runs are its steps that start with `just` (setup recipes,
and steps that run only after a failure, are not checks).

No YAML library: the workflows are plain enough to read by indentation
(`guardrails/tests/test_workflows.py` reads them the same way).
"""

import json
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ACTIONS_APP = "github-actions"  # a check posted any other way is not believed
RULESET = "docs/dev/main-ruleset.json"
# Recipes that prepare a job and prove nothing.
SETUP = re.compile(r"^(install|.*-setup)$")
# A shell word that ends a recipe's arguments.
SHELL_END = re.compile(r"^(\||\|\||&&|;|>|>>|\d?>.*|2>&1|#.*)$")


@dataclass
class Check:
    name: str
    recipes: list[tuple[str, tuple[str, ...]]] = field(default_factory=list)


def jobs_of(text: str) -> dict[str, str]:
    """{job id: its text}: the blocks one level under the top-level `jobs:`."""
    found = re.search(r"^jobs:\s*\n", text, re.M)
    body = text[found.end() :] if found else ""
    parts = re.split(r"^  ([A-Za-z0-9_-]+):\s*$", body, flags=re.M)
    return {parts[i]: parts[i + 1] for i in range(1, len(parts) - 1, 2)}


def matrix_of(text: str) -> tuple[str, list[str]] | None:
    _, matrix, values = text.partition("\n      matrix:\n")
    found = re.search(r"^\s+(\w+):\s*\[(.*?)\]\s*$", values, re.M)
    if not (matrix and found):
        return None
    return found.group(1), [v.strip() for v in found.group(2).split(",")]


def steps_of(text: str) -> list[str]:
    """The steps of a job, each its own text."""
    body = text.split("\n    steps:", 1)[-1] if "\n    steps:" in text else ""
    return list(re.split(r"^      - ", body, flags=re.M)[1:])


def folder_of(text: str) -> str:
    found = re.search(r"^\s+working-directory:\s*(\S+)", text, re.M)
    return found.group(1) if found else "."


def recipes_of(job: str, values: dict[str, str]) -> list[tuple[str, tuple[str, ...]]]:
    """The `just` recipes a job's steps run, with their arguments, when it runs on a pull
    request and nothing has failed yet. The recipe `test` in the frontend folder is the
    frontend's own, so it is named `flutter-test`."""
    found = []
    folder_of(job)
    for step in steps_of(job):
        condition = re.search(r"^\s+if:\s*(.+)$", step, re.M)
        if condition and re.search(r"failure\(\)|always\(\)", condition.group(1)):
            continue  # runs after a failure, for the pictures: not a check
        for line in step.splitlines():
            code = line.split("#", 1)[0].strip()
            code = re.sub(r"^(run:\s*)?\|?\s*", "", code)
            if not code.startswith("just "):
                continue
            for key, value in values.items():
                code = re.sub(r"\$\{\{\s*matrix\." + key + r"\s*\}\}", value, code)
            words = []
            for word in code.split()[1:]:
                if SHELL_END.match(word):
                    break
                words.append(word)
            if not words or SETUP.match(words[0]):
                continue
            found.append((words[0], tuple(words[1:])))
    return found


def job_name(text: str) -> str:
    found = re.search(r"^    name:\s*(.+?)\s*$", text, re.M)
    return found.group(1) if found else ""


def required_names(root: Path = ROOT) -> list[str]:
    ruleset = json.loads((root / RULESET).read_text())
    for rule in ruleset["rules"]:
        if rule["type"] == "required_status_checks":
            return [c["context"] for c in rule["parameters"]["required_status_checks"]]
    return []


def check_state(runs: list[dict], required: list[str]) -> tuple[list[str], list[str]]:
    """(failed, not done) of the required checks, from the commit's check runs. Only runs
    of GitHub Actions count, and of each name the newest (a re-run replaces a failure)."""
    newest: dict[str, dict] = {}
    for run in runs:
        if (run.get("app") or {}).get("slug") != ACTIONS_APP:
            continue
        name = run.get("name", "")
        if name not in newest or run.get("id", 0) > newest[name].get("id", 0):
            newest[name] = run
    failed, waiting = [], []
    for name in required:
        run = newest.get(name)
        if not run or run.get("status") != "completed":
            waiting.append(name)
        elif run.get("conclusion") != "success":
            failed.append(f"{name} ({run.get('conclusion')})")
    return failed, waiting


def required_checks(root: Path = ROOT) -> list[Check]:
    """The required checks, in the ruleset's order, each with what it runs."""
    by_name: dict[str, Check] = {}
    for workflow in sorted((root / ".github" / "workflows").glob("*.yml")):
        jobs = jobs_of(workflow.read_text())
        needed = {}  # a job -> the jobs it needs
        for job_id, text in jobs.items():
            needs = re.search(r"^    needs:\s*\[([^\]]*)\]", text, re.M)
            needed[job_id] = (
                [n.strip() for n in needs.group(1).split(",")] if needs else []
            )
        parts = {part for needs in needed.values() for part in needs}

        def expansions(job_id: str, jobs: dict = jobs):
            """(check name, recipes) for each value of the job's matrix, once if none."""
            text = jobs[job_id]
            matrix = matrix_of(text)
            for values in [{matrix[0]: v} for v in matrix[1]] if matrix else [{}]:
                name = job_name(text)
                for key, v in values.items():
                    name = re.sub(r"\$\{\{\s*matrix\." + key + r"\s*\}\}", v, name)
                yield name, recipes_of(text, values)

        for job_id in jobs:
            if job_id in parts:
                continue  # a part of another job's check
            if matrix_of(jobs[job_id]):
                # one check for each value of a matrix named by it ("Screens strict at 360")
                for name, recipes in expansions(job_id):
                    by_name[name] = Check(name, recipes)
                continue
            check = Check(job_name(jobs[job_id]), recipes_of(jobs[job_id], {}))
            for part in needed[job_id]:
                for _, recipes in expansions(part):
                    check.recipes += recipes
            by_name[check.name] = check
    return [by_name[n] for n in required_names(root) if n in by_name]


def main(argv: list[str]) -> int:
    for check in required_checks():
        print(check.name)
        for name, args in check.recipes:
            print("   just", name, *args)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
