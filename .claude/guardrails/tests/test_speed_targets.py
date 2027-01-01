"""Exercise the comparison command with real scoring and no Chrome processes."""

import contextlib
import io
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import api_link  # noqa: E402
import bar  # noqa: E402
import speed_verdict as speed  # noqa: E402
from test_phone_bar import VOTE, result, vote  # noqa: E402
from test_phone_link import counters  # noqa: E402


def game(answer=400, feedback=80, counted=True):
    row = vote(
        answer_ms=answer,
        first_ms=feedback,
        count_checked=counted,
        completed_draw_start_ms=210,
    )
    row["tap"]["actions"][0].update(
        reply_ms=190, round_trip_ms=178, transport="websocket"
    )
    data = result(
        row,
        api_link=api_link.MODE,
        net=api_link.LIMITS,
        link_counters=counters(),
        runtime_by_page=[{"pageerror": 0, "crash": 0, "console_error": 0}],
        summary={"pages": 1, "moments": 1},
    )
    data["bar"] = bar.evaluate(data)
    return data


class TargetChecks(unittest.TestCase):
    def compare(self, cases=None, *args, chosen=None):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)

            def play(side, folder, name, options):
                if "--require-targets" in args or "--api-link" in args:
                    self.assertIn("--api-link", options)
                if "--vitals-js" in args:
                    index = options.index("--vitals-js")
                    self.assertEqual(options[index + 1], "web-vitals.iife.js")
                else:
                    self.assertNotIn("--vitals-js", options)
                if "--guest" in args:
                    self.assertIn("--guest", options)
                    self.assertEqual(options[options.index("--table") + 1], "eight")
                log = folder / (name + ".log")
                log.write_text("sample")
                if "--map-only" in options:
                    (folder / (name + ".json")).write_text("{}")
                    return 0, {}, log
                data = (cases or {}).get(name, game())
                return (2 if data is None else 3 if data.get("lost") else 0), data, log

            chosen = chosen or [{"name": VOTE, "kind": "tap"}]
            with (
                mock.patch.dict(os.environ, HEAVY_SLOT="test"),
                mock.patch.object(speed.bench_sources, "freeze"),
                mock.patch.object(speed.lab_vitals, "bundle_at"),
                mock.patch.object(speed, "commit", side_effect=lambda x: x),
                mock.patch.object(speed, "checkout", side_effect=lambda sha: out / sha),
                mock.patch.object(speed, "port_for", return_value=23456),
                mock.patch.object(speed, "phone_frames", side_effect=play),
                mock.patch.object(speed.script, "pick", return_value=(chosen, 1)),
                contextlib.redirect_stdout(io.StringIO()) as text,
                contextlib.redirect_stderr(io.StringIO()),
            ):
                status = speed.main(
                    ["origin", "change", "--runs", "2", "--out", tmp, *args]
                )
            data = json.loads((out / "verdict.json").read_text())
            self.assertIn(data["target_summary"], (out / "verdict.md").read_text())
            self.assertIn(data["target_summary"], text.getvalue())
            return status, data

    def test_a_better_first_response_can_hide_a_slower_checked_selection(self):
        name = "guest Troublemaker: night pick Bea"
        chosen = [{"name": name, "kind": "tap"}]
        cases = {}
        for label, first, answer in (("base", 240, 320), ("head", 40, 1200)):
            data = game(answer, first)
            row = data["rows"][0]
            row["name"] = name
            row["tap"]["actions"] = []
            data.update(checked={name: 0.0}, expected=[name])
            data["bar"] = bar.evaluate(data)
            cases[label + "1"] = cases[label + "2"] = data
        code, data = self.compare(cases, "--require-targets", chosen=chosen)
        self.assertEqual(code, 1)
        self.assertEqual(data["rows"][0]["verdict"], "better")
        self.assertEqual(data["answers"][0]["verdict"], "worse")
        self.assertEqual(data["answers"][0]["head"]["median"], 1200)
        self.assertEqual(data["confirmations"], [])

    def test_a_slow_countdown_on_one_build_has_no_paired_time(self):
        cases = {}
        for label in ("base", "head"):
            data = game()
            rest = {"kind": "screen", "name": "night", "seconds": 2, "longtask_ms": 0}
            if label == "head":
                rest.update(drawing_jobs=1, drawing_ms_max=610)
            data["rows"].append(rest)
            data["expected"].append("night")
            data["summary"]["moments"] += 1
            data["bar"] = bar.evaluate(data)
            cases[label + "1"] = cases[label + "2"] = data
        code, data = self.compare(cases, "--require-targets")
        self.assertEqual(code, 1)
        self.assertEqual(data["answers"], [])
        self.assertEqual(len(data["confirmations"]), 1)
        night = next(r for r in data["draws"] if r["name"] == "night")
        self.assertEqual(night["verdict"], "not measured")
        self.assertNotIn("base", night)
        self.assertEqual(night["head"]["median"], 610)
        self.assertIn("drawing_ms_max", data["target_summary"])

    def test_unverified_draft_does_not_count_as_a_checked_answer(self):
        name = "guest: 09 pick Bea"
        draft = dict(vote(stored_checked=False), name=name)
        checked = bar.evaluate(result(draft, checked={name: 0.0}))["checks"]
        self.assertIsNone(bar.paired_readings(checked)["answers"][name])

    def test_slower_confirmation_is_visible_despite_equal_feedback(self):
        cases = {"head1": game(1200), "head2": game(1200)}
        status, data = self.compare(cases, "--require-targets")
        self.assertEqual(status, 1)
        self.assertEqual(data["rows"][0]["verdict"], "level")
        self.assertEqual(data["confirmations"][0]["verdict"], "worse")
        self.assertEqual(data["confirmations"][0]["head"]["median"], 1200)
        self.assertIn("vote_ms", data["target_summary"])
        self.assertEqual(self.compare(cases, "--api-link")[0], 0)

    def test_earlier_build_can_miss_a_limit_while_candidate_passes(self):
        status, data = self.compare(
            {"base1": game(1300), "base2": game(1300)}, "--require-targets"
        )
        self.assertEqual(status, 0)
        self.assertEqual(data["confirmations"][0]["verdict"], "better")

    def test_a_limit_can_fail_under_the_fifty_ms_relative_floor(self):
        status, data = self.compare(
            {"head1": game(feedback=120), "head2": game(feedback=120)},
            "--require-targets",
        )
        self.assertEqual(status, 1)
        self.assertEqual(data["rows"][0]["verdict"], "level")
        self.assertIn("tap_first_ms", data["target_summary"])

    def test_a_slow_base_with_no_drawing_evidence_is_incomplete(self):
        base = game(feedback=120)
        base["rows"][0]["drawing_jobs"] = 0
        base["bar"] = bar.evaluate(base)
        status, data = self.compare({"base1": base}, "--require-targets")
        self.assertEqual(status, 1)
        self.assertIn("drawing", data["runs"]["base"][0]["targets"]["reason"])

    def test_a_replacement_does_not_erase_a_failure_or_lost_step(self):
        for value in [None, dict(game(), lost={"at": VOTE, "why": "wrong count"})]:
            for arm in ("head", "base"):
                with self.subTest(arm=arm, failed=value is None):
                    status, data = self.compare({arm + "1": value}, "--require-targets")
                    self.assertEqual(status, 1)
                    self.assertIn(arm + "1", data["target_summary"])
                    self.assertEqual(len(data["runs"][arm]), 3)
                    self.assertEqual(data["rows"][0]["verdict"], "level")

    def test_incomplete_proof_cannot_pass(self):
        lost_link = game()
        del lost_link["api_link"], lost_link["link_counters"]
        for value in [game(counted=False), lost_link, dict(game(), bar=None)]:
            status, data = self.compare({"head1": value}, "--require-targets")
            self.assertEqual(status, 1)
            self.assertIn("head1", data["target_summary"])

    def test_ordinary_measurement_still_succeeds_with_a_replacement(self):
        status, data = self.compare({"head1": None})
        self.assertEqual(status, 0)
        self.assertIn("head1", data["target_summary"])

    def test_guest_and_table_reach_the_map_and_every_attempt(self):
        status, data = self.compare(
            {}, "--table", "eight", "--guest", "--require-targets"
        )
        self.assertEqual(status, 0)
        self.assertTrue(data["targets_met"] and data["guest"] and data["api_link"])
        self.assertEqual(data["table"], "eight")
        self.assertEqual(data["order"], ["base1", "head1", "head2", "base2"])

    def test_web_vitals_are_optional_but_never_silently_excluded(self):
        code, data = self.compare({}, "--require-targets")
        self.assertEqual(code, 0)
        self.assertFalse(data["lab_vitals"])
        self.assertIn("Web Vitals not measured", data["scope"])
        flags = ("--vitals-js", "web-vitals.iife.js", "--require-targets")
        code, data = self.compare({}, *flags)
        self.assertEqual(code, 1)
        self.assertIn("missing Web Vitals", data["target_summary"])
        self.assertEqual(data["confirmations"][0]["head"]["median"], 400)

        def visit(inp):
            sample = game()
            sample["lab_vitals"] = True
            sample["summary"]["lab_vitals_by_page"] = [
                {
                    "moments": [VOTE],
                    "interactive": True,
                    "metrics": {
                        "version": bar.lab_vitals.VERSION,
                        "inp_ms": inp,
                        "lcp_ms": 2000,
                        "cls": 0,
                    },
                }
            ]
            sample["bar"] = bar.evaluate(sample)
            return sample

        cases = {name: visit(180) for name in ("base1", "head1", "head2", "base2")}
        code, data = self.compare(cases, *flags)
        self.assertEqual(code, 0)
        self.assertTrue(data["lab_vitals"])
        for side, inp in [("base2", None), ("head1", 201)]:
            code, data = self.compare({**cases, side: visit(inp)}, *flags)
            self.assertEqual(code, 1)
            self.assertIn("inp_ms", data["target_summary"])
            self.assertIn(side, data["target_summary"])

        self.assertEqual(
            data["runs"]["head"][0]["lab_vitals"][0]["metrics"]["inp_ms"], 201
        )
        for key in ("base1", "head1"):
            passive = visit(None)
            passive["summary"]["lab_vitals_by_page"][0]["interactive"] = False
            passive["bar"] = bar.evaluate(passive)
            self.assertEqual(self.compare({**cases, key: passive}, *flags)[0], 1)
            both = visit(120)
            both["summary"]["lab_vitals_by_page"].append(
                passive["summary"]["lab_vitals_by_page"][0]
            )
            both["summary"]["pages"] = 2
            both["rows"].append(
                {
                    "name": "join",
                    "kind": "rest",
                    "frames": 1,
                    "over16": 0,
                    "worst_ms": 10,
                }
            )
            both["expected"].append("join")
            both["summary"]["moments"] = 2
            pages = both["summary"]["lab_vitals_by_page"]
            pages[1]["moments"] = ["join"]
            both["runtime_by_page"].append(dict(both["runtime_by_page"][0]))
            both["bar"] = bar.evaluate(both)
            self.assertEqual(self.compare({**cases, key: both}, *flags)[0], 0)
            pages[1]["moments"] = [VOTE]
            self.assertEqual(self.compare({**cases, key: both}, *flags)[0], 1)
            pages[1]["moments"] = ["join"]
            pages[0]["interactive"], pages[1]["interactive"] = False, True
            pages[0]["metrics"], pages[1]["metrics"] = (
                pages[1]["metrics"],
                pages[0]["metrics"],
            )
            both["bar"] = bar.evaluate(both)
            self.assertEqual(self.compare({**cases, key: both}, *flags)[0], 1)
            pages.pop()
            self.assertEqual(self.compare({**cases, key: both}, *flags)[0], 1)

    def test_bad_vitals_path_fails_before_running_games(self):
        with mock.patch.object(speed, "phone_frames") as play:
            for src in ("", "   ", __file__):
                with self.subTest(src=src), contextlib.redirect_stderr(io.StringIO()):
                    self.assertEqual(
                        speed.main(["main", "--require-targets", "--vitals-js", src]), 2
                    )
            play.assert_not_called()

    def test_focused_run_cannot_claim_an_absolute_pass(self):
        with contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(
                speed.main(["main", "--moments", "09 Vote for", "--require-targets"]), 2
            )

    def test_corrupt_attempt_is_retained(self):
        run: dict = {"failed": "invalid", "lost": None}
        speed.score_attempt(run, ["incomplete"], True)
        self.assertEqual(run["targets"]["status"], "failed")
        self.assertFalse(run["confirmations"])

    def test_two_ready_moments_do_not_share_the_worst_reading(self):
        rows = []
        for label, ms in (("04 Ready", 300), ("08 Ready to vote", 715)):
            row = vote(answer_ms=ms)
            row["name"] = "guest: " + label
            row["tap"]["actions"][0]["kind"] = "ready"
            rows.append(row)
        data = result(*rows, checked={r["name"]: 0.0 for r in rows})
        score = bar.evaluate(data)["checks"]["ready_ms"]
        self.assertEqual(
            score["by_moment"], {"guest: 04 Ready": 300, "guest: 08 Ready to vote": 715}
        )


class FixedInputs(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = root = Path(tmp.name)
        speed.git("init", "-q", cwd=root)
        self.src = root / "frontend/lib/game.dart"
        self.src.parent.mkdir(parents=True)
        self.src.write_text("original")
        speed.git("add", "frontend", cwd=root)
        speed.git(
            "-c",
            "user.email=local@example.invalid",
            "-c",
            "user.name=Test",
            "-c",
            "commit.gpgSign=false",
            "commit",
            "-qm",
            "initial",
            cwd=root,
        )
        self.arm = SimpleNamespace(
            place=root, sha=speed.git("rev-parse", "HEAD", cwd=root)
        )

    def test_changed_sources_stop_measurement_even_if_already_dirty(self):
        self.src.write_text("first change")
        check = speed.bench_sources.freeze(self.root, [self.arm])
        check()
        self.src.write_text("second change")
        with self.assertRaisesRegex(SystemExit, "changed"):
            check()

    def test_new_instrumentation_is_also_a_change(self):
        check = speed.bench_sources.freeze(self.root, [self.arm])
        folder = self.root / "tool/phone_frames"
        folder.mkdir(parents=True)
        (folder / "probe.py").write_text("added")
        with self.assertRaisesRegex(SystemExit, "changed"):
            check()

    def test_named_ref_with_uncommitted_changes_fails_before_timing(self):
        self.src.write_text("uncommitted")
        with self.assertRaisesRegex(SystemExit, "Cached checkout"):
            speed.bench_sources._revision(
                self.root, speed.bench_sources.APP, clean=True
            )
