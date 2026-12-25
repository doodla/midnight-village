"""The bench's words, read by copy key from the frontend it measures
(tool/phone_frames/app_words.py), on small frontends made here: a key's words, a
template filled or cut at its first gap, a list's item, a key that points at another,
the one line a missing key gives (which key, which file), another frontend's own words,
and the check run.sh runs before it starts anything. The moments walked without a
browser read no copy at all.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
FRAMES = ROOT / "tool" / "phone_frames"
sys.path.insert(0, str(FRAMES))
import app_words  # noqa: E402
import script  # noqa: E402

VOTE = """part of 'copy.dart';

/// 09 Vote.
abstract final class VoteCopy {
  static const headline = Words._('Who dies today?');
  static const voteFor = Template('Vote for {name}');
  static const progress = Template('{d} of {n} voted');
}
"""
DECK = """part of 'copy.dart';

abstract final class DeckCopy {
  static const practice = TableCopy.practice;
  static const chips = ['Simple', 'Classic', 'Chaos'];
  static const headline = Words._("Tonight's game");
  static const long = Words._(
    'Swap 2 other '
    'players\\' cards.',
  );
  static const done = Words._('Done');
}

abstract final class TableCopy {
  static const practice = Words._('Practice');
}
"""


def frontend(where, files):
    folder = Path(where) / "lib" / "design_system" / "copy"
    folder.mkdir(parents=True)
    (folder / "copy.dart").write_text("part 'vote_copy.dart';\n")
    for name, text in files.items():
        (folder / name).write_text(text)
    return Path(where)


class Fixture(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.front = frontend(
            Path(self.tmp.name) / "a", {"vote_copy.dart": VOTE, "deck_copy.dart": DECK}
        )
        self.copy = app_words.Copy(self.front)


class Words(Fixture):
    def test_a_key_is_its_words(self):
        self.assertEqual(self.copy.say("VoteCopy.headline"), "Who dies today?")
        self.assertEqual(self.copy.say("DeckCopy.headline"), "Tonight's game")

    def test_words_written_in_two_pieces_are_one_line(self):
        self.assertEqual(self.copy.say("DeckCopy.long"), "Swap 2 other players' cards.")

    def test_a_list_gives_its_item_by_number(self):
        self.assertEqual(self.copy.say("DeckCopy.chips[1]"), "Classic")

    def test_a_key_that_names_another_has_the_others_words(self):
        self.assertEqual(self.copy.say("DeckCopy.practice"), "Practice")

    def test_a_template_is_filled_with_its_values(self):
        self.assertEqual(self.copy.say("VoteCopy.voteFor", name="Bea"), "Vote for Bea")
        self.assertEqual(self.copy.say("VoteCopy.progress", d=1, n=4), "1 of 4 voted")

    def test_a_template_without_values_is_its_words_before_the_first_gap(self):
        self.assertEqual(self.copy.say("VoteCopy.voteFor"), "Vote for ")

    def test_a_control_starts_with_the_words_or_is_them(self):
        starts = self.copy.starts("VoteCopy.voteFor")
        self.assertTrue(re.search(starts, "Vote for Bea"))
        self.assertFalse(re.search(starts, "Change to Bea"))
        whole = self.copy.whole("VoteCopy.headline")
        self.assertTrue(re.search(whole, "Who dies today?"))
        self.assertFalse(re.search(whole, "Who dies today? Pick"))
        self.assertEqual(self.copy.whole("DeckCopy.done"), "^Done$")

    def test_a_panels_first_line_is_not_a_button_that_begins_with_the_same_word(self):
        first = self.copy.first_line("DeckCopy.done")
        self.assertTrue(re.search(first, "Done\nClassic, 5 cards"))
        for label in ("Done", "Done with your name", "Done with it\nAnn", "Go\nDone\n"):
            self.assertIsNone(re.search(first, label), label)


class Missing(Fixture):
    def said(self, *args, **values):
        with self.assertRaises(app_words.Unworded) as caught:
            self.copy.say(*args, **values)
        return str(caught.exception)

    def test_a_missing_key_names_the_key_and_its_classs_file(self):
        line = self.said("VoteCopy.lockIn")
        self.assertIn("VoteCopy.lockIn", line)
        self.assertIn(str(self.front / "lib/design_system/copy/vote_copy.dart"), line)
        self.assertNotIn("\n", line)

    def test_a_missing_class_names_the_copy_folder(self):
        line = self.said("TalkCopy.myNight")
        self.assertIn("TalkCopy", line)
        self.assertIn(str(self.front / "lib/design_system/copy"), line)

    def test_values_that_are_not_the_templates_gaps_say_its_gaps(self):
        line = self.said("VoteCopy.voteFor", who="Bea")
        self.assertIn("{name}", line)
        self.assertIn("who", line)

    def test_a_template_that_begins_with_a_gap_needs_its_values(self):
        self.assertIn("{d}", self.said("VoteCopy.progress"))

    def test_whole_words_need_every_gap_filled(self):
        with self.assertRaises(app_words.Unworded):
            self.copy.whole("VoteCopy.voteFor")

    def test_a_list_without_a_number_is_not_one_line(self):
        self.assertIn("DeckCopy.chips", self.said("DeckCopy.chips"))


class TheFrontendMeasured(Fixture):
    def test_another_frontends_words_are_its_own(self):
        other = frontend(
            Path(self.tmp.name) / "b",
            {"vote_copy.dart": VOTE.replace("Vote for {name}", "Choose {name}")},
        )
        with mock.patch.dict(os.environ, {"PHONE_FRAMES_FRONTEND": str(self.front)}):
            self.assertEqual(
                app_words.say("VoteCopy.voteFor", name="Bea"), "Vote for Bea"
            )
        with mock.patch.dict(os.environ, {"PHONE_FRAMES_FRONTEND": str(other)}):
            self.assertEqual(
                app_words.say("VoteCopy.voteFor", name="Bea"), "Choose Bea"
            )
            self.assertEqual(app_words.starts("VoteCopy.voteFor"), "^Choose\\ ")

    def test_the_moments_walked_without_a_browser_read_no_copy(self):
        empty = Path(self.tmp.name) / "none"
        with mock.patch.dict(os.environ, {"PHONE_FRAMES_FRONTEND": str(empty)}):
            self.assertTrue(script.names(3))
            with app_words.keys_only():
                self.assertEqual(
                    app_words.say("VoteCopy.voteFor", name="Bea"),
                    "VoteCopy.voteFor(name=Bea)",
                )


class TheCheck(Fixture):
    def bench(self, text):
        path = Path(self.tmp.name) / "bench.py"
        path.write_text(text)
        return path

    def test_every_key_the_bench_names_is_there(self):
        path = self.bench(
            'say("VoteCopy.headline")\nstarts("VoteCopy.voteFor")\n'
            'x = [whole("DeckCopy.done"), f"={say(\'VoteCopy.progress\', d=1, n=4)}"]\n'
        )
        self.assertEqual(app_words.check(self.front, [path]), [])

    def test_each_missing_key_is_one_line_with_where_the_bench_names_it(self):
        path = self.bench(
            'ok = say("VoteCopy.headline")\nstarts("VoteCopy.lockIn")\n'
            'say("VoteCopy.lockIn")\n'
        )
        problems = app_words.check(self.front, [path])
        self.assertEqual(len(problems), 1)
        self.assertTrue(problems[0].startswith(f"{path}:2: VoteCopy.lockIn "))
        self.assertIn("vote_copy.dart", problems[0])

    def test_a_gap_the_bench_fills_that_the_template_lacks_is_a_problem(self):
        path = self.bench('say("VoteCopy.voteFor", who="Bea")\n')
        self.assertEqual(len(app_words.check(self.front, [path])), 1)

    def test_a_folder_with_no_copy_says_so(self):
        problems = app_words.check(Path(self.tmp.name) / "none", [self.bench("")])
        self.assertEqual(len(problems), 1)
        self.assertIn("lib/design_system/copy", problems[0])

    def test_the_check_run_by_run_sh_says_each_missing_key_and_stops(self):
        gone = frontend(
            Path(self.tmp.name) / "old",
            {"vote_copy.dart": VOTE.replace("voteFor", "lockIn")},
        )
        done = subprocess.run(
            [sys.executable, "-I", str(FRAMES / "app_words.py"), str(gone)],
            capture_output=True,
            text=True,
            timeout=60,
        )
        lines = [x for x in done.stderr.splitlines() if "VoteCopy.voteFor" in x]
        self.assertEqual(done.returncode, 2, done.stderr)
        self.assertTrue(lines, done.stderr)
        self.assertIn(str(gone / "lib/design_system/copy/vote_copy.dart"), lines[0])
        self.assertTrue(lines[0].startswith("[phone-frames] tool/phone_frames/"))


if __name__ == "__main__":
    unittest.main()
