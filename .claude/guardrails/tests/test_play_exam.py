"""The play-tester's exam (tool/play_exam.py): its folders and its score.

Eleven folders, five of main's own tree and three recorded mistakes twice each, in an
order its seed fixes; a planted mistake is made from main's tree with the recorded edit
and never touches a branch. Nothing but the pictures tells a clean folder from a planted
one, the key and main's films live apart from the folders, and after prepare nothing
outside the key names a planted commit or file. The score reads the lead's reports per
model: a mistake is caught only as a sure finding in its moment quoting a rule the key
names for it; a sure finding on a clean folder fails it; an unsure one is counted and
passes; a report whose reader read outside its folder, or has no transcript, is void.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import json
import os
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool"))
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
import play_exam  # noqa: E402
import play_rules as rules  # noqa: E402
import play_verdict  # noqa: E402
from play_exam_plants import PLANTS  # noqa: E402

REVEAL = "g1 Drunk: 09 -> end board reveal"
TALK = "g1 Minion: 08 talk"
SEER = "guest Seer: night Seer"
QUOTES = {
    "the_end_board_opens_without_its_art": (
        REVEAL,
        "The board shows every card face down in the seat it keeps",
    ),
    "talk_deck_four_to_a_row_or_words_alone": (
        TALK,
        "Deck: in columns, sized to the room under My night",
    ),
    "the_seers_or_on_a_name": (SEER, "A player's name is never truncated"),
}
ANOTHER = "Nobody beside the player can read their role or their night"


def finding(moment, rule, sure="sure"):
    return (
        f"1. moment: {moment}\n   change: #10\n   main: #20\n   sees: something\n"
        f'   rule: "{rule}"\n   certainty: {sure}\n'
    )


def moment(name, differs=False):
    return {
        "moment": name,
        "kind": "still",
        "frames": [10],
        "main_frames": [20],
        "share": 0.01 if differs else 0.0,
        "new": [],
        "missing": [],
        "only": None,
        "differs": differs,
        "count_differs": False,
        "torn": [],
        "pages": [f"strip-00{n}.png" for n in (1, 2)],
    }


def played(where, sha, film, reached):
    """A play-through folder as `just play-through <sha>` writes it."""
    where.mkdir(parents=True)
    (where / "change" / "frames").mkdir(parents=True)
    (where / "change" / "frames" / "00010.jpg").write_bytes(b"same picture")
    (where / "change" / "pf.json").write_text(json.dumps({"sha": sha}))
    (where / "change" / "strip-001.png").write_bytes(sha.encode())
    for n in (1, 2):
        (where / f"strip-00{n}.png").write_bytes(b"same page")
    data = {
        "ref": sha,
        "sha": sha,
        "merged": "m" + sha[1:],
        "main": "a" * 40,
        "main_film": str(film),
        "main_reused": bool(reached),
        "reached": reached,
        "lost": {"change": False, "main": False},
        "table": "four",
        "slow_at": "",
        "intent": "",
        "games": 1,
        "moments": [moment(REVEAL, differs=True), moment(SEER)],
    }
    (where / "changed.json").write_text(json.dumps(data))
    (where / "READ-ME-FIRST.md").write_text(f"# Play-through: {sha} merged with main\n")


def every_file(top):
    return {
        p.relative_to(top): p.read_bytes()
        for p in sorted(top.rglob("*"))
        if p.is_file()
    }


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

    def test_every_mistake_still_applies_to_this_tree(self):
        known = {b.name: b for b in PLANTS}
        for name in play_exam.PLANTED:
            for edit in known[name].edits:
                text = (ROOT / edit.path).read_text()
                self.assertNotEqual(play_exam.apply_edit(text, edit), text)

    def test_every_rule_a_catch_may_quote_is_a_rule_of_its_moments_rules_md(self):
        for name, plant in play_exam.PLANTED.items():
            said = rules.text([QUOTES[name][0]])
            every = play_verdict.rules_of(said)
            for rule in plant["rules"]:
                self.assertTrue(
                    any(play_verdict.plain(rule) in r for r in every), (name, rule)
                )

    def test_every_true_rule_readers_quoted_for_a_plant_is_in_its_key(self):
        quoted = {
            "the_end_board_opens_without_its_art": [
                "The banner is taken up off the roof and unrolls down, once",
                "Every shadow falls away from it. Cards further from it are a little"
                " darker.",
                "The banner lies furled on the roof (`FurledScroll`)",
                "the stamp lifts off and the ribbon is pinned on",
                "One light: the lantern. Every shadow falls away from it.",
            ],
            "talk_deck_four_to_a_row_or_words_alone": [
                "in columns, sized to the room under My night (two at the acting size,"
                " then the caption size, then three; then the names alone)"
            ],
        }
        unbroken = {
            "the_end_board_opens_without_its_art": "Every control works from the"
            " first frame",
            "talk_deck_four_to_a_row_or_words_alone": "No marks on the tags and no"
            " list of who is ready",
        }
        for name, quotes in quoted.items():
            every = play_verdict.rules_of(rules.text([QUOTES[name][0]]))
            named = [play_verdict.plain(r) for r in play_exam.PLANTED[name]["rules"]]
            for quote in [*quotes, unbroken[name]]:
                said = {"rule": (1, f'"{quote}"')}
                self.assertEqual(
                    play_exam.names_its_rule(said, every, named),
                    quote != unbroken[name],
                    (name, quote),
                )

    def test_a_planted_commit_is_main_with_the_edit_and_moves_no_branch(self):
        head = play_exam.git("rev-parse", "HEAD")
        branches = play_exam.git("for-each-ref", "refs/heads")
        name = "the_seers_or_on_a_name"
        made = play_exam.planted_commit(head, name)
        self.assertEqual(play_exam.planted_commit(head, name), made)
        changed = play_exam.git("diff", "--name-only", head, made).split()
        self.assertEqual(
            changed,
            [known.path for known in next(b for b in PLANTS if b.name == name).edits],
        )
        same = play_exam.planted_commit(head, None)
        self.assertEqual(play_exam.git("diff", "--name-only", head, same), "")
        self.assertEqual(play_exam.git("for-each-ref", "refs/heads"), branches)


class NothingButThePictures(unittest.TestCase):
    def test_a_clean_and_a_planted_folder_of_the_same_pictures_are_the_same_bytes(self):
        top = Path(tempfile.mkdtemp())
        keys = top / "key"
        clean, planted = (
            dict(e)
            for e in (
                play_exam.CLEAN[0],
                play_exam.PLANTED["the_end_board_opens_without_its_art"],
            )
        )
        clean.update(kind="clean", main_film="main-1")
        planted.update(kind="planted", main_film="main-1")
        built = []
        for side, entry, sha, reached in (
            ("a", clean, "c" * 40, []),
            ("b", planted, "d" * 40, ["frontend/lib/x.dart"]),
        ):
            folder = top / side / "exam-04"
            played(folder, sha, top / f"cache-{side}" / "main-1", reached)
            play_exam.rebuild(folder, entry, keys)
            built.append(every_file(folder))
            for name, data in built[-1].items():
                self.assertNotIn(sha.encode(), data, name)
                self.assertNotIn(b"cache-", data, name)
        self.assertEqual(sorted(built[0]), sorted(built[1]))
        for name in built[0]:
            self.assertEqual(built[0][name], built[1][name], name)
        data = json.loads(built[0][Path("changed.json")])
        self.assertNotIn("reached", data)
        self.assertEqual(data["moments_asked"], play_exam.END["moments"])

    def test_after_prepare_nothing_outside_the_key_names_a_planted_commit_or_file(self):
        top = Path(tempfile.mkdtemp())
        out, keys, cache = top / "exam", top / "key", top / "cache"
        film = cache / "main" / "frontend" / "build" / "play-through" / "main-1"
        (film / "frames").mkdir(parents=True)
        (film / "frames" / "00020.jpg").write_bytes(b"main")
        planted = {
            e.path for b in PLANTS if b.name in play_exam.PLANTED for e in b.edits
        }

        def fake(sha, entry, main):
            reached = [] if not entry.get("break") else sorted(planted)
            shutil.rmtree(play_exam.BUILT / sha, ignore_errors=True)
            played(play_exam.BUILT / sha, sha, film, reached)
            checkout = cache / f"change-{sha}"
            checkout.mkdir(exist_ok=True)
            for path in reached:
                (checkout / Path(path).name).write_text(path)
            (cache / f"change-{sha}.lock").write_text("")
            return 0

        head = play_exam.git("rev-parse", "HEAD")
        with (
            mock.patch.object(play_exam, "BUILT", top / "built"),
            mock.patch.object(play_exam, "play", fake),
            mock.patch.object(play_exam, "fetch", lambda *a, **k: None),
            mock.patch.object(play_exam, "MAIN", head),
            mock.patch.dict(os.environ, {"PLAY_THROUGH_DIR": str(cache)}),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            self.assertEqual(play_exam.prepare(out, keys), 0)
        key = json.loads((keys / "key.json").read_text())
        shas = {e["commit"] for e in key["folders"].values()}
        self.assertEqual(len(shas), 4)
        self.assertTrue((keys / ".films" / "main-1").is_dir())
        words = [s.encode() for s in shas]
        words += [w.encode() for p in planted for w in (p, Path(p).name)]
        for where in (out, top / "built", cache):
            for name, data in every_file(where).items():
                for word in words:
                    self.assertNotIn(word, data, f"{where / name}: {word!r}")
        self.assertEqual([p.name for p in cache.iterdir()], ["main"])

    def test_a_key_dir_in_or_around_the_exam_is_refused(self):
        top = Path(tempfile.mkdtemp())
        for keys in (top / "exam" / "key", top, top / "exam"):
            with contextlib.redirect_stdout(io.StringIO()):
                code = play_exam.main(
                    ["refresh", "--out", str(top / "exam"), "--key-dir", str(keys)]
                )
            self.assertEqual(code, 2)


class TheScore(unittest.TestCase):
    def setUp(self):
        self.out = Path(tempfile.mkdtemp())
        self.keys = Path(tempfile.mkdtemp())
        self.transcripts = Path(tempfile.mkdtemp())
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
            (self.out / folder / "rules.md").write_text(rules.text(moments))
        (self.keys / "key.json").write_text(json.dumps(self.key))
        self.reports = Path(tempfile.mkdtemp())

    def read(self, model, folder, *calls):
        """The transcript of `model`'s reader of `folder`: its prompt, then its calls."""
        where = self.out / folder
        calls = calls or (("Read", {"file_path": str(where / "READ-ME-FIRST.md")}),)
        lines = [{"type": "user", "message": {"content": f"Read {where}"}}]
        for name, given in calls:
            part = {"type": "tool_use", "name": name, "input": given}
            message = {"model": f"claude-{model}-5", "content": [part]}
            lines.append({"type": "assistant", "cwd": str(ROOT), "message": message})
        path = self.transcripts / f"agent-{model}-{folder}.jsonl"
        path.write_text("".join(json.dumps(x) + "\n" for x in lines))

    def answer(self, model, choose, read=True):
        where = self.reports / model
        where.mkdir()
        for folder, entry in self.key["folders"].items():
            (where / f"{folder}.md").write_text(choose(entry))
            if read:
                self.read(model, folder)

    def score(self):
        printed = io.StringIO()
        with contextlib.redirect_stdout(printed):
            code = play_exam.score(self.reports, self.out, self.keys, self.transcripts)
        return code, printed.getvalue()

    @staticmethod
    def right(entry):
        if entry["kind"] == "clean":
            return "CLEAN\n"
        return "FAULTS: 1\n\n" + finding(*QUOTES[entry["break"]])

    def test_every_mistake_caught_and_every_clean_folder_clean_passes(self):
        self.answer("opus", self.right)
        code, said = self.score()
        self.assertEqual(code, 0, said)
        self.assertIn(
            "opus: false sure findings on the clean folders: 0; unsure"
            " findings: 0; PASS",
            said,
        )

    def differs_at_rest(self, which):
        """The Seer's board at rest differs from main's in the folders `which` picks."""
        for folder, entry in self.key["folders"].items():
            if not which(entry):
                continue
            changed = self.out / folder / "changed.json"
            data = json.loads(changed.read_text())
            seer = next(m for m in data["moments"] if m["moment"] == SEER)
            seer.update(kind="still", differs=True, pages=["strip-012.png"])
            changed.write_text(json.dumps(data))

    def test_a_still_plant_with_a_clean_report_is_caught_by_the_unexplained_still(self):
        seers = "the_seers_or_on_a_name"
        self.assertTrue(play_exam.PLANTED[seers]["still"])
        self.differs_at_rest(lambda e: e.get("break") == seers)
        self.answer(
            "opus", lambda e: "CLEAN\n" if e.get("break") == seers else self.right(e)
        )
        code, said = self.score()
        self.assertEqual(code, 0, said)
        self.assertEqual(said.count("caught: unexplained"), 2, said)
        self.assertIn(f"unexplained: {SEER} (strip-012.png)", said)

    def test_a_still_plant_whose_folder_differs_nowhere_at_rest_is_missed(self):
        seers = "the_seers_or_on_a_name"
        self.answer(
            "opus", lambda e: "CLEAN\n" if e.get("break") == seers else self.right(e)
        )
        code, said = self.score()
        self.assertEqual(code, 1)
        self.assertEqual(said.count("MISSED"), 2, said)

    def test_a_clean_folder_whose_still_differs_fails_as_unexplained(self):
        self.differs_at_rest(lambda e: e["kind"] == "clean")
        self.answer("opus", self.right)
        code, said = self.score()
        self.assertEqual(code, 1)
        self.assertEqual(said.count("UNEXPLAINED"), 5, said)

    def test_a_sure_finding_at_its_moment_quoting_another_rule_is_missed(self):
        def wrong_rule(entry):
            if entry["kind"] == "clean":
                return "CLEAN\n"
            return "FAULTS: 1\n\n" + finding(QUOTES[entry["break"]][0], ANOTHER)

        self.answer("opus", wrong_rule)
        code, said = self.score()
        self.assertEqual(code, 1)
        self.assertEqual(said.count("MISSED"), 6)
        self.assertIn("1 sure not naming it", said)

    def test_a_reader_that_read_outside_its_folder_voids_its_report(self):
        self.answer("opus", self.right, read=False)
        folders = sorted(self.key["folders"])
        for folder in folders:
            self.read("opus", folder)
        where = self.out / folders[0]
        self.read("opus", folders[0], ("Read", {"file_path": f"{where}/../key.json"}))
        self.read("opus", folders[1], ("Glob", {"pattern": "**/*.json"}))
        self.read("opus", folders[2], ("Glob", {"pattern": "../*", "path": str(where)}))
        self.read("opus", folders[3], ("Bash", {"command": "ls"}))
        code, said = self.score()
        self.assertEqual(code, 1)
        self.assertEqual(said.count("VOID"), 4, said)
        self.assertIn("key.json, outside", said)
        self.assertIn("its reader used Bash", said)

    def test_a_reader_that_hands_its_report_back_through_the_harness_is_not_void(self):
        self.answer("opus", self.right, read=False)
        for folder, _entry in self.key["folders"].items():
            where = self.out / folder
            report = (self.reports / "opus" / f"{folder}.md").read_text()
            self.read(
                "opus",
                folder,
                ("Read", {"file_path": str(where / "READ-ME-FIRST.md")}),
                ("SubagentHandback", {"message": report}),
            )
        code, said = self.score()
        self.assertEqual(code, 0, said)
        self.assertNotIn("VOID", said)

    def test_a_report_with_no_transcript_of_its_reader_is_void(self):
        self.answer("opus", self.right, read=False)
        code, said = self.score()
        self.assertEqual(code, 1)
        self.assertEqual(said.count("VOID: no transcript"), 11)

    def test_an_unsure_finding_on_a_clean_folder_is_counted_and_passes(self):
        def unsure(entry):
            if entry["kind"] == "clean":
                return "FAULTS: 1\n\n" + finding(TALK, ANOTHER, "unsure")
            return self.right(entry)

        self.answer("opus", unsure)
        code, said = self.score()
        self.assertEqual(code, 0)
        self.assertIn("unsure findings: 5; PASS", said)

    def test_a_sure_finding_on_a_clean_folder_fails_and_is_reported(self):
        def alarm(entry):
            return (
                "FAULTS: 1\n\n" + finding(REVEAL, ANOTHER)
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
                return "FAULTS: 1\n\n" + finding(REVEAL, QUOTES[entry["break"]][1])
            if entry.get("break") == "talk_deck_four_to_a_row_or_words_alone":
                return "FAULTS: 1\n\n" + finding(*QUOTES[entry["break"]], "unsure")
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

    def test_score_without_transcripts_is_refused(self):
        self.answer("opus", self.right)
        with contextlib.redirect_stdout(io.StringIO()):
            code = play_exam.main(
                [
                    "score",
                    str(self.reports),
                    "--out",
                    str(self.out),
                    "--key-dir",
                    str(self.keys),
                ]
            )
        self.assertEqual(code, 2)


if __name__ == "__main__":
    unittest.main()
