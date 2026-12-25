"""Every guardrail test runs, side by side, at every commit that reaches them and on GitHub
(tool/guardrail_run.py): none can be left out, a stopped run leaves nothing behind, and a
run past its time says plainly it is too slow.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import os
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import guardrail_run  # noqa: E402
from waits import BOUND, until  # noqa: E402

TESTS = ".claude/guardrails/tests"
PASSING = "import unittest\nclass T(unittest.TestCase):\n    def test_ok(self):\n        pass\n"
DISCOVERED = """
import sys, unittest
def walk(suite):
    for item in suite:
        if isinstance(item, unittest.TestSuite):
            yield from walk(item)
        elif type(item).__module__ == "unittest.loader":
            yield item._testMethodName
        else:
            yield type(item).__module__
print("\\n".join(sorted(set(walk(unittest.defaultTestLoader.discover(sys.argv[1]))))))
"""


def discovered(root: Path) -> list[str]:
    """The modules `unittest discover` finds there."""
    out = subprocess.run(
        [sys.executable, "-c", DISCOVERED, str(root / TESTS)],
        cwd=root,
        capture_output=True,
        text=True,
        check=True,
    ).stdout
    return sorted(line for line in out.splitlines() if line)


def alive(pid: int) -> bool:
    try:
        stat = Path(f"/proc/{pid}/stat").read_text()
    except OSError:
        return False
    return stat.rsplit(")", 1)[1].split()[0] != "Z"


class GitForTheTests(unittest.TestCase):
    def test_a_commit_in_a_test_is_not_signed_and_the_persons_settings_stay(self):
        with tempfile.TemporaryDirectory() as folder:
            own, home = Path(folder) / "zoë", Path(folder) / "repo"
            given = "[commit]\n\tgpgSign = true\n[gpg]\n\tprogram = false\n"
            own.write_text(given + "[user]\n\tname = Ada\n\temail = a@b\n")
            with mock.patch.dict(os.environ, GIT_CONFIG_GLOBAL=str(own)):
                run = guardrail_run.Run(REPO, Path(folder))

            def git(*args, env=run.env):
                return subprocess.run(
                    ["git", "-C", folder, *args],
                    env=env,
                    capture_output=True,
                    text=True,
                )

            git("init", "-q", str(home))
            signed = dict(run.env, GIT_CONFIG_GLOBAL=str(own))
            commit = ("-C", "repo", "commit", "-q", "--allow-empty", "-m", "x")
            self.assertNotEqual(git(*commit, env=signed).returncode, 0)
            self.assertEqual(git(*commit).returncode, 0)
            self.assertEqual(git("config", "user.name").stdout, "Ada\n")
            self.assertEqual(own.read_text().count("gpgSign = true"), 1)


class Tree(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name).resolve() / "repo"
        (self.root / ".claude" / "hooks").mkdir(parents=True)

    def put(self, name: str, text: str) -> None:
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

    def run_them(self, within: float | None = BOUND) -> tuple[int, str, float]:
        tests = guardrail_run.test_files(self.root)
        said = io.StringIO()
        started = time.monotonic()
        with contextlib.redirect_stdout(said):
            code = guardrail_run.run(self.root, tests, within, workers=2)
        return code, said.getvalue(), time.monotonic() - started


class NoneLeftOut(Tree):
    def test_the_files_are_what_unittest_discover_finds_and_the_hook_tests(self):
        for name in ("test_a.py", "testb.py", "test-bad.py", "helper.py", "test_c.txt"):
            self.put(f"{TESTS}/{name}", PASSING)
        self.put(".claude/hooks/test_gate.sh", "exit 0\n")
        self.put(".claude/hooks/gate.sh", "exit 0\n")
        tests = guardrail_run.test_files(self.root)
        self.assertEqual(
            [Path(t).stem for t in tests if t.endswith(".py")], discovered(self.root)
        )
        self.assertEqual(
            tests,
            [f"{TESTS}/test_a.py", f"{TESTS}/testb.py", ".claude/hooks/test_gate.sh"],
        )

    def test_in_this_repo_every_test_file_runs(self):
        tests = guardrail_run.test_files(REPO)
        self.assertEqual(
            [Path(t).stem for t in tests if t.endswith(".py")],
            discovered(REPO),
            "Fix: tool/guardrail_run.py test_files() must pick what discover picks",
        )
        known = subprocess.run(
            [
                "git",
                "-C",
                str(REPO),
                "ls-files",
                "--cached",
                "--others",
                "--exclude-standard",
                ".claude",
            ],
            capture_output=True,
            text=True,
            check=True,
        ).stdout.split("\n")
        named = {
            n
            for n in known
            if Path(n).name.startswith("test")
            and n.endswith((".py", ".sh"))
            and (REPO / n).is_file()
        }
        self.assertEqual(
            named - set(tests),
            set(),
            "a test file under .claude/ that no run picks up. Fix: put it in"
            f" {TESTS}/ or .claude/hooks/ as test_<name>, or teach"
            " tool/guardrail_run.py test_files() its folder",
        )

    def test_the_gate_and_github_run_this_runner(self):
        gate = (REPO / ".claude/hooks/lib/gate.sh").read_text()
        recipe = (REPO / "justfile").read_text().split("\ntest-guardrails")[1]
        self.assertTrue(
            "uv run --quiet tool/guardrail_run.py --within" in gate,
            "Fix: .claude/hooks/lib/gate.sh runs the guardrail tests through the runner",
        )
        self.assertIn("tool/guardrail_run.py", recipe.split("\n\n")[0])

    def test_a_test_file_deleted_without_git_rm_is_not_run_and_crashes_nothing(self):
        self.put(f"{TESTS}/test_a.py", PASSING)
        self.put(f"{TESTS}/test_gone.py", PASSING)
        subprocess.run(["git", "init", "-q", str(self.root)], check=True)
        subprocess.run(["git", "-C", str(self.root), "add", "-A"], check=True)
        (self.root / TESTS / "test_gone.py").unlink()
        code, said, _ = self.run_them()
        self.assertEqual(code, 0, said)
        self.assertIn("1 of 1 test files passed", said)


class Running(Tree):
    def test_passing_files_pass_and_it_says_how_many_and_the_slowest(self):
        for name in ("test_a.py", "test_b.py", "test_c.py"):
            self.put(f"{TESTS}/{name}", PASSING)
        self.put(".claude/hooks/test_gate.sh", "exit 0\n")
        code, said, _ = self.run_them(within=None)
        self.assertEqual(code, 0, said)
        self.assertIn("4 of 4 test files passed", said)
        self.assertIn("slowest", said)

    def test_a_failing_file_fails_the_run_and_shows_what_it_printed(self):
        self.put(f"{TESTS}/test_a.py", PASSING)
        self.put(
            f"{TESTS}/test_agents.py",
            "import unittest\nclass T(unittest.TestCase):\n"
            "    def test_no(self):\n        self.fail('the agents are wrong')\n",
        )
        code, said, _ = self.run_them()
        self.assertEqual(code, 1)
        self.assertIn(f"FAILED {TESTS}/test_agents.py", said)
        self.assertIn("the agents are wrong", said)
        self.assertIn("FAILED test_agents.py", said.splitlines()[-1])

    def test_its_tests_run_without_flutter_or_dart_as_on_github(self):
        tools = Path(self.tmp.name) / "bin"
        tools.mkdir()
        for name in ("flutter", "dart"):
            (tools / name).write_text("#!/bin/sh\n")
            (tools / name).chmod(0o755)
        self.put(
            f"{TESTS}/test_tools.py",
            "import shutil, unittest\nclass T(unittest.TestCase):\n"
            "    def test_none(self):\n"
            "        self.assertEqual([shutil.which(n) for n in ('flutter', 'dart')], [None, None])\n"
            "        self.assertIsNotNone(shutil.which('git'))\n",
        )
        old = os.environ["PATH"]
        os.environ["PATH"] = f"{tools}{os.pathsep}{old}"
        try:
            code, said, _ = self.run_them()
        finally:
            os.environ["PATH"] = old
        self.assertEqual(code, 0, said)

    def test_past_its_time_it_stops_and_says_too_slow_naming_the_file(self):
        self.put(f"{TESTS}/test_a.py", PASSING)
        self.put(f"{TESTS}/test_agents.py", "import time\ntime.sleep(600)\n")
        code, said, took = self.run_them(within=2)
        self.assertEqual(code, 3, said)
        self.assertIn("TOO SLOW", said)
        self.assertIn("test_agents.py", said)
        self.assertLess(took, 30)


class Remembered(Tree):
    """The commit gate (a run with a limit) leaves out only what passed on exactly this."""

    LIMIT, FRESH = BOUND, None  # the commit gate; GitHub and everyone else

    def setUp(self):
        super().setUp()
        self.git("init", "-q")
        self.put(".gitignore", "__pycache__/\nlead/\nown.txt\n")
        self.put(".claude/lead/memory.json", "{}")
        self.put("own.txt", "mine")
        self.log = Path(self.tmp.name) / "ran.log"
        for name in ("test_a.py", "test_b.py"):
            self.put(f"{TESTS}/{name}", self.logging(name))
        self.git("add", "-A")

    def git(self, *args: str) -> None:
        who = ("-c", "user.name=a", "-c", "user.email=a@b")
        subprocess.run(["git", *who, *args], cwd=self.root, check=True)

    def logging(self, name: str, then: str = "pass") -> str:
        return (
            "import time, unittest\nfrom pathlib import Path\n"
            "class T(unittest.TestCase):\n    def test_x(self):\n"
            f"        open({str(self.log)!r}, 'a').write({name[5]!r})\n        {then}\n"
        )

    def ran(self, within: float | None) -> str:
        """Which files a run started, in order."""
        self.log.write_text("")
        self.code, self.said, _ = self.run_them(within)
        return self.log.read_text()

    def test_what_passed_on_exactly_this_is_not_run_again_by_the_commit_gate(self):
        self.assertEqual(sorted(self.ran(self.LIMIT)), ["a", "b"])
        self.assertEqual((self.ran(self.LIMIT), self.code), ("", 0))
        self.assertIn("2 of 2 test files passed", self.said)
        self.assertIn("2 passed on exactly this before", self.said)

    def test_a_run_without_a_limit_as_on_github_runs_every_file_each_time(self):
        for _ in range(2):
            self.assertEqual(sorted(self.ran(self.FRESH)), ["a", "b"])
            self.assertNotIn("before", self.said)

    def test_anything_a_test_may_read_that_changed_runs_every_file(self):
        def an_hour_later():
            later = time.strftime("%Y-%m-%d %H", time.gmtime(time.time() + 9000))
            patched = mock.patch.object(
                guardrail_run.time, "strftime", lambda *_: later
            )
            patched.start()
            self.addCleanup(patched.stop)

        commit = ("commit", "-q", "--allow-empty", "-m")
        for what, change in (
            ("a file git does not know", lambda: self.put("tool/new.txt", "x")),
            ("a file git ignores", lambda: self.put("own.txt", "changed")),
            (
                "a file in a folder git ignores",
                lambda: self.put(".claude/lead/memory.json", '{"a": 1}'),
            ),
            ("the index", lambda: self.git("add", "-A")),
            ("a commit", lambda: self.git(*commit, "x")),
            (
                "main",
                lambda: self.git("update-ref", "refs/remotes/origin/main", "HEAD"),
            ),
            (
                "a spec branch",
                lambda: self.git("update-ref", "refs/remotes/origin/spec/x", "HEAD"),
            ),
            ("the branch it is on", lambda: self.git("switch", "-q", "-c", "other")),
            ("the hour", an_hour_later),
        ):
            with self.subTest(what):
                self.ran(self.LIMIT)
                self.assertEqual(self.ran(self.LIMIT), "")
                change()
                self.assertEqual(sorted(self.ran(self.LIMIT)), ["a", "b"])

    def test_another_builders_branch_changes_nothing_but_for_a_test_of_the_brief(self):
        self.put(f"{TESTS}/test_b.py", self.logging("test_b.py") + "# runs the brief\n")
        self.git("commit", "-q", "--allow-empty", "-m", "x")
        self.ran(self.LIMIT)
        self.git("update-ref", "refs/remotes/origin/claude/theirs", "HEAD")
        self.assertEqual(self.ran(self.LIMIT), "b")

    def test_an_ignored_file_written_anew_with_the_same_words_changes_nothing(self):
        self.ran(self.LIMIT)
        self.put("own.txt", "mine")
        os.utime(self.root / "own.txt", (1, 1))
        self.assertEqual(self.ran(self.LIMIT), "")

    def test_a_file_with_a_skipped_test_is_not_kept(self):
        self.put(
            f"{TESTS}/test_b.py", self.logging("test_b.py", "self.skipTest('no x')")
        )
        self.ran(self.LIMIT)
        self.assertEqual(self.ran(self.LIMIT), "b")

    def test_a_red_one_is_run_again_and_one_red_since_is_forgotten(self):
        self.ran(self.LIMIT)
        flag = Path(self.tmp.name) / "red"
        red = f"self.assertFalse(Path({str(flag)!r}).exists())"
        self.put(f"{TESTS}/test_b.py", self.logging("test_b.py", red))
        self.assertEqual((sorted(self.ran(self.LIMIT)), self.code), (["a", "b"], 0))
        flag.touch()
        self.assertEqual((sorted(self.ran(self.FRESH)), self.code), (["a", "b"], 1))
        for _ in range(2):
            self.assertEqual((self.ran(self.LIMIT), self.code), ("b", 1))

    def test_nothing_is_kept_when_the_files_moved_while_the_tests_ran(self):
        moved = self.root / "moved.txt"
        moves = f"Path({str(moved)!r}).touch()"
        self.put(f"{TESTS}/test_b.py", self.logging("test_b.py", moves))
        for _ in range(2):
            self.assertEqual(sorted(self.ran(self.LIMIT)), ["a", "b"])
            moved.unlink()  # back to what the run began with, which it did not test

    def test_after_too_slow_the_next_commit_runs_only_the_rest(self):
        slow = "time.sleep(60)"
        self.put(f"{TESTS}/test_b.py", self.logging("test_b.py", slow))
        self.assertEqual(sorted(self.ran(4)), ["a", "b"])
        self.assertEqual(self.code, 3)
        self.assertEqual(self.ran(4), "b")

    def test_the_slowest_file_starts_first_and_one_never_timed_before_it(self):
        self.put(f"{TESTS}/test_a.py", self.logging("test_a.py", "time.sleep(1.5)"))
        self.put(f"{TESTS}/test_b.py", self.logging("test_b.py") + "# larger\n" * 50)
        self.ran(self.FRESH)
        started = []
        start = guardrail_run.Run.start

        def noted(run, test):
            started.append(Path(test).name)
            start(run, test)

        self.put(f"{TESTS}/test_c.py", self.logging("test_c.py"))
        with mock.patch.object(guardrail_run.Run, "start", noted):
            self.ran(self.FRESH)
        self.assertEqual(started, ["test_c.py", "test_a.py", "test_b.py"])


@unittest.skipUnless(Path("/proc").is_dir(), "reads /proc")
class NothingLeftBehind(Tree):
    """A test that starts a process in a session of its own and keeps a temp file."""

    def setUp(self):
        super().setUp()
        self.pids = Path(self.tmp.name) / "pids"
        self.mine = Path(self.tmp.name) / "tmp"
        self.mine.mkdir()

    def leaver(self, then: str) -> None:
        self.put(
            f"{TESTS}/test_leaver.py",
            "import os, subprocess, tempfile, time\n"
            "kept = tempfile.mkdtemp()\n"
            "child = subprocess.Popen(['sleep', '300'], start_new_session=True)\n"
            "near = subprocess.Popen(['sleep', '300'])\n"
            f"open({str(self.pids)!r}, 'a').write(f'{{child.pid}} {{near.pid}} {{os.getpid()}}\\n')\n"
            + then
            + PASSING,
        )

    def started(self, runner: subprocess.Popen) -> list[int]:
        until(
            lambda: self.pids.exists() and self.pids.read_text().endswith("\n"),
            "the test started",
            lambda: runner.poll() is None,
        )
        return [int(p) for p in self.pids.read_text().split()]

    def gone(self, pids: list[int]) -> None:
        for pid in pids:
            self.assertFalse(alive(pid), f"process {pid} was left running")
        self.assertEqual(list(self.mine.iterdir()), [], "a temp folder was left")

    def start_runner(self) -> subprocess.Popen:
        script = (
            f"import sys; sys.path.insert(0, {str(REPO / 'tool')!r})\n"
            "from pathlib import Path\nimport guardrail_run as g\n"
            f"root = Path({str(self.root)!r})\n"
            "g.stop_on_signals()\nsys.exit(g.run(root, g.test_files(root), None, 2))\n"
        )
        return subprocess.Popen(
            [sys.executable, "-c", script],
            env=dict(os.environ, TMPDIR=str(self.mine)),
            stdout=subprocess.PIPE,
            text=True,
        )

    def test_sigterm_stops_every_test_process_and_removes_their_temp_folders(self):
        self.leaver("time.sleep(600)\n")
        runner = self.start_runner()
        pids = self.started(runner)
        runner.send_signal(signal.SIGTERM)
        said, _ = runner.communicate(timeout=BOUND)
        self.assertEqual(runner.returncode, 128 + signal.SIGTERM, said)
        self.assertIn("stopped", said)
        self.gone(pids)

    def test_a_process_a_passing_test_left_is_stopped_when_the_run_ends(self):
        self.leaver("")
        runner = self.start_runner()
        said, _ = runner.communicate(timeout=BOUND)
        self.assertEqual(runner.returncode, 0, said)
        self.gone(self.started(runner))

    def test_a_stranger_given_an_ended_tests_number_is_never_killed(self):
        """Linux gives a number again once its process is reaped, and a busy machine goes
        round its 32768 in a minute or two. The run killed every process whose session
        had the number of any test it had run: at its end, another builder's job or
        another run's test that had been given one."""
        each = guardrail_run.Run(self.root, self.mine)
        stranger = subprocess.Popen(["sleep", "300"], start_new_session=True)
        self.addCleanup(stranger.wait)
        self.addCleanup(stranger.kill)
        ended = subprocess.Popen(["true"])
        ended.wait()
        ended.pid = stranger.pid
        each.running["test_x.py"] = (ended, time.monotonic())
        each.stop_all()
        self.assertTrue(
            alive(stranger.pid),
            "guardrail_run.py stop_all: it killed a session named by a reaped test's"
            " number. Fix: only the sessions of tests not yet reaped",
        )

    def test_each_test_file_has_a_heavy_queue_of_its_own(self):
        self.put(
            f"{TESTS}/test_q.py",
            "import os, unittest\nclass T(unittest.TestCase):\n    def test_q(self):\n"
            "        self.assertTrue(os.environ.get('HEAVY_DIR', '').startswith("
            "os.environ['TMPDIR']))\n",
        )
        code, said, _ = self.run_them()
        self.assertEqual(
            code,
            0,
            "guardrail_run.py: a test file's heavy commands wait in the machine's queue"
            f" (or another run's). Fix: HEAVY_DIR inside its own temp folder.\n{said}",
        )


if __name__ == "__main__":
    unittest.main()
