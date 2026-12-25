"""A draft pull request runs only the fast checks; marked ready, it runs them all.

GitHub counts a SKIPPED required check as passed, so a job that is left out on a draft must
not be there under its required name: its name ends with github_checks.NOT_ON_A_DRAFT, or it
is a check that sums up, which always runs and is red. Names and conditions are worked out
from the workflow files for every name the rulesets require: a check added later is held to
the same.

Run with: uv run --no-project python .claude/guardrails/tests/test_drafts.py
"""

import json
import re
import subprocess
import sys
import unittest
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import github_checks as gh  # noqa: E402
import live_proof  # noqa: E402
from release_repo import UNFILLED, names_when_skipped  # noqa: E402
from test_main_round_wiring import code_of, condition, holds  # noqa: E402

FOLDER = ROOT / ".github" / "workflows"
RULESETS = ("docs/dev/main-ruleset.json", "docs/dev/rulesets/spec-branches.json")
FAST = {"Analyze and Format", "PR description"}
SUMS = {"Backend Checks", "Widget Tests"}
PULLS = [
    w.name for w in sorted(FOLDER.glob("*.yml")) if "\n  pull_request:" in w.read_text()
]

# (event, the branch, github.event.pull_request.draft: empty when there is no pull request)
DRAFT = ("pull_request", "refs/pull/1/merge", True)
READY = ("pull_request", "refs/pull/1/merge", False)
NO_PULL = [
    ("push", "refs/heads/main", ""),
    ("push", "refs/heads/release/1-2", ""),
    ("push", "refs/heads/spec/x", ""),
    ("workflow_dispatch", "refs/heads/any", ""),
]
# The only conditions a job of the wall may have, off a draft: what they were before drafts.
PROVED = "(needs.proof.result != 'success' || needs.proof.outputs.proved != 'true')"
BEFORE = {"", f"!cancelled() && {PROVED}", f"always() && {PROVED}"}
NOT_A_DRAFT = "!github.event.pull_request.draft && "
# The only recipe a step of the wall runs under a condition of its own, by the step's name:
# it draws what is already red, and proves nothing. `!cancelled()` leaves nothing out.
UNDER_A_CONDITION = {
    "Generate golden diff report": "failure() && steps.golden-tests.outcome == 'failure'"
}
# How a step of the wall calls a recipe, and the only thing it may tell pytest beside it.
ONE_RECIPE = r"\Ajust [\w-]+( (\w+|\$\{\{ matrix\.\w+ \}\}))*\Z"
ADDOPTS = "PYTEST_ADDOPTS: --junitxml=build/junit.xml"


def required() -> set[str]:
    names: set[str] = set()
    for path in RULESETS:
        for rule in json.loads((ROOT / path).read_text())["rules"]:
            if rule["type"] == "required_status_checks":
                listed = rule["parameters"]["required_status_checks"]
                names |= {check["context"] for check in listed}
    return names


def filled(name: str, draft: object) -> str:
    """The name GitHub gives a job it runs."""
    return re.sub(
        r"\$\{\{ (.+?) \}\}",
        lambda m: str(holds(m[1], {gh.IF_DRAFT: draft}) or ""),
        name.strip("\"'"),
    )


def shown(event: tuple[str, str, object]) -> list[tuple[str, str, bool]]:
    """(workflow, name, whether it runs) of every job, for one event of the wall."""
    kind, ref, draft = event
    found = []
    for workflow in PULLS:
        for job_id, text in gh.jobs_of(code_of(workflow)).items():
            if job_id == "proof":
                continue
            values = {
                "always()": True,
                "cancelled()": False,
                "needs.proof.result": "success" if ref.endswith("/main") else "skipped",
                "needs.proof.outputs.proved": "false" if ref.endswith("/main") else "",
                "github.event_name": kind,
                "github.ref": ref,
                gh.IF_DRAFT: draft,
            }
            asked = condition(text)
            assert asked or "\n    if:" not in f"\n{text}", f"{job_id}: unread `if:`"
            runs = bool(holds(asked, values)) if asked else True
            (name,) = re.findall(r"(?m)^    name: (.+)$", text)
            matrix = gh.matrix_of(text)
            for value in matrix[1] if matrix else [""]:
                one = re.sub(r"\$\{\{ matrix\.\w+ \}\}", value, name)
                found.append((workflow, filled(one, draft), runs))
    return found


def sums() -> list[tuple[str, str]]:
    """(name, its text) of the checks that sum up other jobs."""
    found = []
    for workflow in PULLS:
        for text in gh.jobs_of(code_of(workflow)).values():
            if condition(text).startswith("always()"):
                found.append((gh.job_name(text), text))
    return found


class OnADraft(unittest.TestCase):
    def test_no_required_check_is_there_skipped(self):
        """THE rule: skipped is passed, so skipped under a required name opens the wall."""
        for workflow, name, runs in shown(DRAFT):
            if name in required():
                self.assertTrue(
                    runs, f"{workflow}: a draft skips {name}: GitHub says passed"
                )

    def test_only_the_fast_checks_and_the_sums_are_there(self):
        there = {name for _, name, _ in shown(DRAFT)} & required()
        self.assertEqual(there, FAST | SUMS)
        self.assertEqual({name for name, _ in sums()}, SUMS)

    def test_a_sum_is_red_first_of_all_and_says_why(self):
        for name, text in sums():
            with self.subTest(name):
                steps = gh.steps_of(text)
                first = steps[0]
                self.assertIn(f'name: "{gh.DRAFT_STEP}"\n', first)
                (asked,) = re.findall(r"(?m)^ +if: \$\{\{ (.+) \}\}$", first)
                for draft in (True, False, ""):
                    self.assertIs(
                        bool(holds(asked, {gh.IF_DRAFT: draft})), draft is True
                    )
                script = first.split("run: |\n", 1)[1]
                done = subprocess.run(
                    ["bash", "-e", "-c", script], capture_output=True, text=True
                )
                self.assertEqual(done.returncode, 1)
                self.assertTrue(done.stdout.startswith(f"::error::{gh.DRAFT_STEP}"))
                self.assertNotIn("continue-on-error", "".join(steps))
                self.assertNotRegex("".join(steps[1:]), r"(?m)^ +if:")

    def test_the_fast_checks_run_and_nothing_slow(self):
        ran: list[str] = []
        for workflow in PULLS:
            for text in gh.jobs_of(code_of(workflow)).values():
                if NOT_A_DRAFT not in condition(text):
                    ran += [recipe for recipe, _ in gh.recipes_of(text, {})]
        self.assertEqual(
            sorted(ran),
            [
                *("analyze", "check", "description-check", "flutter-format-check"),
                *("gen-check", "test-privacy-wide"),
            ],
        )


class OffADraft(unittest.TestCase):
    def test_every_required_check_is_there_under_its_name_and_runs(self):
        for event in (READY, *NO_PULL):
            with self.subTest(event):
                runs = [name for _, name, runs in shown(event) if runs]
                once = {n for n, times in Counter(runs).items() if times == 1}
                self.assertEqual(required() - once, set())
                self.assertEqual(len(runs), len(shown(event)))
                self.assertFalse([n for n in runs if "draft" in n or "$" in n])

    def test_no_job_has_a_condition_more_than_before(self):
        """A job left out on a draft carries both marks or neither."""
        for workflow in PULLS:
            for job_id, text in gh.jobs_of(code_of(workflow)).items():
                if job_id == "proof":
                    continue
                with self.subTest(workflow, job=job_id):
                    asked = condition(text)
                    self.assertIn(asked.replace(NOT_A_DRAFT, "", 1), BEFORE)
                    self.assertEqual(NOT_A_DRAFT in asked, gh.NOT_ON_A_DRAFT in text)
                    self.assertNotIn(gh.IF_DRAFT, gh.job_name(text))

    def test_no_step_that_checks_is_left_out_and_no_red_is_forgiven(self):
        """A job can run, and be green, with its check left out."""
        seen = set()
        for workflow in PULLS:
            for job_id, text in gh.jobs_of(code_of(workflow)).items():
                if job_id == "proof":  # its trouble costs main a full round, no more
                    continue
                self.assertNotIn("continue-on-error", text, f"{workflow}: {job_id}")
                for step in gh.steps_of(text):
                    asked = re.findall(r"(?m)^ *[\"']?if[\"']?:(.*)$", step)
                    always = re.sub(r"(?m)^ *[\"']?if[\"']?:.*$", "", step)
                    if not asked or not gh.recipes_of(
                        f"\n    steps:\n      - {always}", {}
                    ):
                        continue
                    name = step.partition("\n")[0].removeprefix("name: ")
                    found = [re.sub(r"^\$\{\{ | \}\}$", "", a.strip()) for a in asked]
                    if found != ["!cancelled()"]:
                        seen.add(name)
                        self.assertEqual(
                            found,
                            [UNDER_A_CONDITION.get(name)],
                            f"{workflow}: {job_id}: this step's check can be left out",
                        )
        self.assertEqual(seen, set(UNDER_A_CONDITION))

    def test_a_step_that_checks_is_one_line_the_recipe_and_nothing_else(self):
        """Nothing beside a recipe can skip it, forgive its red or run less of it."""
        for workflow in PULLS:
            code = code_of(workflow)
            self.assertNotRegex(code, r"\bshell[\"']?:", workflow)
            for line in code.splitlines():
                if "PYTEST_ADDOPTS" in line:
                    self.assertEqual(line.strip(), ADDOPTS, workflow)
            for text in gh.jobs_of(code).values():
                for step in gh.steps_of(text):
                    key = r"(?ms)^ *[\"']?run[\"']?:\s(.*?)(?=^ {8}\S|\Z)"
                    ran = "".join(re.findall(key, step)).rstrip("\n")
                    named = re.findall(r"\bjust\s+(\S+)", ran)
                    if not all(gh.SETUP.match(recipe) for recipe in named):
                        self.assertRegex(ran, ONE_RECIPE, workflow)

    def test_marking_ready_starts_the_round_and_back_to_draft_stops_it(self):
        for workflow in PULLS:
            text = code_of(workflow)
            if gh.IF_DRAFT not in text.replace("pull_request.draft_", ""):
                continue
            (types,) = re.findall(r"(?m)^    types: \[(.+)\]$", text)
            self.assertEqual(
                set(types.split(", ")),
                {"opened", "synchronize", "reopened"}
                | {"ready_for_review", "converted_to_draft"},
                workflow,
            )
            self.assertIn("github.event_name == 'pull_request' ||", text)

    def test_a_sum_passes_only_when_every_part_it_needs_did(self):
        for name, text in sums():
            (needs,) = re.findall(r"(?m)^    needs: \[proof, (.+)\]$", text)
            last = gh.steps_of(text)[-1]
            asked = dict(
                re.findall(r"(?m)^ +(\w+): \$\{\{ needs\.(\S+)\.result \}\}$", last)
            )
            self.assertEqual(sorted(asked.values()), sorted(needs.split(", ")), name)
            script = last.split("run: |\n", 1)[1]
            for bad in (None, *asked):
                ends = {v: "failure" if v == bad else "success" for v in asked}
                done = subprocess.run(
                    ["bash", "-e", "-c", script], env=ends, capture_output=True
                )
                self.assertEqual(done.returncode == 0, bad is None, f"{name}: {bad}")

    def test_the_backends_checks_each_run_once(self):
        ran: list[str] = []
        for text in gh.jobs_of(code_of("backend-tests.yml")).values():
            ran += [recipe for recipe, _ in gh.recipes_of(text, {})]
        self.assertEqual(
            sorted(ran), ["check", "previous-build-check", "test", "test-privacy-wide"]
        )
        (sum_,) = [c for c in gh.required_checks(ROOT) if c.name == "Backend Checks"]
        self.assertEqual(sorted(r for r, _ in sum_.recipes), sorted(ran))


# The rehearsal of 25 Dec 2026, as GitHub's API gave it, without the tries of other ways: the
# six drafts' runs were alike, and three full rounds were cut off by a newer push. The step
# that is red on a draft alone came later.
ALWAYS = {"Rehearsal proof": "skipped", "Rehearsal B sum": "failure"}
A_DRAFTS = ALWAYS | {
    "Rehearsal fast": "success",
    f"Rehearsal A needs{UNFILLED}": "skipped",
    f"Rehearsal A matrix ${{{{ matrix.width }}}}{UNFILLED}": "skipped",
    f"Rehearsal W waiting{UNFILLED}": "skipped",
    "Rehearsal B part ${{ matrix.part }} of 2": "skipped",
}
CUT_OFF = [
    ALWAYS
    | dict(zip(names, ended, strict=True))
    | {f"Rehearsal W waiting{UNFILLED}": "cancelled"}
    for names in [
        [f"Rehearsal {n}" for n in ("fast", "A needs", "A matrix 360", "A matrix 390")]
        + [f"Rehearsal B part {n} of 2" for n in (1, 2)]
    ]
    for ended in (
        ["success"] * 4 + ["cancelled"] * 2,
        ["cancelled", "cancelled", "success"] + ["cancelled"] * 3,
        ["cancelled"] * 6,
    )
]
# Main's skipped rounds at c4b22e54c and 0587ceef6 (alike), before a draft had names.
SKIPPED_ON_MAIN = {
    "backend-tests.yml": {"Backend checks and tests", "Backend privacy cases"}
    | {"Backend Checks"},
    "flutter-tests.yml": {
        *("Release has no debug toolbar", "Golden Tests", "Analyze and Format"),
        *("Web page smoke", "End-to-end Harness", "Android build", "Integration Tests"),
        *("Screens strict at ${{ matrix.width }}", "Widget Tests"),
        "Widget Tests part ${{ matrix.part }} of 5",
    },
}


class AsGitHubRecordedIt(unittest.TestCase):
    RUN = {
        "event": "pull_request",
        "status": "completed",
        "conclusion": "failure",
        "run_attempt": 1,
    }

    def jobs(self, recorded: dict[str, str], step: str) -> list[dict]:
        steps = [{"name": gh.DRAFT_STEP, "conclusion": step}]
        return [
            {"name": n, "conclusion": c, "steps": steps if n.endswith("sum") else []}
            for n, c in recorded.items()
        ]

    def test_a_drafts_run_is_told_for_certain(self):
        self.assertTrue(live_proof.drafts(self.RUN, self.jobs(A_DRAFTS, "failure")))
        self.assertFalse(live_proof.drafts(self.RUN, self.jobs(A_DRAFTS, "skipped")))

    def test_nothing_but_a_pull_requests_first_ended_try_is_a_drafts(self):
        jobs = self.jobs(A_DRAFTS, "failure")
        for field, value, told in (
            ("conclusion", "cancelled", True),
            ("conclusion", "success", False),
            ("conclusion", "timed_out", False),
            ("conclusion", None, False),
            ("status", "in_progress", False),
            ("status", None, False),
            ("event", "push", False),
            ("event", "workflow_dispatch", False),
            ("run_attempt", 2, False),
            ("run_attempt", None, False),
        ):
            with self.subTest(field, value=value):
                run = self.RUN | {field: value}
                self.assertIs(live_proof.drafts(run, jobs), told)

    def test_a_round_that_was_cut_off_is_never_taken_for_a_drafts(self):
        for recorded in CUT_OFF:
            for step in ("skipped", "failure"):  # by its names alone, too
                self.assertFalse(live_proof.drafts(self.RUN, self.jobs(recorded, step)))

    def test_mains_skipped_round_has_these_names_but_for_the_drafts_part(self):
        """What the tests of main's round are answered with (release_repo.py)."""
        for workflow, before in SKIPPED_ON_MAIN.items():
            now = names_when_skipped(f".github/workflows/{workflow}")
            plain = {name.replace(UNFILLED, "") for name in now}
            renamed = {"Backend checks and tests": "Backend tests"}
            want = {renamed.get(name, name) for name in before}
            if workflow == "backend-tests.yml":
                want.add("Backend lint, format and types")
            self.assertEqual(plain, want)


if __name__ == "__main__":
    unittest.main()
