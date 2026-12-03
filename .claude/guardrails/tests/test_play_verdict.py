"""The play-tester's report and its verdict (tool/play_verdict.py), and what it judges by.

A report in the shape the play-tester's definition shows is accepted; a finding with no
frame number, no quoted rule, a quote that is not in the folder's rules.md, or a frame
not of its moment is refused with its line. The verdict: success for CLEAN or only unsure
findings, failure for a sure one, "not played" for a lost moment, "unexplained" for a
still that differs with no intent naming it, whatever the report says. rules.md
(tool/phone_frames/play_rules.py) holds the two rules of every frame, with no exception, and
the spec of each screen a changed moment shows; the read-me says what the change is
meant to change.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import json
import re
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Any
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool"))
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
import beside  # noqa: E402
import play_rules as rules  # noqa: E402
import play_verdict  # noqa: E402

AGENT = ROOT / ".claude" / "agents" / "play-tester.md"
REVEAL = "g1 Drunk: 09 -> end board reveal"
SEER = "guest Seer: night Seer"
RULE = "The board shows every card face down in the seat it keeps"


def the_read_mes_example():
    text = beside.REPORT
    found = re.search(r"^```\n(.*?)^```", text, re.S | re.M)
    assert found, "the report shows no example"
    return found.group(1)


def fault(n=1, moment=REVEAL, change="#412, #413", main="#398", rule=None, sure="sure"):
    rule = f'"{RULE}"' if rule is None else rule
    return (
        f"{n}. moment: {moment}\n   change: {change}\n   main: {main}\n"
        f"   sees: the board is bare sky\n   rule: {rule}\n   certainty: {sure}\n"
    )


def report(*faults):
    return f"FAULTS: {len(faults)}\n\n" + "\n".join(faults)


def folder(lost=None, played=True, why="", timed=False, still_differs=False, intent=""):
    """A play-through folder of four players: the reveal and the Seer's board; `timed`:
    the reveal a burst whose frames carry their time into it; `still_differs`: the
    Seer's board at rest differs from main's; `intent`: what the change says it meant."""
    out = Path(tempfile.mkdtemp())
    data: dict[str, Any]
    if not played:
        data = {"ref": "x", "played": False, "why": why}
    else:
        reveal: dict[str, Any] = {
            "moment": REVEAL,
            "frames": [412, 413, 414],
            "main_frames": [398, 399],
        }
        seer: dict[str, Any] = {"moment": SEER, "frames": [300], "main_frames": [290]}
        if timed:
            reveal.update(kind="motion", ms=[2300, 3700, 4200], main_ms=[2100, 3400])
        if still_differs:
            seer.update(
                kind="still", differs=True, share=0.004, pages=["strip-012.png"]
            )
        data = {
            "sha": "c" * 40,
            "lost": {"change": bool(lost), "main": False},
            "moments": [reveal, seer],
            "intent": intent,
        }
        (out / "change").mkdir()
        (out / "change" / "moments.json").write_text(
            json.dumps({"lost": {"at": lost, "why": "no answer"} if lost else None})
        )
    (out / "changed.json").write_text(json.dumps(data))
    (out / "rules.md").write_text(rules.text([REVEAL, SEER]))
    return out


class TheShape(unittest.TestCase):
    def test_the_example_the_read_me_shows_is_accepted(self):
        count, faults = play_verdict.parse(the_read_mes_example())
        self.assertEqual(count, 1)
        self.assertEqual(faults[0]["certainty"][1], "sure")
        self.assertIn(play_verdict.LATER, faults[0])

    def test_the_definition_ends_on_the_reports_shape_with_its_notes(self):
        text = AGENT.read_text().rstrip()
        self.assertTrue(text.endswith("```"))
        shape = text[: -len("```")].rsplit("```", 1)[1]
        lines = [x.strip() for x in shape.splitlines() if x.strip()]
        self.assertRegex(lines[0], r"^FAULTS: \d+$")
        self.assertIn(play_verdict.NOTES, lines)

    def test_clean_with_sentences_under_it_is_clean_and_with_a_fault_is_refused(self):
        self.assertEqual(play_verdict.parse("CLEAN\n"), (0, []))
        self.assertEqual(play_verdict.parse("CLEAN\nthe vote looked odd\n"), (0, []))
        with self.assertRaises(play_verdict.Refused) as said:
            play_verdict.parse("CLEAN\n\n" + fault())
        self.assertIn("line 3: a fault under CLEAN", said.exception.problems[0])

    def test_a_line_between_the_faults_that_is_no_field_is_notes(self):
        text = report(fault(), fault(2, SEER)).replace(
            "   sees:", "   (the camera caught it twice)\n   sees:", 1
        )
        text = text.replace("2. moment:", "Seen at 411 wide.\n2. **moment:**", 1)
        count, faults = play_verdict.parse(text)
        self.assertEqual((count, faults[1]["moment"][1]), (2, SEER))

    def test_certainty_is_read_by_its_first_word(self):
        for said, word in (
            ("unsure. Main has no frame", "unsure"),
            ("**Sure**", "sure"),
        ):
            _, faults = play_verdict.parse(report(fault(sure=said)))
            self.assertEqual(faults[0]["certainty"][1], word)
        with self.assertRaises(play_verdict.Refused):
            play_verdict.parse(report(fault(sure="maybe sure")))

    def test_notes_under_clean_or_the_faults_are_for_the_lead_never_judged(self):
        notes = "\nNOTES:\n- 04 Ready (#76 to #81): noise, the clock a second apart\n"
        notes += "1. moment: not a fault\ncertainty: maybe\n"
        self.assertEqual(play_verdict.parse("CLEAN\n" + notes), (0, []))
        count, faults = play_verdict.parse(report(fault(), fault(2, SEER)) + notes)
        self.assertEqual((count, faults[1]["moment"][1]), (2, SEER))
        said, _, _ = play_verdict.verdict("CLEAN\n" + notes, folder())
        self.assertEqual(said, "success")

    def test_a_paragraph_before_the_first_line_is_still_refused(self):
        text = "I lost main's half of the pages.\n\n" + report(fault())
        with self.assertRaises(play_verdict.Refused) as said:
            play_verdict.parse(text + "\nNOTES:\nnoise\n")
        self.assertRegex(said.exception.problems[0], r"^line 1: .*`CLEAN` or `FAULTS")
        with self.assertRaises(play_verdict.Refused):
            play_verdict.parse("NOTES:\n" + report(fault()))

    def test_a_finding_with_no_frame_number_is_refused_naming_its_line(self):
        with self.assertRaises(play_verdict.Refused) as said:
            play_verdict.parse(report(fault(change="the first frames")))
        self.assertEqual(len(said.exception.problems), 1)
        self.assertRegex(
            said.exception.problems[0], r"^line 4: change: .* names no frame"
        )

    def test_a_finding_with_no_main_frame_is_refused(self):
        with self.assertRaises(play_verdict.Refused) as said:
            play_verdict.parse(report(fault(main="main is fine")))
        self.assertRegex(said.exception.problems[0], r"^line 5: main: ")

    def test_a_rule_not_quoted_is_refused(self):
        with self.assertRaises(play_verdict.Refused) as said:
            play_verdict.parse(report(fault(rule="the end board's art rule")))
        self.assertRegex(
            said.exception.problems[0], r"^line 7: rule: .* quotes nothing"
        )

    def test_a_missing_field_a_wrong_count_and_a_vague_certainty_are_each_named(self):
        text = 'FAULTS: 2\n\n1. moment: x\n   change: #1\n   main: #2\n   rule: "y"\n'
        text += "   certainty: maybe\n"
        with self.assertRaises(play_verdict.Refused) as said:
            play_verdict.parse(text)
        problems = "\n".join(said.exception.problems)
        self.assertIn("says 2 faults, the report has 1", problems)
        self.assertIn("no `sees:`", problems)

    def test_a_first_line_that_is_neither_is_refused(self):
        with self.assertRaises(play_verdict.Refused) as said:
            play_verdict.parse("Looks fine to me.\n")
        self.assertIn("`CLEAN` or `FAULTS: <n>`", said.exception.problems[0])


class AgainstTheFolder(unittest.TestCase):
    def test_a_quote_not_in_rules_md_is_refused(self):
        with self.assertRaises(play_verdict.Refused) as said:
            play_verdict.verdict(
                report(fault(rule='"The board is never bare"')), folder()
            )
        self.assertIn("is not a rule of rules.md", said.exception.problems[0])

    def test_a_quote_is_a_whole_rule_or_six_of_its_words_in_a_row_never_the(self):
        for short in ('"the"', '"every card face down"', '"seat it keeps the"'):
            with self.assertRaises(play_verdict.Refused, msg=short) as said:
                play_verdict.verdict(report(fault(rule=short)), folder())
            self.assertIn("is not a rule of rules.md", said.exception.problems[0])
        six = '"every card face down in the"'
        got = play_verdict.verdict(report(fault(rule=six)), folder())
        self.assertEqual(got[0], "failure")
        whole = folder()
        (whole / "rules.md").write_text("# Rules\n\n- One light: the lantern.\n")
        quote = '"One light: the lantern."'
        got = play_verdict.verdict(report(fault(rule=quote)), whole)
        self.assertEqual(got[0], "failure")

    def test_a_quote_is_matched_whatever_its_bold_marks_and_line_breaks(self):
        quote = '"**Names are 16 Gloock and   are never cut.**"'
        got = play_verdict.verdict(report(fault(rule=quote)), folder())
        self.assertEqual(got[0], "failure")

    def test_a_frame_not_of_its_moment_and_an_unknown_moment_are_refused(self):
        with self.assertRaises(play_verdict.Refused) as said:
            play_verdict.verdict(report(fault(change="#300")), folder())
        self.assertIn("#300 not of", said.exception.problems[0])
        with self.assertRaises(play_verdict.Refused) as said:
            play_verdict.verdict(report(fault(moment="the end")), folder())
        self.assertIn("no moment 'the end'", said.exception.problems[0])


def later(at, **kw):
    """A fault in the reveal's burst naming main's frame `at` as main_later."""
    text = fault(**kw)
    return text.replace("   sees:", f"   main_later: {at}\n   sees:", 1)


WHOLE = "#412, #413, #414"


class InABurst(unittest.TestCase):
    def test_a_sure_finding_in_a_burst_with_no_later_frame_of_mains_is_refused(self):
        with self.assertRaises(play_verdict.Refused) as said:
            play_verdict.verdict(report(fault(change=WHOLE)), folder(timed=True))
        self.assertIn("has no `main_later:`", said.exception.problems[0])

    def test_an_unsure_findings_main_later_is_notes(self):
        text = report(later("none. Main's burst ends earlier", sure="unsure"))
        self.assertEqual(play_verdict.verdict(text, folder(timed=True))[0], "success")

    def test_mains_frame_caught_before_the_changes_is_the_cameras_instant(self):
        text = report(later("#399", change="#413, #414"))
        with self.assertRaises(play_verdict.Refused) as said:
            play_verdict.verdict(text, folder(timed=True))
        self.assertIn("+3400 ms, before", said.exception.problems[0])

    def test_mains_frame_at_the_same_time_or_later_makes_a_sure_finding(self):
        said, _, _ = play_verdict.verdict(
            report(later("#399", change=WHOLE)), folder(timed=True)
        )
        self.assertEqual(said, "failure")

    def test_a_later_frame_not_of_mains_moment_is_refused(self):
        with self.assertRaises(play_verdict.Refused) as said:
            play_verdict.verdict(
                report(later("#413", change=WHOLE)), folder(timed=True)
            )
        self.assertIn("is not a frame of main's", said.exception.problems[0])

    def test_main_later_takes_its_frame_first_then_any_words(self):
        words = "#399 (+3400 ms, against the change's #412 at +2300 ms); #398 too"
        said, _, _ = play_verdict.verdict(
            report(later(words, change=WHOLE)), folder(timed=True)
        )
        self.assertEqual(said, "failure")

    def test_main_later_with_words_before_its_frame_is_refused(self):
        with self.assertRaises(play_verdict.Refused) as said:
            play_verdict.verdict(
                report(later("main's #399", change=WHOLE)), folder(timed=True)
            )
        self.assertIn("Fix: main's frame first, as `#n`", said.exception.problems[0])

    def test_unsure_and_still_findings_need_no_later_frame(self):
        text = report(fault(sure="unsure"), fault(2, SEER, "#300", "#290"))
        said, _, _ = play_verdict.verdict(text, folder(timed=True))
        self.assertEqual(said, "failure")


def burst(frames, new):
    """A folder whose reveal is a burst of `frames`, `new` drawn nowhere in main's, and
    main's frames at the same times, as the exam's folders recorded them."""
    where = folder(timed=True)
    data = json.loads((where / "changed.json").read_text())
    data["moments"][0].update(
        frames=frames,
        main_frames=[f + 900 for f in frames],
        ms=[400 * i for i in range(len(frames))],
        main_ms=[400 * i for i in range(len(frames))],
        new=[[f, f + 900, 0.05] for f in new],
    )
    (where / "changed.json").write_text(json.dumps(data))
    return where


def sure_at(frames, named):
    """A sure finding in the reveal naming `named`, main's last frame as main_later."""
    at = f"#{frames[-1] + 900}"
    return report(later(at, change=named, main=at))


class OneFrameOfABurstIsNotEvidence(unittest.TestCase):
    def test_a_portrait_not_yet_loaded_in_one_mid_burst_frame_is_made_unsure(self):
        frames = [103, 104, 105, 106, 107]
        said, _, faults = play_verdict.verdict(
            sure_at(frames, "#105"), burst(frames, [105])
        )
        self.assertEqual((said, faults[0]["certainty"][1]), ("success", "unsure"))
        self.assertIn("#105; the burst ends on #107", faults[0]["why"])

    def test_a_last_frame_main_also_draws_is_no_evidence(self):
        frames = [143, 144, 145, 146, 147, 148]
        got = play_verdict.verdict(
            sure_at(frames, "#147, #148"), burst(frames, [143, 145, 146, 147])
        )
        self.assertEqual(got[0], "success")

    def test_a_fault_still_there_at_the_bursts_last_frame_stays_sure(self):
        frames = [104, 105, 106, 107]
        got = play_verdict.verdict(
            sure_at(frames, "#106, #107"), burst(frames, [105, 106, 107])
        )
        self.assertEqual(got[0], "failure")

    def test_a_fault_across_three_frames_of_a_long_burst_stays_sure(self):
        frames = list(range(146, 156))
        new = list(range(148, 155))
        got = play_verdict.verdict(
            sure_at(frames, "#148, #150, #152"), burst(frames, new)
        )
        self.assertEqual(got[0], "failure")
        got = play_verdict.verdict(sure_at(frames, "#148, #150"), burst(frames, new))
        self.assertEqual(got[0], "success")

    def test_the_verdict_prints_why_it_made_a_finding_unsure(self):
        frames = [103, 104, 105, 106, 107]
        where = burst(frames, [105])
        (where / "report.md").write_text(sure_at(frames, "#105"))
        printed = io.StringIO()
        with contextlib.redirect_stdout(printed):
            code = play_verdict.main([str(where / "report.md"), "--folder", str(where)])
        self.assertEqual(code, 0)
        self.assertIn("unsure, not sure:", printed.getvalue())

    def test_the_read_me_asks_for_every_frame_and_the_bursts_last(self):
        self.assertIn("every frame (`#n`) that shows it", beside.REPORT)
        self.assertIn("still so at its last frame", beside.REPORT)


class TheVerdict(unittest.TestCase):
    def test_clean_is_success(self):
        self.assertEqual(
            play_verdict.verdict("CLEAN\n", folder())[:2], ("success", "CLEAN")
        )

    def test_a_sure_finding_is_failure_with_its_moment_and_what_a_player_sees(self):
        said, description, _ = play_verdict.verdict(report(fault()), folder())
        self.assertEqual(said, "failure")
        self.assertEqual(description, f"{REVEAL}: the board is bare sky")

    def test_only_unsure_findings_are_success_and_go_to_the_lead(self):
        text = report(
            fault(sure="unsure"), fault(2, SEER, "#300", "#290", sure="unsure")
        )
        said, description, _ = play_verdict.verdict(text, folder())
        self.assertEqual(
            (said, description), ("success", "2 unsure finding(s), for the lead")
        )

    def test_a_lost_moment_is_not_played_never_a_failure(self):
        said, description, _ = play_verdict.verdict(report(fault()), folder(lost=SEER))
        self.assertEqual(said, "not played")
        self.assertIn(SEER, description)

    def test_nothing_a_player_sees_is_success_and_a_conflict_is_not_played(self):
        quiet = folder(
            played=False, why="[play-through] nothing a player sees changed: x"
        )
        self.assertEqual(play_verdict.verdict("CLEAN\n", quiet)[0], "success")
        torn = folder(played=False, why="x does not merge with main")
        self.assertEqual(play_verdict.verdict("CLEAN\n", torn)[0], "not played")

    def test_a_still_that_differs_with_nothing_stated_is_unexplained_by_its_page(self):
        said, description, _ = play_verdict.verdict(
            "CLEAN\n", folder(still_differs=True)
        )
        self.assertEqual(said, "unexplained")
        self.assertIn(SEER, description)
        self.assertIn("strip-012.png", description)

    def test_an_intent_naming_the_still_clears_it(self):
        meant = folder(still_differs=True, intent="The night Seer screen gets a plate.")
        self.assertEqual(
            play_verdict.verdict("CLEAN\n", meant)[:2], ("success", "CLEAN")
        )
        other = folder(still_differs=True, intent="The reveal's banner is taller.")
        self.assertEqual(play_verdict.verdict("CLEAN\n", other)[0], "unexplained")

    def test_a_sure_fault_at_the_differing_still_is_a_failure(self):
        text = report(fault(1, SEER, "#300", "#290"))
        self.assertEqual(
            play_verdict.verdict(text, folder(still_differs=True))[0], "failure"
        )

    def test_unexplained_exits_4_and_names_its_still_page_and_the_fix(self):
        where = folder(still_differs=True)
        (where / "report.md").write_text("CLEAN\n")
        printed = io.StringIO()
        with contextlib.redirect_stdout(printed):
            code = play_verdict.main(
                [str(where / "report.md"), "--folder", str(where), "--post", "261"]
            )
        self.assertEqual(code, 4)
        self.assertIn(str(where / "strip-012.png"), printed.getvalue())
        self.assertIn("--intent", printed.getvalue())
        self.assertIn('"state": "pending"', printed.getvalue())

    def test_post_prints_the_status_on_the_commit_played_and_exits_by_the_verdict(self):
        where = folder()
        (where / "report.md").write_text(report(fault()))
        printed = io.StringIO()
        with contextlib.redirect_stdout(printed):
            code = play_verdict.main(
                [str(where / "report.md"), "--folder", str(where), "--post", "260"]
            )
        self.assertEqual(code, 1)
        self.assertIn(f"/statuses/{'c' * 40}", printed.getvalue())
        self.assertIn('"context": "Play-through"', printed.getvalue())
        self.assertIn('"state": "failure"', printed.getvalue())

    def test_a_sure_finding_prints_its_picture_and_words_for_the_owners_board(self):
        where = folder()
        listed = json.loads((where / "changed.json").read_text())
        listed["moments"][0]["pages"] = ["strip-086.png", "strip-087.png"]
        (where / "changed.json").write_text(json.dumps(listed))
        unsure = fault(2, SEER, "#300", "#290", sure="unsure")
        (where / "report.md").write_text(report(fault(), unsure))
        printed = io.StringIO()
        with contextlib.redirect_stdout(printed):
            play_verdict.main([str(where / "report.md"), "--folder", str(where)])
        lines = [x for x in printed.getvalue().splitlines() if "owner's board" in x]
        self.assertEqual(len(lines), 1)
        self.assertIn(str(where / "strip-087.png"), lines[0])
        self.assertIn(f'the board is bare sky; breaks: "{RULE}"', printed.getvalue())

    def test_a_refused_report_exits_2_with_file_and_line(self):
        where = folder()
        (where / "report.md").write_text(report(fault(change="early on")))
        printed = io.StringIO()
        with contextlib.redirect_stderr(printed):
            code = play_verdict.main([str(where / "report.md"), "--folder", str(where)])
        self.assertEqual(code, 2)
        self.assertIn("report.md:4: change:", printed.getvalue())


class NoVerdictWithoutItsFolder(unittest.TestCase):
    def run_it(self, *args):
        printed = io.StringIO()
        with (
            contextlib.redirect_stderr(printed),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            try:
                code = play_verdict.main([str(a) for a in args])
            except SystemExit as stopped:
                code = stopped.code
        return code, printed.getvalue()

    def test_a_missing_or_wrong_folder_is_refused_never_a_verdict(self):
        where = folder()
        (where / "report.md").write_text("CLEAN\n")
        self.assertEqual(self.run_it(where / "report.md")[0], 2)
        code, said = self.run_it(where / "report.md", "--folder", where / "typo")
        self.assertEqual(code, 2)
        self.assertIn("typo has no changed.json", said)
        (where / "rules.md").unlink()
        code, said = self.run_it(where / "report.md", "--folder", where)
        self.assertEqual(code, 2)
        self.assertIn("has no rules.md", said)

    def test_a_folder_not_played_is_not_played_whichever_folder_the_report_is_in(self):
        torn = folder(played=False, why="x does not merge with main")
        report_elsewhere = folder() / "report.md"
        report_elsewhere.write_text("CLEAN\n")
        self.assertEqual(self.run_it(report_elsewhere, "--folder", torn)[0], 3)

    def test_a_report_or_folder_that_cannot_be_read_exits_2_not_failure(self):
        where = folder()
        code, said = self.run_it(where / "nothing.md", "--folder", where)
        self.assertEqual(code, 2)
        self.assertIn("could not be read", said)
        (where / "report.md").write_text(report(fault()))
        (where / "changed.json").write_text("{broken")
        self.assertEqual(self.run_it(where / "report.md", "--folder", where)[0], 2)
        (where / "changed.json").write_text(json.dumps({"moments": [{"frames": []}]}))
        self.assertEqual(self.run_it(where / "report.md", "--folder", where)[0], 2)


class WhatItJudgesBy(unittest.TestCase):
    def test_every_rules_md_has_the_two_rules_of_every_frame(self):
        text = rules.text([])
        self.assertIn(
            "Nobody beside the player can read their role or their night", text
        )
        self.assertIn("A player's name is never truncated (CLAUDE.md", text)
        claude = (ROOT / "CLAUDE.md").read_text()
        self.assertIn("A player's name is never truncated.", claude)
        self.assertIn("No moment differs from main's", text)

    def test_no_frame_at_rest_may_show_a_night_and_the_talk_opens_sealed(self):
        text = rules.text(["guest Seer: 08 talk"])
        every = text.split("## On every frame", 1)[1].split("\n## ", 1)[0]
        self.assertNotIn("exception", every)
        self.assertIn("**Opening (owner, 29 November 2026", text)
        self.assertIn("opens the talk with My night SEALED", text)
        self.assertNotIn("**Opening (owner", rules.text([SEER]))

    def test_a_changed_moment_brings_its_screens_spec_and_the_end_boards_own(self):
        sections = rules.brief.spec_sections(rules.DOCS.text(rules.brief.SPEC))
        self.assertEqual(rules.screens_of(REVEAL, sections), ["09", "10"])
        self.assertEqual(rules.screens_of(SEER, sections), ["05", "06"])
        self.assertEqual(rules.screens_of("guest: join screen", sections), ["01"])
        text = rules.text([REVEAL])
        self.assertIn(RULE, text)
        self.assertIn("**09 Vote**", text)

    def test_a_rule_gone_from_its_source_stops_with_the_line_to_fix(self):
        added = (*rules.FRAME_RULES, "A rule nobody wrote")
        with mock.patch.object(rules, "FRAME_RULES", added):
            with self.assertRaises(rules.Missing) as said:
                rules.frame_rules()
        self.assertIn("FRAME_RULES names 'A rule nobody wrote'", str(said.exception))

    def test_the_read_me_says_what_the_change_is_meant_to_change(self):
        self.assertIn("every difference from main's is unexplained", beside.meant(""))
        said = beside.meant("The talk's deck shows names alone at six seats.")
        self.assertIn("> The talk's deck shows names alone at six seats.", said)
        self.assertIn("judge it against its screen's spec", said)


if __name__ == "__main__":
    unittest.main()
