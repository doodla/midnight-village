"""`just prove-guards` (tool/prove_guards.py): a guard counts only if a recorded break proves it bites.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
GUARDRAILS = ".claude/guardrails/tests"
sys.path.insert(0, str(REPO / "tool"))

import breaks_app  # noqa: E402
import breaks_rules  # noqa: E402
import prove_guards as pg  # noqa: E402
from breaks_kit import Break, Edit, NoLongerApplies, apply_edit  # noqa: E402

CODE = """def a():
    x = 1
    return x


def b():
    x = 1
    return x
"""


def a_break(
    name="m", tests=("backend/tests/t.py",), survives="", promise="atomicity", **more
):
    return Break(
        name=name,
        promise=promise,
        why="w",
        edits=(),
        tests=tests,
        survives=survives,
        expect="fails",
        **more,
    )


class TheListsReadAsTheBases(unittest.TestCase):
    def test_this_commits_lists_of_breaks_read_alone_as_a_base_is_read(self):
        """A pull request's break run reads its base's lists from the files alone, in a
        temporary folder (breaks_rules.lists_at): a list that reads anything beside
        itself at import fails every pull request built on it."""
        with tempfile.TemporaryDirectory() as folder:
            tool = REPO / "tool"
            for path in [
                *tool.glob("breaks_*.py"),
                tool / "guard_edits.py",
                tool / "change_base.py",
            ]:
                (Path(folder) / path.name).write_text(path.read_text())
            done = subprocess.run(
                [sys.executable, "-I", "-c", breaks_rules.READ_LISTS, folder],
                capture_output=True,
                text=True,
            )
        self.assertEqual(done.returncode, 0, done.stderr[-800:])

    def test_a_base_is_read_laid_out_as_in_the_repository(self):
        """lists_at gives a base's lists the files around them (the pubspec a list may
        read), so a base that reads one, like main at #349, still reads."""
        lists = breaks_rules.lists_at("HEAD", REPO)
        self.assertIsInstance(lists, dict)
        assert isinstance(lists, dict)
        self.assertNotIn("error", lists, lists)
        self.assertGreater(len(lists["names"]), 0)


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

    def test_every_break_applies_to_the_tree_as_it_stands(self):
        for m in pg.BREAKS:
            texts = {}
            for edit in m.edits:
                text = texts.get(edit.path) or (REPO / edit.path).read_text()
                with self.subTest(name=m.name):
                    try:
                        texts[edit.path] = apply_edit(text, edit)
                    except NoLongerApplies as problem:
                        self.fail(f"{m.name} no longer applies: {problem}")


class EveryGuardHasABreak(unittest.TestCase):
    def problems(self, breaks, guards, debt=frozenset(), was_guard=None):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for path in {
                *guards,
                *(t.split("::")[0] for m in breaks for t in m.tests),
            }:
                (root / path).parent.mkdir(parents=True, exist_ok=True)
                (root / path).write_text("")
            return breaks_rules.list_problems(
                breaks, list(guards), debt, was_guard, root
            )

    def test_a_guard_that_kills_a_break_passes(self):
        self.assertEqual(self.problems([a_break()], ["backend/tests/t.py"]), [])

    def test_a_guard_with_no_break_fails_and_says_what_to_add(self):
        found = self.problems([a_break()], ["backend/tests/t.py", "backend/tests/g.py"])
        self.assertEqual(len(found), 1)
        self.assertIn(
            "backend/tests/g.py is a guard with no recorded break", (found or [""])[0]
        )
        self.assertIn("add a break", (found or [""])[0])

    def test_a_break_that_survives_proves_no_bite(self):
        found = self.problems([a_break(survives="later")], ["backend/tests/t.py"])
        self.assertIn("no recorded break", (found or [""])[0])

    def test_the_old_guards_are_listed_and_the_list_only_shrinks(self):
        guards = ["backend/tests/t.py", "backend/tests/old.py"]
        debt = frozenset({"backend/tests/old.py"})
        self.assertEqual(self.problems([a_break()], guards, debt, lambda p: True), [])
        found = self.problems([a_break()], guards, debt, lambda p: False)
        self.assertIn("NOT_YET_PROVED only shrinks", (found or [""])[0])
        bitten = self.problems(
            [a_break()], ["backend/tests/t.py"], frozenset({"backend/tests/t.py"})
        )
        self.assertIn("take it off NOT_YET_PROVED", (bitten or [""])[0])

    def test_a_break_naming_no_promise_fails(self):
        found = self.problems([a_break(promise="vibes")], ["backend/tests/t.py"])
        self.assertIn("no promise named 'vibes'", (found or [""])[0])

    def test_a_tool_is_no_guard(self):
        found = self.problems([a_break()], ["backend/tests/t.py", "tool/x.py"])
        self.assertEqual(
            found, ["tool/x.py: a tool is no guard: take its `Guard file` line off"]
        )

    def test_the_real_list_has_no_problem(self):
        base = pg.change_base(pg.ROOT, "origin/main")
        found = breaks_rules.list_problems(
            pg.BREAKS,
            breaks_rules.guard_files(),
            pg.NOT_YET_PROVED,
            breaks_rules.was_guard_on(base),
        )
        self.assertEqual(found, [])


class TheVerdict(unittest.TestCase):
    def test_killed_passes_survived_fails(self):
        self.assertIsNone(pg.verdict(a_break(), {"status": "killed"}))
        self.assertIn("SURVIVED", pg.verdict(a_break(), {"status": "survived"}) or "")

    def test_a_known_survivor_that_is_killed_must_lose_its_mark(self):
        known = a_break(survives="later")
        self.assertIsNone(pg.verdict(known, {"status": "survived"}))
        self.assertIn(
            "take its `survives` mark off",
            pg.verdict(known, {"status": "killed"}) or "",
        )

    def test_a_broken_run_or_a_moved_anchor_is_a_failure(self):
        self.assertIn("broken", pg.verdict(a_break(), {"status": "broken"}) or "")
        self.assertIn(
            "no longer applies",
            pg.verdict(a_break(), {"status": "no longer applies"}) or "",
        )


BACKEND_ONLY = ["backend/README.md"]
FRONTEND_ONLY = ["frontend/lib/x.dart"]
TOOL_ONLY = ["tool/heavy.py"]


def names(breaks, changed):
    return [m.name for m in pg.reached(breaks, changed)]


class WhatAChangeReaches(unittest.TestCase):
    def test_a_server_break_is_reached_by_any_server_change_its_promise_or_its_list(
        self,
    ):
        lock = a_break(name="lock", promise="atomicity")
        for path in [
            "backend/README.md",
            "contract_samples/x.json",
            "tool/breaks_leaks.py",
            "tool/prove_guards.py",
        ]:
            self.assertEqual(names([lock], [path]), ["lock"], path)
        for path in ["docs/dev/status.md", "frontend/lib/x.dart", "tool/heavy.py"]:
            self.assertEqual(names([lock], [path]), [], path)

    def test_a_tool_break_is_reached_by_the_tools_only(self):
        tool = a_break(
            name="tool", promise="guards-hold", tests=(f"{GUARDRAILS}/test_heavy.py",)
        )
        for path in [*TOOL_ONLY, ".claude/hooks/x.py", ".github/workflows/x.yml"]:
            self.assertEqual(names([tool], [path]), ["tool"], path)
        for path in [*BACKEND_ONLY, "backend/tests/conftest.py", *FRONTEND_ONLY]:
            self.assertEqual(names([tool], [path]), [], path)

    def test_an_app_break_is_reached_by_any_app_change_its_samples_or_its_lists_only(
        self,
    ):
        app = a_break(
            name="app", promise="one-look", tests=("frontend/test/x_test.dart",)
        )
        for path in [
            *FRONTEND_ONLY,
            "frontend/web/x",
            "frontend/pubspec.lock",
            "contract_samples/x",
            "tool/breaks_app.py",
        ]:
            self.assertEqual(names([app], [path]), ["app"], path)
        for path in [*BACKEND_ONLY, *TOOL_ONLY, "docs/x.md"]:
            self.assertEqual(names([app], [path]), [], path)
        waits = a_break(
            name="waits", promise="no-added-waits", tests=("frontend/test/x_test.dart",)
        )
        self.assertEqual(names([waits], ["frontend/lib/core/clock.dart"]), ["waits"])
        self.assertEqual(names([waits], ["backend/apps/onuw/voting.py"]), [])

    def test_the_sealed_card_app_breaks_run_on_a_server_change_too(self):
        """#364: the server decides what a phone is sent, so a break of the phone's
        hidden information also runs when the server or its recordings change."""
        sealed = a_break(
            name="sealed",
            promise="hidden-information",
            tests=("frontend/test/x_test.dart",),
        )
        for path in [*BACKEND_ONLY, "contract_samples/x", "frontend/test/x_test.dart"]:
            self.assertEqual(names([sealed], [path]), ["sealed"], path)
        self.assertEqual(names([sealed], TOOL_ONLY), [])

    def test_a_break_for_every_change_is_reached_by_any(self):
        wall = a_break(
            name="wall", tests=(f"{GUARDRAILS}/test_workflows.py",), tier="every"
        )
        for path in [*BACKEND_ONLY, *FRONTEND_ONLY, *TOOL_ONLY, "docs/x.md"]:
            self.assertEqual(names([wall], [path]), ["wall"], path)

    def test_a_change_to_a_killer_reaches_its_break(self):
        tool = a_break(name="tool", tests=(f"{GUARDRAILS}/test_heavy.py",), tier="tool")
        self.assertEqual(names([tool], ["backend/tests/t.py"]), [])
        tool = a_break(
            name="tool", tests=("backend/tests/t.py",), tier="tool", promise="the-wall"
        )
        self.assertEqual(names([tool], ["backend/tests/t.py"]), ["tool"])

    def test_what_must_stay_runs_on_a_backend_only_change(self):
        """#364: the game's breaks, the workflow tests' and one self-test of the break
        machine still run on a change of the server alone."""
        stay = r"(L\d+|X4|T[1345]|B\d+[a-z]?)_|a_crash_counts_as_a_catch$"
        held = [
            m.name
            for m in pg.BREAKS
            if re.match(stay, m.name)
            or {
                f"{GUARDRAILS}/test_workflows.py",
                f"{GUARDRAILS}/test_release_workflows.py",
            }
            & set(m.killers())
        ]
        held += [m.name for m in breaks_app.APP if m.promise == "hidden-information"]
        self.assertGreater(len(held), 75)
        reached = names(pg.BREAKS, BACKEND_ONLY)
        self.assertEqual([n for n in held if n not in reached], [])

    def test_every_app_break_runs_on_any_change_of_the_app(self):
        """Review of #364: the sealed card's breaks ran on 0 of 23 for a change to the
        card flip, where `faceUp` is decided, or a package bump."""
        app = {m.name for m in breaks_app.APP}
        sealed = {m.name for m in breaks_app.APP if m.promise == "hidden-information"}
        self.assertIn("own_night_card_face_up_at_rest", sealed)
        for path in [
            "frontend/lib/design_system/primitives/paper_flip.dart",
            "frontend/lib/design_system/night/night_story.dart",
            "frontend/lib/design_system/faces/face_night_prompt.dart",
            "frontend/lib/features/game/presentation/live_game_state.dart",
            "frontend/pubspec.yaml",
            "frontend/pubspec.lock",
        ]:
            self.assertEqual(app - set(names(pg.BREAKS, [path])), set(), path)

    def test_a_game_break_runs_when_a_file_its_killer_reads_changes(self):
        """T4's killer imports tool/github_checks.py, which reads the ruleset; B12's
        killer imports tool/change_base.py: a change to either can blunt it."""
        for path, wanted in [
            ("tool/github_checks.py", "T4_"),
            ("docs/dev/main-ruleset.json", "T4_"),
            ("tool/change_base.py", "B12_"),
        ]:
            reached = names(pg.BREAKS, [path])
            self.assertTrue(any(n.startswith(wanted) for n in reached), path)

    def test_a_change_of_one_side_leaves_the_others_breaks(self):
        server = names(pg.BREAKS, BACKEND_ONLY)
        sealed = {m.name for m in breaks_app.APP if m.promise == "hidden-information"}
        self.assertEqual({m.name for m in breaks_app.APP} & set(server), sealed)
        tools = [m.name for m in pg.BREAKS if m.tier == "tool"]
        self.assertGreater(len(tools), 80)
        self.assertFalse(set(tools) & set(server))
        self.assertFalse(set(tools) & set(names(pg.BREAKS, FRONTEND_ONLY)))
        app = {m.name for m in breaks_app.APP}
        self.assertFalse(app & set(names(pg.BREAKS, TOOL_ONLY)))
        self.assertTrue(set(tools) <= set(names(pg.BREAKS, TOOL_ONLY)))

    def test_a_nightly_run_or_one_by_hand_runs_every_break(self):
        for event in ("schedule", "workflow_dispatch"):
            run = {"GITHUB_EVENT_NAME": event}
            self.assertEqual(pg.reached_now(pg.BREAKS, "HEAD", run), list(pg.BREAKS))


def git(where, *args):
    return subprocess.run(
        ["git", "-C", str(where), "-c", "user.email=t@t", "-c", "user.name=t", *args],
        check=True,
        capture_output=True,
        text=True,
    ).stdout


def main_after_a_merge(folder: Path) -> Path:
    """GitHub's one-commit-deep checkout of main after merging tool/y.py."""
    remote, clone = folder / "remote", folder / "clone"
    remote.mkdir()
    git(remote, "init", "-q", "-b", "main")
    for name in ("backend/x.py", "tool/y.py"):
        (remote / name).parent.mkdir(exist_ok=True)
        (remote / name).write_text("x = 1\n")
        git(remote, "add", "-A")
        git(remote, "commit", "-q", "-m", name)
    git(folder, "clone", "-q", "--depth=1", remote.as_uri(), str(clone))
    return clone


class MainAfterAMerge(unittest.TestCase):
    def test_main_with_nothing_of_its_own_reaches_what_its_last_merge_changed(self):
        """A push to main has no change of its own: it proves what the merge brought,
        in GitHub's one-commit-deep checkout."""
        with tempfile.TemporaryDirectory() as folder:
            clone = main_after_a_merge(Path(folder))
            head = git(clone, "rev-parse", "HEAD").strip()
            self.assertEqual(pg.changed_files(head, clone), ["tool/y.py"])

    def test_a_parent_that_cannot_be_fetched_proves_every_break(self):
        """Review of #364: a failed fetch of the parent left the change empty, so the
        push to main proved 0 breaks and stayed green."""
        with tempfile.TemporaryDirectory() as folder:
            clone = main_after_a_merge(Path(folder))
            git(clone, "remote", "set-url", "origin", str(Path(folder) / "gone"))
            head = git(clone, "rev-parse", "HEAD").strip()
            self.assertIsNone(pg.changed_files(head, clone))
            chosen = pg.reached_now(pg.BREAKS, head, {}, clone)
            self.assertEqual(chosen, list(pg.BREAKS))


if __name__ == "__main__":
    unittest.main()
