"""`just prove-guards`: a catch is a named test failing an assertion, never a crash; the list
only shrinks against main; a guard is proved by a run that saw it fail.

The three bogus breaks of the review of 28 November 2026 (scripts/fake_breaks.py) are the
first cases: each was counted as a kill, each is "broken" now.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import io
import shutil
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from dataclasses import replace
from pathlib import Path
from typing import Any
from unittest import mock

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))

import breaks_rules  # noqa: E402
import breaks_verdict as v  # noqa: E402
import prove_guards as pg  # noqa: E402
from breaks_kit import Break, Edit  # noqa: E402

KILLER = "backend/tests/privacy/test_two_deals.py"


def junit(classname, kind, message):
    return (
        f'<testsuites><testsuite><testcase classname="{classname}" name="test_x">'
        f'<{kind} message="{message}">...</{kind}></testcase></testsuite></testsuites>'
    )


class ACatchIsAFailedAssertion(unittest.TestCase):
    def test_a_named_killer_failing_an_assertion_kills(self):
        status, failed, _ = v.backend(
            1,
            junit(
                "tests.privacy.test_two_deals",
                "failure",
                "AssertionError: seat 1 learns",
            ),
            [KILLER],
        )
        self.assertEqual((status, failed), ("killed", {KILLER}))

    def test_x1_an_import_error_inside_the_code_under_test_is_broken(self):
        status, _, why = v.backend(
            1,
            junit(
                "tests.privacy.test_two_deals",
                "failure",
                "ModuleNotFoundError: No module named 'apps.onuw.no_such_module_xyz'",
            ),
            [KILLER],
        )
        self.assertEqual(status, "broken")
        self.assertIn("crashed", why)

    def test_x2_a_command_that_cannot_run_is_broken(self):
        out = "ModuleNotFoundError: No module named 'no_such_module_xyz'"
        self.assertEqual(
            v.command(1, out, "<- needs its line", "tool/x.py")[0], "broken"
        )
        self.assertEqual(v.command(1, out, "", "tool/x.py")[0], "broken")
        self.assertEqual(
            v.command(1, "a <- needs its line", "<- needs its line", "tool/x.py")[0],
            "killed",
        )

    def test_x3_a_guardrail_that_errors_is_broken(self):
        out = "ERROR: test_a (test_file_sizes.Sizes.test_a)\n\nFAILED (errors=10)\n"
        self.assertEqual(
            v.guardrails(1, out, ".claude/guardrails/tests/test_file_sizes.py")[0],
            "broken",
        )
        good = "FAIL: test_a (test_file_sizes.Sizes.test_a)\n\nFAILED (failures=1)\n"
        self.assertEqual(
            v.guardrails(1, good, ".claude/guardrails/tests/test_file_sizes.py")[0],
            "killed",
        )

    def test_an_error_a_collection_failure_or_another_files_failure_is_broken(self):
        self.assertEqual(
            v.backend(1, junit("tests.privacy.test_two_deals", "error", "x"), [KILLER])[
                0
            ],
            "broken",
        )
        self.assertEqual(v.backend(2, None, [KILLER])[0], "broken")
        other = junit("tests.onuw.test_other", "failure", "AssertionError: x")
        self.assertEqual(v.backend(1, other, [KILLER])[0], "broken")

    def test_flutter_must_fail_an_expectation_and_build(self):
        self.assertEqual(
            v.flutter(1, "Error: Could not resolve the package", "f")[0], "broken"
        )
        self.assertEqual(v.flutter(1, "Some tests failed.", "f")[0], "broken")
        self.assertEqual(v.flutter(1, "Expected: <1>\n Actual: <2>", "f")[0], "killed")

    def test_a_flutter_break_that_names_its_line_dies_only_on_it(self):
        said = "Expected: empty\n Actual: ['at rest a face is up: ...']"
        self.assertEqual(v.flutter(1, said, "f", "at rest a face is up")[0], "killed")
        other = "Expected: empty\n Actual: ['takes a finger at 58x19']"
        self.assertEqual(v.flutter(1, other, "f", "at rest a face is up")[0], "broken")

    def test_a_named_line_flutter_wrapped_still_kills(self):
        said = "Expected: empty\n Actual: ['OwnNightCard: held, the card shows no\nface. Fix']"
        self.assertEqual(
            v.flutter(1, said, "f", "held, the card shows no face")[0], "killed"
        )

    def test_a_pass_is_a_survivor(self):
        self.assertEqual(v.backend(0, None, [KILLER])[0], "survived")

    def test_the_runner_hands_a_flutter_break_its_named_line(self):
        m = Break(
            name="x",
            promise="the-wall",
            why="x",
            edits=(),
            tests=("frontend/test/x_test.dart",),
            expect="at rest a face is up",
        )
        other = "Expected: empty\n Actual: ['takes a finger at 58x19']"
        self.assertEqual(pg.judge(m, 1, other, "f", Path("."))[0], "broken")


class AKillIsThePromisesOwnAssertion(unittest.TestCase):
    """Round 2 of the review: X4 (no leak; every unlocked vote refused) was counted as a
    privacy kill, because every scripted move of the two-deal test was an assert."""

    X4 = junit(
        "tests.privacy.test_two_deals",
        "failure",
        "tests.privacy.two_deals.ScriptError: the script could not play: POST"
        " /onuw/games/{game_id}/vote/ as Seat0: 400 lock must be true or false",
    )

    def test_x4_a_script_that_cannot_play_is_broken_not_killed(self):
        status, _, why = v.backend(1, self.X4, [KILLER], "learns")
        self.assertEqual(status, "broken")
        self.assertIn("the script could not play", why)
        self.assertEqual(v.backend(1, self.X4, [KILLER])[0], "broken")  # even unnamed

    def test_an_assertion_that_is_not_the_named_one_is_broken(self):
        setup = junit(
            "tests.privacy.test_two_deals",
            "failure",
            "AssertionError: the games did not differ as the case says",
        )
        status, _, why = v.backend(1, setup, [KILLER], "learns")
        self.assertEqual(status, "broken")
        self.assertIn("not as the break names", why)
        learns = junit(
            "tests.privacy.test_two_deals", "failure", "AssertionError: seat 1 learns"
        )
        self.assertEqual(v.backend(1, learns, [KILLER], "learns")[0], "killed")

    def test_the_bogus_x4_is_recorded_and_must_come_out_broken(self):
        x4 = next(m for m in pg.BREAKS if m.name.startswith("X4_"))
        self.assertTrue(x4.proves_nothing)
        self.assertIsNone(pg.verdict(x4, {"status": "broken"}))
        self.assertIn(
            "must come out broken", pg.verdict(x4, {"status": "killed"}) or ""
        )
        self.assertIn(
            "must come out broken", pg.verdict(x4, {"status": "survived"}) or ""
        )
        ran = [{"name": x4.name, "status": "killed", "failed": {KILLER}}]
        self.assertEqual(pg.proved([x4], ran), set())  # it proves no guard

    def test_a_backend_break_must_name_its_failure(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "backend/tests").mkdir(parents=True)
            (root / "backend/tests/t.py").write_text("")
            loose = Break(
                name="loose",
                promise="atomicity",
                why="w",
                edits=(),
                tests=("backend/tests/t.py",),
            )
            found = breaks_rules.list_problems([loose], [], frozenset(), None, root)
            self.assertIn("names the failure that kills it", found[0])
            for named in (
                replace(loose, expect="learns"),
                replace(loose, tests=("backend/tests/t.py::test_x",)),
            ):
                self.assertEqual(
                    breaks_rules.list_problems([named], [], frozenset(), None, root), []
                )


class TheListOnlyShrinks(unittest.TestCase):
    BEFORE = {"names": ["a", "b"], "survives": ["b"], "debt": ["x.dart"]}

    def test_the_same_list_or_a_shorter_one_passes(self):
        now = {"names": ["a", "b", "c"], "survives": [], "debt": []}
        self.assertEqual(breaks_rules.shrink_problems(now, self.BEFORE, ""), [])

    def test_growth_and_loss_fail_unless_the_description_names_them(self):
        now = {"names": ["a"], "survives": ["a"], "debt": ["x.dart", "y.dart"]}
        found = breaks_rules.shrink_problems(now, self.BEFORE, "")
        self.assertEqual(len(found), 3)
        body = (
            "Guards changed\n- y.dart: moved its rule to a new test, later\n"
            "- a: the tool it guards is being rewritten\n- b: merged into the break a"
        )
        self.assertEqual(breaks_rules.shrink_problems(now, self.BEFORE, body), [])

    def test_only_a_pull_requests_run_fails_for_a_missing_line(self):
        """A pull request's run reads its description; a push to main or a spec branch has
        none (its pull request was read) and a builder's machine has none: those say the
        line, never fail (pull request #332 failed with the line in its description)."""
        now = {"names": ["a"], "survives": ["b"], "debt": ["x.dart"]}
        said = "- b: merged into the break a, which holds the same promise"
        runs = {
            "pull request, line given": (
                {"GITHUB_EVENT_NAME": "pull_request", "PR_BODY": said},
                0,
                0,
            ),
            "pull request, line missing": (
                {"GITHUB_EVENT_NAME": "pull_request", "PR_BODY": ""},
                1,
                0,
            ),
            "push to main": ({"GITHUB_EVENT_NAME": "push", "PR_BODY": ""}, 0, 1),
            "merge queue": ({"GITHUB_EVENT_NAME": "merge_group"}, 0, 1),
            "builder's machine": ({}, 0, 1),
            "builder's machine, line given": ({"PR_BODY": said}, 0, 0),
        }
        for run, (env, failing, reminding) in runs.items():
            with self.subTest(run=run):
                fails, says = breaks_rules.description_rule(now, self.BEFORE, env)
                self.assertEqual((len(fails), len(says)), (failing, reminding))

    def test_a_pull_requests_step_not_given_the_description_fails_and_says_the_fix(
        self,
    ):
        now = {"names": ["a"], "survives": ["b"], "debt": ["x.dart"]}
        fails, says = breaks_rules.description_rule(
            now, self.BEFORE, {"GITHUB_EVENT_NAME": "pull_request"}
        )
        self.assertEqual(says, [])
        self.assertIn("PR_BODY: ${{ github.event.pull_request.body }}", fails[0])

    def test_an_unreadable_base_always_fails_as_itself(self):
        """A tool fault, not a missing line: never only said, never told to add PR_BODY."""
        now = {"names": ["a"], "survives": [], "debt": []}
        broken = {"error": ["boom"]}
        for env in (
            {},
            {"GITHUB_EVENT_NAME": "push"},
            {"GITHUB_EVENT_NAME": "pull_request"},
            {"GITHUB_EVENT_NAME": "pull_request", "PR_BODY": ""},
        ):
            with self.subTest(env=env):
                fails, says = breaks_rules.description_rule(now, broken, env)
                self.assertEqual(
                    (fails, says),
                    (["the base's list of breaks cannot be read: ['boom']"], []),
                )

    def test_what_the_description_must_name_is_listed_by_name(self):
        now = {"names": ["a"], "survives": ["a"], "debt": ["x.dart", "y.dart"]}
        self.assertEqual(
            [name for name, _ in breaks_rules.shrink_moves(now, self.BEFORE)],
            ["y.dart", "a", "b"],
        )
        self.assertEqual(breaks_rules.shrink_moves(now, {"error": ["boom"]}), [])

    def test_the_lists_on_main_are_read_when_they_are_there(self):
        self.assertIsNone(breaks_rules.lists_at(None))


class AGuardIsProvedByARunThatSawItFail(unittest.TestCase):
    def test_naming_a_helper_its_tests_do_not_import_is_refused(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "t.py").write_text("from tests.privacy.two_deals import x\n")
            ok = Break(
                name="ok",
                promise="atomicity",
                why="w",
                edits=(),
                tests=("t.py",),
                guards=("backend/tests/privacy/two_deals.py",),
            )
            bad = Break(
                name="bad",
                promise="atomicity",
                why="w",
                edits=(),
                tests=("t.py",),
                guards=("frontend/test/helpers/finger.dart",),
            )
            self.assertEqual(breaks_rules.helper_problems(ok, root), [])
            self.assertIn(
                "not its command's file", breaks_rules.helper_problems(bad, root)[0]
            )

    def test_a_dart_part_is_read_through_its_library(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            helpers = root / "frontend/test/helpers"
            helpers.mkdir(parents=True)
            (helpers / "rule.dart").write_text("part 'rule_frames.dart';\n")
            (helpers / "rule_frames.dart").write_text("part of 'rule.dart';\n")
            (helpers / "other.dart").write_text("part of 'elsewhere.dart';\n")
            (root / "t_test.dart").write_text(
                "import 'frontend/test/helpers/rule.dart';\n"
            )
            frames = "frontend/test/helpers/rule_frames.dart"
            self.assertTrue(breaks_rules.reads(root, "t_test.dart", frames))
            self.assertFalse(
                breaks_rules.reads(
                    root, "t_test.dart", "frontend/test/helpers/other.dart"
                )
            )

    def test_a_guard_whose_breaks_ran_and_never_failed_in_it_is_unproved(self):
        m = Break(name="m", promise="atomicity", why="w", edits=(), tests=(KILLER,))
        ran = [{"name": "m", "status": "killed", "failed": set()}]
        self.assertEqual(pg.proved([m], ran), set())
        self.assertTrue(pg.unproved([m], {"m"}, set(), {KILLER}))
        self.assertEqual(
            pg.unproved([m], set(), set(), {KILLER}), []
        )  # not run: nothing said

    def test_a_skipped_flutter_break_fails_on_github(self):
        self.assertTrue(pg.can_run("backend"))


class AGuardAnotherGuardAlsoKillsIsListed(unittest.TestCase):
    """`just prove-guards --redundant`: given each break's killers, which guard files could go."""

    def test_a_guard_whose_every_break_another_guard_kills_is_redundant_by_breaks(self):
        table = pg.redundancy(
            {"b1": {"g/a.py", "g/b.py"}, "b2": {"g/a.py", "g/c.py"}, "b3": {"g/c.py"}}
        )
        self.assertEqual(table["g/a.py"][0], "redundant by breaks")
        self.assertEqual(table["g/a.py"][1], {"b1": {"g/b.py"}, "b2": {"g/c.py"}})

    def test_the_sole_killer_of_one_break_is_named_for_it_and_stays(self):
        table = pg.redundancy({"b1": {"g/a.py", "g/b.py"}, "b2": {"g/b.py"}})
        self.assertEqual(table["g/b.py"][0], "sole killer of b2")
        self.assertEqual(table["g/a.py"][0], "redundant by breaks")

    def test_a_long_list_of_sole_breaks_is_cut_to_three_names(self):
        table = pg.redundancy({f"b{n}": {"g/a.py"} for n in range(5)})
        self.assertEqual(table["g/a.py"][0], "sole killer of b0, b1, b2 and 2 more")

    def test_two_guards_that_kill_the_same_break_are_each_redundant_alone(self):
        table = pg.redundancy({"b1": {"g/a.py", "g/b.py"}})
        self.assertEqual(
            {g: v for g, (v, _) in table.items()},
            {"g/a.py": "redundant by breaks", "g/b.py": "redundant by breaks"},
        )

    def test_a_models_verdict_never_counts_as_another_killer(self):
        table = pg.redundancy({"b1": {"g/a.py", "play-tester"}})
        self.assertEqual(table["g/a.py"][0], "sole killer of b1")
        self.assertNotIn("play-tester", table)

    def test_a_break_nothing_killed_gives_no_guard_a_row(self):
        self.assertEqual(pg.redundancy({"b1": set()}), {})

    def test_the_report_names_each_guard_its_verdict_and_the_other_killers(self):
        report = "\n".join(
            pg.redundant_report(
                pg.redundancy({"b1": {"g/a.py", "g/b.py"}, "b2": {"g/b.py"}})
            )
        )
        self.assertIn("redundant by breaks  g/a.py", report)
        self.assertIn("b1: also g/b.py", report)
        self.assertIn("sole killer of b2  g/b.py", report)

    def test_every_killer_of_a_break_is_run_in_its_own_command(self):
        two = Break(
            name="m",
            promise="atomicity",
            why="w",
            edits=(),
            tests=(
                "backend/tests/a.py::t1",
                "backend/tests/a.py::t2",
                "backend/tests/b.py",
            ),
        )
        stop_at_first = pg.commands(two, Path("/c"))
        every = pg.commands(two, Path("/c"), every=True)
        self.assertEqual(len(stop_at_first), 1)
        self.assertIn("-x", stop_at_first[0][1])
        self.assertEqual(
            [k for _, _, k in every], ["backend/tests/a.py", "backend/tests/b.py"]
        )
        self.assertTrue(all("-x" in argv for _, argv, _ in every))
        self.assertEqual(
            [a for a in every[0][1] if a.startswith("tests/")],
            ["tests/a.py::t1", "tests/a.py::t2"],
        )

    def test_a_run_for_redundancy_sees_every_killer_not_the_first(self):
        guards = ("t/test_a.py", "t/test_b.py", "t/test_c.py")
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "t").mkdir()
            (root / "src.py").write_text("VALUE = 1\n")
            for guard in guards:
                (root / guard).write_text(
                    "import unittest\nimport src\n\n\nclass T(unittest.TestCase):\n"
                    "    def test_value(self):\n        self.assertEqual(src.VALUE, 1)\n"
                )
            m = Break(
                name="m",
                promise="atomicity",
                why="w",
                edits=(Edit("src.py", "VALUE = 1", "VALUE = 3"),),
                tests=guards,
            )
            first = pg.run_one(m, root)
            every = pg.run_one(m, root, every=True)
            put_back = (root / "src.py").read_text()
        self.assertEqual((first["status"], len(first["failed"])), ("killed", 1))
        self.assertEqual((every["status"], every["failed"]), ("killed", set(guards)))
        self.assertEqual(put_back, "VALUE = 1\n")


def checkout(root: Path) -> Path:
    """A git checkout with the files a copy needs to write its own backend/.env."""
    (root / "tool").mkdir(parents=True)
    (root / "backend").mkdir()
    shutil.copy2(REPO / "tool" / "ensure_env.sh", root / "tool" / "ensure_env.sh")
    shutil.copy2(REPO / "backend" / ".env.example", root / "backend" / ".env.example")
    (root / ".gitignore").write_text("backend/.env\n")
    quiet: dict[str, Any] = {"cwd": root, "check": True, "capture_output": True}
    subprocess.run(["git", "init", "-q"], **quiet)
    subprocess.run(["git", "add", "-A"], **quiet)
    return root


class ACopyReachesTheDatabase(unittest.TestCase):
    """A fresh worktree has no backend/.env; its copy still needs the local login, or every
    break that re-records the samples is "broken" by `fe_sendauth: no password supplied`."""

    def test_a_checkout_with_no_env_gives_its_copy_the_local_login(self):
        with tempfile.TemporaryDirectory() as folder:
            root = checkout(Path(folder) / "tree")
            pg.make_copy(Path(folder) / "copy", root)
            written = (Path(folder) / "copy" / "backend" / ".env").read_text()
            self.assertFalse((root / "backend" / ".env").exists())
        self.assertIn("DB_USER=postgres", written.splitlines())
        self.assertIn("DB_PASSWORD=postgres", written.splitlines())

    def test_a_checkouts_own_env_is_copied_as_it_is(self):
        with tempfile.TemporaryDirectory() as folder:
            root = checkout(Path(folder) / "tree")
            (root / "backend" / ".env").write_text("DB_NAME=mine\nDB_USER=me\n")
            pg.make_copy(Path(folder) / "copy", root)
            copied = (Path(folder) / "copy" / "backend" / ".env").read_text()
        self.assertEqual(copied, "DB_NAME=mine\nDB_USER=me\n")


class ABreakRunsAsItSaysOnEveryRun(unittest.TestCase):
    """Main went red on #336: B12 gives an empty description, but on main's push there is
    no pull request, so guard_edits.py only reminded and the break survived."""

    def test_b12_is_killed_whatever_run_proves_it(self):
        b12 = next(m for m in pg.BREAKS if m.name == "B12_privacy_guard_disarmed")
        said = "Guards changed\n- test_contract_privacy.py: the line this break lacks\n"
        runs = {
            "push to main": {"GITHUB_EVENT_NAME": "push", "GITHUB_ACTIONS": "true"},
            "merge queue": {"GITHUB_EVENT_NAME": "merge_group"},
            "a pull request that explains it": {
                "GITHUB_EVENT_NAME": "pull_request",
                "PR_BODY": said,
            },
            "builder's machine": {},
        }
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for name in (
                "tool/guard_edits.py",
                "tool/change_base.py",
                b12.edits[0].path,
            ):
                (root / name).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(REPO / name, root / name)
            quiet: dict[str, Any] = {"cwd": root, "check": True, "capture_output": True}
            subprocess.run(["git", "init", "-q"], **quiet)
            subprocess.run(["git", "add", "-A"], **quiet)
            subprocess.run(
                [
                    "git",
                    "-c",
                    "user.name=t",
                    "-c",
                    "user.email=t@t",
                    "-c",
                    "commit.gpgsign=false",
                    "commit",
                    "-qm",
                    "t",
                ],
                **quiet,
            )
            for run, env in runs.items():
                outer = {"PATH": pg.os.environ["PATH"], "HOME": str(Path.home()), **env}
                with (
                    self.subTest(run),
                    mock.patch.dict(pg.os.environ, outer, clear=True),
                ):
                    result = pg.run_one(b12, root)
                    self.assertEqual(result["status"], "killed", result["tail"])

    def test_a_break_with_no_env_of_its_own_never_sees_the_outer_description_or_event(
        self,
    ):
        show = (
            "import os; print('PR_BODY=' + repr(os.environ.get('PR_BODY')));"
            " print('EVENT=' + repr(os.environ.get('GITHUB_EVENT_NAME')))"
        )
        bare = Break(
            name="bare",
            promise="the-wall",
            why="w",
            edits=(),
            command=(sys.executable, "-c", show),
        )
        outer = {
            "PATH": pg.os.environ["PATH"],
            "PR_BODY": "outer text",
            "GITHUB_EVENT_NAME": "push",
        }
        with tempfile.TemporaryDirectory() as folder:
            with mock.patch.dict(pg.os.environ, outer, clear=True):
                result = pg.run_one(bare, Path(folder))
        self.assertIn("PR_BODY=None", result["tail"])
        self.assertIn("EVENT=None", result["tail"])
        self.assertNotIn("outer text", result["tail"])
        self.assertNotIn("push", result["tail"])


RECORDED = (
    "E\nERROR tests/contract/test_contract_samples.py::test_x (in its setup)\n"
    + "    @async_unsafe\n    def ensure_connection(self):\n" * 40
    + "E               psycopg.OperationalError: connection failed: connection to server"
    ' at "127.0.0.1", port 5432 failed: fe_sendauth: no password supplied\n'
    + "/site-packages/django/db/backends/base/base.py:279: in connect\n"
    * 60
    + "=== warnings summary ===\n  -- Docs: https://docs.pytest.org/en/stable/how-to/capture-warnings.html\n"
    "ERROR tests/contract/test_contract_samples.py::test_x\n"
    "!!! stopping after 1 failures !!!\n2 warnings, 1 error in 0.20s\n"
)


class ABrokenRunSaysItsFirstError(unittest.TestCase):
    def test_the_first_error_is_shown_not_the_last_lines(self):
        shown = "\n".join(pg.first_errors(RECORDED))
        self.assertIn("fe_sendauth: no password supplied", shown)
        self.assertNotIn("stopping after 1 failures", shown)

    def test_output_with_no_error_line_shows_its_first_lines(self):
        self.assertEqual(pg.first_errors("\nwhy\nit\nstopped\n", 2), ["why", "it"])

    def test_a_failed_re_recording_names_its_first_error(self):
        with tempfile.TemporaryDirectory() as folder:
            fake = Path(folder) / "python"
            (Path(folder) / "said.txt").write_text(RECORDED)
            fake.write_text(f"#!/bin/sh\ncat '{folder}/said.txt'\nexit 1\n")
            fake.chmod(0o755)
            (Path(folder) / "backend").mkdir()
            with mock.patch.object(pg, "python", return_value=str(fake)):
                why = pg.resample(Path(folder), {})
        self.assertIn("fe_sendauth: no password supplied", why or "")

    def test_a_broken_command_shows_its_first_error_above_its_last_lines(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "t").mkdir()
            (root / "t" / "test_a.py").write_text(
                "import atexit\nimport sys\n"
                "atexit.register(lambda: print('noise\\n' * 40, file=sys.stderr))\n"
                "import module_that_is_not_there\n"
            )
            m = Break(
                name="m", promise="atomicity", why="w", edits=(), tests=("t/test_a.py",)
            )
            result = pg.run_one(m, root)
        self.assertEqual(result["status"], "broken")
        self.assertIn("No module named 'module_that_is_not_there'", result["tail"])


class AVerdictIsTheTrees(unittest.TestCase):
    """Issue #347: the suite runs shuffled and reseeded, and a break's run stops at its first
    failure, so a file whose cases crash or judge by the order or the deal gave a verdict by
    the dice. The same tree must give the same verdict whatever seed the run is handed."""

    def test_a_breaks_verdict_does_not_change_with_the_runs_seed(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "backend/tests").mkdir(parents=True)
            (root / "backend/tests/test_cases.py").write_text(
                "import random\n\nimport pytest\n\n\n"
                '@pytest.mark.parametrize("case", range(6))\n'
                "def test_a_case(case):\n"
                "    if case or random.random() > 0.5:\n"
                '        raise LookupError("no such seat")\n'
                '    assert False, "seat 1 learns"\n'
            )
            m = Break(
                name="m",
                promise="hidden-information",
                why="w",
                edits=(),
                tests=("backend/tests/test_cases.py",),
                expect="learns",
            )
            verdicts = set()
            for seed in (1, 2):
                with mock.patch.dict(
                    "os.environ", {"PYTEST_ADDOPTS": f"--randomly-seed={seed}"}
                ):
                    result = pg.run_one(m, root)
                verdicts.add((result["status"], result["why"]))
        self.assertEqual(verdicts, {("killed", "")})


class ACopyRunsTheOuterInterpreter(unittest.TestCase):
    """A break's copy has no backend/.venv, and most worktrees have none either: a backend
    killer, or a guardrail test that runs one, must still start."""

    def test_a_copy_is_handed_the_interpreter_of_the_run_around_it(self):
        show = "import os; print(os.environ['PROVE_GUARDS_PYTHON'])"
        bare = Break(
            name="bare",
            promise="the-wall",
            why="w",
            edits=(),
            command=(sys.executable, "-c", show),
        )
        for outer, handed in (
            ({}, str(REPO / "backend/.venv/bin/python")),
            ({"PROVE_GUARDS_PYTHON": sys.executable}, sys.executable),
        ):
            with (
                tempfile.TemporaryDirectory() as folder,
                mock.patch.dict(pg.os.environ, outer),
                mock.patch.object(pg.subprocess, "run", wraps=subprocess.run) as run,
            ):
                if not outer:
                    pg.os.environ.pop("PROVE_GUARDS_PYTHON", None)
                result = pg.run_one(bare, Path(folder))
            self.assertEqual(result["tail"].strip(), handed)
            self.assertNotIn("sync", str(run.call_args_list))


def stand_ins(folder: Path, python_exits: int | None, sync: str) -> tuple[Path, dict]:
    """A backend whose interpreter exits `python_exits` (None: none there) and a `uv` on PATH
    that writes down its call and then, as `sync` says, fails or makes a ready interpreter."""
    python = folder / "backend/.venv/bin/python"
    python.parent.mkdir(parents=True)
    ready = "#!/bin/sh\nexit 0\n"
    if python_exits is not None:
        python.write_text(
            f"#!/bin/sh\necho 'No module named pytest' >&2\nexit {python_exits}\n"
        )
        python.chmod(0o755)
    (folder / "bin").mkdir()
    uv = folder / "bin/uv"
    then = (
        "echo 'error: Failed to fetch: network unreachable' >&2\nexit 1\n"
        if sync == "fails"
        else f"printf '{ready}' > {python}\nchmod +x {python}\nexit 0\n"
    )
    uv.write_text(f'#!/bin/sh\necho "$PWD $*" >> {folder}/uv-calls.txt\n{then}')
    uv.chmod(0o755)
    path = f"{folder / 'bin'}:{pg.os.environ['PATH']}"
    return python, {"PROVE_GUARDS_PYTHON": str(python), "PATH": path}


class TheInterpreterIsReadyOrTheRunStops(unittest.TestCase):
    """Review 2 of #347: a failed `uv sync` left a venv with no packages; its `bin/python`
    counted as ready, so every later run failed on "No module named pytest", unsaid."""

    def test_a_ready_interpreter_is_used_as_it_is(self):
        with tempfile.TemporaryDirectory() as folder:
            python, env = stand_ins(Path(folder), 0, sync="fails")
            with mock.patch.dict(pg.os.environ, env):
                self.assertEqual(pg.python(), str(python))
            self.assertFalse((Path(folder) / "uv-calls.txt").exists())

    def test_a_half_made_venv_is_synced_again_in_its_own_backend(self):
        with tempfile.TemporaryDirectory() as folder:
            python, env = stand_ins(Path(folder), 1, sync="works")
            with mock.patch.dict(pg.os.environ, env):
                self.assertEqual(pg.python(), str(python))
            calls = (Path(folder) / "uv-calls.txt").read_text()
        self.assertEqual(
            calls, f"{Path(folder).resolve() / 'backend'} sync -q --frozen\n"
        )

    def test_a_failed_sync_stops_the_run_and_says_why(self):
        for python_exits in (None, 1):
            with (
                tempfile.TemporaryDirectory() as folder,
                self.subTest(python_exits=python_exits),
            ):
                _, env = stand_ins(Path(folder), python_exits, sync="fails")
                with (
                    mock.patch.dict(pg.os.environ, env),
                    self.assertRaises(SystemExit) as stop,
                ):
                    pg.python()
                said = str(stop.exception.code)
                self.assertIn("`uv sync --frozen`", said)
                self.assertIn(str(Path(folder) / "backend"), said)
                self.assertIn("network unreachable", said)


class TheDescriptionIsJudgedByItsOwnRun(unittest.TestCase):
    """Editing a pull request's description must not rerun the heavy checks, so they never
    fail on it: the list's shrink is judged by `prove_guards.py --description` (the
    "PR description" check), and the heavy run only says it."""

    NOW = {"names": ["a"], "survives": ["b"], "debt": ["x.dart"]}
    BEFORE = {"names": ["a", "z"], "survives": [], "debt": []}
    SAID = (
        "- z: merged into the break a, which holds the same promise\n"
        "- x.dart: its rule moves to a new test, later\n"
        "- b: it still survives while its tool is rewritten"
    )

    def run_main(self, argv, env):
        said = io.StringIO()
        with (
            mock.patch.object(pg, "run_all", side_effect=AssertionError("ran a break")),
            mock.patch.object(pg, "lists_now", return_value=self.NOW),
            mock.patch.object(pg, "lists_at", return_value=self.BEFORE),
            mock.patch.object(pg, "list_problems", return_value=[]),
            mock.patch.dict(pg.os.environ, env, clear=True),
            redirect_stdout(said),
        ):
            return pg.main(argv), said.getvalue()

    def test_the_heavy_run_never_fails_on_the_description(self):
        for env in (
            {"GITHUB_EVENT_NAME": "pull_request", "PR_BODY": ""},
            {"GITHUB_EVENT_NAME": "pull_request"},
        ):
            with (
                self.subTest(env=env),
                mock.patch.object(pg, "lists_now", return_value=self.NOW),
                mock.patch.object(pg, "lists_at", return_value=self.BEFORE),
                mock.patch.object(pg, "list_problems", return_value=[]),
                mock.patch.dict(pg.os.environ, env, clear=True),
                redirect_stdout(io.StringIO()),
            ):
                self.assertEqual(pg.problems_before_running("base"), [])

    def test_the_description_run_fails_for_a_line_missing_and_passes_with_it(self):
        pull = {"GITHUB_EVENT_NAME": "pull_request"}
        code, said = self.run_main(["--description"], {**pull, "PR_BODY": ""})
        self.assertEqual(code, 1)
        self.assertIn("the description needs '- z: <why>'", said)
        code, said = self.run_main(["--description"], {**pull, "PR_BODY": self.SAID})
        self.assertEqual(code, 0, said)

    def test_a_reminder_names_the_check_that_fails_and_a_pass_says_so(self):
        _, said = self.run_main(["--description"], {})
        self.assertIn('"PR description" check fails without the line', said)
        self.assertNotIn("Backend Checks", said)
        code, said = self.run_main(
            ["--description"],
            {"GITHUB_EVENT_NAME": "pull_request", "PR_BODY": self.SAID},
        )
        self.assertEqual(code, 0)
        self.assertIn("every line the list of breaks needs is there", said)

    def test_the_description_run_runs_no_break(self):
        code, said = self.run_main(
            ["--description"],
            {"GITHUB_EVENT_NAME": "pull_request", "PR_BODY": self.SAID},
        )
        self.assertEqual(code, 0, said)

    def test_the_description_run_only_says_it_off_a_pull_request(self):
        for env in ({"GITHUB_EVENT_NAME": "push", "PR_BODY": ""}, {}):
            with self.subTest(env=env):
                code, said = self.run_main(["--description"], env)
                self.assertEqual(code, 0, said)

    def test_the_description_run_still_fails_when_the_description_is_not_given(self):
        code, said = self.run_main(
            ["--description"], {"GITHUB_EVENT_NAME": "pull_request"}
        )
        self.assertEqual(code, 1)
        self.assertIn("PR_BODY: ${{ github.event.pull_request.body }}", said)


class AnUnknownFlagRunsNothing(unittest.TestCase):
    """Review 2 of #347: `prove_guards.py --help` ran every break."""

    def test_an_unknown_flag_is_refused_with_the_usage(self):
        for argv in (["--help"], ["B12_privacy_guard_disarmed", "--dry"]):
            said = io.StringIO()
            with (
                self.subTest(argv=argv),
                mock.patch.object(pg, "run_all", side_effect=AssertionError("ran")),
                redirect_stdout(said),
            ):
                self.assertEqual(pg.main(argv), 2)
            self.assertIn(f"unknown flag {argv[-1]}", said.getvalue())
            self.assertIn("just prove-guards --list", said.getvalue())


if __name__ == "__main__":
    unittest.main()
