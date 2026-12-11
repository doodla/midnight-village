"""The replay cases are well formed (tool/replay.py); the set itself is run by `just replay`.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
import breaks_kit  # noqa: E402
import breaks_rules  # noqa: E402
import by_path  # noqa: E402
import prove_guards  # noqa: E402

cases = by_path.load(REPO / "tool" / "replay_cases.py")
replay = by_path.load(REPO / "tool" / "replay.py")


class ReplayCases(unittest.TestCase):
    def test_ids_are_unique_and_kinds_known(self):
        ids = [c.id for c in cases.CASES]
        self.assertEqual(len(ids), len(set(ids)))
        for c in cases.CASES:
            self.assertIn(c.kind, {"bug", "guard", "machinery", "blocked", "spiral"})

    def test_a_case_is_run_or_asks_a_question_never_neither(self):
        for c in cases.CASES:
            self.assertTrue(c.runs or c.question, c.id)

    def test_a_bug_has_a_fix_and_a_run_with_text_to_find(self):
        for c in cases.CASES:
            if c.kind == "bug":
                self.assertTrue(c.fix and c.runs and c.runs[0].expect, c.id)

    def test_a_check_id_has_no_whitespace(self):
        for c in cases.CASES:
            for run in c.runs:
                self.assertNotRegex(run.check, r"\s", c.id)

    def test_red_is_caught_only_where_the_runner_names_the_test(self):
        run = cases.Run("x", [], ".", "test_a", "FAILED")
        red = "FAILED tests/t.py::test_a - AssertionError: assert 1 == 2"
        self.assertEqual(replay.judge(run, 1, red), "fired")
        self.assertEqual(replay.judge(run, 1, "ERROR connecting\ntest_a ran"), "broken")
        self.assertEqual(
            replay.judge(run, 1, "FAILED tests/t.py::test_b - AssertionError: x"),
            "broken",
        )
        self.assertEqual(replay.judge(run, 0, red), "passed")

    def test_a_named_test_that_crashes_is_not_a_catch(self):
        run = cases.Run("x", [], ".", "test_a", "FAILED")
        for crash in (
            "FAILED tests/t.py::test_a - AttributeError: 'Game' has no attribute 'x'",
            "FAILED tests/t.py::test_a - KeyError: 'seat'",
            "FAILED tests/t.py::test_a - Failed: DID NOT RAISE",
            "FAILED tests/t.py::test_a",
        ):
            self.assertEqual(replay.judge(run, 1, crash), "broken", crash)

    def test_every_way_pytest_words_an_assertion_is_a_catch(self):
        run = cases.Run("x", [], ".", "test_a", "FAILED")
        for line in (
            "FAILED tests/t.py::T::test_a - AssertionError: 3 != 4",
            "FAILED tests/t.py::T::test_a - assert 403 == 409",
            "FAILED tests/t.py::test_a - assert False",
            "FAILED tests/t.py::test_a - AssertionError",
        ):
            self.assertEqual(replay.judge(run, 1, line), "fired", line)

    def test_a_crash_whose_message_starts_like_an_assertion_is_still_a_crash(self):
        run = cases.Run("x", [], ".", "test_a", "FAILED")
        line = "FAILED tests/t.py::test_a - TypeError: assertion helper missing"
        self.assertEqual(replay.judge(run, 1, line), "broken")

    def test_a_guard_tool_line_needs_no_assertion(self):
        run = cases.Run("x", [], ".", "needs its line", "FAIL")
        self.assertEqual(replay.judge(run, 1, "FAIL a needs its line"), "fired")

    def test_the_runs_are_given_a_terminal_wide_enough_for_pytest_to_name_the_error(
        self,
    ):
        with tempfile.TemporaryDirectory() as tmp:
            seen = Path(tmp) / "columns"
            run = cases.Run("x", ["sh", "-c", f"echo $COLUMNS > {seen}"], ".", "t")
            replay.run_one(run, Path(tmp))
            self.assertGreaterEqual(int(seen.read_text()), 400)

    def test_a_timeout_is_broken_never_caught(self):
        run = cases.Run("x", [], ".", "test_a", "FAILED")
        out = f"{replay.TIMED_OUT} 900 s\nFAILED t.py::test_a"
        self.assertEqual(replay.judge(run, replay.TIMEOUT_CODE, out), "broken")

    def test_a_case_is_lost_only_if_the_removed_check_caught_it(self):
        caught = {
            "id": "c",
            "status": "caught",
            "caught_by": ["a"],
            "secs": 0,
            "tail": "",
        }
        missed = {"id": "m", "status": "missed", "caught_by": [], "secs": 0, "tail": ""}
        both = {
            "id": "d",
            "status": "caught",
            "caught_by": ["a", "b"],
            "secs": 0,
            "tail": "",
        }
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(replay.report([caught, missed, both], {"a"}, 0), 0)
        text = out.getvalue()
        self.assertIn("only they catch c", text)
        self.assertNotIn("only they catch m", text)
        self.assertNotIn("only they catch d", text)

    def test_a_run_red_on_the_clean_tree_makes_the_case_broken(self):
        run = cases.Run("x", ["false"], ".", "t")
        case = cases.Case("c", "bug", 1, "t", fix="abc", runs=[run])
        with tempfile.TemporaryDirectory() as tmp:
            result = replay.replay(case, Path(tmp), {})
        self.assertEqual(result["status"], "broken")
        self.assertIn("fails on the clean tree", result["tail"])


class WhatTheCommandLineAccepts(unittest.TestCase):
    def run_main(self, *argv: str) -> tuple[int, str]:
        with contextlib.redirect_stderr(io.StringIO()) as err:
            with contextlib.redirect_stdout(io.StringIO()) as out:
                code = replay.main(list(argv))
        return code, err.getvalue() + out.getvalue()

    def test_a_flag_with_no_value_is_refused_not_a_crash(self):
        for argv in (["--without"], ["--kind"], ["--without", "--kind", "bug"]):
            code, said = self.run_main(*argv)
            self.assertEqual(code, 2, argv)
            self.assertIn("needs a value", said)

    def test_an_unknown_kind_fails_loudly_and_names_the_kinds(self):
        code, said = self.run_main("--kind", "bugs")
        self.assertEqual(code, 2)
        self.assertIn("no kind bugs", said)
        self.assertIn("bug", said)

    def test_a_known_kind_still_lists(self):
        code, said = self.run_main("--list", "--kind", "guard")
        self.assertEqual(code, 0)
        self.assertIn("g01_guard_skipped", said)
        self.assertNotIn("b01_pick_leaves_vote", said)

    def test_an_unknown_check_or_case_or_flag_is_refused(self):
        self.assertEqual(self.run_main("--without", "nope")[0], 2)
        self.assertEqual(self.run_main("b99")[0], 2)
        self.assertEqual(self.run_main("--nope")[0], 2)


def gone(pid: int) -> bool:
    state = subprocess.run(
        ["ps", "-o", "stat=", "-p", str(pid)], capture_output=True, text=True
    ).stdout.strip()
    return not state or state.startswith("Z")


class WhatAStoppedRunLeavesBehind(unittest.TestCase):
    def a_run_that_starts_a_sleeper(self, marker: Path) -> "cases.Run":
        script = f"sleep 300 & echo $! > {marker}; wait"
        return cases.Run("x", ["sh", "-c", script], ".", "t")

    def wait_for(self, marker: Path) -> int:
        end = time.monotonic() + 20
        while time.monotonic() < end:
            if marker.exists() and marker.read_text().strip():
                return int(marker.read_text())
            time.sleep(0.05)
        self.fail("the run never started")

    def test_a_timed_out_run_takes_what_it_started_with_it(self):
        with tempfile.TemporaryDirectory() as tmp:
            marker = Path(tmp) / "pid"
            old = replay.LIMIT
            replay.LIMIT = 1
            try:
                code, _ = replay.run_one(
                    self.a_run_that_starts_a_sleeper(marker), Path(tmp)
                )
            finally:
                replay.LIMIT = old
            self.assertEqual(code, replay.TIMEOUT_CODE)
            self.assertTrue(gone(int(marker.read_text())))

    def test_a_sigterm_in_the_middle_of_a_run_stops_all_of_it(self):
        with tempfile.TemporaryDirectory() as tmp:
            marker = Path(tmp) / "pid"
            signal.signal(signal.SIGALRM, replay.terminate)
            signal.setitimer(signal.ITIMER_REAL, 0.7)
            try:
                with self.assertRaises(SystemExit) as stopped:
                    replay.run_one(self.a_run_that_starts_a_sleeper(marker), Path(tmp))
            finally:
                signal.setitimer(signal.ITIMER_REAL, 0)
                signal.signal(signal.SIGALRM, signal.SIG_DFL)
            self.assertEqual(stopped.exception.code, 128 + signal.SIGALRM)
            self.assertTrue(gone(self.wait_for(marker)))

    def test_a_folder_of_a_replay_that_is_gone_is_stale_and_a_live_one_is_not(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            dead = subprocess.Popen(["true"])
            dead.wait()
            for name, pid in (("replay-dead", dead.pid), ("replay-live", os.getpid())):
                (tmp_path / name).mkdir()
                (tmp_path / name / replay.PID_FILE).write_text(f"{pid}\n")
            (tmp_path / "replay-young").mkdir()
            (tmp_path / "replay-old").mkdir()
            (tmp_path / "other-dead").mkdir()
            old = time.time() - 3600
            os.utime(tmp_path / "replay-old", (old, old))
            now = tempfile.tempdir
            tempfile.tempdir = tmp
            try:
                found = [p.name for p in replay.stale_scratches()]
            finally:
                tempfile.tempdir = now
            self.assertEqual(found, ["replay-dead", "replay-old"])

    def test_only_the_test_databases_of_this_replays_runs_are_dropped(self):
        with tempfile.TemporaryDirectory() as tmp:
            bin_dir = Path(tmp) / "bin"
            bin_dir.mkdir()
            log = Path(tmp) / "dropped"
            listing = "test_replay_5_77\ntest_replay_55_78\ntest_replay_6_79\ntest_other_5_1\nreplay_5"
            (bin_dir / "psql").write_text(f"#!/bin/sh\nprintf '%s\\n' '{listing}'\n")
            (bin_dir / "dropdb").write_text(
                f'#!/bin/sh\nfor last; do :; done\necho "$last" >> {log}\n'
            )
            for tool in bin_dir.iterdir():
                tool.chmod(0o755)
            old = os.environ["PATH"]
            os.environ["PATH"] = f"{bin_dir}:{old}"
            try:
                replay.drop_databases(5)
            finally:
                os.environ["PATH"] = old
            self.assertEqual(log.read_text().split(), ["test_replay_5_77"])

    def test_a_replay_that_is_terminated_removes_its_worktree_and_its_folder(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            repo = home / "repo"
            (repo / "tool").mkdir(parents=True)
            for name in ("replay.py", "replay_cases.py"):
                shutil.copy(REPO / "tool" / name, repo / "tool" / name)
            marker = home / "pid"
            with open(repo / "tool" / "replay_cases.py", "a") as cases_file:
                cases_file.write(
                    "\nCASES = [Case('x', 'bug', 1, 't', fix='abc', runs=[Run('slow', "
                    f"['sh', '-c', 'echo $$ > {marker}; exec sleep 300'], '.', 't')])]\n"
                )
            scratch_root = home / "tmp"
            scratch_root.mkdir()
            stale = scratch_root / "replay-left-behind"
            stale.mkdir()
            dead = subprocess.Popen(["true"])
            dead.wait()
            (stale / replay.PID_FILE).write_text(f"{dead.pid}\n")
            env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
            env["TMPDIR"] = str(scratch_root)
            env["DB_HOST"] = "127.0.0.1"
            env["DB_PORT"] = "1"
            git = [
                "git",
                "-C",
                str(repo),
                "-c",
                "user.name=t",
                "-c",
                "user.email=t@example.test",
            ]
            for step in (["init", "-q"], ["add", "."], ["commit", "-q", "-m", "x"]):
                subprocess.run([*git, *step], check=True, env=env)
            proc = subprocess.Popen(
                [sys.executable, str(repo / "tool" / "replay.py")],
                env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
            )  # fmt: skip
            sleeper = self.wait_for(marker)
            self.assertFalse(stale.exists(), "the stale folder goes at the start")
            self.assertEqual(len(list(scratch_root.glob("replay-*"))), 1)
            proc.send_signal(signal.SIGTERM)
            proc.communicate(timeout=60)
            self.assertEqual(proc.returncode, 143)
            self.assertEqual(list(scratch_root.glob("replay-*")), [])
            self.assertTrue(gone(sleeper))
            worktrees = subprocess.run(
                [*git, "worktree", "list"], capture_output=True, text=True, env=env
            ).stdout
            self.assertEqual(len(worktrees.strip().splitlines()), 1, worktrees)


class WhatEachBugCaseClaims(unittest.TestCase):
    def test_only_the_two_bugs_that_fired_on_github_say_so(self):
        fired = {c.id for c in cases.CASES if c.kind == "bug" and "CI red" in c.seen}
        self.assertEqual(fired, {"b02_end_board_ties", "b03_worker_renewal"})

    def test_the_doppelganger_case_names_the_test_that_fails_on_an_assertion(self):
        (case,) = [c for c in cases.CASES if c.id == "b07_doppelganger"]
        self.assertEqual(
            case.runs[0].expect,
            "test_the_same_seats_copy_the_same_seat_whatever_the_player_ids",
        )


class WhyAProveGuardsRunFailed(unittest.TestCase):
    """prove-guards prints FAIL for a break that survived and also for one whose run was
    broken or no longer applies; only the first is a catch."""

    def case_run(self, case_id: str):
        (case,) = [c for c in cases.CASES if c.id == case_id]
        (run,) = [r for r in case.runs if "prove_guards" in r.cmd[0]]
        return run

    def fail_line(self, problem: str | None) -> str:
        return f"prove-guards: FAIL {problem}\n"

    def problem(self, m: breaks_kit.Break, **result) -> str:
        found = prove_guards.verdict(m, result)
        assert found is not None
        return found

    def a_break(self, name: str) -> breaks_kit.Break:
        return breaks_kit.Break(
            name=name,
            promise="p",
            why="w",
            edits=(),
            tests=("backend/tests/t.py",),
            expect="e",
        )

    def test_a_break_that_survived_is_a_catch_of_the_skipped_guard(self):
        run = self.case_run("g01_guard_skipped")
        m = self.a_break(run.cmd[1])
        line = self.fail_line(self.problem(m, status="survived"))
        self.assertEqual(replay.judge(run, 1, line), "fired")

    def test_a_break_whose_run_was_broken_or_moved_is_not_a_catch(self):
        run = self.case_run("g01_guard_skipped")
        m = self.a_break(run.cmd[1])
        for status in ("broken", "no longer applies"):
            problem = self.problem(m, status=status, why="boom")
            self.assertIn(m.name, problem)
            self.assertEqual(
                replay.judge(run, 1, self.fail_line(problem)), "broken", status
            )

    def test_the_description_run_is_a_catch_only_for_the_missing_line(self):
        run = self.case_run("g03_break_dropped")
        before = {"names": ["B1", "B2"], "debt": [], "survives": []}
        now = {"names": ["B1"], "debt": [], "survives": []}
        (missing,) = breaks_rules.shrink_problems(now, before, "")
        self.assertEqual(replay.judge(run, 1, self.fail_line(missing)), "fired")
        (unread,) = breaks_rules.shrink_problems(now, {"error": "boom"}, "")
        self.assertEqual(replay.judge(run, 1, self.fail_line(unread)), "broken")


if __name__ == "__main__":
    unittest.main()
