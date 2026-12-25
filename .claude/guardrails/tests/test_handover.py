"""`just handover` (tool/handover.py): what it refuses, and what its file says.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
import by_path  # noqa: E402


def load(root: Path):
    module = by_path.load(REPO / "tool" / "handover.py")
    module.ROOT = root
    return module


class Piece(unittest.TestCase):
    """A remote with main, and a clone on the piece's branch."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        top = Path(self.tmp.name)
        self.remote, self.root = top / "remote.git", top / "work"
        seed = top / "seed"
        seed.mkdir()
        self.git(seed, "init", "-q", "-b", "main")
        (seed / "a.txt").write_text("one\ntwo\nthree\n")
        self.commit(seed, "main")
        self.git(top, "clone", "-q", "--bare", str(seed), str(self.remote))
        self.git(top, "clone", "-q", str(self.remote), str(self.root))
        self.git(self.root, "checkout", "-q", "-b", "piece")
        (self.root / "b.txt").write_text("the piece\n")
        self.commit(self.root, "the piece")
        self.tool = load(self.root)

    def tearDown(self):
        self.tmp.cleanup()

    def git(self, where: Path, *args: str) -> str:
        return subprocess.run(
            [
                "git",
                "-C",
                str(where),
                "-c",
                "user.email=t@t",
                "-c",
                "user.name=t",
                *args,
            ],
            check=True,
            capture_output=True,
            text=True,
        ).stdout

    def commit(self, where: Path, message: str) -> None:
        self.git(where, "add", "-A")
        self.git(where, "commit", "-q", "-m", message)

    def push(self) -> None:
        self.git(self.root, "push", "-q", "-u", "origin", "piece")


class Refusals(Piece):
    def test_committed_pushed_and_mergeable_is_ready(self):
        self.push()
        self.assertEqual(self.tool.not_ready(), [])

    def test_uncommitted_work_is_refused_and_named(self):
        self.push()
        (self.root / "left.txt").write_text("forgotten\n")
        problems = self.tool.not_ready()
        self.assertEqual(len(problems), 1)
        self.assertIn("left.txt", problems[0])
        self.assertIn("git add -A && git commit", problems[0])

    def test_a_branch_that_is_not_pushed_is_refused_with_the_command(self):
        problems = self.tool.not_ready()
        self.assertEqual(len(problems), 1)
        self.assertIn("git push -u origin piece", problems[0])

    def test_a_commit_made_after_the_push_is_refused(self):
        self.push()
        (self.root / "b.txt").write_text("the piece, fixed\n")
        self.commit(self.root, "a fixing pass")
        problems = self.tool.not_ready()
        self.assertEqual(len(problems), 1)
        self.assertIn("another commit", problems[0])

    def test_a_conflict_with_main_is_refused_and_names_the_file(self):
        (self.root / "a.txt").write_text("one\nTWO, the piece's\nthree\n")
        self.commit(self.root, "the piece edits a line")
        self.push()
        other = Path(self.tmp.name) / "other"
        self.git(Path(self.tmp.name), "clone", "-q", str(self.remote), str(other))
        (other / "a.txt").write_text("one\ntwo, as main now has it\nthree\n")
        self.commit(other, "main moves")
        self.git(other, "push", "-q", "origin", "main")
        problems = self.tool.not_ready()
        self.assertEqual(len(problems), 1)
        self.assertIn("a.txt", problems[0])
        self.assertIn("git merge origin/main", problems[0])

    def test_main_moving_without_a_conflict_is_not_a_refusal(self):
        self.push()
        other = Path(self.tmp.name) / "other"
        self.git(Path(self.tmp.name), "clone", "-q", str(self.remote), str(other))
        (other / "c.txt").write_text("elsewhere\n")
        self.commit(other, "main moves elsewhere")
        self.git(other, "push", "-q", "origin", "main")
        self.assertEqual(self.tool.not_ready(), [])

    def test_main_itself_is_not_a_piece(self):
        self.git(self.root, "checkout", "-q", "main")
        problems = self.tool.not_ready()
        self.assertIn("git switch -c", problems[0])

    def test_nothing_runs_when_it_refuses(self):
        said = io.StringIO()
        with contextlib.redirect_stderr(said):
            code = self.tool.main([str(Path(self.tmp.name) / "handover.md")])
        self.assertEqual(code, 1)
        self.assertIn("Nothing was run", said.getvalue())
        self.assertFalse((Path(self.tmp.name) / "handover.md").exists())


class GitHubJudges(Piece):
    """The hand-over opens the draft, and READY is taken back once main moved in its files."""

    def setUp(self):
        super().setUp()
        (self.root / ".gitignore").write_text("build/\n")
        self.commit(self.root, "what the steps write")
        self.push()
        self.file = Path(self.tmp.name) / "handover.md"
        self.github, self.run_ = self.tool.handover_github, self.tool.handover_run
        self.none = self.github.NoPull("this branch has no open pull request")
        self.step = ("a check", ".", ["true"])
        fake = {
            "piece_check": SimpleNamespace(
                changed_files=lambda base: ["b.txt"],
                plan=lambda changed: [self.step],
                is_fast=lambda command: command == ["true"],
                guess=lambda what, command: 1,
                minutes=str,
            ),
            "piece_screens": None,
            "handover_pictures": SimpleNamespace(
                reached_states=lambda *_: ([], ""), seen_not_drawn=lambda *_: []
            ),
        }
        facts = {"guards": [], "words": [], "specs": [], "screen_code": []}
        for where, name, new in (
            (self.tool, "tool", fake.get),
            (self.tool.handover_file, "facts", lambda *_: facts),
            (self.tool.app_tests, "left_out", lambda *_: []),
            (self.run_, "ROOT", self.root),
            (self.run_, "start", mock.Mock()),
        ):
            self.enterContext(mock.patch.object(where, name, new))
        self.start = self.run_.start

    def main(self, *more, pull=7) -> tuple[int, str]:
        said = io.StringIO()
        answer = mock.Mock(side_effect=[pull], return_value=pull)
        with (
            mock.patch.object(self.github, "pull_request", answer),
            contextlib.redirect_stderr(said),
            contextlib.redirect_stdout(said),
        ):
            return self.tool.main([str(self.file), *more]), said.getvalue()

    def test_without_a_pull_request_or_words_for_one_nothing_runs(self):
        code, said = self.main(pull=self.none)
        self.assertEqual(code, 1)
        self.assertIn("--draft <that file>", said)
        self.assertFalse(self.file.exists())

    def test_the_draft_is_opened_after_the_fast_steps_and_never_on_a_red_one(self):
        words = Path(self.tmp.name) / "words.md"
        words.write_text("fix: the piece\n\nIt works.\n")
        opened = mock.Mock(return_value=9)
        with (
            mock.patch.object(self.github, "open_draft", opened),
            mock.patch.object(self.github, "words", return_value=("fix: it", "b\n")),
        ):
            self.step = ("a check", ".", ["false"])
            with mock.patch.object(
                self.tool.tool("piece_check"), "is_fast", lambda c: c == ["false"]
            ):
                code, _ = self.main("--draft", str(words), pull=self.none)
            self.assertEqual((code, opened.call_count), (1, 0))
            self.step = ("a check", ".", ["true"])
            code, said = self.main("--draft", str(words), pull=self.none)
        self.assertEqual((code, opened.call_count), (3, 1), said)
        self.assertIn("opened pull request #9, a draft", said)
        self.assertEqual(self.start.call_count, 1)
        self.assertIn("- Pull request #9.", self.file.read_text())

    def green(self) -> None:
        self.main()
        path = self.run_.state_path(self.git(self.root, "rev-parse", "HEAD").strip())
        state = self.run_.load(path)
        for step in state["steps"]:
            step.update(status="passed", seconds=1)
        self.assertEqual(self.run_.publish(state, path), "READY")

    def main_moves(self, name: str, text: str) -> None:
        other = Path(self.tmp.name) / "other"
        self.git(Path(self.tmp.name), "clone", "-q", str(self.remote), str(other))
        (other / name).write_text(text)
        self.commit(other, "main moves")
        self.git(other, "push", "-q", "origin", "main")

    def first(self) -> str:
        return self.file.read_text().splitlines()[0]

    def test_ready_stays_when_main_moved_elsewhere(self):
        self.green()
        self.main_moves("c.txt", "elsewhere\n")
        self.assertEqual(self.main("--wait")[0], 0)
        self.assertTrue(self.first().startswith("**READY**"), self.first())

    def test_ready_is_taken_back_when_main_changed_the_same_file(self):
        self.green()
        self.main_moves("b.txt", "the piece\n")  # the same words: git sees no conflict
        code, _ = self.main("--wait")
        self.assertEqual(code, 1)
        self.assertRegex(self.first(), r"NOT READY.*origin/main changed `b.txt` too")

    def test_ready_is_taken_back_when_the_branch_moved_or_clashes(self):
        self.green()
        self.main_moves("b.txt", "other words\n")
        self.assertEqual(self.main("--wait")[0], 1)
        self.assertRegex(self.first(), r"NOT READY.*it was READY, but .*conflicts")

    def test_a_step_that_ended_while_this_start_planned_is_not_run_again(self):
        real = self.run_.holder

        def holder():
            path = self.run_.state_path(
                self.tool.git("rev-parse", "HEAD").stdout.strip()
            )
            step: dict = {"what": "a check", "folder": ".", "command": ["true"]}
            step.update(part="fast", status="passed", seconds=77)
            path.write_text(json.dumps({**self.planned, "steps": [step]}))
            return real()

        self.main()
        path = self.run_.state_path(self.git(self.root, "rev-parse", "HEAD").strip())
        self.planned = self.run_.load(path)
        path.unlink()
        with mock.patch.object(self.run_, "holder", holder):
            self.main()
        self.assertIn("77 s", self.file.read_text())


class Target(Piece):
    """Where the hand-over may write: a new file, or an earlier hand-over file; never a
    file git tracks, never any other that is already there."""

    def run_main(self, name: Path) -> tuple[int, str]:
        said = io.StringIO()
        with (
            contextlib.redirect_stderr(said),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            code = self.tool.main([str(name), "--plan"])
        return code, said.getvalue()

    def test_a_file_git_tracks_is_refused_and_left_byte_for_byte(self):
        source = self.root / "b.txt"
        before = source.read_bytes()
        code, said = self.run_main(source)
        self.assertEqual(code, 2)
        self.assertEqual(source.read_bytes(), before)
        self.assertEqual(said.count("\n"), 1, "one line")
        self.assertIn("tracked by git", said)
        self.assertIn("new file in your scratchpad", said)
        self.assertEqual(self.git(self.root, "status", "--porcelain"), "")

    def test_a_tracked_file_deleted_from_the_folder_is_still_refused(self):
        (self.root / "b.txt").unlink()
        code, _ = self.run_main(self.root / "b.txt")
        self.assertEqual(code, 2)
        self.assertFalse((self.root / "b.txt").exists())

    def test_any_other_file_that_is_there_is_refused_and_left(self):
        other = Path(self.tmp.name) / "notes.md"
        other.write_text("my notes\n")
        code, said = self.run_main(other)
        self.assertEqual(code, 2)
        self.assertEqual(other.read_text(), "my notes\n")
        self.assertIn("not an earlier hand-over", said)
        folder = Path(self.tmp.name) / "folder"
        folder.mkdir()
        self.assertEqual(self.run_main(folder)[0], 2)

    def test_a_new_file_and_an_earlier_hand_over_file_are_places_for_it(self):
        target = self.tool.handover_target
        fresh = Path(self.tmp.name) / "scratch" / "handover.md"
        self.assertIsNone(target.refusal(fresh))
        earlier = Path(self.tmp.name) / "earlier.md"
        earlier.write_text(
            "**READY**: every step passed on abc.\n\n# Hand-over: piece at abc\n"
        )
        self.assertIsNone(target.refusal(earlier))
        code, said = self.run_main(fresh)
        self.assertEqual(code, 1, "past the target: the branch is not pushed yet")
        self.assertNotIn("refused", said)

    def test_the_usage_line_says_what_the_file_is(self):
        said = io.StringIO()
        with contextlib.redirect_stderr(said):
            self.assertEqual(self.tool.main([]), 2)
        self.assertIn("the file the hand-over writes", said.getvalue())

    def test_a_refused_target_is_never_saved_and_a_tracked_one_is_dropped(self):
        run = self.tool.handover_run
        run.ROOT = self.root
        path = Path(self.tmp.name) / "tip" / "state.json"
        tracked = self.root / "b.txt"
        fresh = Path(self.tmp.name) / "handover.md"
        run.add_target(path, tracked)
        run.add_target(path, fresh)
        self.assertEqual(run.targets(path), [fresh])
        saved = (path.parent / "targets.txt").read_text()
        self.assertNotIn("b.txt", saved)
        (path.parent / "targets.txt").write_text(f"{tracked}\n{fresh}\n")
        self.assertEqual(run.targets(path), [fresh], "a saved one git tracks goes")


def tip(steps, pictures=None, found=None, states=("09-vote",), stopped=""):
    return {
        "root": str(REPO),
        "branch": "piece",
        "head": "a" * 40,
        "behind": 2,
        "changed": ["frontend/lib/x.dart"],
        "states": list(states),
        "why_all": "",
        "bound": 270,
        "pictures": pictures,
        "run": {"stopped": stopped},
        "found": found
        or {
            "guards": [],
            "words": [],
            "specs": [],
            "screen_code": [],
        },
        "steps": steps,
    }


def done(what, status="passed", **more):
    return {
        "what": what,
        "folder": ".",
        "command": ["just", what],
        "part": "slow",
        "status": status,
        "seconds": 12,
        **more,
    }


class TheFile(unittest.TestCase):
    """The hand-over file has one shape, and its first line says READY only when every step
    passed on the tip it names."""

    DRAWN = {
        "changed": ["09-vote"],
        "new": [],
        "missing": [],
        "sheets": ["/x/sheet-1.png"],
    }

    def write(self, state):
        files = load(REPO).handover_file
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "out" / "handover.md"
            said = files.write(state, [path])
            return said, path.read_text()

    def test_every_section_is_there_in_order(self):
        said, text = self.write(tip([done("analyze")], self.DRAWN))
        self.assertEqual(said, "READY")
        heads = [line for line in text.splitlines() if line.startswith("#")]
        self.assertEqual(
            [h.split(",")[0].split(" (")[0] for h in heads],
            [
                "# Hand-over: piece at aaaaaaaaa",
                "## Ready",
                "## Checks",
                "## Screens",
                "## For the pull request",
                "## Words",
                "## Spec",
                "## Changed files",
            ],
        )
        self.assertTrue(text.startswith("**READY**"))
        self.assertIn("`/x/<state>-<width>x<height>.png`", text)
        self.assertLess(text.index("/x/sheet-1.png"), text.index("## Ready"))

    def test_a_failed_step_is_not_ready_and_its_first_failure_is_named(self):
        bad = done(
            "test-harness", "FAILED", first_failure="FAILED test_vote", log="/l.log"
        )
        said, text = self.write(tip([done("analyze"), bad], self.DRAWN))
        self.assertEqual(said, "FAILED")
        self.assertTrue(
            text.startswith("**NOT READY**: `test-harness` FAILED"), text[:120]
        )
        self.assertIn("FAILED test_vote", text.splitlines()[0])
        self.assertIn("`just handover --again <file>`", text.splitlines()[0])
        self.assertIn("| **FAILED** | 12 s | here | test-harness (background) |", text)
        self.assertIn("`/l.log`", text)

    def test_running_and_not_started_can_never_be_read_as_ready(self):
        steps = [
            done("analyze"),
            done("test-fast", "running", since=0, log="/r.log"),
            done("test-harness", "not yet started"),
        ]
        said, text = self.write(tip(steps))
        self.assertEqual(said, "RUNNING")
        first = text.splitlines()[0]
        self.assertTrue(first.startswith("**NOT READY**: STILL RUNNING"), first)
        self.assertIn("2 of 3 steps", first)
        self.assertNotIn("**READY", text)
        self.assertIn("| running |", text)
        self.assertIn("| not yet started | - |", text)
        self.assertIn("Not drawn yet", text)

    def test_a_stopped_run_says_why_and_is_not_ready(self):
        steps = [done("analyze"), done("test-fast", "not yet started")]
        said, text = self.write(tip(steps, stopped="the branch moved to bbbbbbbbb"))
        self.assertEqual(said, "STOPPED")
        self.assertIn("the branch moved to bbbbbbbbb", text.splitlines()[0])
        self.assertNotIn("**READY", text)

    def test_a_state_that_could_not_be_drawn_is_not_ready(self):
        shots = {"changed": [], "new": [], "missing": ["09-vote"], "sheets": []}
        said, text = self.write(tip([done("analyze")], shots))
        self.assertEqual(said, "FAILED")
        self.assertIn("FAILED to draw", text)

    def test_a_step_kept_from_an_earlier_run_says_so(self):
        _, text = self.write(tip([done("analyze", kept=True)], self.DRAWN))
        self.assertIn("passed earlier on this same commit", text)

    def test_guards_words_and_a_missing_spec_are_spelled_out(self):
        found = {
            "guards": ["frontend/test/x/type_guard_test.dart"],
            "words": [("VoteCopy.lock", "Lock", "Lock my vote")],
            "specs": [],
            "screen_code": ["frontend/lib/features/game/vote.dart"],
        }
        _, text = self.write(tip([done("analyze")], self.DRAWN, found))
        self.assertIn("- type_guard_test.dart: <why, in a sentence>", text)
        self.assertIn("| `VoteCopy.lock` | Lock | Lock my vote |", text)
        self.assertIn("**No spec file changed**", text)
        self.assertNotIn("owner-feedback", text)


class Pictures(unittest.TestCase):
    """The pictures belong to their step: kept with it, drawn again with it, and READY
    never describes contact sheets that are not there (what is drawn and when:
    test_handover_pictures.py)."""

    def kept(self, tmp: Path, again: bool, sheet_there: bool = True) -> dict:
        """A tip whose pictures passed and whose harness failed, as `just handover
        [--again]` builds it on the same commit."""
        run, files = load(REPO).handover_run, load(REPO).handover_file
        sheet = tmp / "sheet-1.png"
        if sheet_there:
            sheet.write_bytes(b"png")
        path = tmp / "state.json"
        shots = {
            "changed": ["09-vote"],
            "new": [],
            "missing": [],
            "sheets": [str(sheet)],
        }
        (tmp / "pictures.json").write_text(json.dumps(shots))
        before = {
            "steps": [
                {**done(files.PICTURES), "command": ["draw"]},
                done("harness", "FAILED", first_failure="flake", log="/l.log"),
            ]
        }
        steps = [(files.PICTURES, ".", ["draw"]), ("harness", ".", ["just", "harness"])]
        state = tip(run.steps_state(steps, lambda c: False, before, again))
        run.drawn(state, path)
        return state

    def test_again_keeps_the_pictures_of_the_pictures_step_it_keeps(self):
        files = load(REPO).handover_file
        with tempfile.TemporaryDirectory() as tmp:
            state = self.kept(Path(tmp), again=True)
            self.assertEqual(state["steps"][0]["status"], "passed")
            self.assertEqual(state["steps"][1]["status"], "not yet started")
            state["steps"][1].update(status="passed", seconds=9)
            self.assertEqual(files.verdict(state), "READY")
            self.assertIn(f"- {tmp}/sheet-1.png", files.render(state))

    def test_a_kept_pictures_step_whose_sheets_are_gone_is_drawn_again(self):
        with tempfile.TemporaryDirectory() as tmp:
            state = self.kept(Path(tmp), again=False, sheet_there=False)
            self.assertEqual(state["steps"][0]["status"], "not yet started")
            self.assertIsNone(state["pictures"])

    def test_a_passed_pictures_step_without_its_pictures_is_never_ready(self):
        files = load(REPO).handover_file
        state = tip([{**done(files.PICTURES)}, done("harness")], pictures=None)
        self.assertNotEqual(files.verdict(state), "READY")
        self.assertNotIn("**READY", files.render(state))


class EveryStep(Piece):
    """The hand-over runs what `just piece-check` runs, and the pictures; what piece-check
    passed on these files is kept, not run again. GitHub runs the whole suite."""

    CHANGED = (
        "frontend/lib/app.dart",
        "backend/apps/core/views.py",
        "contract_samples/http/x.json",
        "tool/heavy.py",
    )

    def test_the_steps_are_piece_checks_own_and_the_pictures(self):
        tool = load(REPO)
        piece = tool.tool("piece_check")
        planned = piece.plan(list(self.CHANGED))
        steps = tool.every_step(self.CHANGED, piece, ["09-vote"], "b" * 40, "a" * 40)
        pictures = [s for s in steps if s[0] == tool.handover_file.PICTURES]
        self.assertEqual(len(pictures), 1)
        self.assertEqual(steps.pop()[0], tool.handover_file.WALL, "last: GitHub")
        self.assertCountEqual([s for s in steps if s not in pictures], planned)
        fast = [piece.is_fast(c) for _, _, c in steps]
        self.assertEqual(fast, sorted(fast, reverse=True), "the fast ones first")
        for part in (True, False):
            costs = [
                tool.guess(w, c, piece) for w, _, c in steps if piece.is_fast(c) is part
            ]
            self.assertEqual(costs, sorted(costs), "each part cheapest first")

    def test_the_plan_and_the_file_say_what_no_test_here_sees(self):
        (self.root / "frontend").mkdir()
        (self.root / "frontend/pubspec.yaml").write_text("name: x\n")
        self.commit(self.root, "a package")
        piece = load(REPO).tool("piece_check")
        piece.ROOT = self.root
        self.tool.tool = lambda name: SimpleNamespace(
            reached_states=lambda *_: ([], ""), seen_not_drawn=lambda *_: []
        )
        state, _ = self.tool.tip_state(["--plan"], piece)
        line = "o app test here sees (1): pubspec.yaml"
        self.assertIn(f"  n{line}", self.tool.plan_text(state, piece))
        text = self.tool.handover_file.render(
            {**tip([done("harness")]), "left_out": state["left_out"]}
        )
        self.assertIn(f"- N{line}.", text)

    def test_no_command_names_the_tool_that_planned_it(self):
        """piece-check keeps a pass by its command: one that holds the planning script's
        own interpreter is another command when the hand-over plans it."""
        tool = load(REPO)
        for what, _, command in tool.tool("piece_check").plan(list(self.CHANGED)):
            self.assertNotIn(sys.executable, command, what)

    def state(self) -> list[dict]:
        """The tip's steps as `just handover` finds them: one check, one test step."""
        kept = self.tool.piece_kept.Kept(self.root)
        steps = [("tests", ".", ["just", "tests"]), ("more", ".", ["just", "more"])]
        return self.tool.handover_run.steps_state(
            steps, lambda c: False, None, False, kept
        )

    def passed_in_piece_check(self) -> None:
        kept = self.tool.piece_kept.Kept(self.root)
        _, token = kept.before(".", ["just", "tests"])
        kept.after(token, True)

    def test_what_piece_check_passed_before_the_commit_is_kept(self):
        (self.root / "b.txt").write_text("the piece, finished\n")
        self.passed_in_piece_check()
        self.commit(self.root, "the piece, finished")
        tests, more = self.state()
        self.assertEqual(tests["status"], "passed")
        self.assertEqual(more["status"], "not yet started")
        text = "\n".join(self.tool.handover_file.step_rows({"steps": [tests, more]}))
        self.assertIn("passed in `just piece-check`", text)

    def test_a_pass_from_before_an_edit_is_never_kept(self):
        self.passed_in_piece_check()
        (self.root / "b.txt").write_text("edited since\n")
        self.commit(self.root, "an edit")
        self.assertEqual(self.state()[0]["status"], "not yet started")

    def test_a_pass_from_before_git_tracked_a_new_file_is_never_kept(self):
        """A check that lists tracked files (tool/doc_lines.py) passed without seeing it."""
        (self.root / "new.md").write_text("a line of far too many characters\n")
        self.passed_in_piece_check()
        self.assertEqual(self.state()[0]["status"], "not yet started", "not committed")
        self.commit(self.root, "a new file")
        self.assertEqual(self.state()[0]["status"], "not yet started")
        self.passed_in_piece_check()
        self.assertEqual(self.state()[0]["status"], "passed")

    def test_a_pass_from_before_a_changed_file_mode_was_committed_is_never_kept(self):
        self.passed_in_piece_check()
        (self.root / "b.txt").chmod(0o755)
        self.passed_in_piece_check()
        self.commit(self.root, "run it")
        self.assertEqual(self.state()[0]["status"], "not yet started")

    def test_a_pass_on_files_that_are_not_the_committed_ones_is_not_kept(self):
        (self.root / "b.txt").write_text("not committed\n")
        self.passed_in_piece_check()
        self.assertEqual(self.state()[0]["status"], "not yet started")


if __name__ == "__main__":
    unittest.main()
