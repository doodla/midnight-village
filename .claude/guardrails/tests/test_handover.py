"""`just handover` (tool/handover.py): what it refuses, and what its file says.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import importlib.util
import io
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]


def load(root: Path):
    spec = importlib.util.spec_from_file_location(
        "handover", REPO / "tool" / "handover.py"
    )
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    module.ROOT = root
    return module


class Refusals(unittest.TestCase):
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


class Pictures(unittest.TestCase):
    """The pictures belong to their step: kept with it, drawn again with it, and READY
    never describes contact sheets that are not there."""

    def test_pictures_drawn_on_this_commit_are_not_drawn_again(self):
        pictures = load(REPO).tool("handover_pictures")
        drawn = []
        pictures.draw = lambda checkout, states, w, h, out, what: (
            drawn.append(what) or True
        )
        pictures.base_checkout = lambda base: Path("/nowhere")
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            real_run = pictures.subprocess.run
            pictures.subprocess.run = lambda *a, **k: type(
                "Done",
                (),
                {
                    "returncode": 0,
                    "stdout": '{"changed": [], "new": [], "missing": [], "sheets": []}',
                    "stderr": "",
                },
            )()
            try:
                for size in pictures.SIZES:
                    (out / "run-aaaaaaaaaaaa" / f"{size[0]}x{size[1]}").mkdir(
                        parents=True
                    )
                with contextlib.redirect_stdout(io.StringIO()):
                    pictures.pictures(["09-vote"], "base", out, "a" * 40)
                    first = len(drawn)
                    pictures.pictures(["09-vote"], "base", out, "a" * 40)
                    self.assertEqual(first, 4)
                    self.assertEqual(len(drawn), 4, "the second run drew nothing again")
                    pictures.pictures(["09-vote", "08-talk"], "base", out, "a" * 40)
                    self.assertEqual(len(drawn), 8)
            finally:
                pictures.subprocess.run = real_run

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
    pictures, each once, cheapest first, the fast ones being those that only lint."""

    def test_each_planned_step_runs_once_cheapest_first_with_the_pictures(self):
        tool = load(REPO)
        piece = tool.tool("piece_check")
        changed = [
            "frontend/lib/app.dart",
            "backend/apps/core/views.py",
            "contract_samples/http/x.json",
            "tool/heavy.py",
        ]
        planned = {" ".join(c) for _, _, c in tool.steps_for(changed, piece)}
        steps = tool.every_step(changed, piece, ["09-vote"], "b" * 40, "a" * 40)
        commands = [" ".join(c) for _, _, c in steps]
        self.assertEqual(len(commands), len(set(commands)), "each step once")
        self.assertEqual(
            set(commands) - planned,
            {commands[[w for w, _, _ in steps].index(tool.handover_file.PICTURES)]},
        )
        self.assertLessEqual(planned, set(commands))
        costs = [tool.guess(w, c, piece) for w, _, c in steps]
        self.assertEqual(costs, sorted(costs))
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


if __name__ == "__main__":
    unittest.main()
