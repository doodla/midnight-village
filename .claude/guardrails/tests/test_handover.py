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
            "owner_feedback": False,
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
                "## Spec and the owner's feedback",
                "## Changed files",
            ],
        )
        self.assertTrue(text.startswith("**READY**"))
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
        self.assertIn("| **FAILED** | 12 s | test-harness (background) |", text)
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
            "owner_feedback": False,
        }
        _, text = self.write(tip([done("analyze")], self.DRAWN, found))
        self.assertIn("- type_guard_test.dart: <why, in a sentence>", text)
        self.assertIn("| `VoteCopy.lock` | Lock | Lock my vote |", text)
        self.assertIn("**No spec file changed**", text)
        self.assertIn("owner-feedback.md` was not changed", text)

    def test_a_removed_break_needs_its_line_like_a_guard(self):
        """Off a pull request prove-guards only says it, so the builder learned it from a
        red check on GitHub (#332): the hand-over lists it beside the guard files."""
        gone = "the_whole_app_cross_origin_isolated"
        found = {
            "guards": [],
            "breaks": [
                [gone, f"{gone} is gone"],
                ["x_test.dart", "x_test.dart was added to NOT_YET_PROVED"],
            ],
            "words": [],
            "specs": [],
            "screen_code": [],
            "owner_feedback": False,
        }
        _, text = self.write(tip([done("analyze")], self.DRAWN, found))
        self.assertIn("Guards changed", text)
        self.assertIn(f"- {gone}: <why, in a sentence>   ({gone} is gone)", text)
        self.assertIn("- x_test.dart: <why, in a sentence>", text)
        self.assertNotIn("No guard file is edited", text)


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


class EveryStep(unittest.TestCase):
    """Nothing the hand-over ran before is dropped: every step of the plan, and the
    pictures, each once; the fast ones (those that only lint) cheapest first, then the
    frontend test files in parts side by side, then the rest cheapest first."""

    def test_each_planned_step_runs_once_the_test_files_first_in_parts(self):
        tool = load(REPO)
        piece = tool.tool("piece_check")
        parts = tool.tool("handover_parts")
        changed = [
            "frontend/lib/app.dart",
            "backend/apps/core/views.py",
            "contract_samples/http/x.json",
            "tool/heavy.py",
        ]
        planned = tool.steps_for(changed, piece)
        tests = [s for s in planned if "frontend test files" in s[0]]
        self.assertEqual(len(tests), 1, planned)
        steps = tool.every_step(changed, piece, ["09-vote"], "b" * 40, "a" * 40, 3)
        commands = [" ".join(c) for _, _, c in steps]
        self.assertEqual(len(commands), len(set(commands)), "each step once")
        dealt = [s for s in steps if parts.together(s[0])]
        self.assertEqual(len(dealt), 3)
        self.assertEqual(
            sorted(w for _, _, c in dealt for w in c if w.endswith("_test.dart")),
            sorted(w for w in tests[0][2] if w.endswith("_test.dart")),
        )
        others = {" ".join(c) for s in planned if s not in tests for c in [s[2]]}
        self.assertLessEqual(others, set(commands))
        pictures = [w for w, _, _ in steps].index(tool.handover_file.PICTURES)
        self.assertEqual(
            set(commands) - others - {" ".join(c) for _, _, c in dealt},
            {commands[pictures]},
        )
        fast = [w for w, _, c in steps if piece.is_fast(c)]
        self.assertEqual(
            sorted(fast),
            sorted(
                ["analyze", "format", "checks (lint, format, types, links, file sizes)"]
            ),
        )
        self.assertEqual(
            [w for w, _, _ in steps[: len(fast)]], fast, "the fast ones first"
        )
        self.assertEqual(steps[len(fast) : len(fast) + 3], dealt, "then the parts")
        for part in (steps[: len(fast)], steps[len(fast) + 3 :]):
            costs = [tool.guess(w, c, piece) for w, _, c in part]
            self.assertEqual(costs, sorted(costs), "each part cheapest first")


if __name__ == "__main__":
    unittest.main()
