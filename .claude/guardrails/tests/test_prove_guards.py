"""`just prove-guards` (tool/prove_guards.py): a recorded break lands where it says, and a
catch is a named test failing an assertion, never a crash.

The bogus breaks of the review of 28 November 2026 are the first cases: each was counted
as a kill, each is "broken" now.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import io
import shutil
import subprocess
import sys
import tempfile
import unittest
from collections.abc import Generator
from contextlib import contextmanager, redirect_stdout
from pathlib import Path
from typing import Any
from unittest import mock

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))

import breaks_verdict as v  # noqa: E402
import prove_guards as pg  # noqa: E402
from breaks_kit import Break, Edit, NoLongerApplies, apply_edit  # noqa: E402

CODE = """def a():
    x = 1
    return x


def b():
    x = 1
    return x
"""


def a_break(*edits, tests=("backend/tests/t.py",), expect=""):
    return Break(name="m", why="w", edits=edits, tests=tests, expect=expect)


class AnEditLandsWhereItSays(unittest.TestCase):
    def test_it_changes_only_the_function_it_names(self):
        out = apply_edit(CODE, Edit("x.py", "x = 1", "x = 2", within="b"))
        self.assertIn("def a():\n    x = 1", out)
        self.assertIn("def b():\n    x = 2", out)

    def test_text_that_is_gone_fails_loudly(self):
        with self.assertRaises(NoLongerApplies):
            apply_edit(CODE, Edit("x.py", "y = 1", "y = 2", within="a"))

    def test_a_function_that_is_gone_fails_loudly(self):
        with self.assertRaises(NoLongerApplies):
            apply_edit(CODE, Edit("x.py", "x = 1", "x = 2", within="c"))

    def test_text_found_twice_fails_rather_than_guess(self):
        with self.assertRaises(NoLongerApplies):
            apply_edit(CODE, Edit("x.py", "x = 1", "x = 2"))

    def test_a_break_that_does_not_parse_is_refused(self):
        with self.assertRaises(NoLongerApplies):
            apply_edit(CODE, Edit("x.py", "x = 1", "x = (", within="a"))

    def test_a_marker_anchors_a_file_that_is_not_python(self):
        text = "one\nlabel: name\ntwo\nlabel: name\n"
        with self.assertRaises(NoLongerApplies):
            apply_edit(text, Edit("x.dart", "label: name", "label: 'x'"))
        out = apply_edit(
            text, Edit("x.dart", "label: name", "label: 'x'", within="two")
        )
        self.assertEqual(out, "one\nlabel: name\ntwo\nlabel: 'x'\n")


class TheList(unittest.TestCase):
    def test_every_break_applies_to_the_tree_as_it_stands(self):
        """On every change: the breaks themselves run only once a week."""
        for m in pg.BREAKS:
            texts = {}
            for edit in m.edits:
                text = texts.get(edit.path) or (REPO / edit.path).read_text()
                with self.subTest(name=m.name):
                    try:
                        texts[edit.path] = apply_edit(text, edit)
                    except NoLongerApplies as problem:
                        self.fail(f"{m.name} no longer applies: {problem}")

    def test_every_break_has_its_own_name(self):
        names = [m.name for m in pg.BREAKS]
        self.assertEqual(sorted(set(names)), sorted(names))

    def test_a_backend_break_names_the_failure_that_kills_it(self):
        """Without it, any red test of the file would count as the catch."""
        loose = [
            m.name
            for m in pg.BREAKS
            if m.runner() == "backend"
            and not m.expect
            and not all("::" in t for t in m.tests)
        ]
        self.assertEqual(loose, [])


class TheVerdict(unittest.TestCase):
    def test_killed_passes_survived_fails(self):
        self.assertIsNone(pg.verdict(a_break(), {"status": "killed"}))
        self.assertIn("SURVIVED", pg.verdict(a_break(), {"status": "survived"}) or "")

    def test_a_broken_run_or_a_moved_anchor_is_a_failure(self):
        self.assertIn("broken", pg.verdict(a_break(), {"status": "broken"}) or "")
        self.assertIn(
            "no longer applies",
            pg.verdict(a_break(), {"status": "no longer applies"}) or "",
        )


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
        m = a_break(tests=("frontend/test/x_test.dart",), expect="at rest a face is up")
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


class ABreakRunsAloneInItsCopy(unittest.TestCase):
    def run_in(self, root, test, *edits, env=None):
        (root / "t").mkdir()
        (root / "src.py").write_text("VALUE = 1\n")
        (root / "t/test_a.py").write_text(
            "import os\nimport unittest\nimport src\n\n\n"
            f"class T(unittest.TestCase):\n    def test_value(self):\n        {test}\n"
        )
        with mock.patch.dict(pg.os.environ, env or {}):
            return pg.run_one(a_break(*edits, tests=("t/test_a.py",)), root)

    def test_the_mistake_is_put_in_judged_and_taken_out(self):
        test = "self.assertEqual(src.VALUE, 1)"
        for new, status in (("VALUE = 3", "killed"), ("VALUE = 1.0", "survived")):
            with self.subTest(new), tempfile.TemporaryDirectory() as folder:
                edit = Edit("src.py", "VALUE = 1", new)
                result = self.run_in(Path(folder), test, edit)
                self.assertEqual(result["status"], status, result["tail"])
                self.assertEqual((Path(folder) / "src.py").read_text(), "VALUE = 1\n")

    def test_an_edit_that_does_not_land_runs_nothing_and_leaves_no_half_break(self):
        with tempfile.TemporaryDirectory() as folder:
            lands = Edit("src.py", "VALUE = 1", "VALUE = 3")
            gone = Edit("src.py", "OTHER = 1", "OTHER = 3")
            result = self.run_in(Path(folder), "pass", lands, gone)
            self.assertEqual(result["status"], "no longer applies")
            self.assertIn("update it", result["why"])
            self.assertEqual((Path(folder) / "src.py").read_text(), "VALUE = 1\n")

    def test_it_never_sees_the_outer_event(self):
        """A test that judged by the kind of run proving it survived on main's push only
        (#336)."""
        test = "self.assertNotIn('GITHUB_EVENT_NAME', os.environ)"
        outer = {"GITHUB_EVENT_NAME": "push"}
        with tempfile.TemporaryDirectory() as folder:
            result = self.run_in(Path(folder), test, env=outer)
        self.assertEqual(result["status"], "survived", result["tail"])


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
            result = pg.run_one(a_break(tests=("t/test_a.py",)), root)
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
            m = a_break(tests=("backend/tests/test_cases.py",), expect="learns")
            verdicts = set()
            for seed in (1, 2):
                with mock.patch.dict(
                    "os.environ", {"PYTEST_ADDOPTS": f"--randomly-seed={seed}"}
                ):
                    result = pg.run_one(m, root)
                verdicts.add((result["status"], result["why"]))
        self.assertEqual(verdicts, {("killed", "")})


@contextmanager
def stand_ins(folder: Path, python_exits: int | None, sync: str) -> Generator[Path]:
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
    with (
        mock.patch.object(pg, "VENV", python),
        mock.patch.dict(pg.os.environ, {"PATH": path}),
    ):
        yield python


class TheInterpreterIsReadyOrTheRunStops(unittest.TestCase):
    """Review 2 of #347: a failed `uv sync` left a venv with no packages; its `bin/python`
    counted as ready, so every later run failed on "No module named pytest", unsaid."""

    def test_a_ready_interpreter_is_used_as_it_is(self):
        with tempfile.TemporaryDirectory() as folder:
            with stand_ins(Path(folder), 0, sync="fails") as python:
                self.assertEqual(pg.python(), str(python))
            self.assertFalse((Path(folder) / "uv-calls.txt").exists())

    def test_a_half_made_venv_is_synced_again_in_its_own_backend(self):
        with tempfile.TemporaryDirectory() as folder:
            with stand_ins(Path(folder), 1, sync="works") as python:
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
                with (
                    stand_ins(Path(folder), python_exits, sync="fails"),
                    self.assertRaises(SystemExit) as stop,
                ):
                    pg.python()
                said = str(stop.exception.code)
                self.assertIn("`uv sync --frozen`", said)
                self.assertIn(str(Path(folder) / "backend"), said)
                self.assertIn("network unreachable", said)


class AnUnknownFlagRunsNothing(unittest.TestCase):
    """Review 2 of #347: `prove_guards.py --help` ran every break."""

    def test_an_unknown_flag_is_refused_with_the_usage(self):
        for argv in (["--help"], ["L1_wolf_count_on_me", "--dry"]):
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
