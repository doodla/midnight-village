"""The branches Vercel deploys from (tool/promote_live.py): they move only when what they
serve changed, only to a merged commit whose required checks passed, server before app,
only forward, and never below the rollback floor.

Each promise has a deliberate break here that it must catch. No network: git runs on a
throwaway repository, and GitHub's check runs and the server's health are a fake.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import http.client
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
import by_path  # noqa: E402
from live_proof import Proof  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parent))
from release_note import fix_a_skipped_round  # noqa: E402
from release_repo import may_skip, names_when_skipped, read_once  # noqa: E402

SCRIPT = REPO / "tool" / "promote_live.py"
RULESET = REPO / "docs" / "dev" / "main-ruleset.json"
REQUIRED = [
    c["context"]
    for r in json.loads(RULESET.read_text())["rules"]
    if r["type"] == "required_status_checks"
    for c in r["parameters"]["required_status_checks"]
]


HOMES = Proof(
    lambda *a, check: subprocess.run(
        ["git", "-C", str(REPO), *a], capture_output=True, text=True
    ),
    lambda _path: None,  # GitHub is not asked here
    "",
    REQUIRED,
).workflows("HEAD")
ANOTHER = ".github/workflows/another.yml"
KINDS = {  # main's own run, one from main into a spec branch, one by hand, a joined one
    "main": ("push", "main"),
    "spec": ("pull_request", "main"),
    "hand": ("workflow_dispatch", "main"),
    "joined": ("push", "release/1-2-on-x"),
}
WORKFLOWS = {path: (REPO / path).read_text() for path in HOMES}


def load(root: Path):
    module = by_path.load(SCRIPT, "promote_live")
    module.ROOT = root
    return module


class FakeGitHubAndServer:
    """GitHub's check runs for any commit, and the server's /api/health/."""

    def __init__(self, test):
        self.test = test
        # name -> list of (id, status, conclusion, app slug); every required check green
        self.runs: dict[str, list[tuple[int, str, str | None, str]]] = {
            n: [(1, "completed", "success", "github-actions")] for n in REQUIRED
        }
        self.serving = None  # None: the server serves what live-server holds
        self.health_calls = 0
        self.checks_status = 200
        self.elsewhere: dict[str, list[tuple[int, str, str | None, str]]] = {}
        # main's own run, of a workflow file that does not hold the check
        self.another_file: dict[str, list[tuple[int, str, str | None, str]]] = {}

    def __call__(self, url, headers):
        if "/actions/runs?" in url:  # one suite for each file and kind of run
            sha = url.split("head_sha=")[1].split("&")[0]
            rows = [
                {"check_suite_id": f"{kind} {path}", "head_sha": sha, "event": event}
                | {"head_branch": branch, "path": f"{path}@refs/heads/{branch}"}
                for kind, (event, branch) in KINDS.items()
                for path in (*HOMES, ANOTHER)
            ]
            return 200, {"workflow_runs": rows}
        if "/check-runs" in url:
            home = {name: path for path, names in HOMES.items() for name in names}
            found = [("main", home.get(n), n, rows) for n, rows in self.runs.items()]
            for name, rows in self.elsewhere.items():
                found += [(kind, home[name], name, rows) for kind in list(KINDS)[1:]]
            found += [("main", ANOTHER, n, r) for n, r in self.another_file.items()]
            runs = [
                {
                    "id": i,
                    "name": n,
                    "status": s,
                    "conclusion": c,
                    "app": {"slug": app},
                    "check_suite": {"id": f"{kind} {path}"},
                }
                for kind, path, n, rows in found
                for i, s, c, app in rows
            ]
            return self.checks_status, {"check_runs": runs}
        if url.endswith("/api/health/"):
            self.health_calls += 1
            commit = (
                self.serving(self.health_calls)
                if callable(self.serving)
                else self.test.promote.remote_head("live-server")
            )
            return 200, {"status": "ok", "commit": commit}
        # the short way's questions (test_short_way.py): unanswered, so main is waited for
        assert "/repos/o/r/" in url, f"unexpected request {url}"
        return 404, None


class PromoteLive(unittest.TestCase):
    start: tempfile.TemporaryDirectory | None = None

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        base = Path(self.tmp.name)
        self.remote, self.root = base / "remote.git", base / "work"
        shutil.copytree(self.template(), base, dirs_exist_ok=True)
        self.git("remote", "set-url", "origin", str(self.remote))
        self.promote = load(self.root)
        self.promote.git = read_once(self.promote.git, self.remote)
        self.floor = self.promote.FLOOR = self.git("rev-parse", "HEAD^")
        self.fake = FakeGitHubAndServer(self)
        self.promote.fetch_json = self.fake
        self.now = 0.0
        self.promote.clock = lambda: self.now
        self.promote.sleep = self.advance
        env = {"GITHUB_REPOSITORY": "o/r", "GH_TOKEN": "t", "GITHUB_OUTPUT": ""}
        patcher = mock.patch.dict(os.environ, env)
        patcher.start()
        self.addCleanup(patcher.stop)

    def tearDown(self):
        self.tmp.cleanup()

    def template(self) -> str:
        """The start of every test, made once: the floor, then one merge."""
        if PromoteLive.start is None:
            PromoteLive.start = tempfile.TemporaryDirectory()
            base, kept = Path(PromoteLive.start.name), (self.remote, self.root)
            self.remote, self.root = base / "remote.git", base / "work"
            for args in (
                ["init", "-q", "--bare", "-b", "main", str(self.remote)],
                ["clone", "-q", str(self.remote), str(self.root)],
            ):
                subprocess.run(["git", *args], check=True, capture_output=True)
            self.git("config", "user.email", "t@t")
            self.git("config", "user.name", "t")
            # the throwaway main carries the real ruleset and workflows: the checks
            # waited for are its own
            self.merge({"docs/dev/main-ruleset.json": RULESET.read_text()} | WORKFLOWS)
            self.merge({"backend/apps/a.py": "1", "frontend/lib/a.dart": "1"})
            self.remote, self.root = kept
        return PromoteLive.start.name

    def advance(self, seconds):
        self.now += seconds

    def git(self, *args: str) -> str:
        return subprocess.run(
            ["git", "-C", str(self.root), *args],
            check=True,
            capture_output=True,
            text=True,
        ).stdout.strip()

    def merge(self, files: dict[str, str]) -> str:
        """A merge to main touching these files; returns its commit."""
        for name, text in files.items():
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "merge")
        self.git("push", "-q", "origin", "HEAD:main")
        return self.git("rev-parse", "HEAD")

    def live(self) -> dict[str, str]:
        return {
            side: self.promote.remote_head(branch)
            for side, (branch, _, _) in self.promote.SIDES.items()
        }

    def attempt(self, *argv: str) -> tuple[int, str]:
        """(exit code, everything said) of one promotion."""
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            code = self.promote.main(["--api", "https://server.test", *argv])
        return code, out.getvalue()

    def run_it(self) -> dict[str, str]:
        code, said = self.attempt()
        self.assertEqual(code, 0, said)
        return self.live()

    # ---- what moves (unchanged from before the gate) ----

    def test_the_first_run_makes_both_branches(self):
        head = self.git("rev-parse", "HEAD")
        self.assertEqual(self.run_it(), {"server": head, "app": head})

    def test_a_server_change_moves_only_the_server(self):
        first = self.run_it()
        head = self.merge({"backend/apps/a.py": "2"})
        self.assertEqual(self.run_it(), {"server": head, "app": first["app"]})

    def test_an_app_change_moves_only_the_app(self):
        first = self.run_it()
        head = self.merge({"frontend/lib/a.dart": "2"})
        self.assertEqual(self.run_it(), {"server": first["server"], "app": head})

    def test_tests_docs_and_tooling_move_nothing(self):
        first = self.run_it()
        self.merge(
            {
                "backend/tests/test_a.py": "x",
                "backend/CLAUDE.md": "x",
                "frontend/test/a_test.dart": "x",
                "frontend/test_screens/a.dart": "x",
                "frontend/README.md": "x",
                "docs/a.md": "x",
                "tool/a.py": "x",
                ".github/workflows/a.yml": "x",
                "contract_samples/a.json": "x",
            }
        )
        self.assertEqual(self.run_it(), first)

    def test_what_a_build_reads_moves_its_side(self):
        for name, side in (
            ("backend/pyproject.toml", "server"),
            ("backend/vercel.json", "server"),
            ("backend/apps/core/migrations/0099_x.py", "server"),
            ("frontend/pubspec.yaml", "app"),
            ("frontend/assets/a.png", "app"),
            ("frontend/vercel.json", "app"),
            ("frontend/tool/vercel_build.sh", "app"),
        ):
            before = self.run_it()
            head = self.merge({name: name + "changed"})
            after = self.run_it()
            self.assertEqual(after[side], head, name)
            other = "app" if side == "server" else "server"
            self.assertEqual(after[other], before[other], name)

    def test_a_missed_run_is_made_up_by_the_next(self):
        first = self.run_it()
        self.merge({"backend/apps/a.py": "2"})  # its run was cancelled: nothing moved
        head = self.merge({"docs/a.md": "x"})  # this merge ships nothing itself
        self.assertEqual(self.run_it(), {"server": head, "app": first["app"]})

    def test_an_older_run_arriving_late_does_not_move_a_branch_back(self):
        self.run_it()
        older = self.merge({"backend/apps/a.py": "2"})
        newer = self.merge({"backend/apps/a.py": "3"})
        self.run_it()  # the newer merge's run got there first
        self.git("checkout", "-q", older)
        code, said = self.attempt()
        self.assertEqual(code, 0, said)
        self.assertEqual(self.promote.remote_head("live-server"), newer)
        self.assertIn("already past", said)

    def test_a_dry_run_moves_nothing_and_asks_nobody(self):
        self.promote.fetch_json = None  # any request would raise
        code, said = self.attempt("--dry-run")
        self.assertEqual(code, 0, said)
        self.assertEqual(self.promote.remote_head("live-server"), "")
        self.assertIn("would move", said)

    # ---- 1. only a green main goes live ----

    def test_a_red_check_on_main_moves_nothing_and_says_which(self):
        first = self.run_it()
        self.merge({"backend/apps/a.py": "2", "frontend/lib/a.dart": "2"})
        name = REQUIRED[-1]
        self.fake.runs[name] = [(2, "completed", "failure", "github-actions")]
        code, said = self.attempt()
        self.assertEqual(code, 1)
        self.assertEqual(self.live(), first)
        self.assertIn("main is red", said)
        self.assertIn(f"{name} (failure)", said)
        self.assertIn("new merge to main", said)  # what fixes it

    def test_a_round_main_skipped_with_no_proof_says_how_to_run_it(self):
        """Named as GitHub names what it skipped: most required names are not there."""
        first = self.run_it()
        head = self.merge({"backend/apps/a.py": "2", "frontend/lib/a.dart": "2"})
        raw = {p: names_when_skipped(p) if may_skip(p) else HOMES[p] for p in HOMES}
        self.fake.runs = {
            name: [(2, "completed", ended, "github-actions")]
            for path, names in raw.items()
            for ended in ["skipped" if may_skip(path) else "success"]
            for name in names
        }
        there = set(REQUIRED) & set(self.fake.runs)
        self.assertTrue(there and there < set(REQUIRED), there)
        with mock.patch.dict(HOMES, raw):
            code, said = self.attempt()
        self.assertEqual(code, 1)
        self.assertEqual(self.live(), first)
        self.assertIn("not the short way", said)  # the proof was asked, and said no
        self.assertIn(fix_a_skipped_round(head), said)
        self.assertNotIn("main is red", said)

    def test_every_required_check_is_waited_for_none_by_name_here(self):
        """Each check the ruleset requires, missing on its own, holds the release."""
        first = self.run_it()
        self.merge({"backend/apps/a.py": "2"})
        everything = dict(self.fake.runs)
        for name in REQUIRED:
            with self.subTest(check=name):
                self.fake.runs = {n: r for n, r in everything.items() if n != name}
                code, said = self.attempt("--checks-wait", "60")
                self.assertEqual(code, 1)
                self.assertEqual(self.live(), first)
                self.assertIn(name, said)
                self.assertIn("still not done", said)

    def test_checks_still_running_are_waited_for_then_it_moves(self):
        self.run_it()
        head = self.merge({"backend/apps/a.py": "2"})
        name = REQUIRED[0]
        self.fake.runs[name] = [(2, "in_progress", None, "github-actions")]
        before = self.now
        real = self.promote.check_runs

        def finishing(sha):
            if self.now - before >= 90:
                self.fake.runs[name] = [(3, "completed", "success", "github-actions")]
            return real(sha)

        self.promote.check_runs = finishing
        self.assertEqual(self.run_it()["server"], head)
        self.assertGreaterEqual(self.now - before, 90)

    def test_a_check_that_never_finishes_times_out_saying_what_is_missing(self):
        first = self.run_it()
        self.merge({"backend/apps/a.py": "2"})
        self.fake.runs[REQUIRED[0]] = [(2, "queued", None, "github-actions")]
        code, said = self.attempt("--checks-wait", "600")
        self.assertEqual(code, 1)
        self.assertEqual(self.live(), first)
        self.assertGreaterEqual(self.now, 600)
        self.assertIn("after 10 minutes", said)
        self.assertIn(REQUIRED[0], said)

    def test_a_green_check_posted_by_anything_but_github_actions_does_not_count(self):
        first = self.run_it()
        self.merge({"backend/apps/a.py": "2"})
        self.fake.runs[REQUIRED[0]] = [(9, "completed", "success", "someone-elses-app")]
        code, _ = self.attempt("--checks-wait", "60")
        self.assertEqual(code, 1)
        self.assertEqual(self.live(), first)

    def test_a_green_run_of_other_code_on_the_same_commit_does_not_count(self):
        """A pull request from main into a spec branch, or a run by hand, puts newer checks
        on main's commit: they did not test what goes live."""
        first = self.run_it()
        self.merge({"backend/apps/a.py": "2"})
        name = REQUIRED[0]
        self.fake.elsewhere[name] = [(9, "completed", "success", "github-actions")]
        self.fake.runs[name] = [(2, "completed", "failure", "github-actions")]
        code, said = self.attempt()
        self.assertEqual(code, 1)
        self.assertIn(f"{name} (failure)", said)
        self.fake.runs[name] = []
        code, _ = self.attempt("--checks-wait", "60")
        self.assertEqual(code, 1)
        self.assertEqual(self.live(), first)

    def test_a_check_of_the_same_name_in_another_workflow_file_does_not_count(self):
        first = self.run_it()
        self.merge({"backend/apps/a.py": "2"})
        name = REQUIRED[0]
        self.fake.another_file[name] = [(9, "completed", "success", "github-actions")]
        self.fake.runs[name] = [(2, "completed", "failure", "github-actions")]
        code, said = self.attempt()
        self.assertEqual(code, 1)
        self.assertIn(f"{name} (failure)", said)
        self.fake.runs[name] = []
        code, _ = self.attempt("--checks-wait", "60")
        self.assertEqual(code, 1)
        self.assertEqual(self.live(), first)

    def test_a_check_two_files_claim_moves_nothing(self):
        first = self.run_it()
        copy = next(iter(WORKFLOWS.values()))
        self.merge({"backend/apps/a.py": "2", ANOTHER: copy})
        code, said = self.attempt()
        self.assertEqual(code, 1)
        self.assertIn("which workflow makes each check?", said)
        self.assertEqual(self.live(), first)

    def test_one_lost_answer_refuses_nothing(self):
        self.run_it()
        real, lost = self.fake, []

        def flaky(url, headers):
            if "/check-runs" in url and len(lost) < len(answers):
                lost.append(url)
                return answers[len(lost) - 1], None
            return real(url, headers)

        self.promote.fetch_json = flaky
        for answers in ((0, 502), (403, 429)):  # the last two: asked too often
            lost.clear()
            head = self.merge({"backend/apps/a.py": f"{answers}"})
            self.assertEqual(self.run_it()["server"], head)

    def test_an_answer_cut_off_midway_is_no_answer(self):
        with mock.patch("urllib.request.urlopen") as asked:
            opened = asked.return_value.__enter__.return_value
            opened.read.side_effect = http.client.IncompleteRead(b"{")
            self.assertEqual(load(self.root).fetch_json("https://x", {}), (0, None))

    def test_by_hand_without_a_token_the_note_stops_nothing(self):
        self.run_it()
        head = self.merge({"backend/apps/a.py": "2"})
        with mock.patch.dict(os.environ, {"GH_TOKEN": "", "GITHUB_TOKEN": ""}):
            code, said = self.attempt("--skip-waits")
        self.assertEqual(code, 0, said)
        self.assertEqual(self.promote.remote_head("live-server"), head)

    def test_a_re_run_that_passed_replaces_the_failure(self):
        self.run_it()
        head = self.merge({"backend/apps/a.py": "2"})
        self.fake.runs[REQUIRED[0]] = [
            (5, "completed", "failure", "github-actions"),
            (6, "completed", "success", "github-actions"),
        ]
        self.assertEqual(self.run_it()["server"], head)

    def test_when_github_cannot_list_the_checks_nothing_moves(self):
        first = self.run_it()
        self.merge({"backend/apps/a.py": "2"})
        self.fake.checks_status = 403
        code, said = self.attempt()
        self.assertEqual(code, 1)
        self.assertEqual(self.live(), first)
        self.assertIn("checks: read", said)

    # ---- 2. the server goes first ----

    def test_when_both_change_the_app_moves_only_once_the_server_serves_the_commit(
        self,
    ):
        first = self.run_it()
        head = self.merge({"backend/apps/a.py": "2", "frontend/lib/a.dart": "2"})
        seen = []

        def slow_build(calls):
            # what live-app holds at each look: it must not move before the server serves
            seen.append(self.promote.remote_head("live-app"))
            return head if calls >= 3 else first["server"]

        self.fake.serving = slow_build
        self.fake.health_calls = 0
        self.assertEqual(self.run_it(), {"server": head, "app": head})
        self.assertEqual(seen, [first["app"]] * 3)

    def test_a_server_that_never_serves_its_commit_keeps_the_old_app(self):
        first = self.run_it()
        head = self.merge({"backend/apps/a.py": "2", "frontend/lib/a.dart": "2"})
        self.fake.serving = lambda calls: first["server"]  # the build failed in Vercel
        code, said = self.attempt("--health-wait", "300")
        self.assertEqual(code, 1)
        self.assertEqual(self.live(), {"server": head, "app": first["app"]})
        self.assertIn("never goes live ahead of its", said)
        self.assertIn("Instant Rollback", said)

    def test_an_app_change_waits_for_a_server_that_is_not_serving_its_branch(self):
        """The promise is about what serves, not about this run: a server whose last
        build never arrived holds back an app-only change too."""
        first = self.run_it()
        self.merge({"frontend/lib/a.dart": "2"})
        self.fake.serving = lambda calls: "0" * 40  # serving something older
        code, _ = self.attempt("--health-wait", "60")
        self.assertEqual(code, 1)
        self.assertEqual(self.live(), first)

    # ---- 3. only forward ----

    def test_a_live_branch_moved_off_to_the_side_is_refused_and_nothing_moves(self):
        first = self.run_it()
        self.git("checkout", "-q", "-b", "side", first["server"])
        stray = self.merge_on_branch({"backend/apps/a.py": "by hand"})
        self.git("push", "-q", "-f", "origin", f"{stray}:refs/heads/live-server")
        self.git("checkout", "-q", "main")
        self.merge({"backend/apps/a.py": "2", "frontend/lib/a.dart": "2"})
        code, said = self.attempt()
        self.assertEqual(code, 1)
        self.assertEqual(self.live(), {"server": stray, "app": first["app"]})
        self.assertIn("not in the history", said)
        self.assertIn("only the release job moves the live branches", said)

    def merge_on_branch(self, files):
        for name, text in files.items():
            (self.root / name).write_text(text)
        self.git("commit", "-q", "-am", "by hand")
        return self.git("rev-parse", "HEAD")

    # ---- 4. never below the floor ----

    def test_a_commit_without_the_floor_is_refused_even_by_hand(self):
        self.run_it()
        self.git("checkout", "-q", "-b", "later", "main")
        self.promote.FLOOR = self.merge_on_branch({"backend/apps/a.py": "floor"})
        self.git("checkout", "-q", "main")
        head = self.merge({"backend/apps/a.py": "2"})  # does not contain the new floor
        for argv in ((), ("--skip-waits",)):
            with self.subTest(argv=argv):
                code, said = self.attempt(*argv)
                self.assertEqual(code, 1)
                self.assertNotEqual(self.promote.remote_head("live-server"), head)
                self.assertIn("older than the rollback floor", said)
                self.assertIn("roll forward", said)

    def test_the_real_floor_is_the_commit_that_took_is_ready_out_of_the_model(self):
        floor = load(REPO).FLOOR
        self.assertRegex(floor, r"^[0-9a-f]{40}$")
        found = subprocess.run(
            ["git", "-C", str(REPO), "log", "-1", "--format=%s", floor],
            capture_output=True,
            text=True,
        )
        if found.returncode != 0:
            self.skipTest("a shallow checkout without the floor commit")
        self.assertIn("(#81)", found.stdout)
        ancestor = subprocess.run(
            ["git", "-C", str(REPO), "merge-base", "--is-ancestor", floor, "HEAD"]
        )
        shallow = subprocess.run(
            ["git", "-C", str(REPO), "rev-parse", "--is-shallow-repository"],
            capture_output=True,
            text=True,
        ).stdout.strip()
        if ancestor.returncode != 0 and shallow == "true":
            # GitHub's checkout is one commit deep: the floor can be there (a later fetch)
            # with the history between it and HEAD cut, so ancestry cannot be proved
            self.skipTest("a shallow checkout that cannot link the floor to HEAD")
        self.assertEqual(ancestor.returncode, 0)

    def test_the_docs_point_at_the_floor_in_the_code_and_repeat_no_commit(self):
        for doc in ("docs/dev/deploy-vercel.md", "docs/dev/status.md"):
            text = (REPO / doc).read_text()
            with self.subTest(doc=doc):
                self.assertIn("tool/promote_live.py", text)
                self.assertNotIn("e8f50b5", text)  # one place holds the floor: the code

    # ---- when the gate itself is broken ----

    def test_a_person_can_skip_the_waits_and_it_says_so_loudly(self):
        self.run_it()
        head = self.merge({"backend/apps/a.py": "2", "frontend/lib/a.dart": "2"})
        self.fake.runs = {}  # GitHub lists nothing: the gate would wait for ever
        self.fake.serving = lambda calls: ""
        code, said = self.attempt("--skip-waits")
        self.assertEqual(code, 0, said)
        self.assertEqual(self.live(), {"server": head, "app": head})
        self.assertIn("WARNING", said)

    def test_the_decision_alone(self):
        v = self.promote.verdict
        h, o = "a" * 40, "b" * 40
        self.assertTrue(v("server", "", h, "new", [], True).move)
        self.assertTrue(v("server", o, h, "ahead", ["backend/x.py"], True).move)
        self.assertFalse(v("server", o, h, "ahead", [], True).move)
        self.assertFalse(v("server", h, h, "same", [], True).move)
        self.assertFalse(v("app", o, h, "behind", [], True).move)
        for rel, floor_ok in (("diverged", True), ("ahead", False), ("same", False)):
            with self.subTest(rel=rel, floor_ok=floor_ok):
                with self.assertRaises(self.promote.Refused):
                    v("server", o, h, rel, ["backend/x.py"], floor_ok)

    def test_every_refusal_says_what_fixes_it(self):
        text = SCRIPT.read_text()
        refusals = re.findall(r"raise Refused\(\s*(.*?)\)\n", text, re.S)
        self.assertGreaterEqual(len(refusals), 8)
        for r in refusals:
            with self.subTest(refusal=r[:60]):
                self.assertRegex(
                    r,
                    r"(?i)fix|run |pass |look|find out|roll forward|tries again|needs",
                )


if __name__ == "__main__":
    unittest.main()
