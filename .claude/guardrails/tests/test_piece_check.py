"""`just piece-check` (tool/piece_check.py): which tests a change can reach
(tool/app_tests.py), and in what order they run.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import re
import subprocess
import sys
import tempfile
import types
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
import app_tests  # noqa: E402
import by_path  # noqa: E402

SCRIPT = REPO / "tool" / "piece_check.py"


def load(root: Path):
    module = by_path.load(SCRIPT, "piece_check")
    module.ROOT = root
    return module


class FrontendTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name).resolve()
        self.put("frontend/pubspec.yaml", "name: game\n")
        # lib: a leaf widget, a screen that uses it through a part, another screen
        self.put("frontend/lib/kit/band.dart", "class Band {}\n")
        self.put("frontend/lib/talk/talk.dart", "part 'talk_view.dart';\n")
        self.put(
            "frontend/lib/talk/talk_view.dart",
            "part of 'talk.dart';\nimport 'package:game/kit/band.dart';\n",
        )
        self.put(
            "frontend/lib/vote/vote.dart",
            "import 'dart:async';\nimport 'package:flutter/widgets.dart';\n",
        )
        # tests
        self.put(
            "frontend/test/talk_test.dart", "import 'package:game/talk/talk.dart';\n"
        )
        self.put(
            "frontend/test/vote_test.dart",
            "import 'package:game/vote/vote.dart';\nimport 'helpers/pump.dart';\n",
        )
        self.put("frontend/test/helpers/pump.dart", "// reads nothing\n")
        self.put("frontend/test/samples_test.dart", "import 'helpers/samples.dart';\n")
        self.put(
            "frontend/test/helpers/samples.dart", "const dir = '../contract_samples';\n"
        )

    def tearDown(self):
        self.tmp.cleanup()

    def put(self, name: str, text: str) -> None:
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

    def picked(self, *changed: str) -> list[str]:
        return app_tests.choose(self.root, list(changed)).tests

    def test_a_leaf_reaches_the_tests_above_it_through_imports_and_parts(self):
        self.assertEqual(
            self.picked("frontend/lib/kit/band.dart"), ["test/talk_test.dart"]
        )

    def chain(self) -> None:
        """app -> c -> band, each with a test of its own: `c_test` is 2 imports from the
        band, `app_test` 3."""
        self.put("frontend/lib/c.dart", "import 'kit/band.dart';\n")
        self.put("frontend/lib/app.dart", "import 'c.dart';\n")
        self.put(
            "frontend/test/near_test.dart", "import 'package:game/kit/band.dart';\n"
        )
        self.put("frontend/test/c_test.dart", "import 'package:game/c.dart';\n")
        self.put("frontend/test/app_test.dart", "import 'package:game/app.dart';\n")

    def test_only_the_nearest_tests_are_run(self):
        self.chain()
        self.assertEqual(
            self.picked("frontend/lib/kit/band.dart"), ["test/near_test.dart"]
        )

    def test_each_changed_file_runs_its_own_nearest_tests(self):
        # the band has a test 1 import away; talk_view's nearest is 2 away, and the
        # band's must not hide it
        self.chain()
        self.assertEqual(
            self.picked(
                "frontend/lib/kit/band.dart", "frontend/lib/talk/talk_view.dart"
            ),
            ["test/near_test.dart", "test/talk_test.dart"],
        )

    def test_edited_tests_run_but_do_not_pull_the_reach_in_to_themselves(self):
        self.chain()
        self.assertEqual(
            self.picked(
                "frontend/lib/kit/band.dart",
                "frontend/test/vote_test.dart",
                "frontend/test/app_test.dart",
            ),
            ["test/app_test.dart", "test/near_test.dart", "test/vote_test.dart"],
        )

    SWEEPS = {
        "the shared sweep": "import '../helpers/screen_sweep.dart' show sweepSizes;\n",
        "a part of the sweep": "import 'sweep_run.dart';\n",
        "every screen": "import '../../test_screens/screen_catalogue.dart';\n",
        "three phones": "const phones = [Size(320, 568), Size(360, 640.0),\n"
        "  Size(390, 844)];\n",
    }

    def test_a_sweep_is_left_to_github_and_the_nearest_other_tests_run(self):
        self.chain()
        for what, line in self.SWEEPS.items():
            with self.subTest(what):
                self.put(
                    "frontend/test/near_test.dart",
                    f"import 'package:game/kit/band.dart';\n{line}",
                )
                self.assertEqual(
                    self.picked("frontend/lib/kit/band.dart"),
                    ["test/c_test.dart"],
                )

    def test_a_test_that_reads_the_whole_app_runs_for_any_change_of_its_code(self):
        self.chain()
        rule = "import 'helpers/lib_scan.dart';\n" + self.SWEEPS["three phones"]
        self.put("frontend/test/rule_test.dart", rule)
        self.put("frontend/test/own_test.dart", "final f = Directory(d).listSync();\n")
        for changed in ("frontend/lib/kit/band.dart", "frontend/lib/gone.dart"):
            picked = self.picked(changed)
            self.assertLessEqual(
                {"test/own_test.dart", "test/rule_test.dart"}, {*picked}
            )
        self.assertEqual(self.picked("frontend/README.md"), [])

    def test_a_part_of_a_cut_file_is_a_sweep_by_its_name(self):
        self.chain()
        for name, picked in {"deck_2of5_test": False, "deck_2of5s_test": True}.items():
            with self.subTest(name):
                test = f"frontend/test/{name}.dart"
                self.put(test, "import 'package:game/kit/band.dart';\n")
                chosen = app_tests.choose(self.root, ["frontend/lib/kit/band.dart"])
                (chosen.left if not picked else chosen.tests).index(f"test/{name}.dart")
                (self.root / test).unlink()

    def test_what_only_looks_like_a_sweep_runs(self):
        self.chain()
        for what, line in {
            "one phone three times": "// Size(360, 640)\n" * 3,
            "two phones": "const a = [Size(360, 640), Size(390, 844)];\n",
            "cards and canvases": "const a = [Size(50, 68), Size(400, 540),"
            " Size(800, 1400), Size(390, 3000), Size(360, 640), Size(390, 844)];\n",
            "a screen's fixtures": "import '../../test_screens/shell_fixtures.dart';\n",
        }.items():
            with self.subTest(what):
                self.put(
                    "frontend/test/near_test.dart",
                    f"import 'package:game/kit/band.dart';\n{line}",
                )
                self.assertEqual(
                    self.picked("frontend/lib/kit/band.dart"), ["test/near_test.dart"]
                )

    def test_a_files_own_test_runs_even_when_it_sweeps(self):
        self.put(
            "frontend/test/screens/vote_test.dart",
            "import 'package:game/vote/vote.dart';\n" + self.SWEEPS["three phones"],
        )
        self.put(
            "frontend/test/ballot_test.dart", "import 'package:game/vote/vote.dart';\n"
        )
        self.assertEqual(
            self.picked("frontend/lib/vote/vote.dart"),
            [
                "test/ballot_test.dart",
                "test/screens/vote_test.dart",
                "test/vote_test.dart",
            ],
        )

    def test_a_sample_change_leaves_its_sweeps_to_github_and_says_so(self):
        for what, line in self.SWEEPS.items():
            with self.subTest(what):
                self.put(
                    "frontend/test/seals_test.dart",
                    f"import 'helpers/samples.dart';\n{line}",
                )
                choice = app_tests.choose(self.root, ["contract_samples/http/me.json"])
                self.assertEqual(choice.tests, [])
                self.assertEqual(
                    sorted(choice.left),
                    ["test/samples_test.dart", "test/seals_test.dart"],
                )

    def test_the_sweeps_left_and_the_files_no_test_sees_are_said(self):
        self.chain()
        self.put(
            "frontend/test/seals_test.dart",
            "import 'package:game/kit/band.dart';\n" + self.SWEEPS["every screen"],
        )
        unseen = [
            "frontend/assets/moon.webp",
            "frontend/lib/alone.dart",
            "frontend/pubspec.yaml",
            "frontend/test/flutter_test_config.dart",
            "frontend/web/index.html",
        ]
        for name in unseen:
            if name != "frontend/pubspec.yaml":
                self.put(name, "// no test imports it\n")
        changed = [
            *unseen,
            "frontend/lib/gone.dart",
            "frontend/README.md",
            "frontend/lib/kit/band.dart",
        ]
        choice = app_tests.choose(self.root, changed)
        self.assertEqual(choice.unseen, unseen)
        self.assertEqual(choice.tests, ["test/near_test.dart"])
        said = app_tests.left_out(self.root, changed)
        self.assertEqual(len(said), 2, said)
        self.assertIn("(5): assets/moon.webp, lib/alone.dart, pubspec.yaml", said[0])
        self.assertIn("(1): seals_test", said[1])
        piece = load(self.root)
        piece.changed_files = lambda base: changed
        printed = io.StringIO()
        with contextlib.redirect_stdout(printed):
            piece.main(["--list", "--no-screens", "--base", "main"])
        for line in said:
            self.assertIn(f"  {line}\n", printed.getvalue())
        self.assertEqual(app_tests.left_out(self.root, ["frontend/lib/c.dart"]), [])

    def test_an_edited_sweep_runs(self):
        self.put("frontend/test/vote_test.dart", self.SWEEPS["every screen"])
        self.assertEqual(
            self.picked("frontend/test/vote_test.dart"), ["test/vote_test.dart"]
        )

    def test_a_change_only_sweeps_can_see_runs_the_nearest_of_them(self):
        self.put(
            "frontend/test/vote_test.dart",
            "import 'package:game/vote/vote.dart';\n" + self.SWEEPS["three phones"],
        )
        self.assertEqual(
            self.picked("frontend/lib/vote/vote.dart"), ["test/vote_test.dart"]
        )

    def test_a_part_file_reaches_the_tests_of_its_library(self):
        self.assertEqual(
            self.picked("frontend/lib/talk/talk_view.dart"), ["test/talk_test.dart"]
        )

    def test_a_test_helper_reaches_the_tests_that_use_it(self):
        self.assertEqual(
            self.picked("frontend/test/helpers/pump.dart"), ["test/vote_test.dart"]
        )

    def test_a_changed_test_runs_itself(self):
        self.assertEqual(
            self.picked("frontend/test/vote_test.dart"), ["test/vote_test.dart"]
        )

    def test_a_test_outside_the_test_folder_or_deleted_is_not_run_here(self):
        # the harness's suites need its server: `just test-harness` runs them
        self.put("frontend/test_e2e/ui_test.dart", "import 'package:game/app.dart';\n")
        self.assertEqual(
            self.picked(
                "frontend/test_e2e/ui_test.dart", "frontend/test/gone_test.dart"
            ),
            [],
        )

    def test_a_recorded_sample_runs_the_tests_of_all_samples_and_of_its_own(self):
        """Half the suite reads samples through one shared helper: that is GitHub's."""
        for name, text in {
            "all": "final all = Directory('../contract_samples');",
            "its_own": "import 'helpers/samples.dart';\nfinal me = load('http/game/me');",
            "another": "import 'helpers/samples.dart';\n"
            "final x = File('../contract_samples/http/game/x.json');",
            "helper": "import 'helpers/contract/contract_samples.dart';",
        }.items():
            self.put(f"frontend/test/{name}_test.dart", text)
        choice = app_tests.choose(self.root, ["contract_samples/http/game/me.json"])
        self.assertEqual(choice.tests, ["test/all_test.dart", "test/its_own_test.dart"])
        self.assertIn("test/samples_test.dart", choice.left)
        self.assertIn("test/another_test.dart", choice.left)

    def far_from_the_band(self) -> None:
        """app -> a -> b -> c -> band; three tests see the band only through the app,
        so a change to the band leaves them to GitHub."""
        self.put("frontend/lib/c.dart", "import 'kit/band.dart';\n")
        self.put("frontend/lib/b.dart", "import 'c.dart';\n")
        self.put("frontend/lib/a.dart", "import 'b.dart';\n")
        self.put("frontend/lib/app.dart", "import 'a.dart';\n")
        self.put(
            "frontend/test/helpers/contract/from_sample.dart",
            "const root = '../contract_samples';\n",
        )
        self.put(
            "frontend/test/builds_test.dart",
            "import 'package:game/app.dart';\n"
            "import 'helpers/contract/from_sample.dart';\n",
        )
        self.put(
            "frontend/test/names_test.dart",
            "import 'package:game/app.dart';\nimport 'helpers/samples.dart';\n"
            "final told = load('http/game/me_told.json');\n",
        )
        self.put(
            "frontend/test/other_test.dart",
            "import 'package:game/app.dart';\nimport 'helpers/samples.dart';\n"
            "final other = load('me_other');\n",
        )

    def test_a_test_that_names_a_changed_sample_is_nearest_whatever_its_imports(self):
        # t407-sealed (#409): a widget test built its game from the changed samples but
        # sat 5 imports from the changed screen
        self.far_from_the_band()
        picked = self.picked(
            "frontend/lib/kit/band.dart", "contract_samples/http/game/me_told.json"
        )
        self.assertIn("test/names_test.dart", picked)
        self.assertNotIn("test/builds_test.dart", picked, "it names none: GitHub's")
        self.assertNotIn("test/other_test.dart", picked)

    def test_a_change_that_touches_no_sample_picks_as_before(self):
        self.far_from_the_band()
        self.assertEqual(
            self.picked("frontend/lib/kit/band.dart"), ["test/talk_test.dart"]
        )

    def test_a_file_no_import_leads_to_picks_nothing_and_hides_nothing(self):
        self.assertEqual(self.picked("frontend/pubspec.yaml"), [])
        self.assertEqual(
            self.picked("frontend/pubspec.yaml", "frontend/lib/kit/band.dart"),
            ["test/talk_test.dart"],
        )


class OnTheAppsOwnImports(unittest.TestCase):
    def test_every_part_of_the_screen_sweep_is_a_sweep(self):
        parts = list((REPO / "frontend/test/screen_cases").glob("sweep_*_test.dart"))
        self.assertTrue(parts)
        self.assertEqual([p.name for p in parts if not app_tests.sweeps(p)], [])

    def test_every_app_file_runs_the_test_of_its_own_name_or_is_said_to_have_none(self):
        app = REPO / "frontend"
        files = [str(p.relative_to(REPO)) for p in (app / "lib").rglob("*.dart")]
        choice = app_tests.choose(REPO, files)
        self.assertEqual(set(choice.nearest) | set(choice.unseen), set(files))
        self.assertEqual(set(choice.nearest) & set(choice.unseen), set())
        held = 0
        for path in (app / "test").rglob("*_test.dart"):
            stem = path.name.removesuffix("_test.dart")
            for name in re.findall(
                rf"^import 'package:midnight_village/(.*\b{stem}\.dart)'",
                path.read_text(),
                re.M,
            ):
                if Path(name).stem == stem:
                    held += 1
                    self.assertIn(
                        str(path.relative_to(app)),
                        choice.nearest[f"frontend/lib/{name}"],
                    )
        self.assertGreater(held, 20)


class AnOpenJoin(unittest.TestCase):
    """Main edits the server, the branch the app, and both one shared file; the join is
    left open. Main's own files are not the piece's."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.git("init", "-q", "-b", "piece")
        self.git("remote", "add", "origin", str(self.root))
        self.commit("shared.md", "one\n")
        self.git("checkout", "-q", "-b", "news")
        self.commit("shared.md", "main\n")
        self.commit("backend/server.py", "x = 1\n")
        self.git("checkout", "-q", "piece")
        self.commit("shared.md", "piece\n")
        self.commit("frontend/app.dart", "// app\n")
        self.piece = load(self.root)
        self.piece.fetch = lambda *_a, **_k: None

    def git(self, *args: str, ok: bool = True) -> None:
        who = ["-c", "user.name=t", "-c", "user.email=t@t"]
        done = subprocess.run(
            ["git", "-C", str(self.root), *who, *args], capture_output=True, text=True
        )
        self.assertTrue(done.returncode == 0 or not ok, done.stderr)

    def commit(self, name: str, text: str) -> None:
        (self.root / name).parent.mkdir(exist_ok=True)
        (self.root / name).write_text(text)
        self.git("add", "-A")
        self.git("commit", "-q", "-m", name)

    def joined(self, main: str, settled: str) -> list[str]:
        """What counts as the piece's, `news` joined with `main` as origin/main and the
        shared file settled by hand."""
        self.git("update-ref", "refs/remotes/origin/main", main)
        self.git("merge", "--no-commit", "news", ok=False)
        (self.root / "shared.md").write_text(settled)
        self.git("add", "-A")
        return self.piece.changed_files(None)

    def test_what_main_gained_is_not_the_pieces_and_a_file_settled_by_hand_is(self):
        found = self.joined("news", "both\n")
        self.assertEqual(found, ["frontend/app.dart", "shared.md"])

    def test_the_plan_says_what_it_compares_with(self):
        self.joined("news", "both\n")
        self.piece.plan = lambda *_a, **_k: []
        self.piece.app_tests = types.SimpleNamespace(left_out=lambda *_a: [])
        said = io.StringIO()
        with contextlib.redirect_stdout(said):
            self.piece.main(["--list"])
        self.assertIn("a join with main is open: compared with", said.getvalue())

    def test_a_join_of_a_branch_that_is_not_on_main_counts_in_full(self):
        found = self.joined("news~2", "both\n")
        self.assertIn("backend/server.py", found)

    def test_a_branch_that_holds_main_and_more_counts_in_full(self):
        found = self.joined("news~1", "both\n")
        self.assertIn("backend/server.py", found)


class Plan(unittest.TestCase):
    def names(self, *changed: str) -> list[str]:
        return [what for what, _, _ in load(REPO).plan(list(changed))]

    WHOLE = (
        ("all backend tests, in parallel", "backend", ["just", "test-fast"]),
        ("the privacy cases", "backend", ["just", "test-privacy-wide"]),
    )

    def test_a_backend_change_runs_the_nearest_tests_and_github_the_rest(self):
        for path in ("backend/apps/onuw/voting.py", "backend/tests/conftest.py"):
            plan = load(REPO).plan([path])
            self.assertEqual([s for s in plan if s in self.WHOLE], [], path)
            self.assertFalse(any(folder == "frontend" for _, folder, _ in plan), plan)
            [command] = [c for what, _, c in plan if "server test files" in what]
            for name in app_tests.WATCH_THE_SERVER:
                self.assertIn(name, command)
            hidden = "tests/privacy/test_two_deals.py" in command
            self.assertEqual(hidden, "/apps/" in path, "its nearest privacy tests")
            said = app_tests.left_out(REPO, [path])
            self.assertIn("; the privacy games run on GitHub", said[-1])

    def test_a_change_of_githubs_own_jobs_runs_the_whole_suite_and_the_privacy_cases(
        self,
    ):
        """A job emptied there would be green: what GitHub would run is run here too."""
        for path in (
            "backend/apps/onuw/serializers.py",
            "backend/tests/privacy/cases.py",
            "backend/tests/conftest.py",
            "backend/pyproject.toml",
            "contract_samples/http/game/me_x.json",
        ):
            changed = [path, ".github/workflows/backend-tests.yml"]
            plan = load(REPO).plan(changed)
            for step in self.WHOLE:
                self.assertIn(step, plan, path)
            said = " ".join(app_tests.left_out(REPO, changed))
            self.assertNotIn("server tests left to GitHub", said)

    def test_github_runs_what_is_left_to_it_for_every_change(self):
        """Its jobs of the server have no condition on what changed."""
        text = (REPO / ".github/workflows/backend-tests.yml").read_text()
        self.assertNotRegex(text, r"(?m)^\s+paths(-ignore)?:")
        for recipe in ("just test-privacy-wide", "just test\n"):
            self.assertIn(recipe, text)

    def test_a_migration_adds_the_migration_tests(self):
        steps = self.names("backend/apps/core/migrations/0099_x.py")
        self.assertIn("the migration tests", steps)

    def test_which_server_tests_are_near_a_change(self):
        files = {
            "apps/onuw/voting.py": "",
            "tests/conftest.py": "",
            "tests/onuw/test_edited.py": "",
            "tests/onuw/test_voting_ties.py": "",
            "tests/onuw/test_by_name.py": "from apps.onuw.voting import tally",
            "tests/onuw/test_from_folder.py": "from apps.onuw import (\n    hooks,\n    voting,\n)",
            "tests/onuw/test_other.py": "from apps.onuw.voting_table import x",
            "tests/privacy/test_quick.py": "",
            "tests/onuw/test_live.py": 'settings = "config.settings.vercel"',
            app_tests.NO_LEAK: "",
            "tests/privacy/test_games.py": "from apps.onuw.voting import x\n@pytest.mark.privacy_wide",
            **dict.fromkeys(app_tests.WATCH_THE_SERVER, ""),
            **{
                f"tests/core/test_wide{n}.py": "import apps.core.lobbies"
                for n in range(app_tests.NEAR_TO + 1)
            },
        }
        watch = [Path(name).name for name in app_tests.WATCH_THE_SERVER]
        hidden = ["test_quick.py", Path(app_tests.NO_LEAK).name]
        named = ["test_by_name.py", "test_from_folder.py", "test_voting_ties.py"]
        with tempfile.TemporaryDirectory() as tmp:
            for name, text in files.items():
                path = Path(tmp) / "backend" / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(text)
            for changed, near in (
                (["backend/apps/onuw/voting.py"], [*watch, *named, *hidden]),
                (["backend/config/settings/vercel.py"], [*watch, "test_live.py"]),
                (["backend/apps/onuw/migrations/0009_x.py"], watch),
                (["backend/tests/onuw/test_edited.py"], [*watch, "test_edited.py"]),
                (["backend/tests/conftest.py"], watch),
                (["backend/apps/core/lobbies.py"], [*watch, *hidden]),
                (["backend/tests/privacy/cases.py"], [*watch, *hidden]),
                (["backend/tests/privacy/test_games.py"], [*watch, *hidden]),
                (["backend/tests/onuw/test_deleted.py"], watch),
                (["docs/x.md"], []),
            ):
                found = app_tests.server_near(Path(tmp), changed)
                self.assertEqual(
                    sorted(Path(f).name for f in found), sorted(near), changed
                )

    def test_a_docs_change_runs_only_the_checks(self):
        self.assertEqual(len(self.names("docs/dev/status.md")), 1)

    def test_a_tooling_change_runs_the_guardrail_tests(self):
        for path in (
            "tool/x.py",
            ".claude/hooks/x.sh",
            "justfile",
            ".github/workflows/x.yml",
        ):
            self.assertIn("guardrail tests", self.names(path), path)

    def test_a_sample_reaches_both_sides(self):
        steps = self.names("contract_samples/http/game/me_x.json")
        self.assertTrue(any("server test files" in s for s in steps), steps)
        self.assertTrue(any("frontend test files" in s for s in steps), steps)

    def test_the_app_tests_run_a_file_per_core(self):
        import os

        plan = load(REPO).plan(["frontend/lib/app.dart"])
        [command] = [c for what, _, c in plan if "frontend test files" in what]
        at = command.index("--concurrency")
        self.assertEqual(command[at + 1], str(os.cpu_count()))

    def test_an_asset_or_package_change_leaves_the_whole_suite_to_github(self):
        for path in ("frontend/pubspec.yaml", "frontend/assets/x.png"):
            steps = self.names(path)
            self.assertFalse(any("frontend test" in s for s in steps), steps)
            self.assertTrue(any("screen states" in s for s in steps), steps)

    def test_a_changed_harness_runs_the_end_to_end_harness(self):
        """GitHub runs it for every change; here it proves a change of its own."""
        sample = "contract_samples/ws/host_changed.json"
        for paths, runs in (
            (["frontend/test_e2e/api_lifecycle_test.dart"], True),
            (["frontend/tool/run_harness.sh"], True),
            ([sample, ".github/workflows/flutter-tests.yml"], True),
            ([sample], False),
        ):
            steps = self.names(*paths)
            self.assertEqual(any("end-to-end harness" in s for s in steps), runs, paths)

    def test_a_change_that_reaches_a_hold_runs_the_tap_hold_check(self):
        """A quick touch taken for a hold shows only in a real browser: no widget
        test sees Chrome keep a lift back. The parts' files come from the code."""
        for path in (
            "frontend/lib/design_system/primitives/finger_hold.dart",
            "frontend/lib/features/lobby/presentation/deck_parts.dart",
            "tool/tap_hold/check.py",
        ):
            self.assertTrue(any("tap/hold check" in s for s in self.names(path)), path)
        for path in ("frontend/lib/x.dart", "docs/x.md"):
            self.assertFalse(any("tap/hold check" in s for s in self.names(path)), path)

    def test_the_lines_the_description_needs_are_said_and_nothing_when_none_are(self):

        module = by_path.load(REPO / "tool" / "piece_check.py", "piece_check_said")

        class Ran:
            def __init__(self, stdout):
                self.stdout = stdout

        real = module.subprocess.run
        try:
            module.subprocess.run = lambda *a, **k: Ran(
                "guard edited: x_test.dart (+1 -0)  <- needs its line\n"
                "Guards changed\n- x_test.dart: <why, in a sentence>\n"
            )
            said = module.for_the_description()
            self.assertIn("FOR THE PULL REQUEST", said)
            self.assertIn("- x_test.dart: <why, in a sentence>", said)
            module.subprocess.run = lambda *a, **k: Ran(
                "guard edits: no guard file is edited.\n"
            )
            self.assertEqual(module.for_the_description(), "")
        finally:
            module.subprocess.run = real

    def test_a_change_with_no_payload_in_it_does_not_run_the_harness(self):
        for path in ("frontend/lib/x.dart", "backend/apps/core/x.py", "docs/x.md"):
            self.assertFalse(
                any("end-to-end harness" in s for s in self.names(path)), path
            )


if __name__ == "__main__":
    unittest.main()


class ScreensThatDrawAChange(unittest.TestCase):
    """tool/piece_screens.py: from each state's widgets to the states a file reaches."""

    def setUp(self):
        self.screens = by_path.load(REPO / "tool" / "piece_screens.py")
        self.widgets = {
            "01-join": ["App", "JoinView", "PrimaryButton"],
            "02-table": ["App", "TableView", "PrimaryButton", "PlayerRow"],
            "08-talk": ["App", "TalkScreen", "PlayerRow"],
        }
        self.owner = {
            "App": {"frontend/lib/app.dart"},
            "JoinView": {"frontend/lib/join_view.dart"},
            "TableView": {"frontend/lib/table_view.dart"},
            "TalkScreen": {"frontend/lib/talk_screen.dart"},
            "PrimaryButton": {"frontend/lib/kit/button.dart"},
            "PlayerRow": {"frontend/lib/kit/player_row.dart"},
        }
        # the lobby's notifier draws nothing: the table's view and the app import it
        self.imported_by = {
            "frontend/lib/lobby_notifier.dart": {"frontend/lib/table_view.dart"},
            "frontend/lib/copy.dart": {
                "frontend/lib/join_view.dart",
                "frontend/lib/table_view.dart",
                "frontend/lib/talk_screen.dart",
            },
            "frontend/lib/join_view.dart": {"frontend/lib/app.dart"},
        }

    def states(self, *changed):
        return self.screens.states_for(
            list(changed), self.widgets, self.owner, self.imported_by
        )

    def test_a_widgets_file_reaches_the_states_that_draw_it_and_no_others(self):
        self.assertEqual(self.states("frontend/lib/join_view.dart"), ({"01-join"}, ""))
        self.assertEqual(
            self.states("frontend/lib/kit/player_row.dart"),
            ({"02-table", "08-talk"}, ""),
        )

    def test_it_does_not_climb_to_the_app_which_every_state_draws(self):
        states, _ = self.states("frontend/lib/join_view.dart")
        self.assertNotIn("08-talk", states)

    def test_a_file_that_draws_nothing_is_followed_to_the_files_that_use_it(self):
        self.assertEqual(
            self.states("frontend/lib/lobby_notifier.dart"), ({"02-table"}, "")
        )
        states, _ = self.states("frontend/lib/copy.dart")
        self.assertEqual(states, {"01-join", "02-table", "08-talk"})

    def test_a_change_no_state_draws_renders_nothing(self):
        self.assertEqual(self.states("frontend/lib/unused.dart"), (set(), ""))
        self.assertEqual(self.states("backend/apps/onuw/voting.py"), (set(), ""))

    def test_what_cannot_be_mapped_renders_everything_and_says_why(self):
        for path in (
            "frontend/assets/skins/a.png",
            "frontend/test_screens/screen_catalogue.dart",
            "frontend/test/helpers/shell_setup.dart",
            "frontend/pubspec.yaml",
        ):
            states, why = self.states(path)
            self.assertIsNone(states, path)
            self.assertIn(path, why)

    def test_a_class_name_is_found_where_it_is_declared(self):
        found = self.screens.DECLARED.findall(
            "final class A {}\nabstract class B {}\nenum C { x }\nmixin D {}\n"
            "  class NotTopLevel {}\nextension type E(int i) {}\n"
        )
        self.assertEqual(found, ["A", "B", "C", "D", "E"])

    def test_many_states_are_rendered_at_one_width(self):
        many = self.screens.MANY
        self.assertEqual(self.screens.widths_for(many), (360, 390))
        self.assertEqual(self.screens.widths_for(many + 1), (390,))

    def test_no_screens_drops_the_step_and_nothing_else(self):
        tool = load(REPO)
        with_screens = [w for w, _, _ in tool.plan(["frontend/lib/app.dart"])]
        without = [w for w, _, _ in tool.plan(["frontend/lib/app.dart"], screens=False)]
        self.assertEqual([w for w in with_screens if "screen states" not in w], without)
        self.assertEqual(len(with_screens), len(without) + 1)

    def test_the_plan_renders_screens_only_for_what_can_change_one(self):
        def steps(*changed):
            return [what for what, _, _ in load(REPO).plan(list(changed))]

        self.assertTrue(
            any("screen states" in s for s in steps("frontend/lib/app.dart"))
        )
        self.assertFalse(
            any("screen states" in s for s in steps("frontend/test/a_test.dart"))
        )
        self.assertFalse(
            any("screen states" in s for s in steps("backend/apps/core/views.py"))
        )


class TheOtherSide(unittest.TestCase):
    """A test of one side that reads a file of the other by its path. No import leads there:
    two hand-overs said READY on one day and were red on GitHub (#561, #564)."""

    APP = {
        "test/core/perf/field_vocabulary_test.dart": (
            "backend/config/urls.py",
            "backend/apps/core/urls.py",
            "backend/apps/onuw/urls.py",
            "backend/apps/observe/vocabulary.py",
        ),
        "test/core/perf/field_summary_test.dart": ("backend/apps/observe/summary.py",),
        "test/core/perf/drawing_env_test.dart": ("backend/apps/observe/summary.py",),
        "test/design_system/primitives/clock_widest_test.dart": (
            "backend/apps/onuw/engine/validation.py",
        ),
        "test/design_system/primitives/night_rail_test.dart": (
            "docs/specs/onuw/night-phase.md",
        ),
        "test/design_system/skin/layered_scene_test.dart": (
            "docs/design/art/layers/night-village/flat.jpg",
            "docs/design/art/layers/dawn-gallows/birds.png",
        ),
        "test/design_system/skin/raw_values_test.dart": ("tool/change_base.py",),
        "test/screen_cases/screen_registry_test.dart": ("tool/change_base.py",),
    }
    SOCKET = "frontend/lib/core/websocket/reconnecting_websocket.dart"
    SERVER = {
        SOCKET: ["tests/core/test_beat_pace.py", "tests/onuw/test_never_opened.py"],
        "frontend/pubspec.lock": ["tests/core/test_too_late.py"],
        "docs/specs/onuw/recommended-setups.md": ["tests/onuw/test_auto_deck.py"],
        "tool/deployed_check.py": ["tests/core/test_deployed_check.py"],
        "tool/field_report.py": [
            "tests/observe/test_failures.py",
            "tests/observe/test_field_report_tool.py",
            "tests/observe/test_field_since_release.py",
        ],
    }

    def test_every_app_test_known_to_read_another_side_is_found(self):
        """Red here: such a test names its file in a way `reads` does not see (mend it), or
        reads it no more (take it out)."""
        files = {file for names in self.APP.values() for file in names}
        choice = app_tests.choose(REPO, sorted(files))
        self.assertEqual({*choice.tests, *choice.left}, set(self.APP))
        for test, names in self.APP.items():
            for file in names:
                self.assertTrue(app_tests.reads(REPO / "frontend" / test, [file]), file)

    def test_every_server_test_known_to_read_another_side_is_found(self):
        for file, tests in self.SERVER.items():
            self.assertEqual(app_tests.server_tests(REPO, [file]), tests, file)

    def test_a_file_nobody_names_brings_nothing(self):
        files = ["backend/apps/onuw/voting.py", "docs/dev/status.md", "justfile"]
        self.assertEqual(app_tests.choose(REPO, files).tests, [])
        self.assertEqual(app_tests.server_tests(REPO, ["frontend/lib/app.dart"]), [])

    def test_the_plan_runs_them(self):
        steps = {what: command for what, _, command in load(REPO).plan([self.SOCKET])}
        (server,) = [c for what, c in steps.items() if "server test files" in what]
        self.assertIn("tests/core/test_beat_pace.py", server)
        (app,) = [
            command
            for what, _, command in load(REPO).plan(["backend/apps/core/urls.py"])
            if "frontend test files" in what
        ]
        self.assertIn("test/core/perf/field_vocabulary_test.dart", app)

    def test_a_name_counts_whole_or_from_a_folder_down_and_never_alone(self):
        with tempfile.TemporaryDirectory() as tmp:
            file = Path(tmp) / "x.dart"
            for text, seen in (
                ("File('../backend/apps/core/urls.py')", True),
                ("serverFile('core/urls.py')", True),
                ("File('${d.path}/urls.py')", True),
                ("say('urls.py')", False),
                ("// reads backend/apps/core/urls.py", False),
                ("File('score/urls.py')", False),
                ("File('../backend/apps/$name/urls.py')", True),
                ("File('../backend/apps/core/$name.py')", True),
                ("File('../$dir/$name.py')", False),
            ):
                file.write_text(text)
                self.assertEqual(
                    app_tests.reads(file, ["backend/apps/core/urls.py"]), seen, text
                )


class CheapestFirst(unittest.TestCase):
    """Seven hand-overs failed a 5-second check after ten minutes of slow ones: the steps
    run cheapest first and the run stops at the first failure."""

    CHANGED = [
        "backend/apps/core/views.py",
        "backend/apps/core/migrations/0001_initial.py",
        "frontend/lib/app.dart",
        "contract_samples/http/x.json",
        "tool/piece_check.py",
    ]

    def test_the_steps_run_cheapest_first(self):
        tool = load(REPO)
        steps = tool.ordered(tool.plan(self.CHANGED))
        costs = [tool.guess(what, command) for what, _, command in steps]
        self.assertEqual(costs, sorted(costs))
        self.assertEqual(len(steps), len(tool.plan(self.CHANGED)), "none dropped")
        fast = [what for what, _, command in steps if tool.is_fast(command)]
        self.assertEqual([what for what, _, _ in steps[: len(fast)]], fast)

    def test_it_stops_at_the_first_failure(self):
        import os
        import sys
        import unittest.mock

        tool = load(REPO)
        with tempfile.TemporaryDirectory() as tmp:
            marker = Path(tmp) / "third-ran"
            steps = [
                ("first", ".", [sys.executable, "-c", "pass"]),
                ("second", ".", [sys.executable, "-c", "raise SystemExit(1)"]),
                ("third", ".", [sys.executable, "-c", f"open({str(marker)!r}, 'w')"]),
            ]
            nowhere = tool.piece_kept.Kept(Path(tmp))
            with unittest.mock.patch.dict(os.environ, {"HEAVY_SLOT": "1"}):
                with contextlib.redirect_stdout(io.StringIO()):
                    results = tool.run_until_failure(steps, nowhere)
            self.assertEqual(
                [(ok, what) for ok, what, _ in results],
                [(True, "first"), (False, "second")],
            )
            self.assertFalse(marker.exists())


class NeverSilent(unittest.TestCase):
    """A builder's run "timed out at 500 s" having printed nothing: the plan says
    what it will cost before it starts, and a quiet step says it is alive."""

    def setUp(self):
        import os
        import unittest.mock

        # its steps run at once, not in the machine's heavy queue: in a commit's 100 s
        # these waited minutes for a slot and the gate ran out of time
        patch = unittest.mock.patch.dict(os.environ, {"HEAVY_SLOT": "1"})
        patch.start()
        self.addCleanup(patch.stop)

    def test_every_step_of_a_plan_has_a_guess_and_none_is_the_fallback(self):
        tool = load(REPO)
        changed = [
            "backend/apps/core/views.py",
            "backend/apps/core/migrations/0001_initial.py",
            "frontend/lib/app.dart",
            "frontend/pubspec.yaml",
            "contract_samples/http/x.json",
            "tool/piece_check.py",
        ]
        for what, _, command in tool.plan(changed):
            known = " test files nearest" in what or any(
                what.startswith(words) for words, _ in tool.GUESSES
            )
            self.assertTrue(known, f"no time guess for the step: {what}")
            self.assertGreater(tool.guess(what, command), 0)

    def test_a_selected_frontend_run_is_guessed_by_its_files(self):
        tool = load(REPO)
        few = tool.guess(
            "3 frontend test files nearest the change", ["a_test.dart"] * 3
        )
        many = tool.guess(
            "30 frontend test files nearest the change", ["a_test.dart"] * 30
        )
        self.assertGreater(many, few)

    def test_a_quiet_step_says_it_is_still_running(self):
        import contextlib
        import io
        import sys
        import time

        tool = load(REPO)
        tool.HEARTBEAT = 0.2
        said = io.StringIO()
        with contextlib.redirect_stdout(said):
            code = tool.run_aloud(
                [sys.executable, "-c", "import time; time.sleep(0.7)"],
                REPO,
                "a quiet step",
                time.monotonic(),
            )
        self.assertEqual(code, 0)
        self.assertIn("still running", said.getvalue())
        self.assertIn("a quiet step", said.getvalue())

    def test_a_failing_step_still_fails(self):
        import sys
        import time

        tool = load(REPO)
        code = tool.run_aloud(
            [sys.executable, "-c", "raise SystemExit(3)"], REPO, "x", time.monotonic()
        )
        self.assertEqual(code, 3)
