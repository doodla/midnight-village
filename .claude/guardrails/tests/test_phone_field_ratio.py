"""Matched slow-frame shares and their limits."""

import sys
import unittest
from pathlib import Path
from typing import Any
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
import field_ratio  # noqa: E402

DEVICE = "android chrome"
BASE = "123abcd"
NEW = "ab34567"


def frames(slow, total):
    return {"frames": total, "over_50": slow, "over_100": slow // 2}


def page(slow, total, stamp, game=1):
    return {
        "moments": [{"kind": "tap", "name": f"g{game} Minion: 09 Vote for"}],
        "rec": {
            "field_samples_invalid": 0,
            "field_commit": stamp,
            "field_samples": [
                {
                    "end": "end_board",
                    "frames": {"vote": frames(slow, total)},
                    "renderer": "skwasm",
                    "isolated": True,
                }
            ],
        },
    }


def game(slow, total, stamp):
    return {
        "gpu": "same",
        "ran": {"build": "wasm", "isolated": True, "own_thread": True},
        "profile": {"games": 1, "field_samples": True, "seed": 1},
        "runs": [page(slow, total, stamp)],
    }


class VoteEvidence(unittest.TestCase):
    def test_the_same_tap_needs_a_confirmed_lock_and_a_checked_picture(self):
        raw = game(4, 8, BASE)
        run = raw["runs"][0]
        run["rec"].update(frames=[[1, 4, 6]], lt=[], loaf=[])
        moment = run["moments"][0]
        raw["checked"] = {moment["name"]: 0}
        action = {
            "kind": "vote",
            "lock": True,
            "status": 200,
            "sent_ms": 20,
            "reply_ms": 90,
        }
        run["rec"]["owed"] = {"jobs": [[98, 121]]}
        moment.update(
            t0=0,
            t1=300,
            tap={
                "answer_ms": 145,
                "count_checked": True,
                "stored_checked": True,
                "actions": [action],
            },
        )

        def read():
            return field_ratio.lab(raw, "vote", 50, "skwasm", BASE, True)

        self.assertEqual(read()["games"], 1)
        for item, changes in (
            (action, {"lock": False}),
            (action, {"status": 503}),
            (moment["tap"], {"answer_ms": None}),
            (moment["tap"], {"count_checked": False}),
            (moment["tap"], {"stored_checked": False}),
            (run["rec"], {"owed": {"jobs": [[13, 24], [180, 200]]}}),
            (raw, {"checked": {}}),
        ):
            with (
                patch.dict(item, changes),
                self.assertRaisesRegex(ValueError, "successful vote"),
            ):
                read()


class Estimates(unittest.TestCase):
    def setUp(self):
        self.group: dict[str, Any] = {
            "commit": BASE,
            "renderer": "skwasm",
            "device": DEVICE,
            "isolated": True,
            "summaries": 5,
            "at_game_end": 5,
            "screens": [{"device": DEVICE, "screen": "vote", **frames(10, 100)}],
        }
        self.live: dict[str, Any] = {
            "filter": {"commit": BASE, "renderer": "skwasm"},
            "commits": {BASE: 5},
            "devices": {DEVICE: 5},
            "screens": self.group["screens"],
            "by": [self.group],
        }
        self.runs = [
            game(4, 8, BASE),
            game(5, 20, NEW),
            game(6, 10, NEW),
            game(5, 10, BASE),
        ]
        self.rec = self.runs[1]["runs"][0]["rec"]
        self.report: dict[str, Any] = {
            "summary_unavailable": None,
            "ran": True,
            "bar": {
                "status": "miss",
                "checks": {"vote_ms": {"measured": 1, "missing": {}}},
            },
        }
        mock = patch.object(field_ratio.report, "results", return_value=self.report)
        mock.start()
        self.addCleanup(mock.stop)

    def compare(self, over=50):
        return field_ratio.compare(
            self.live, self.runs, device=DEVICE, base=BASE, over=over
        )

    def test_frame_buckets_must_nest_even_for_the_other_threshold(self):
        for row in (
            self.group["screens"][0],
            self.rec["field_samples"][0]["frames"]["vote"],
        ):
            for change in ({"over_100": row["over_50"] + 1}, {"over_50": True}):
                for threshold in (50, 100):
                    with (
                        self.subTest(change=change, threshold=threshold),
                        patch.dict(row, change),
                        self.assertRaisesRegex(ValueError, "frame counts"),
                    ):
                        self.compare(threshold)

    def test_leftover_frames_outside_voting_windows_also_need_to_nest(self):
        self.group["vote_windows"] = {
            "windows": 2,
            "with_frames": 5,
            **frames(9, 40),
            "over_100": 2,
        }
        # The rest cannot have one frame over 50 ms but three over 100 ms.
        for threshold in (50, 100):
            with self.assertRaisesRegex(ValueError, "voting"):
                self.compare(threshold)

    def test_each_build_loads_the_same_program_in_both_orders(self):
        for i, run in enumerate(self.runs):
            size = 100 if i in (0, 3) else 200
            run["runs"][0]["rec"]["field_commit"] = None
            run["ran"]["files"] = {
                "main.dart.wasm": {"in_ms": i, "sent": 75, "unpacked": size},
                "skwasm.wasm": {"in_ms": i, "sent": 65, "unpacked": 80},
            }
        self.assertIn("lacks a stamp", " ".join(self.compare()["gaps"]))
        for i, name, key in (
            (0, "main.dart.wasm", "unpacked"),
            (1, "skwasm.wasm", "sent"),
        ):
            sizes = self.runs[i]["ran"]["files"][name]
            with (
                patch.dict(sizes, {key: 42}),
                self.assertRaisesRegex(ValueError, "program sizes"),
            ):
                self.compare()
        for run in self.runs:
            run["ran"]["files"]["main.dart.wasm"]["unpacked"] = 100
        self.assertIn("indistinguishable", " ".join(self.compare()["gaps"]))

    def test_missing_program_evidence_is_a_gap(self):
        self.assertIn("program sizes", " ".join(self.compare()["gaps"]))
        for run in self.runs:
            run["ran"]["files"] = {"main.dart.wasm": {"sent": 0, "unpacked": 120}}
        self.assertIn("program sizes", " ".join(self.compare()["gaps"]))

    def test_no_vote_windows_cannot_have_frames(self):
        self.group["vote_windows"] = {"windows": 0, "with_frames": 3, **frames(3, 12)}
        with self.assertRaisesRegex(ValueError, "voting"):
            self.compare()

    def test_vote_count_projection_requires_both_edges_in_each_lab_game(self):
        self.group["vote_windows"] = {"windows": 2, "with_frames": 5, **frames(6, 40)}
        key = "estimate_slow_per_vote_window"
        self.assertNotIn(key, self.compare()["pairs"][0])
        for run in self.runs:
            run["runs"][0]["rec"]["field_samples"][0]["both_vote_edges"] = True
        result = self.compare()
        a, b = result["pairs"]
        self.assertEqual(a["estimate"], 0.05)
        self.assertEqual(a[key], 3.75)
        self.assertAlmostEqual(b[key], 3.6)
        self.assertIn("2 of 5", " ".join(result["gaps"]))
        self.assertEqual(self.compare(100)["pairs"][0][key], 1.5)
        self.group["vote_windows"]["windows"] = 0
        self.group["vote_windows"].update(frames(0, 0))
        self.assertNotIn(key, self.compare()["pairs"][0])
        del self.group["vote_windows"]
        self.assertNotIn(key, self.compare()["pairs"][1])

    def test_impossible_window_subsets_are_rejected(self):
        window = {"windows": 2, "with_frames": 5, **frames(6, 40)}
        for change in (
            {"windows": 6},
            {"windows": True},
            {"with_frames": 6},
            {"with_frames": 1},
            {"frames": 99},
            {"over_50": 11},
            {"windows": 5},
        ):
            self.group["vote_windows"] = {**window, **change}
            with self.assertRaisesRegex(ValueError, "voting"):
                self.compare()

    def test_rates_and_both_orders_with_no_pooling_or_claim_of_improvement(self):
        result = self.compare()
        a, b = result["pairs"]
        self.assertEqual((a["estimate"], b["estimate"]), (0.05, 0.12))
        self.assertEqual(a["candidate"]["slow"], 5)
        self.assertIn("direction", " ".join(result["gaps"]))
        self.assertAlmostEqual(self.compare(100)["pairs"][0]["estimate"], 0.02)

    def test_a_lower_share_can_include_more_slow_frames_and_vice_versa(self):
        self.runs[2] = game(4, 6, NEW)
        self.runs[3] = game(6, 12, BASE)
        result = self.compare()
        warnings = [s for s in result["gaps"] if "opposite changes" in s]
        self.assertEqual(len(warnings), 2)
        self.assertIn("4/8 to 5/20", warnings[0])
        self.assertIn("6/12 to 4/6", warnings[1])
        self.runs[1] = game(3, 20, NEW)
        self.runs[2] = game(7, 12, NEW)
        self.assertNotIn("opposite changes", " ".join(self.compare()["gaps"]))

    def test_all_games_contribute_by_frame_count(self):
        self.group["vote_transport"] = {"by": {"lock": {"socket": 5}}}
        for run in self.runs:
            run["profile"]["games"] = 2
            stamp = run["runs"][0]["rec"]["field_commit"]
            run["runs"].append(page(2, 32, stamp, game=2))
            for leg in run["runs"]:
                sample = leg["rec"]["field_samples"][0]
                sample["vote_transport"] = {"lock": {"socket": 1, "accepted": 1}}
        self.report["bar"]["checks"]["vote_ms"]["measured"] = 2
        result = self.compare()
        base = result["pairs"][0]["base"]
        self.assertEqual(base["share"], 6 / 40)
        self.assertEqual(base["vote_counts"]["lock"], {"socket": 2, "accepted": 2})
        self.assertNotIn("unavailable", " ".join(result["gaps"]))

    def test_a_summary_on_the_wrong_page_cannot_cover_a_vote(self):
        host = self.runs[1]["runs"][0]
        join = page(2, 32, NEW)
        join["moments"] = [{"kind": "tap", "name": "Join"}]
        host["rec"]["field_samples"] = []
        self.runs[1]["runs"].append(join)
        with self.assertRaisesRegex(ValueError, "same page"):
            self.compare()

    def test_votes_use_matching_group_and_only_report_known_counts(self):
        path = "POST /api/onuw/games/·/vote/"
        self.live["vote_transport"] = {"by": {"lock": {"socket": 200}}}
        self.group.update(
            vote_transport={"by": {"lock": {"socket": 4, "accepted": 3}}},
            failed={"by": {path: {"no_answer": 2}, "other": {"no_answer": 88}}},
            lost_taps={"by": {"vote": {"lost": 1}, "ready": {"lost": 40}}},
        )
        self.rec["field_samples"][0]["vote_transport"] = {
            "pick": {"socket": 1},
            "lock": {"socket": 1, "fallback": 1, "private": "private"},
        }
        result = self.compare()
        self.assertEqual(
            result["field"]["vote_counts"],
            {
                "lock": {"socket": 4, "accepted": 3},
                "failed": {"no_answer": 2},
                "lost_taps": {"lost": 1},
            },
        )
        first = result["pairs"][0]
        self.assertEqual(first["base"]["vote_counts"], {})
        self.assertEqual(
            first["candidate"]["vote_counts"],
            {"pick": {"socket": 1}, "lock": {"socket": 1, "fallback": 1}},
        )
        self.assertIn("Vote counts differ", " ".join(result["gaps"]))
        self.assertIn("unavailable", " ".join(result["gaps"]))
        self.group["lost_taps"]["by"]["vote"]["lost"] = True
        with self.assertRaisesRegex(ValueError, "invalid vote count"):
            self.compare()

    def test_only_matching_group_and_partial_summary_warning(self):
        other = {"device": DEVICE, "screen": "vote", **frames(90, 100)}
        self.live["by"].insert(0, {**self.group, "isolated": False, "screens": [other]})
        self.live["devices"][DEVICE] = self.live["commits"][BASE] = 10
        self.live["screens"] = [{**other, **frames(100, 200)}]
        self.group["at_game_end"] = 3
        got = self.compare()
        self.assertEqual(got["pairs"][0]["estimate"], 0.05)
        field = got["field"]
        self.assertTrue(field["isolated"])
        self.assertEqual(
            (field["summaries"], field["at_game_end"], field["partial"]), (5, 3, 2)
        )
        self.assertIn("partial summaries", " ".join(got["gaps"]))

    def test_no_mixed_device_totals_when_group_is_missing_or_uncertain(self):
        for fields in (
            {"isolated": None},
            {"isolated": False},
            {"renderer": "canvaskit"},
            {"at_game_end": 0},
            {"at_game_end": 6},
            {"screens": []},
        ):
            with (
                self.subTest(fields=fields),
                patch.dict(self.group, fields),
                self.assertRaises(ValueError),
            ):
                self.compare()
        for groups in ([], [self.group, self.group]):
            with (
                patch.dict(self.live, by=groups),
                self.assertRaisesRegex(ValueError, "group"),
            ):
                self.compare()

    def test_group_prefix_cannot_override_conflicting_longer_commits(self):
        self.live["filter"]["commit"] = BASE + "1"
        with self.assertRaisesRegex(ValueError, "baselines"):
            field_ratio.compare(self.live, self.runs, device=DEVICE, base=BASE + "2")
        for index in (0, 3):
            self.runs[index]["runs"][0]["rec"]["field_commit"] = BASE + "2"
        with self.assertRaisesRegex(ValueError, "baselines"):
            self.compare()

    def test_canvaskit_after_a_failed_start_is_its_own_group(self):
        self.live["filter"]["renderer"] = self.group["renderer"] = "canvaskit"
        for run in self.runs:
            run["ran"].update(build="js", own_thread=False)
            run["runs"][0]["rec"]["field_samples"][0]["renderer"] = "canvaskit"
        with self.assertRaisesRegex(ValueError, "fallback evidence"):
            self.compare()
        for run in self.runs:
            run["runs"][0]["rec"]["field_samples"][0]["fallback"] = "wasm_start_failed"
        with self.assertRaisesRegex(ValueError, "group"):
            self.compare()
        self.group["fallback"] = "wasm_start_failed"
        self.assertEqual(self.compare()["field"]["fallback"], "wasm_start_failed")
        self.rec["field_samples"][0]["fallback"] = None
        with self.assertRaisesRegex(ValueError, "fallbacks differ"):
            self.compare()

    def test_invalid_recordings_never_scale_the_field(self):
        for status in ("invalid", "no_data"):
            self.report["bar"]["status"] = status
            with self.assertRaisesRegex(ValueError, "invalid lab recording"):
                self.compare()
        self.report["bar"]["status"] = "partial"
        self.assertEqual(self.compare()["pairs"][0]["base"]["bar_status"], "partial")

    def test_recording_gap(self):
        for key, value in (
            ("field_samples", []),
            ("field_samples_invalid", 1),
            ("field_commit", BASE),
        ):
            with (
                self.subTest(key=key),
                patch.dict(self.rec, {key: value}),
                self.assertRaises(ValueError),
            ):
                self.compare()
        sample = self.rec["field_samples"][0]
        for key, value in (
            ("end", "hidden"),
            ("renderer", "canvaskit"),
            ("frames", {}),
        ):
            with (
                self.subTest(key=key),
                patch.dict(sample, {key: value}),
                self.assertRaises(ValueError),
            ):
                self.compare()
        self.report["bar"]["checks"]["vote_ms"]["measured"] = 0
        with self.assertRaisesRegex(ValueError, "successful vote"):
            self.compare()

    def test_rejects_mixed_conditions_and_duplicate_runs(self):
        self.runs[1]["profile"]["seed"] = 2
        with self.assertRaisesRegex(ValueError, "matching settings"):
            self.compare()
        self.runs[1] = self.runs[2]
        with self.assertRaisesRegex(ValueError, "same recording"):
            self.compare()

    def test_unstamped_runs_leave_the_question_open(self):
        for run in self.runs:
            del run["runs"][0]["rec"]["field_commit"]
        self.assertIn("lacks a stamp", " ".join(self.compare()["gaps"]))

    def test_no_extrapolation_from_a_different_or_empty_baseline(self):
        self.live["filter"]["commit"] = NEW
        with self.assertRaisesRegex(ValueError, "baselines"):
            self.compare()
        self.live["filter"]["commit"] = BASE
        self.live["screens"][0].update(over_50=0, over_100=0)
        with self.assertRaisesRegex(ValueError, "zero baseline"):
            self.compare()
