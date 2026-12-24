"""How the two heavy workflows ask tool/main_round.py before they skip main's round: only a
clear yes skips a job, and nothing but a push to main is ever asked or kept waiting.

The conditions are worked out from the files' own text, for every answer the first job can
give. Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import ast
import itertools
import re
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool"))
import main_round  # noqa: E402

FOLDER = ROOT / ".github" / "workflows"
HEAVY = ("backend-tests.yml", "flutter-tests.yml")
GATES = {"backend-tests.yml": "backend-checks", "flutter-tests.yml": "widget-tests"}
RESULTS = ("success", "failure", "cancelled", "skipped")


def code_of(name: str) -> str:
    return "\n".join(
        line.split(" #", 1)[0].rstrip()
        for line in (FOLDER / name).read_text().splitlines()
        if not line.lstrip().startswith("#")
    )


def jobs_of(code: str) -> dict[str, str]:
    parts = re.split(r"(?m)^  ([\w-]+):\s*$", code.split("\njobs:\n", 1)[1])
    return dict(zip(parts[1::2], parts[2::2], strict=True))


def condition(job: str) -> str:
    found = re.search(r"(?m)^    if: \$\{\{ (.+) \}\}$", job)
    return found.group(1) if found else ""


def holds(text: str, values: dict[str, object]) -> object:
    """A GitHub condition, worked out: every name in it must be one of `values`."""
    for name in sorted(values, key=len, reverse=True):
        text = text.replace(name, repr(values[name]))
    text = text.replace("&&", " and ").replace("||", " or ")
    return worked_out(
        ast.parse(re.sub(r"!(?!=)", " not ", text).strip(), mode="eval").body
    )


def worked_out(part: ast.expr) -> object:
    match part:
        case ast.Constant(value):
            return value
        case ast.UnaryOp(ast.Not(), inner):
            return not worked_out(inner)
        case ast.BoolOp(ast.And(), parts):
            return all(worked_out(p) for p in parts)
        case ast.BoolOp(ast.Or(), parts):
            return any(worked_out(p) for p in parts)
        case ast.Compare(left, [ast.Eq()], [right]):
            return worked_out(left) == worked_out(right)
        case ast.Compare(left, [ast.NotEq()], [right]):
            return worked_out(left) != worked_out(right)
    raise AssertionError(f"cannot work out {ast.unparse(part)}")


def runs(job: str, result: str, proved: str, cancelled=False) -> object:
    return holds(
        condition(job),
        {
            "always()": True,
            "cancelled()": cancelled,
            "needs.proof.result": result,
            "needs.proof.outputs.proved": proved,
        },
    )


class OnlyAClearYesSkips(unittest.TestCase):
    def test_every_job_waits_for_the_first_and_runs_on_any_other_answer(self):
        for name in HEAVY:
            jobs = jobs_of(code_of(name))
            jobs.pop("proof")
            self.assertGreaterEqual(len(jobs), 3)
            for job, body in jobs.items():
                self.assertRegex(body, r"(?m)^    needs: \[proof[\],]", f"{name} {job}")
                for result in RESULTS:
                    for proved in ("true", "false", ""):
                        with self.subTest(name, job=job, result=result, proved=proved):
                            yes = (result, proved) == ("success", "true")
                            self.assertEqual(runs(body, result, proved), not yes)

    def test_a_round_that_was_cut_off_starts_no_job_and_is_never_green(self):
        """The jobs do not start; the two that gather parts do, and are red."""
        for name in HEAVY:
            jobs = jobs_of(code_of(name))
            jobs.pop("proof")
            gate = jobs.pop(GATES[name])
            for job, body in jobs.items():
                self.assertFalse(runs(body, "cancelled", "", cancelled=True), job)
            self.assertTrue(runs(gate, "cancelled", "", cancelled=True))
            for part in re.findall(r"needs\.([\w-]+)\.result \}\}", gate):
                self.assertIn(part, jobs)
            self.assertIn('= "success" ]', gate)


class TheFirstJob(unittest.TestCase):
    def test_it_runs_on_the_first_try_of_a_push_to_main_alone(self):
        for name in HEAVY:
            asked = condition(jobs_of(code_of(name))["proof"])
            for event, ref, attempt in itertools.product(
                ("push", "pull_request", "workflow_dispatch", "schedule"),
                ("refs/heads/main", "refs/heads/release/1-2", "refs/heads/spec/x"),
                (1, 2),
            ):
                with self.subTest(name, event=event, ref=ref, attempt=attempt):
                    self.assertEqual(
                        holds(
                            asked,
                            {
                                "github.event_name": event,
                                "github.ref": ref,
                                "github.run_attempt": attempt,
                            },
                        ),
                        (event, ref, attempt) == ("push", "refs/heads/main", 1),
                    )

    def test_it_only_reads_and_its_actions_cannot_move(self):
        for name in HEAVY:
            job = jobs_of(code_of(name))["proof"]
            rights = re.search(r"(?m)^    permissions:\n((?:      .+\n)+)", job)
            assert rights, f"{name}: the first job names no rights"
            self.assertEqual(
                {line.split(":")[1].strip() for line in rights.group(1).splitlines()},
                {"read"},
            )
            self.assertNotIn("secrets.", job)
            for used in re.findall(r"uses: (\S+)", job):
                self.assertRegex(used, r"@[0-9a-f]{40}$")
            self.assertIn("persist-credentials: false", job)
            self.assertIn("fetch-depth: 0", job)

    def test_it_asks_about_its_own_workflow_and_hands_on_the_tools_own_word(self):
        for name in HEAVY:
            job = jobs_of(code_of(name))["proof"]
            self.assertIn(f"run: uv run tool/main_round.py {name}\n", job)
            self.assertRegex(job, rf"(?m)^    name: \w+ {main_round.FIRST_JOB}$")
            self.assertIn("proved: ${{ steps.ask.outputs.proved }}", job)
            self.assertRegex(job, r"(?m)^ +id: ask$")
            # its own trouble costs a full round, and is not "main is red"
            self.assertRegex(job, r"(?m)^    continue-on-error: true$")
            self.assertRegex(job, r"(?m)^    timeout-minutes: [1-5]$")


class TheRedRound(unittest.TestCase):
    def test_the_watcher_turns_the_skipping_off_even_when_its_other_step_fails(self):
        code = code_of("main-red.yml")
        step = code.split("- name: Stop skipping main's round after a red one", 1)[1]
        self.assertIn("if: ${{ !cancelled() }}", step)
        self.assertIn("run: uv run tool/main_round.py --red", step)


class TheAndroidFile(unittest.TestCase):
    """The published app is what this run built from main's own commit, signature checked."""

    def test_nothing_from_another_run_can_reach_the_publishing_job(self):
        code = code_of("android-download.yml")
        self.assertNotRegex(code, r"(?m)^\s+(run-id|github-token|repository|ref):")
        self.assertNotIn("workflow_run", code)
        self.assertEqual(code.count("name: android-apk"), 2)  # handed on, taken

    def test_the_signature_is_checked_before_the_file_is_handed_on(self):
        build = jobs_of(code_of("android-download.yml"))["build"]
        order = [
            build.index("tool/build_android.sh"),
            build.index("tool/apk_signed_by_release_key.sh"),
            build.index("actions/upload-artifact"),
        ]
        self.assertEqual(order, sorted(order))


if __name__ == "__main__":
    unittest.main()
