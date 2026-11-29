"""The commit gate's guardrail block (tool/guardrail_reach.py): a commit runs the guardrail
tests that can see what it changes, side by side, and says plainly when they are too slow.

Run with: python3 -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
import guardrail_reach

TESTS = ".claude/guardrails/tests"


def names(tests: list[str]) -> list[str]:
    return [Path(t).name for t in tests]


class Repo(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name).resolve()
        self.addCleanup(self.tmp.cleanup)
        self.put("tool/a.py", "VALUE = 1\n")
        self.put("tool/b.py", "import a\n")
        self.put("tool/c.py", "from b import a\n")
        self.put(f"{TESTS}/test_a.py", "import a\n")
        self.put(f"{TESTS}/test_b.py", "import b\n")
        self.put(f"{TESTS}/test_c.py", "import c\n")
        self.put(f"{TESTS}/test_other.py", "import os\n")
        self.put(".claude/hooks/lib/gate.sh", "gate_route() { :; }\n")
        self.put(".claude/hooks/test_gate.sh", 'source "$HOOKS/lib/gate.sh"\n')
        self.put(".claude/agents/reviewer.md", "a reviewer\n")
        self.put(
            f"{TESTS}/test_agents.py",
            'AGENTS = ROOT / ".claude" / "agents"\nGONE = "tool/gone.py"\n',
        )
        self.put("tool/lonely.py", "print(1)\n")
        subprocess.run(["git", "init", "-q", str(self.root)], check=True)
        subprocess.run(["git", "-C", str(self.root), "add", "-A"], check=True)

    def put(self, name: str, text: str) -> None:
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

    def reach(self, *changed: str) -> tuple[list[str], str]:
        return guardrail_reach.reach(self.root, list(changed))


class WhichTests(Repo):
    def test_a_tool_runs_the_tests_that_use_it_and_one_step_further_never_the_rest(
        self,
    ):
        tests, why = self.reach("tool/a.py")
        self.assertEqual(why, "")
        self.assertEqual(names(tests), ["test_a.py", "test_b.py"])

    def test_a_hook_runs_the_shell_test_that_sources_it(self):
        tests, why = self.reach(".claude/hooks/lib/gate.sh")
        self.assertEqual((names(tests), why), (["test_gate.sh"], ""))

    def test_an_edited_test_file_runs_itself(self):
        tests, why = self.reach(f"{TESTS}/test_other.py")
        self.assertEqual((names(tests), why), (["test_other.py"], ""))

    def test_a_file_no_test_names_runs_every_test_and_says_which(self):
        tests, why = self.reach("tool/lonely.py")
        self.assertEqual(len(tests), 6)
        self.assertIn("tool/lonely.py", why)

    def test_a_deleted_file_runs_the_tests_that_named_it(self):
        tests, why = self.reach("tool/gone.py")
        self.assertEqual((names(tests), why), (["test_agents.py"], ""))

    def test_a_file_that_is_not_code_is_seen_through_the_folder_a_test_reads(self):
        tests, why = self.reach(".claude/agents/reviewer.md")
        self.assertEqual((names(tests), why), (["test_agents.py"], ""))

    def test_a_change_of_very_many_files_runs_every_test(self):
        many = [f"tool/n{i}.py" for i in range(guardrail_reach.MANY + 1)]
        tests, why = self.reach(*many)
        self.assertEqual(len(tests), 6)
        self.assertIn("files", why)


class InThisRepo(unittest.TestCase):
    """The cases the gate exists for, on the real tests."""

    def test_a_change_to_the_job_engine_runs_its_tests_not_the_suite(self):
        tests, why = guardrail_reach.reach(REPO, ["tool/jobs.py"])
        every = guardrail_reach.test_files(guardrail_reach.tracked(REPO))
        self.assertEqual(why, "")
        self.assertIn("test_jobs.py", names(tests))
        self.assertLess(len(tests), len(every) / 3)

    def test_a_change_to_the_commit_gate_runs_the_gate_tests(self):
        for hook in (".claude/hooks/lib/gate.sh", ".claude/hooks/git/pre-commit"):
            tests, why = guardrail_reach.reach(REPO, [hook])
            self.assertEqual(why, "", hook)
            self.assertIn("test_gate_routing.sh", names(tests), hook)

    def test_a_change_to_this_runner_runs_its_own_tests(self):
        tests, _ = guardrail_reach.reach(REPO, ["tool/guardrail_reach.py"])
        self.assertIn("test_guardrail_reach.py", names(tests))


class Running(Repo):
    def run_them(self, within: float = 60.0) -> tuple[int, str, float]:
        tests = guardrail_reach.test_files(guardrail_reach.tracked(self.root))
        tests = [t for t in tests if t.startswith(TESTS)]
        said = io.StringIO()
        started = time.monotonic()
        with contextlib.redirect_stdout(said):
            code = guardrail_reach.run(self.root, tests, within, workers=2)
        return code, said.getvalue(), time.monotonic() - started

    def passing(self, name: str) -> None:
        self.put(
            f"{TESTS}/{name}",
            "import unittest\nclass T(unittest.TestCase):\n    def test_ok(self):\n        pass\n",
        )

    def test_passing_files_pass_and_it_says_how_many_and_the_slowest(self):
        for name in (
            "test_a.py",
            "test_b.py",
            "test_c.py",
            "test_other.py",
            "test_agents.py",
        ):
            self.passing(name)
        code, said, _ = self.run_them()
        self.assertEqual(code, 0, said)
        self.assertIn("5 of 5 test files passed", said)
        self.assertIn("slowest", said)

    def test_a_failing_file_fails_the_run_and_shows_what_it_printed(self):
        for name in ("test_a.py", "test_b.py", "test_c.py", "test_other.py"):
            self.passing(name)
        self.put(
            f"{TESTS}/test_agents.py",
            "import unittest\nclass T(unittest.TestCase):\n"
            "    def test_no(self):\n        self.fail('the agents are wrong')\n",
        )
        code, said, _ = self.run_them()
        self.assertEqual(code, 1)
        self.assertIn("FAILED .claude/guardrails/tests/test_agents.py", said)
        self.assertIn("the agents are wrong", said)

    def test_past_its_time_it_stops_and_says_too_slow_naming_the_file(self):
        for name in ("test_a.py", "test_b.py", "test_c.py", "test_other.py"):
            self.passing(name)
        # the stand-in for a slow test: it never ends by itself
        self.put(f"{TESTS}/test_agents.py", "import time\ntime.sleep(600)\n")
        code, said, took = self.run_them(within=2)
        self.assertNotEqual(code, 0)
        self.assertIn("TOO SLOW", said)
        self.assertIn("test_agents.py", said)
        self.assertLess(took, 30)


if __name__ == "__main__":
    unittest.main()
