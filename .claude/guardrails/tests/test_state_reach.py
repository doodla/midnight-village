"""Which states a changed Dart file outside lib/ reaches (tool/state_reach.py), and how the
hand-over and the strict screens use it (tool/handover_pictures.py, tool/piece_screens.py).

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
import by_path  # noqa: E402
import state_reach  # noqa: E402

TS = "frontend/test_screens"
HELPERS = "frontend/test/helpers"

FILES = {
    "frontend/pubspec.yaml": "name: app\n",
    f"{TS}/look_test.dart": "import 'screen_catalogue.dart';\nvoid main() {}\n",
    f"{TS}/flutter_test_config.dart": (
        "import '../test/helpers/fonts.dart';\nFuture<void> testExecutable() async {}\n"
    ),
    f"{TS}/screen_catalogue.dart": (
        "import '../test/helpers/screen_sweep.dart';\n"
        "import 'package:app/end_view.dart';\n"
        "import 'package:app/talk_view.dart';\n"
        "import 'end_pages.dart';\n"
        "import 'talk_pages.dart';\n"
        "class ScreenEntry {\n"
        "  ScreenEntry(this.id, {required this.build, this.sweep = const SweepPlan()});\n"
        "}\n"
        "final screenCatalogue = [...endEntries, ...talkEntries];\n"
    ),
    f"{TS}/end_pages.dart": (
        "import '../test/helpers/pump.dart';\n"
        "import '../test/helpers/outcomes.dart';\n"
        "import 'screen_catalogue.dart';\n"
        "final endEntries = [\n"
        "  for (final o in outcomes)\n"
        "    ScreenEntry('12-end-$o', build: (t) => pumpEnd(t, o), sweep: SweepPlan()),\n"
        "];\n"
        "String endTitle(String o) => o; // used by nobody\n"
    ),
    f"{TS}/talk_pages.dart": (
        "import '../test/helpers/pump.dart';\n"
        "import 'screen_catalogue.dart';\n"
        "final talkEntries = [\n"
        "  ScreenEntry('08-talk', build: (t) => pumpTalk(t), sweep: SweepPlan()),\n"
        "  ScreenEntry('08-talk-late', build: (t) => pumpTalk(t)),\n"
        "];\n"
    ),
    f"{HELPERS}/pump.dart": (
        "Future<void> pumpEnd(Object t, String o) async {}\n"
        "Future<void> pumpTalk(Object t) async {}\n"
    ),
    f"{HELPERS}/outcomes.dart": "const outcomes = ['wolves', 'village'];\n",
    f"{HELPERS}/fonts.dart": "void loadFonts() {}\n",
    f"{HELPERS}/screen_sweep.dart": (
        "import 'reach.dart';\n"
        "class SweepPlan {\n  const SweepPlan();\n"
        "  List<String> run(Object t) => reachProblems(t);\n}\n"
        "List<String> sweepScreen(Object t, SweepPlan plan) => reachProblems(t);\n"
    ),
    f"{HELPERS}/reach.dart": (
        "import 'settled_parts.dart';\n"
        "List<String> reachProblems(Object t) => tapTakers(t);\n"
    ),
    f"{HELPERS}/settled_parts.dart": "List<String> tapTakers(Object t) => [];\n",
    f"{HELPERS}/barrel.dart": "export 'pump.dart';\n",
    "frontend/test/rule_test.dart": "import 'helpers/reach.dart';\nvoid main() {}\n",
}
STATES = ["12-end-wolves", "12-end-village", "08-talk", "08-talk-late"]


def line_of(root: Path, name: str, needle: str) -> int:
    text = (root / name).read_text().splitlines()
    return next(n for n, line in enumerate(text, 1) if needle in line)


class Reach(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name).resolve()
        for name, text in FILES.items():
            self.put(name, text)
        end = line_of(self.root, f"{TS}/end_pages.dart", "final endEntries")
        talk = line_of(self.root, f"{TS}/talk_pages.dart", "final talkEntries")
        cat = line_of(self.root, f"{TS}/screen_catalogue.dart", "final screenCatalogue")
        base = f"{self.root}/{TS}"
        entry = line_of(self.root, f"{TS}/screen_catalogue.dart", "ScreenEntry(this.id")
        assembly = [
            f"{base}/screen_catalogue.dart:{entry}",
            f"{base}/screen_catalogue.dart:{cat}",
            f"{base}/look_test.dart:2",
        ]
        self.sources = {
            "12-end-wolves": [
                assembly[0],
                f"{base}/end_pages.dart:{end}",
                *assembly[1:],
            ],
            "12-end-village": [
                assembly[0],
                f"{base}/end_pages.dart:{end}",
                *assembly[1:],
            ],
            "08-talk": [assembly[0], f"{base}/talk_pages.dart:{talk}", *assembly[1:]],
            "08-talk-late": [
                assembly[0],
                f"{base}/talk_pages.dart:{talk}",
                *assembly[1:],
            ],
        }

    def tearDown(self):
        self.tmp.cleanup()

    def put(self, name: str, text: str) -> None:
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

    def reach(self, *changed: str, sources=None):
        found, why = state_reach.reach(
            self.root,
            list(changed),
            STATES,
            self.sources if sources is None else sources,
        )
        return (None if found is None else sorted(found)), why

    def test_a_gallery_page_reaches_the_states_it_registers_and_no_others(self):
        self.assertEqual(
            self.reach(f"{TS}/end_pages.dart"),
            (["12-end-village", "12-end-wolves"], ""),
        )
        self.assertEqual(
            self.reach(f"{TS}/talk_pages.dart"), (["08-talk", "08-talk-late"], "")
        )

    def test_a_helper_a_state_calls_reaches_every_state_that_calls_it(self):
        found, _ = self.reach(f"{HELPERS}/pump.dart")
        self.assertEqual(found, sorted(STATES))
        found, _ = self.reach(f"{HELPERS}/outcomes.dart")
        self.assertEqual(found, ["12-end-village", "12-end-wolves"])

    def test_a_fixture_one_screen_uses_reaches_that_screen_only(self):
        self.put(f"{HELPERS}/pump.dart", FILES[f"{HELPERS}/pump.dart"])
        self.put(
            f"{HELPERS}/end_fixture.dart",
            "Object endFixture() => 1;\n",
        )
        self.put(
            f"{HELPERS}/pump.dart",
            "import 'end_fixture.dart';\n"
            "Future<void> pumpEnd(Object t, String o) async { endFixture(); }\n"
            "Future<void> pumpTalk(Object t) async {}\n",
        )
        found, _ = self.reach(f"{HELPERS}/end_fixture.dart")
        self.assertEqual(found, ["12-end-village", "12-end-wolves"])

    def test_a_helper_only_judging_code_uses_reaches_no_state_and_says_why(self):
        found, why = self.reach(f"{HELPERS}/settled_parts.dart")
        self.assertEqual(found, [])
        self.assertIn("settled_parts.dart", why)
        self.assertIn("reach.dart", why)
        self.assertIn("no state", why)

    def test_what_an_entry_passes_for_a_field_only_judging_reads_is_not_drawn(self):
        found, _ = self.reach(f"{HELPERS}/reach.dart")
        self.assertEqual(found, [])
        found, _ = self.reach(f"{HELPERS}/screen_sweep.dart")
        self.assertEqual(found, [], "the drawing never reads entry.sweep")

    def test_a_field_the_drawing_reads_is_drawn(self):
        self.put(
            f"{TS}/look_test.dart",
            "import 'screen_catalogue.dart';\n"
            "void main() { for (final e in screenCatalogue) { e.sweep.run(e); } }\n",
        )
        found, _ = self.reach(f"{HELPERS}/reach.dart")
        self.assertEqual(found, sorted(STATES))

    def test_the_entry_class_changing_reaches_every_state(self):
        found, _ = self.reach(f"{TS}/screen_catalogue.dart")
        self.assertEqual(found, sorted(STATES))

    def test_a_private_name_is_the_files_own_except_for_its_parts(self):
        self.put(
            f"{HELPERS}/settled_parts.dart",
            "bool _ok() => true;\nList<String> tapTakers(Object t) => _ok() ? [] : [];\n",
        )
        self.put(
            f"{TS}/talk_pages.dart",
            FILES[f"{TS}/talk_pages.dart"]
            + "bool _ok() => true;\nfinal talkOk = _ok();\n",
        )
        found, _ = self.reach(f"{HELPERS}/settled_parts.dart")
        self.assertEqual(found, [])
        self.put(
            f"{TS}/talk_pages.dart",
            "part of 'screen_catalogue.dart';\n"
            "final talkEntries = [\n"
            "  ScreenEntry('08-talk', build: (t) => pumpTalk(t)),\n"
            "  ScreenEntry('08-talk-late', build: (t) => _ok()),\n"
            "];\n",
        )
        self.put(
            f"{TS}/screen_catalogue.dart",
            FILES[f"{TS}/screen_catalogue.dart"]
            .replace("end_pages.dart';", "end_pages.dart';\npart 'talk_pages.dart';", 1)
            .replace("import 'talk_pages.dart';\n", "")
            + "bool _ok() => true;\n",
        )
        found, _ = self.reach(f"{TS}/screen_catalogue.dart")
        self.assertEqual(found, sorted(STATES))

    def test_generic_arguments_and_parameters_do_not_give_names(self):
        decls = state_reach.parse(
            "x.dart",
            "List<String> f(String a, {bool b = false}) => [];\n"
            "const a = 1, b = 2;\n"
            "Map<String, int> m = {};\n",
        )
        self.assertEqual(decls[0].gives, {"f"})
        self.assertEqual(decls[1].gives, {"a", "b"})
        self.assertEqual(decls[2].gives, {"m"})

    def test_a_name_in_a_string_or_interpolation_counts_a_comment_does_not(self):
        self.put(
            f"{HELPERS}/pump.dart",
            "import 'words.dart';\n"
            "Future<void> pumpEnd(Object t, String o) async { print('${pickWord(o)}'); }\n"
            "// pumpTalk lives here too\n",
        )
        self.put(f"{HELPERS}/words.dart", "String pickWord(String o) => o;\n")
        self.put(f"{HELPERS}/lonely.dart", "// pumpEnd\nint unused() => 1;\n")
        found, _ = self.reach(f"{HELPERS}/words.dart")
        self.assertEqual(found, ["12-end-village", "12-end-wolves"])

    def test_a_state_with_no_recorded_entry_is_reached_by_any_such_change(self):
        found, _ = self.reach(f"{HELPERS}/settled_parts.dart", sources={})
        self.assertEqual(found, sorted(STATES))

    def test_what_every_drawing_loads_reaches_every_state_and_is_named(self):
        for name in (
            f"{HELPERS}/fonts.dart",
            f"{TS}/flutter_test_config.dart",
            f"{TS}/look_test.dart",
        ):
            found, why = self.reach(name)
            self.assertIsNone(found, name)
            self.assertIn(name, why)

    def test_a_removed_file_and_a_file_of_only_exports_stay_wide_and_are_named(self):
        found, why = self.reach(f"{HELPERS}/gone.dart")
        self.assertIsNone(found)
        self.assertIn("gone.dart", why)
        self.put(
            f"{TS}/talk_pages.dart",
            FILES[f"{TS}/talk_pages.dart"] + "import 'barrel.dart';\n",
        )
        self.put(f"{TS}/barrel.dart", "export '../test/helpers/pump.dart';\n")
        found, why = self.reach(f"{TS}/barrel.dart")
        self.assertIsNone(found)
        self.assertIn("barrel.dart", why)

    def called_from_talk(self, helper: str):
        self.put(
            f"{TS}/talk_pages.dart",
            FILES[f"{TS}/talk_pages.dart"]
            .replace(
                "import 'screen_catalogue.dart';\n",
                "import 'screen_catalogue.dart';\nimport '../test/helpers/seats.dart';\n",
            )
            .replace("build: (t) => pumpTalk(t)),", "build: (t) => talkSeats(t)),"),
        )
        self.put(f"{HELPERS}/seats.dart", helper)
        return self.reach(f"{HELPERS}/seats.dart")

    def test_a_helper_reaches_the_state_that_calls_it_in_every_top_level_form(self):
        forms = {
            "plain": "int talkSeats(Object t) => 3;\n",
            "record return": "(int, int) talkSeats(Object t) => (3, 4);\n",
            "named record return": "({int a, int b}) talkSeats(Object t) => (a: 1, b: 2);\n",
            "function return": "Duration Function() talkSeats(Object t) => () => Duration.zero;\n",
            "function-typed variable": (
                "final Future<void> Function(Object) talkSeats = (t) async {};\n"
            ),
            "nullable function variable": "void Function(Object)? talkSeats;\n",
            "record variable": "final (int, int) talkSeats = (3, 4);\n",
            "getter": "int get talkSeats => 3;\n",
            "generic function": "T talkSeats<T>(T t) => t;\n",
            "const list": "const List<(int, int)> talkSeats = [(1, 2)];\n",
            "annotated": "@pragma('vm:never-inline')\nint talkSeats(Object t) => 3;\n",
            "extension type": "extension type talkSeats(int n) {}\n",
            "typedef": "typedef talkSeats = void Function(int);\n",
        }
        for label, helper in forms.items():
            with self.subTest(label):
                found, why = self.called_from_talk(helper)
                self.assertEqual(found, ["08-talk", "08-talk-late"], why)

    def test_a_declaration_whose_name_cannot_be_read_reaches_every_state(self):
        found, why = self.called_from_talk("Function;\n")
        self.assertIsNone(found)
        self.assertEqual(
            why,
            f"{HELPERS}/seats.dart:1: cannot read this declaration's name,"
            " so it reaches every state",
        )

    def test_a_file_the_drawing_does_not_load_reaches_nothing(self):
        found, why = self.reach("frontend/test/rule_test.dart")
        self.assertEqual(found, [])
        self.assertIn("does not load", why)

    def test_a_declaration_is_cut_where_it_ends(self):
        text = (
            "import 'a.dart';\n"
            "const sweepSizes = [1, 2];\n"
            "typedef Rule = List<String> Function(int);\n"
            "Future<void> pump<T>(T t, {int a = 1}) async {\n  if (t == a) { return; }\n}\n"
            "final m = {'a': () { return 1; }};\n"
            "abstract class A<T> extends B { int get n => 1; }\n"
            "extension on String { int shout() => 1; }\n"
        )
        decls = state_reach.parse("x.dart", text)
        self.assertEqual(
            [d.name for d in decls],
            ["sweepSizes", "Rule", "pump", "m", "A", None],
        )
        self.assertEqual([d.first for d in decls], [2, 3, 4, 7, 8, 9])
        self.assertIn("shout", decls[-1].gives)

    def test_strings_and_comments_never_move_a_declaration_boundary(self):
        text = (
            "const a = '}; // not the end';\n"
            "const b = '''\n}\n;\n''';\n"
            "/* class Ghost {} */\n"
            "const c = r'$notAnInterpolation}' + \"${[1].map((e) { return '}'; })}\";\n"
        )
        decls = state_reach.parse("x.dart", text)
        self.assertEqual([d.name for d in decls], ["a", "b", "c"])
        self.assertNotIn("Ghost", decls[0].mentions | decls[1].mentions)


class Used(unittest.TestCase):
    """The hand-over and the strict screens follow the same reach."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name).resolve()
        subprocess.run(["git", "init", "-q", "-b", "main", str(self.root)], check=True)
        for name, text in FILES.items():
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
        self.put("frontend/lib/end_view.dart", "class EndView {}\n")
        self.put("frontend/lib/talk_view.dart", "class TalkView {}\n")
        self.put("frontend/build/placeholder", "")
        self.git("add", "-A", "-f")
        self.git("commit", "-q", "-m", "base")
        self.base = self.git("rev-parse", "HEAD").strip()
        self.screens = by_path.load(REPO / "tool" / "piece_screens.py")
        self.screens.ROOT = self.root
        self.pictures = by_path.load(REPO / "tool" / "handover_pictures.py")
        self.pictures.ROOT = self.root
        self.pictures.drawn_from.ROOT = self.root
        end, talk = (
            f"{self.root}/{TS}/end_pages.dart",
            f"{self.root}/{TS}/talk_pages.dart",
        )
        cat = f"{self.root}/{TS}/screen_catalogue.dart"
        self.widgets = {
            "12-end-wolves": ["EndView"],
            "12-end-village": ["EndView"],
            "08-talk": ["TalkView"],
            "08-talk-late": ["TalkView"],
        }
        entry = line_of(self.root, f"{TS}/end_pages.dart", "final endEntries")
        chat = line_of(self.root, f"{TS}/talk_pages.dart", "final talkEntries")
        ctor = line_of(self.root, f"{TS}/screen_catalogue.dart", "ScreenEntry(this.id")
        sources = {
            "12-end-wolves": [f"{cat}:{ctor}", f"{end}:{entry}"],
            "12-end-village": [f"{cat}:{ctor}", f"{end}:{entry}"],
            "08-talk": [f"{cat}:{ctor}", f"{talk}:{chat}"],
            "08-talk-late": [f"{cat}:{ctor}", f"{talk}:{chat}"],
        }
        build = self.root / "frontend" / "build"
        (build / "state_sources.json").write_text(__import__("json").dumps(sources))
        (build / "state_widgets.json").write_text(
            __import__("json").dumps(self.widgets)
        )
        self.screens.state_widgets = lambda: self.widgets

    def tearDown(self):
        self.tmp.cleanup()

    def put(self, name: str, text: str) -> None:
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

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

    def reached(self, files: dict[str, str]):
        for name, text in files.items():
            self.put(name, text)
        self.git("add", "-A", "-f")
        self.git("commit", "-q", "-m", "change")
        return self.pictures.reached_states(sorted(files), self.screens, self.base)

    def test_a_change_to_one_screens_files_draws_that_screen_not_the_catalogue(self):
        states, why = self.reached(
            {
                "frontend/lib/end_view.dart": "class EndView { int a = 1; }\n",
                f"{TS}/end_pages.dart": FILES[f"{TS}/end_pages.dart"] + "// edit\n",
                f"{HELPERS}/settled_parts.dart": "// judging only\n"
                "List<String> tapTakers(Object t) => [];\n",
            }
        )
        self.assertEqual(states, ["12-end-village", "12-end-wolves"])
        self.assertEqual(why, "")

    def test_a_judging_helper_alone_draws_nothing_and_says_why(self):
        states, why = self.reached(
            {
                f"{HELPERS}/settled_parts.dart": "List<String> tapTakers(Object t) => 1;\n"
            }
        )
        self.assertEqual(states, [])
        self.assertIn("settled_parts.dart", why)
        self.assertIn("no state", why)

    def test_a_change_in_lib_still_reaches_every_state_that_draws_it(self):
        states, _ = self.reached(
            {"frontend/lib/talk_view.dart": "class TalkView { int a = 1; }\n"}
        )
        self.assertEqual(states, ["08-talk", "08-talk-late"])

    def test_a_helper_every_screen_calls_reaches_every_screen(self):
        states, _ = self.reached(
            {f"{HELPERS}/pump.dart": FILES[f"{HELPERS}/pump.dart"] + "// edit\n"}
        )
        self.assertEqual(states, sorted(self.widgets))

    def test_what_every_state_reads_is_every_state_and_names_the_file(self):
        for name in (f"{HELPERS}/fonts.dart", f"{TS}/look_test.dart"):
            states, why = self.reached({name: FILES[name] + f"// edit {name}\n"})
            self.assertEqual(states, sorted(self.widgets), name)
            self.assertIn(name, why)

    def test_the_strict_screens_follow_the_same_reach(self):
        self.screens.ROOT = self.root

        def picked(*changed):
            return self.screens.states_for(
                list(changed),
                self.widgets,
                self.screens.owners(),
                self.screens.importers(),
                lambda names: self.screens.test_reach(names, self.widgets),
            )

        self.assertEqual(
            picked(f"{TS}/talk_pages.dart"), ({"08-talk", "08-talk-late"}, "")
        )
        states, why = picked(f"{HELPERS}/settled_parts.dart")
        self.assertEqual(states, set())
        self.assertIn("no state", why)
        states, why = picked(f"{HELPERS}/fonts.dart")
        self.assertIsNone(states)
        self.assertIn("fonts.dart", why)
        states, _ = picked("frontend/assets/a.png")
        self.assertIsNone(states)
        states, _ = self.screens.states_for(
            [f"{TS}/talk_pages.dart"], self.widgets, {}, {}
        )
        self.assertIsNone(states, "without the reach, a test-side file reaches all")


if __name__ == "__main__":
    unittest.main()
