"""The play-tester's exam (tool/play_exam.py): its folders and its score.

Eleven folders, five of main's own tree and three recorded mistakes twice each, in an
order its seed fixes, named so nothing says which is which; a planted mistake is made
from main's tree with the recorded edit and never touches a branch. The score reads the
lead's reports per model: a mistake is caught only as a sure finding in its moment; a
sure finding on a clean folder fails it; an unsure one is counted and passes.

Run with: python3 -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool"))
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
import play_exam  # noqa: E402
import play_rules as rules  # noqa: E402
from breaks_app import APP  # noqa: E402

REVEAL = "g1 Drunk: 09 -> end board reveal"
TALK = "g1 Minion: 08 talk"
SEER = "guest Seer: night Seer"
RULE = "A player's name is never truncated or covered"


def finding(moment, sure="sure"):
    return (
        f"1. moment: {moment}\n   change: #10\n   main: #20\n   sees: something\n"
        f'   rule: "{RULE}"\n   certainty: {sure}\n'
    )


class TheExam(unittest.TestCase):
    def test_five_clean_folders_and_each_mistake_twice_in_a_fixed_order(self):
        made = play_exam.exam()
        self.assertEqual([f for f, _ in made], [f"exam-{i:02d}" for i in range(1, 12)])
        self.assertEqual(made, play_exam.exam())
        kinds = [e.get("break") or "clean" for _, e in made]
        self.assertEqual(kinds.count("clean"), 5)
        for name in play_exam.PLANTED:
            self.assertEqual(kinds.count(name), 2)
        self.assertNotEqual(kinds[:5], ["clean"] * 5)

    def test_every_mistake_is_a_recorded_break_that_still_applies_to_this_tree(self):
        known = {b.name: b for b in APP}
        for name in play_exam.PLANTED:
            for edit in known[name].edits:
                text = (ROOT / edit.path).read_text()
                self.assertNotEqual(play_exam.apply_edit(text, edit), text)

    def test_a_planted_commit_is_main_with_the_edit_and_moves_no_branch(self):
        head = play_exam.git("rev-parse", "HEAD")
        branches = play_exam.git("for-each-ref", "refs/heads")
        name = "the_seers_or_on_a_name"
        made = play_exam.planted_commit(head, name)
        self.assertEqual(play_exam.planted_commit(head, name), made)
        changed = play_exam.git("diff", "--name-only", head, made).split()
        self.assertEqual(
            changed,
            [known.path for known in next(b for b in APP if b.name == name).edits],
        )
        same = play_exam.planted_commit(head, None)
        self.assertEqual(play_exam.git("diff", "--name-only", head, same), "")
        self.assertEqual(play_exam.git("for-each-ref", "refs/heads"), branches)

    def test_a_folder_does_not_say_what_its_change_reached(self):
        folder = Path(tempfile.mkdtemp())
        (folder / "change").mkdir()
        (folder / "change" / "pf.json").write_text("{}")
        (folder / "changed.json").write_text(json.dumps({"reached": ["frontend/x"]}))
        play_exam.scrub(folder)
        self.assertNotIn("reached", json.loads((folder / "changed.json").read_text()))
        self.assertEqual(list((folder / "change").iterdir()), [])


class TheScore(unittest.TestCase):
    def setUp(self):
        self.out = Path(tempfile.mkdtemp())
        self.key = {"folders": {}}
        moments = [REVEAL, TALK, SEER]
        for folder, entry in play_exam.exam():
            self.key["folders"][folder] = entry
            (self.out / folder).mkdir()
            listed = [
                {"moment": m, "frames": [10], "main_frames": [20]} for m in moments
            ]
            (self.out / folder / "changed.json").write_text(
                json.dumps({"moments": listed})
            )
            (self.out / folder / "rules.md").write_text(rules.text([]))
        (self.out / "key.json").write_text(json.dumps(self.key))
        self.reports = Path(tempfile.mkdtemp())

    def answer(self, model, choose):
        where = self.reports / model
        where.mkdir()
        for folder, entry in self.key["folders"].items():
            (where / f"{folder}.md").write_text(choose(entry))

    def score(self):
        printed = io.StringIO()
        with contextlib.redirect_stdout(printed):
            code = play_exam.score(self.reports, self.out)
        return code, printed.getvalue()

    @staticmethod
    def right(entry):
        if entry["kind"] == "clean":
            return "CLEAN\n"
        moment = {
            "the_end_board_opens_without_its_art": REVEAL,
            "talk_deck_four_to_a_row_or_words_alone": TALK,
        }.get(entry["break"], SEER)
        return "FAULTS: 1\n\n" + finding(moment)

    def test_every_mistake_caught_and_every_clean_folder_clean_passes(self):
        self.answer("opus", self.right)
        code, said = self.score()
        self.assertEqual(code, 0)
        self.assertIn(
            "opus: false sure findings on the clean folders: 0; unsure"
            " findings: 0; PASS",
            said,
        )

    def test_an_unsure_finding_on_a_clean_folder_is_counted_and_passes(self):
        def unsure(entry):
            if entry["kind"] == "clean":
                return "FAULTS: 1\n\n" + finding(TALK, "unsure")
            return self.right(entry)

        self.answer("opus", unsure)
        code, said = self.score()
        self.assertEqual(code, 0)
        self.assertIn("unsure findings: 5; PASS", said)

    def test_a_sure_finding_on_a_clean_folder_fails_and_is_reported(self):
        def alarm(entry):
            return (
                "FAULTS: 1\n\n" + finding(REVEAL)
                if entry["kind"] == "clean"
                else self.right(entry)
            )

        self.answer("sonnet", alarm)
        code, said = self.score()
        self.assertEqual(code, 1)
        self.assertIn("1 FALSE sure", said)
        self.assertIn("sonnet: false sure findings on the clean folders: 5", said)

    def test_a_mistake_found_in_the_wrong_moment_or_only_unsure_is_missed(self):
        def wrong(entry):
            if entry.get("break") == "the_seers_or_on_a_name":
                return "FAULTS: 1\n\n" + finding(REVEAL)
            if entry.get("break") == "talk_deck_four_to_a_row_or_words_alone":
                return "FAULTS: 1\n\n" + finding(TALK, "unsure")
            return self.right(entry)

        self.answer("haiku", wrong)
        code, said = self.score()
        self.assertEqual(code, 1)
        self.assertEqual(said.count("MISSED"), 4)

    def test_each_model_is_scored_on_its_own_and_a_refused_report_fails(self):
        self.answer("opus", self.right)
        self.answer("sonnet", lambda e: "FAULTS: 1\n\n1. moment: x\n   change: early\n")
        code, said = self.score()
        self.assertEqual(code, 1)
        self.assertIn(
            "opus: false sure findings on the clean folders: 0; unsure findings: 0; PASS",
            said,
        )
        self.assertIn("refused: line", said)
        self.assertIn("FAIL", said.split("## sonnet", 1)[1])


if __name__ == "__main__":
    unittest.main()
