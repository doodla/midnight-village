"""The hand-over's pictures (tool/handover_pictures.py, tool/drawn_from.py): drawn only
from what they are drawn from, main's side kept on this machine and reused, several drawn
at once.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import fcntl
import importlib.util
import io
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import types
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
from by_path import load as load_from  # noqa: E402
from waits import BOUND, until  # noqa: E402


def swap(case: unittest.TestCase, module, **names) -> None:
    """The names in a module every test shares, put back when `case` ends."""
    patch = mock.patch.multiple(module, **names)
    patch.start()
    case.addCleanup(patch.stop)


def load(name: str, root: Path):
    module = load_from(REPO / "tool" / f"{name}.py")
    module.ROOT = root
    return module


APP = {
    "frontend/pubspec.yaml": "name: app\n",
    "frontend/test_screens/look_test.dart": "import 'screen_catalogue.dart';\n",
    "frontend/test_screens/flutter_test_config.dart": (
        "import '../test/helpers/fonts.dart';\n"
    ),
    "frontend/test_screens/screen_catalogue.dart": (
        "import 'package:flutter/material.dart';\n"
        "import 'package:app/screen.dart';\n"
        "import '../test/helpers/sweep.dart';\n"
    ),
    "frontend/lib/screen.dart": (
        "import 'leave_stub.dart' if (dart.library.js_interop) 'leave_web.dart';\n"
        "part 'screen.g.dart';\n"
    ),
    "frontend/lib/screen.g.dart": "part of 'screen.dart';\n",
    "frontend/lib/leave_stub.dart": "",
    "frontend/lib/leave_web.dart": "",
    "frontend/lib/unused.dart": "",
    "frontend/test/helpers/sweep.dart": "",
    "frontend/test/helpers/fonts.dart": "",
    "frontend/test/helpers/reach.dart": "import 'sweep.dart';\n",
    "frontend/test/rule_test.dart": "import 'helpers/reach.dart';\n",
    "frontend/assets/a.png": "png",
    "contract_samples/index.json": "{}",
    "backend/apps/x.py": "",
}


class Repo:
    def __init__(self, top: Path):
        self.root = top
        self.git("init", "-q", "-b", "main")

    def git(self, *args: str) -> str:
        return subprocess.run(
            [
                "git",
                "-C",
                str(self.root),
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

    def commit(self, files: dict[str, str]) -> str:
        for name, text in files.items():
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "c", "--allow-empty")
        return self.git("rev-parse", "HEAD").strip()


class DrawnFrom(unittest.TestCase):
    """What the pictures are drawn from is what look_test.dart imports, followed to the
    end, and what a drawing reads while it runs: never a folder's name."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.repo = Repo(Path(self.tmp.name))
        self.base = self.repo.commit(APP)
        self.drawn = load("drawn_from", self.repo.root)
        self.drawn.FLUTTER = {"flutter": ("7.1.0", "rev-7.1.0")}
        self.drawn.DEFAULT_FLUTTER = Path(self.tmp.name) / "no-default" / "flutter"

    def tearDown(self):
        self.tmp.cleanup()

    def test_the_imports_are_followed_through_parts_conditional_imports_and_package_names(
        self,
    ):
        files = self.drawn.closure(self.repo.root, self.base)
        self.assertEqual(
            files,
            {
                "frontend/test_screens/look_test.dart",
                "frontend/test_screens/flutter_test_config.dart",
                "frontend/test_screens/screen_catalogue.dart",
                "frontend/lib/screen.dart",
                "frontend/lib/screen.g.dart",
                "frontend/lib/leave_stub.dart",
                "frontend/lib/leave_web.dart",
                "frontend/test/helpers/sweep.dart",
                "frontend/test/helpers/fonts.dart",
            },
        )

    def test_what_a_drawing_reads_while_it_runs_is_drawn_from(self):
        files = self.drawn.closure(self.repo.root, self.base)
        for path in (
            "frontend/assets/a.png",
            "contract_samples/index.json",
            "frontend/pubspec.lock",
            "frontend/lib/screen.dart",
        ):
            self.assertTrue(self.drawn.is_drawn_from(path, files), path)
        for path in (
            "frontend/test/helpers/reach.dart",
            "frontend/test/rule_test.dart",
            "frontend/lib/unused.dart",
            "backend/apps/x.py",
        ):
            self.assertFalse(self.drawn.is_drawn_from(path, files), path)

    def test_main_keeps_its_key_until_a_file_it_is_drawn_from_changes(self):
        look = "import 'screen_catalogue.dart';\n"
        key = self.drawn.main_key(self.repo.root, self.base, look)
        later = self.repo.commit(
            {"backend/apps/x.py": "changed\n", "frontend/lib/unused.dart": "x"}
        )
        self.assertEqual(self.drawn.main_key(self.repo.root, later, look), key)
        drawn = self.repo.commit({"frontend/lib/leave_web.dart": "// changed\n"})
        self.assertNotEqual(self.drawn.main_key(self.repo.root, drawn, look), key)
        self.assertNotEqual(
            self.drawn.main_key(self.repo.root, self.base, look + "// more\n"),
            key,
            "main is drawn with this change's look_test.dart: it is part of the key",
        )
        self.drawn.FLUTTER = {"flutter": ("7.0.8", "rev-7.0.8")}
        self.assertNotEqual(self.drawn.main_key(self.repo.root, self.base, look), key)

    def test_each_side_is_drawn_with_the_flutter_its_pubspec_pins(self):
        sdks = Path(self.tmp.name) / "sdks"
        other = sdks / "7.2.0" / "bin" / "flutter"
        other.parent.mkdir(parents=True)
        other.write_text("")
        with mock.patch.dict(os.environ, {"FLUTTER_SDKS": str(sdks)}):
            self.drawn.DEFAULT_FLUTTER = Path(self.tmp.name) / "none" / "flutter"
            self.assertEqual(self.drawn.flutter_for(None), "flutter")
            default = sdks / "default" / "bin" / "flutter"
            default.parent.mkdir(parents=True)
            default.write_text("")
            self.drawn.DEFAULT_FLUTTER = default
            self.assertEqual(
                self.drawn.flutter_for(None),
                str(default),
                "an unpinned side runs the container's default, not the folder's pin",
            )
            self.assertEqual(self.drawn.flutter_for("7.1.0"), "flutter")
            self.assertEqual(self.drawn.flutter_for("7.2.0"), str(other))
            with self.assertRaisesRegex(RuntimeError, r"tool/flutter_sdk\.sh 7\.0\.9"):
                self.drawn.flutter_for("7.0.9")

    def test_a_pin_the_reader_refuses_stops_the_drawing(self):
        self.assertIsNone(self.drawn.pinned("name: app\n"))
        with self.assertRaisesRegex(RuntimeError, "must pin one exact Flutter"):
            self.drawn.pinned("name: app\nenvironment:\n  flutter: stable\n")

    def test_main_s_key_follows_the_flutter_main_pins(self):
        look = "import 'screen_catalogue.dart';\n"
        sdks = Path(self.tmp.name) / "sdks"
        for version in ("7.1.0", "7.2.0"):
            flutter = sdks / version / "bin" / "flutter"
            flutter.parent.mkdir(parents=True)
            flutter.write_text("")
            self.drawn.FLUTTER[str(flutter)] = (version, f"rev-{version}")
        pinned = {
            "frontend/pubspec.yaml": "name: app\nenvironment:\n  flutter: 7.1.0\n"
        }
        with mock.patch.dict(os.environ, {"FLUTTER_SDKS": str(sdks)}):
            old = self.repo.commit(pinned)
            key = self.drawn.main_key(self.repo.root, old, look)
            moved = self.repo.commit(
                {
                    "frontend/pubspec.yaml": pinned["frontend/pubspec.yaml"].replace(
                        "7.1.0", "7.2.0"
                    )
                }
            )
            self.assertEqual(self.drawn.pin_at(self.repo.root, moved), "7.2.0")
            self.assertNotEqual(
                self.drawn.main_key(self.repo.root, moved, look),
                key,
                "main pinned to another Flutter is drawn by it: another key",
            )


class Reached(unittest.TestCase):
    """A change that touched nothing the pictures are drawn from draws nothing, and says
    why; one that touched what every state reads draws every state."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.repo = Repo(Path(self.tmp.name))
        self.base = self.repo.commit(APP)
        self.pictures = load("handover_pictures", self.repo.root)
        self.pictures.drawn_from.ROOT = self.repo.root
        self.widgets = {"09-vote": ["Screen"], "08-talk": ["Talk"]}

    def tearDown(self):
        self.tmp.cleanup()

    def screens(self, picked=frozenset()):
        widgets = self.widgets
        return type(
            "Screens",
            (),
            {
                "state_widgets": staticmethod(lambda: widgets),
                "owners": staticmethod(lambda: {}),
                "importers": staticmethod(lambda: {}),
                "states_for": staticmethod(lambda changed, *a: (set(picked), "")),
                "test_reach": staticmethod(lambda names, widgets: (None, "")),
            },
        )

    def reached(self, files: dict[str, str], picked=frozenset()):
        self.repo.commit(files)
        changed = sorted(files)
        return self.pictures.reached_states(changed, self.screens(picked), self.base)

    def test_a_change_to_tests_and_helpers_no_drawing_imports_draws_nothing_and_says_why(
        self,
    ):
        states, why = self.reached(
            {
                "frontend/test/helpers/reach.dart": "// changed\n",
                "frontend/test/rule_test.dart": "// changed\n",
                "backend/apps/x.py": "changed\n",
            }
        )
        self.assertEqual(states, [])
        self.assertIn("none of the 3 changed files", why)

    def test_the_hand_over_file_says_why_nothing_was_drawn(self):
        files = load("handover_file", self.repo.root)
        _, why = self.reached({"backend/apps/x.py": "changed again\n"})
        said = files.screens({"states": [], "why_all": why})
        self.assertEqual(said, [f"Nothing drawn: {why}."])

    def test_a_recorded_sample_or_an_asset_draws_every_state_and_names_the_file(
        self,
    ):
        for changed in (
            "contract_samples/index.json",
            "frontend/assets/a.png",
            "frontend/pubspec.yaml",
        ):
            states, why = self.reached({changed: "// changed again\n"})
            self.assertEqual(states, ["08-talk", "09-vote"], changed)
            self.assertIn(changed, why)

    def test_a_test_side_file_is_left_to_the_reach_that_reads_the_code(self):
        seen = []

        def reach(names):
            seen.append(names)
            return {"09-vote"}, ""

        screens = self.screens()
        screens.states_for = staticmethod(lambda changed, w, o, i, test: test(changed))
        screens.test_reach = staticmethod(lambda names, widgets: reach(names))
        self.repo.commit({"frontend/test/helpers/sweep.dart": "// changed\n"})
        states, why = self.pictures.reached_states(
            ["frontend/test/helpers/sweep.dart"], screens, self.base
        )
        self.assertEqual((states, why), (["09-vote"], ""))
        self.assertEqual(seen, [["frontend/test/helpers/sweep.dart"]])

    def test_a_test_side_file_that_reaches_everything_says_which_one(self):
        screens = self.screens()
        screens.states_for = staticmethod(
            lambda changed, *a: (None, "x.dart is loaded")
        )
        self.repo.commit({"frontend/test/helpers/sweep.dart": "// changed\n"})
        states, why = self.pictures.reached_states(
            ["frontend/test/helpers/sweep.dart"], screens, self.base
        )
        self.assertEqual(states, ["08-talk", "09-vote"])
        self.assertEqual(why, "x.dart is loaded")

    def test_an_app_file_draws_the_states_that_reach_it(self):
        states, why = self.reached(
            {"frontend/lib/screen.dart": "// changed\n"}, picked={"09-vote"}
        )
        self.assertEqual((states, why), (["09-vote"], ""))

    def test_a_drawn_from_file_that_reaches_no_state_says_so(self):
        states, why = self.reached({"frontend/lib/leave_web.dart": "// changed\n"})
        self.assertEqual(states, [])
        self.assertIn("frontend/lib/leave_web.dart", why)
        self.assertIn("reach no catalogue state", why)

    def test_files_players_see_that_no_state_draws_are_named(self):
        files = {
            "frontend/lib/unused.dart": "// changed\n",
            "frontend/lib/leave_web.dart": "// changed\n",
            "frontend/lib/screen.dart": "// changed\n",
            "frontend/tool/vercel_build.sh": "FLUTTER_VERSION=7.0.8\n",
            "frontend/vercel.json": "{}\n",
            "frontend/android/app/src/main/AndroidManifest.xml": "<manifest/>\n",
            "frontend/test/rule_test.dart": "// changed\n",
            "backend/apps/x.py": "changed\n",
        }
        self.repo.commit(files)
        screens = self.screens()
        screens.states_for = staticmethod(
            lambda changed, *a: (
                {"09-vote"} if "frontend/lib/screen.dart" in changed else set(),
                "",
            )
        )
        unseen = self.pictures.seen_not_drawn(sorted(files), screens, self.base)
        self.assertEqual(
            unseen,
            [
                "frontend/android/app/src/main/AndroidManifest.xml",
                "frontend/lib/leave_web.dart",
                "frontend/lib/unused.dart",
                "frontend/tool/vercel_build.sh",
                "frontend/vercel.json",
            ],
        )
        said = load("handover_file", self.repo.root).screens(
            {"states": [], "why_all": "w", "not_drawable": unseen}
        )
        self.assertIn("Seen by players, not drawable here", "\n".join(said))
        self.assertIn("`frontend/tool/vercel_build.sh`", "\n".join(said))

    def test_each_checkout_is_drawn_by_the_flutter_it_pins(self):
        """draw() runs the Flutter the drawn checkout's own pubspec pins: main's side
        by main's pin, this change's by its own."""
        drawn = self.pictures.drawn_from
        sdks = Path(self.tmp.name) / "sdks"
        drawn.FLUTTER = {"flutter": ("7.2.0", "rev-7.2.0")}
        ran = []

        class Finished:
            returncode = 0

            def __init__(self, argv, **_):
                ran.append(argv[0])

            def wait(self, timeout=None):
                return 0

        for pin in ("7.1.0", "7.2.0"):
            flutter = sdks / pin / "bin" / "flutter"
            flutter.parent.mkdir(parents=True, exist_ok=True)
            flutter.write_text("")
            checkout = Path(self.tmp.name) / f"checkout-{pin}"
            (checkout / "frontend").mkdir(parents=True)
            (checkout / "frontend" / "pubspec.yaml").write_text(
                f"name: app\nenvironment:\n  flutter: {pin}\n"
            )
            with (
                mock.patch.dict(os.environ, {"FLUTTER_SDKS": str(sdks)}),
                mock.patch.object(
                    self.pictures,
                    "subprocess",
                    types.SimpleNamespace(
                        Popen=Finished,
                        STDOUT=subprocess.STDOUT,
                        TimeoutExpired=subprocess.TimeoutExpired,
                    ),
                ),
            ):
                out = checkout / "out"
                self.assertTrue(
                    self.pictures.draw(checkout, ["09-vote"], 1, 1, out, "x")
                )
        self.assertEqual(
            ran,
            [str(sdks / "7.1.0" / "bin" / "flutter"), "flutter"],
            "the 7.1.0 checkout runs its own SDK; the one pinned like `flutter` runs it",
        )

    def test_main_s_key_holds_how_main_is_drawn(self):
        self.pictures.drawn_from.FLUTTER = {"flutter": ("7.1.0", "rev-7.1.0")}
        self.pictures.drawn_from.DEFAULT_FLUTTER = Path("/nonexistent/flutter")
        key = self.pictures.main_key(self.base)
        drawing = self.pictures.command
        self.pictures.command = lambda *a: [*drawing(*a), "--dart-define=MORE=1"]
        self.assertNotEqual(
            self.pictures.main_key(self.base),
            key,
            "a branch that draws main with another flag must not reuse main's pictures",
        )

    def test_this_change_s_key_follows_what_is_drawn_and_the_tools_that_draw(self):
        self.pictures.drawn_from.FLUTTER = {"flutter": ("7.1.0", "rev-7.1.0")}
        self.pictures.drawn_from.DEFAULT_FLUTTER = Path("/nonexistent/flutter")
        key = self.pictures.own_key(self.base)
        self.assertTrue(key.startswith(f"own-{self.pictures.main_key(self.base)}"))
        words = self.repo.commit({"docs/a.md": "words", "backend/apps/x.py": "server"})
        self.assertEqual(self.pictures.own_key(words), key)
        for path in ("frontend/lib/screen.dart", *self.pictures.drawn_from.TOOLS):
            before = self.pictures.own_key("HEAD")
            changed = self.repo.commit({path: f"// {path}\n"})
            self.assertNotEqual(self.pictures.own_key(changed), before, path)


class DrawnFromTheCommit(unittest.TestCase):
    """A real repo, and a drawing that copies the screen's source into the picture: what
    is shown for a commit is that commit's, whatever happens to the worktree meanwhile."""

    SCREEN = "frontend/lib/screen.dart"

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        top = Path(self.tmp.name)
        (top / "repo").mkdir()
        self.repo = Repo(top / "repo")
        self.base = self.repo.commit({**APP, ".gitignore": "build/\n"})
        self.head = self.repo.commit({self.SCREEN: "// this change\n"})
        self.pictures = load("handover_pictures", self.repo.root)
        swap(
            self,
            self.pictures.drawn_from,
            ROOT=self.repo.root,
            FLUTTER={"flutter": ("7.1.0", "rev-7.1.0")},
            DEFAULT_FLUTTER=Path("/nonexistent/flutter"),
            flutter_for=lambda pin: "flutter",
        )
        store = mock.patch.dict(os.environ, {"MAIN_PICTURES_DIR": str(top / "store")})
        store.start()
        self.addCleanup(store.stop)
        self.pictures.sheets = lambda run, out, states: {
            "changed": [],
            "new": [],
            "missing": [],
            "sheets": [],
            "run": str(run),
        }
        self.drawn, self.meanwhile = 0, lambda: None
        self.pictures.draw = self.draw

    def draw(self, checkout, states, width, height, out, what):
        self.drawn += 1
        self.meanwhile()
        out.mkdir(parents=True, exist_ok=True)
        source = (checkout / self.SCREEN).read_text()
        look = (checkout / "frontend/test_screens/look_test.dart").read_text()
        for state in states:
            (out / f"{state}.png").write_text(source + look)
        (out / "states.txt").write_text("\n".join(states))
        return True

    def shown(self, head: str, side: str = "after") -> set[str]:
        out = self.repo.root / "frontend" / "build" / "handover"
        with contextlib.redirect_stdout(io.StringIO()):
            run = self.pictures.pictures(["09-vote"], self.base, out, head)["run"]
        return {p.read_text() for p in Path(run).glob(f"*/{side}/*.png")}

    def edit(self, path=None, text="// EDITED\n"):
        (self.repo.root / (path or self.SCREEN)).write_text(text)

    def test_an_edit_while_it_draws_never_reaches_a_picture(self):
        self.meanwhile = self.edit
        first = self.shown(self.head)
        self.assertEqual(len(first), 1)
        self.assertIn("this change", *first)
        self.repo.git("checkout", "--", ".")
        self.meanwhile = lambda: None
        self.assertEqual(self.shown(self.head), first, "the same commit again")
        self.drawn = 0
        later = self.repo.commit({"docs/a.md": "words"})
        self.assertEqual(self.shown(later), first, "a later commit takes what is kept")
        self.assertEqual(self.drawn, 0)

    def stops(self, meanwhile, names):
        """A drawing its checkouts were touched in keeps nothing: the next one, here and at
        a later commit, shows the commit's own."""
        one = threading.Lock()  # two parts draw at once

        def alone():
            with one:
                meanwhile()

        self.meanwhile = alone
        with self.assertRaises(SystemExit) as said:
            self.shown(self.head)
        self.assertIn("Fix:", str(said.exception))
        self.assertRegex(str(said.exception), names)
        self.meanwhile = lambda: None
        self.repo.git("checkout", "--", ".")
        for head in (self.head, self.repo.commit({"docs/a.md": "words"})):
            for side, own in (("after", "// this change\n"), ("before", "import")):
                (picture,) = self.shown(head, side)
                self.assertTrue(picture.startswith(own), picture)
                self.assertNotIn("EDITED", picture)

    def test_an_edit_that_reaches_the_checkouts_keeps_nothing(self):
        def everywhere():
            for path in (self.repo.root / "frontend").rglob("screen.dart"):
                path.write_text("// EDITED\n")

        self.stops(everywhere, "screen.dart")

    def test_each_side_s_checkout_is_watched(self):
        look = self.repo.root / "frontend" / "build" / "look"
        for held, path in (
            ("head", self.SCREEN),
            ("head", "frontend/lib/new.dart"),
            ("handover-base", self.SCREEN),
            ("handover-base", "frontend/test_screens/look_test.dart"),
        ):
            with self.subTest(held=held, path=path):
                shutil.rmtree(self.pictures.store(), ignore_errors=True)
                shutil.rmtree(self.repo.root / "frontend/build", ignore_errors=True)
                self.repo.git("worktree", "prune")
                self.stops(
                    lambda h=held, p=path: (look / h / p).write_text("EDITED"), path
                )

    def test_a_checkout_moved_to_another_commit_keeps_nothing(self):
        other = self.repo.commit({self.SCREEN: "// EDITED by another commit\n"})
        self.repo.git("checkout", "-q", self.head)
        self.stops(lambda: self.pictures.head_checkout(other), "no longer stands at")

    def test_a_drawing_file_taken_away_meanwhile_is_named(self):
        look = "frontend/test_screens/look_test.dart"
        held = self.repo.root / "frontend/build/look/handover-base" / look
        self.meanwhile = lambda: held.unlink(missing_ok=True)
        self.pictures.draw = lambda *_: self.meanwhile() or True
        with self.assertRaises(SystemExit) as said:
            self.shown(self.head)
        self.assertIn(look, str(said.exception))

    def test_a_new_commit_is_drawn_from_its_own_files(self):
        self.shown(self.head)
        later = self.repo.commit({self.SCREEN: "// a later change\n"})
        self.assertIn("a later change", *self.shown(later))

    def test_a_list_of_states_that_changes_and_changes_back_is_shown_whole(self):
        first = self.shown(self.head)
        out = self.repo.root / "frontend" / "build" / "handover"
        shutil.rmtree(self.pictures.store())
        self.pictures.draw = lambda *_: False
        with contextlib.redirect_stdout(io.StringIO()):
            self.pictures.pictures(["09-vote", "10-end"], self.base, out, self.head)
        self.pictures.draw = self.draw
        self.assertEqual(self.shown(self.head), first)

    def test_each_commit_s_sheets_have_a_folder_of_their_own(self):
        asked = []
        plain = self.pictures.sheets
        self.pictures.sheets = lambda run, out, states: (
            asked.append(out) or plain(run, out, states)
        )
        later = self.repo.commit({self.SCREEN: "// a later change\n"})
        for head in (self.head, later):
            self.shown(head)
        self.assertEqual([p.name for p in asked], [self.head[:12], later[:12]])

    def test_the_sheets_of_old_commits_go_and_none_stands_outside_a_commit_s_folder(
        self,
    ):
        home = self.repo.root / "frontend" / "build" / "handover"
        for age, tip in enumerate(("newer", "new", "old", "older")):
            (home / "tips" / tip).mkdir(parents=True)
            (home / "tips" / tip / "sheet-1.png").write_text(tip)
            (home / "tips" / tip / "state.json").write_text("{}")
            os.utime(home / "tips" / tip, (1000 - age, 1000 - age))
        (home / "09-vote-412x915.png").write_text("an older tool's")
        self.shown(self.head)
        left = sorted(str(p.relative_to(home)) for p in home.glob("**/sheet-1.png"))
        self.assertEqual(left, ["tips/new/sheet-1.png", "tips/newer/sheet-1.png"])
        self.assertEqual(list(home.glob("*.png")), [])
        self.assertEqual(len(list(home.glob("tips/*/state.json"))), 4)

    def test_main_is_drawn_by_the_commit_s_drawing_not_an_edited_one(self):
        self.edit("frontend/test_screens/look_test.dart")
        self.assertNotIn("EDITED", *self.shown(self.head, "before"))

    def test_an_edit_left_in_the_checkout_is_undone_before_the_next_drawing(self):
        self.shown(self.head)
        held = self.repo.root / "frontend" / "build" / "look" / "head"
        (held / self.SCREEN).write_text("// EDITED\n")
        (held / "frontend/lib/left.dart").write_text("// EDITED\n")
        again = self.pictures.head_checkout(self.head)
        self.assertEqual((again / self.SCREEN).read_text(), "// this change\n")
        self.assertFalse((again / "frontend/lib/left.dart").exists())

    def test_a_checkout_that_lost_its_git_is_made_again_and_no_work_is_undone(self):
        held = self.pictures.head_checkout(self.head)
        for commit in (self.head, self.repo.commit({"docs/a.md": "words"})):
            (held / ".git").unlink()
            self.edit()
            again = self.pictures.head_checkout(commit)
            self.assertEqual((again / self.SCREEN).read_text(), "// this change\n")
            mine = (self.repo.root / self.SCREEN).read_text()
            self.assertEqual(mine, "// EDITED\n", "the builder's own edit stays")
            self.repo.git("checkout", "--", ".")

    def test_a_lock_a_killed_git_left_does_not_stop_the_next_run(self):
        held = self.pictures.head_checkout(self.head)
        (
            Path(self.repo.git("-C", str(held), "rev-parse", "--git-dir").strip())
            / "index.lock"
        ).write_text("")
        again = self.pictures.head_checkout(self.head)
        self.assertEqual((again / self.SCREEN).read_text(), "// this change\n")

    def test_a_checkout_whose_making_was_killed_is_made_again(self):
        held = self.pictures.head_checkout(self.head)
        self.repo.git("worktree", "lock", "--reason", "initializing", str(held))
        shutil.rmtree(held)
        again = self.pictures.head_checkout(self.head)
        self.assertEqual((again / self.SCREEN).read_text(), "// this change\n")

    def test_the_estimate_stands_when_a_flutter_is_not_installed(self):
        def missing(*_):
            raise RuntimeError("no such Flutter here")

        swap(self, self.pictures.drawn_from, main_key=missing)
        self.assertGreater(self.pictures.seconds(["09-vote"], self.base, self.head), 0)


class FakeDraw:
    """Draws by writing a picture and a word count for every state the checkout has."""

    def __init__(self, has: dict[str, set[str]]):
        self.has, self.calls = has, []

    def __call__(self, checkout, states, width, height, out, what) -> bool:
        self.calls.append((str(checkout), tuple(states), width, height))
        out.mkdir(parents=True, exist_ok=True)
        known = [s for s in states if s in self.has[str(checkout)]]
        for state in known:
            (out / f"{state}.png").write_text(f"{checkout} {state} {width}")
            (out / f"{state}.words").write_text("3")
        (out / "states.txt").write_text("\n".join(known))
        return True


class StoreCase(unittest.TestCase):
    """A store of its own, and drawings that are not real."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        top = Path(self.tmp.name)
        self.pictures = load("handover_pictures", top)
        self.pictures.WORKERS = 2
        self.store = top / "store"
        os.environ["MAIN_PICTURES_DIR"] = str(self.store)
        self.addCleanup(os.environ.pop, "MAIN_PICTURES_DIR", None)
        self.pictures.base_checkout = lambda base, head: Path("/main")
        self.pictures.head_checkout = lambda head: top
        self.pictures.stop_if_touched = lambda *_: None  # no real checkouts here
        self.pictures.main_key = lambda base, head="": f"key-{base}"
        self.key_of = lambda head: f"own-{head[:4]}"
        self.pictures.own_key = lambda head: self.key_of(head)
        swap(
            self,
            self.pictures.drawn_from,
            pin_at=lambda *_: "",
            flutter_for=lambda pin: "flutter",
        )
        self.draw = FakeDraw(
            {
                str(top): {"09-vote", "08-talk", "12-new"},
                "/main": {"09-vote", "08-talk"},
            }
        )
        self.pictures.draw = self.draw
        self.pictures.sheets = lambda run, out, states: {
            "changed": [],
            "new": [],
            "missing": [],
            "sheets": [],
            "run": str(run),
        }
        self.out = top / "out"

    def tearDown(self):
        self.tmp.cleanup()

    def run_for(self, head: str, states: list[str], base: str = "b1") -> dict:
        with contextlib.redirect_stdout(io.StringIO()):
            return self.pictures.pictures(states, base, self.out, head)

    def main_calls(self):
        return [c for c in self.draw.calls if c[0] == "/main"]


class MainKept(StoreCase):
    """Main's side is drawn once per key on this machine; every worktree reuses it."""

    def test_a_second_change_on_the_same_main_draws_only_its_own_side(self):
        states = ["08-talk", "09-vote", "12-new"]
        shots = self.run_for("a" * 40, states)
        drawn_main = sorted(s for c in self.main_calls() for s in c[1])
        self.assertEqual(drawn_main, sorted(states * 2), "each state at both sizes")
        self.draw.calls.clear()
        shots = self.run_for("c" * 40, states)
        self.assertEqual(self.main_calls(), [], "main's side came from the store")
        run = Path(shots["run"])
        for width, height in self.pictures.SIZES:
            before = run / f"{width}x{height}" / "before"
            self.assertEqual(
                sorted(p.name for p in before.iterdir()),
                ["08-talk.png", "08-talk.words", "09-vote.png", "09-vote.words"],
                "a state main has not (12-new) stays missing, and is not drawn again",
            )
            self.assertEqual(
                (before / "09-vote.png").read_text(), f"/main 09-vote {width}"
            )

    def test_a_state_not_yet_kept_is_the_only_one_drawn_from_main(self):
        self.run_for("a" * 40, ["09-vote"])
        self.draw.calls.clear()
        self.run_for("c" * 40, ["08-talk", "09-vote"])
        self.assertEqual(
            sorted(c[1] for c in self.main_calls()), [("08-talk",), ("08-talk",)]
        )

    def test_another_main_is_drawn_again_and_old_ones_are_pruned(self):
        self.pictures.KEEP = 2
        for number, base in enumerate(("b1", "b2", "b3")):
            self.run_for(f"{number}" * 40, ["09-vote"], base)
            time.sleep(0.01)
        self.assertEqual(
            sorted(p.name for p in self.store.glob("key-*") if p.is_dir()),
            ["key-b2", "key-b3"],
        )

    def test_several_are_drawn_at_once_and_every_state_once_a_pass(self):
        self.pictures.WORKERS, self.pictures.MIN_SHARD = 4, 1
        states = [f"s{n:02}" for n in range(10)]
        self.draw.has[str(self.pictures.ROOT)] |= set(states)
        self.draw.has["/main"] |= set(states)
        self.run_for("a" * 40, states)
        self.draw.calls.clear()
        self.run_for("c" * 40, states)
        self.assertEqual(len(self.draw.calls), 4, "four at once, main's side kept")
        for width, _ in self.pictures.SIZES:
            drawn = [s for c in self.draw.calls if c[2] == width for s in c[1]]
            self.assertEqual(sorted(drawn), states)

    def test_a_commit_drawn_already_is_not_drawn_again(self):
        self.run_for("a" * 40, ["09-vote"])
        self.draw.calls.clear()
        self.run_for("a" * 40, ["09-vote"])
        self.assertEqual(self.draw.calls, [])

    def test_a_main_drawing_that_failed_keeps_nothing_and_is_drawn_next_time(self):
        def broken(checkout, states, width, height, out, what):
            self.draw.calls.append((str(checkout), tuple(states), width, height))
            return False

        self.pictures.draw = broken
        self.run_for("a" * 40, ["09-vote"])
        self.pictures.draw = self.draw
        self.draw.calls.clear()
        self.run_for("c" * 40, ["09-vote"])
        self.assertEqual(len(self.main_calls()), 2)

    def test_a_prune_from_another_hand_over_never_removes_the_key_in_use(self):
        self.run_for("a" * 40, ["09-vote"], "old")
        old = self.store / "key-old"
        os.utime(old, (time.time() - 3600, time.time() - 3600))
        fake, pruned, first = self.draw, [], threading.Lock()

        def draw_while_another_prunes(checkout, states, width, height, out, what):
            if str(checkout) == "/main" and first.acquire(blocking=False):
                later = time.time() + 60
                for other in ("key-c", "key-b"):  # used later, and with a picture
                    (self.store / other / "412x915").mkdir(parents=True)
                    (self.store / other / "412x915" / "09-vote.png").write_text("")
                    os.utime(self.store / other, (later, later))
                self.pictures.prune(self.store / "key-b")
                pruned.append(True)
            return fake(checkout, states, width, height, out, what)

        self.pictures.draw = draw_while_another_prunes
        shots = self.run_for("c" * 40, ["08-talk", "09-vote"], "old")
        self.assertTrue(pruned)
        self.assertTrue(old.is_dir(), "prune removed key-old while a hand-over used it")
        for width, height in self.pictures.SIZES:
            before = Path(shots["run"]) / f"{width}x{height}" / "before"
            self.assertEqual(
                sorted(p.name for p in before.glob("*.png")),
                ["08-talk.png", "09-vote.png"],
            )

    def test_a_key_not_in_use_is_pruned_by_when_it_was_used_not_by_its_name(self):
        self.pictures.KEEP = 2
        for name, age in (("key-b", 10), ("key-c", 20), ("key-a", 30), ("key-x", 0)):
            (self.store / name).mkdir(parents=True)
            os.utime(self.store / name, (time.time() - age, time.time() - age))
        with contextlib.redirect_stdout(io.StringIO()):
            self.pictures.prune(self.store / "key-x")
        self.assertEqual(
            sorted(p.name for p in self.store.iterdir() if p.is_dir()),
            ["key-b", "key-x"],
        )

    def test_a_key_another_prune_removes_while_this_one_ranks_is_skipped(self):
        self.pictures.KEEP = 1
        (self.store / "key-old").mkdir(parents=True)
        gone = self.store / "key-gone"
        real_iterdir, real_is_dir = Path.iterdir, Path.is_dir

        def listed_then_removed(path):
            yield from real_iterdir(path)
            if path == self.store:
                yield gone

        def is_dir(path):
            return True if path == gone else real_is_dir(path)

        with (
            mock.patch.object(Path, "iterdir", listed_then_removed),
            mock.patch.object(Path, "is_dir", is_dir),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            self.pictures.prune(self.store / "key-x")
        self.assertFalse((self.store / "key-old").exists())

    def test_a_lock_another_prune_unlinked_is_taken_again_so_the_key_survives(self):
        self.pictures.KEEP = 1
        key = self.store / "key-x"
        key.mkdir(parents=True)
        lock = self.store / "key-x.lock"
        fd = os.open(lock, os.O_RDWR | os.O_CREAT)
        fcntl.flock(fd, fcntl.LOCK_EX)  # the first prune holds the old lock
        opened, inside, done = (threading.Event() for _ in range(3))
        flock = fcntl.flock

        def opened_then_locks(*args):
            opened.set()
            return flock(*args)

        swap(self, fcntl, flock=opened_then_locks)
        picture = key / "412x915" / "08-talk.png"

        def run():
            with self.pictures.hold(key):  # blocks on the old lock file
                picture.parent.mkdir(parents=True, exist_ok=True)
                picture.write_bytes(b"main")
                inside.set()
                done.wait(BOUND)

        worker = threading.Thread(target=run, daemon=True)
        worker.start()
        until(opened.is_set, "the run opened the old lock file", worker.is_alive)
        shutil.rmtree(key)  # the first prune finishes: key and lock go
        lock.unlink()
        os.close(fd)
        until(inside.is_set, "the run holds the key", worker.is_alive)
        os.utime(key, (0, 0))
        with contextlib.redirect_stdout(io.StringIO()):
            self.pictures.prune(self.store / "key-other")  # a second prune
        survived = picture.is_file()
        done.set()
        worker.join(BOUND)
        self.assertTrue(survived, "prune removed a key a run holds on a new lock")

    def test_main_s_picture_missing_is_a_failure_never_new(self):
        def main_fails(checkout, states, width, height, out, what):
            if str(checkout) == "/main":
                out.mkdir(parents=True, exist_ok=True)
                (out / "states.txt").write_text("\n".join(states))
                return False
            return self.draw(checkout, states, width, height, out, what)

        self.pictures.draw = main_fails
        self.pictures.sheets = lambda run, out, states: {
            "changed": [],
            "new": [
                s
                for s in states
                if not (run / "412x915" / "before" / f"{s}.png").is_file()
            ],
            "missing": [],
            "sheets": [],
        }
        with contextlib.redirect_stderr(io.StringIO()) as said:
            shots = self.run_for("a" * 40, ["09-vote"])
        self.assertEqual(shots["new"], [], "main has 09-vote: it is never shown as new")
        self.assertEqual(shots["missing"], ["09-vote"])
        self.assertIn("09-vote", said.getvalue())

    def test_a_state_main_has_but_did_not_draw_is_drawn_again_not_remembered_absent(
        self,
    ):
        def main_skips_one(checkout, states, width, height, out, what):
            if str(checkout) != "/main":
                return self.draw(checkout, states, width, height, out, what)
            out.mkdir(parents=True, exist_ok=True)
            (out / "states.txt").write_text("\n".join(states))
            return True

        self.pictures.draw = main_skips_one
        with contextlib.redirect_stderr(io.StringIO()):
            self.run_for("a" * 40, ["09-vote"])
        self.assertEqual(list(self.store.rglob("*.none")), [])
        self.pictures.draw = self.draw
        self.draw.calls.clear()
        self.run_for("c" * 40, ["09-vote"])
        self.assertEqual(len(self.main_calls()), 2, "main's 09-vote drawn again")

    def test_a_main_part_that_failed_remembers_nothing_as_absent(self):
        def main_crashes(checkout, states, width, height, out, what):
            if str(checkout) != "/main":
                return self.draw(checkout, states, width, height, out, what)
            out.mkdir(parents=True, exist_ok=True)
            (out / "states.txt").write_text("")
            return False

        self.pictures.draw = main_crashes
        with contextlib.redirect_stderr(io.StringIO()):
            self.run_for("a" * 40, ["09-vote"])
        self.assertEqual(list(self.store.rglob("*.none")), [])

    def test_a_part_of_this_change_that_failed_is_drawn_again_on_the_same_commit(self):
        def small_fails(checkout, states, width, height, out, what):
            self.draw(checkout, states, width, height, out, what)
            return width != 360

        self.pictures.draw = small_fails
        with contextlib.redirect_stderr(io.StringIO()):
            self.run_for("a" * 40, ["09-vote"])
        self.pictures.draw = self.draw
        self.draw.calls.clear()
        self.run_for("a" * 40, ["09-vote"])
        self.assertEqual(
            [c for c in self.draw.calls if c[0] != "/main"],
            [(str(self.pictures.ROOT), ("09-vote",), 360, 640)],
        )

    def test_the_parts_are_drawn_at_the_same_time(self):
        self.pictures.WORKERS, self.pictures.MIN_SHARD = 2, 1
        together, alone = threading.Barrier(2), []
        handed_out = threading.Event()

        class Pool(ThreadPoolExecutor):
            """Says when it has every part, and so every thread it will have."""

            def __init__(self, max_workers):
                handed_out.clear()
                super().__init__(max_workers, thread_name_prefix="draws-a-part")

            def map(self, *args, **options):
                drawn = super().map(*args, **options)
                handed_out.set()
                return drawn

        def meets_another(checkout, states, width, height, out, what):
            me = threading.current_thread().name
            if me.startswith("draws-a-part"):
                handed_out.wait(BOUND)
            names = [thread.name for thread in threading.enumerate()]
            if sum(name.startswith("draws-a-part") for name in names) > 1:
                together.wait(BOUND)
            else:
                alone.append(what)
            return self.draw(checkout, states, width, height, out, what)

        swap(self, self.pictures, ThreadPoolExecutor=Pool)
        self.pictures.draw = meets_another
        self.run_for("a" * 40, ["08-talk", "09-vote"])
        self.assertEqual(alone, [], "a part was drawn with no other beside it")

    def test_a_killed_run_s_drawing_folder_is_cleaned_and_a_live_one_kept(self):
        gone = subprocess.Popen(["true"])
        gone.wait()
        living = subprocess.Popen(["sleep", "30"])
        self.addCleanup(living.wait)
        self.addCleanup(living.kill)
        folder = self.store / "key-b1" / "412x915"
        for pid in (gone.pid, living.pid):
            (folder / f".drawing-{pid}" / "part-0").mkdir(parents=True)
        self.run_for("a" * 40, ["09-vote"])
        self.assertFalse((folder / f".drawing-{gone.pid}").exists())
        self.assertTrue((folder / f".drawing-{living.pid}").exists())

    def test_the_estimate_counts_only_what_is_left_to_draw(self):
        states = [f"s{n:03}" for n in range(300)]
        self.draw.has[str(self.pictures.ROOT)] |= set(states)
        self.draw.has["/main"] |= set(states)
        cold = self.pictures.seconds(states, "b1")
        self.run_for("a" * 40, states)
        warm = self.pictures.seconds(states, "b1")
        self.assertLess(warm, cold * 0.6, "main's side kept: only this change drawn")
        self.assertLess(cold, 900, "measured: 300 states, both sides, 2 at once")
        self.assertGreater(warm, 60)
        self.pictures.WORKERS = 1
        self.assertGreater(self.pictures.seconds(states, "b2"), 900)


class OwnKept(StoreCase):
    """This change's side is kept by what it is drawn from, as main's is."""

    def own_calls(self):
        return [c for c in self.draw.calls if c[0] != "/main"]

    def same_key(self):
        self.key_of = lambda head: "own-same"

    def test_a_commit_that_touches_nothing_drawn_draws_nothing(self):
        self.same_key()
        states = ["08-talk", "09-vote", "12-new"]
        first = Path(self.run_for("a" * 40, states)["run"])
        was = {p.relative_to(first): p.read_text() for p in first.rglob("after/*.png")}
        self.draw.calls.clear()
        run = Path(self.run_for("c" * 40, states)["run"])
        self.assertEqual(self.draw.calls, [])
        self.assertEqual(
            {p.relative_to(run): p.read_text() for p in run.rglob("after/*.png")}, was
        )
        self.assertEqual(len(was), 6)
        words = run / "412x915" / "after" / "09-vote.words"
        self.assertEqual(words.read_text(), "3")

    def test_only_the_states_not_kept_are_drawn(self):
        self.same_key()
        self.run_for("a" * 40, ["09-vote"])
        self.draw.calls.clear()
        self.run_for("c" * 40, ["08-talk", "09-vote"])
        self.assertEqual({c[1] for c in self.own_calls()}, {("08-talk",)})

    def test_another_key_draws_its_own(self):
        self.run_for("a" * 40, ["09-vote"])
        self.draw.calls.clear()
        self.run_for("c" * 40, ["09-vote"])
        self.assertEqual(len(self.own_calls()), 2)

    def test_a_drawing_that_failed_is_not_kept(self):
        self.same_key()

        def fails(*args):
            self.draw(*args)
            return False

        self.pictures.draw = fails
        with contextlib.redirect_stderr(io.StringIO()):
            self.run_for("a" * 40, ["09-vote"])
        self.assertEqual(list(self.store.glob("own-same/*/*.png")), [])

    def test_it_never_stands_in_for_main(self):
        self.same_key()
        self.run_for("a" * 40, ["09-vote"])
        for picture in self.store.glob("key-b1/*/*.png"):
            self.assertIn("/main", picture.read_text())

    def test_main_s_keys_and_changes_own_are_pruned_apart(self):
        self.pictures.KEEP = 2
        for number in range(4):
            self.run_for(f"{number}" * 40, ["09-vote"])
            time.sleep(0.01)
        self.assertEqual(
            sorted(p.name for p in self.store.iterdir() if p.is_dir()),
            ["key-b1", "own-1111", "own-2222", "own-3333"],
        )

    def test_a_run_that_drew_nothing_costs_no_other_its_pictures(self):
        for number in range(3):
            self.run_for(f"{number}" * 40, ["09-vote"])
            time.sleep(0.01)
        self.pictures.draw = lambda *args: False
        for number in range(3, 6):
            with contextlib.redirect_stderr(io.StringIO()):
                self.run_for(f"{number}" * 40, ["09-vote"])
        self.pictures.draw = self.draw
        for number in range(3):
            self.assertTrue(
                self.pictures.filled(self.store / f"own-{number * 1111:04}")
            )

    def test_its_key_is_held_while_it_draws(self):
        fake, held = self.draw, []

        def another_prunes(*args):
            for other in ("own-x", "own-y", "own-z"):
                (self.store / other / "1x1").mkdir(parents=True, exist_ok=True)
                (self.store / other / "1x1" / "s.png").write_text("")
            self.pictures.prune(self.store / "own-z")
            held.append((self.store / "own-aaaa").is_dir())
            return fake(*args)

        self.pictures.draw = another_prunes
        self.run_for("a" * 40, ["09-vote"])
        self.assertTrue(held and all(held))

    def test_the_words_are_kept_before_the_picture(self):
        landed, real = [], os.replace

        def replace(source, target):
            if "own-" in str(target):
                landed.append(Path(target).suffix)
            real(source, target)

        with mock.patch.object(self.pictures.os, "replace", replace):
            self.run_for("a" * 40, ["09-vote"])
        self.assertEqual(landed, [".words", ".png"] * 2)

    def test_the_estimate_counts_nothing_for_what_is_kept(self):
        self.same_key()
        states = [f"s{n:03}" for n in range(100)]
        self.draw.has[str(self.pictures.ROOT)] |= set(states)
        self.draw.has["/main"] |= set(states)
        self.run_for("a" * 40, states)
        self.assertLess(self.pictures.seconds(states, "b1", "c" * 40), 60)


@unittest.skipUnless(importlib.util.find_spec("PIL"), "needs Pillow")
class Sheets(unittest.TestCase):
    """Most states are byte for byte main's: the sheets never open those (measured: five
    minutes of decoding 606 pictures of 2.5 MB for 18 sheets)."""

    def test_a_picture_byte_for_byte_main_s_is_never_opened(self):
        import sys

        sys.path.insert(0, str(REPO / "frontend" / "tool"))
        self.addCleanup(sys.path.remove, str(REPO / "frontend" / "tool"))
        sheet = load_from(REPO / "frontend" / "tool" / "handover_sheet.py")
        with tempfile.TemporaryDirectory() as top:
            run = Path(top) / "run" / "412x915"
            for side in ("after", "before"):
                (run / side).mkdir(parents=True)
                (run / side / "09-vote.png").write_bytes(b"not a picture at all")
            with contextlib.redirect_stdout(io.StringIO()) as said:
                sheet.main(["", str(run.parent), str(Path(top) / "out"), "09-vote"])
        self.assertIn('"changed": []', said.getvalue())


class SheetsDecide(unittest.TestCase):
    """The sheet shows every pair whose bytes differ: a picture is skipped only when its
    bytes are main's exactly (Pillow stood in for, so this runs on any machine)."""

    def test_two_pictures_of_the_same_length_that_differ_are_compared(self):
        row = mock.MagicMock(width=100, height=100)
        row.resize.return_value = row
        compare = mock.MagicMock(BG=(0, 0, 0), GAP=4)
        compare.changed.return_value = (mock.MagicMock(), 7)
        compare.labelled.return_value = row
        pil = mock.MagicMock()
        stand_ins = {"PIL": pil, "PIL.Image": pil.Image, "look_compare": compare}
        with (
            mock.patch.dict(sys.modules, stand_ins),
            tempfile.TemporaryDirectory() as top,
        ):
            sheet = load_from(REPO / "frontend" / "tool" / "handover_sheet.py")
            run = Path(top) / "run" / "412x915"
            for side, text in (("after", b"picture A"), ("before", b"picture B")):
                (run / side).mkdir(parents=True)
                (run / side / "09-vote.png").write_bytes(text)
            with contextlib.redirect_stdout(io.StringIO()) as said:
                sheet.main(["", str(run.parent), str(Path(top) / "out"), "09-vote"])
        self.assertIn('"changed": ["09-vote"]', said.getvalue())


if __name__ == "__main__":
    unittest.main()
