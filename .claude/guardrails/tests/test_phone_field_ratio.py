"""Matched frame-rate scenarios and their limits."""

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


def page(slow, total, stamp):
    return {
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
        }
    }


def game(slow, total, stamp):
    return {
        "gpu": "same",
        "ran": {"build": "wasm", "isolated": True, "own_thread": True},
        "profile": {"games": 1, "field_samples": True, "seed": 1},
        "runs": [page(slow, total, stamp)],
    }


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

    def test_rates_and_both_orders_with_no_pooling_or_claim_of_improvement(self):
        result = self.compare()
        a, b = result["pairs"]
        self.assertEqual((a["estimate"], b["estimate"]), (0.05, 0.12))
        self.assertEqual(a["candidate"]["slow"], 5)
        self.assertIn("direction", " ".join(result["gaps"]))
        self.assertAlmostEqual(self.compare(100)["pairs"][0]["estimate"], 0.02)

    def test_all_games_contribute_by_frame_count(self):
        for run in self.runs:
            run["profile"]["games"] = 2
            stamp = run["runs"][0]["rec"]["field_commit"]
            run["runs"].append(page(2, 32, stamp))
        self.report["bar"]["checks"]["vote_ms"]["measured"] = 2
        self.assertEqual(self.compare()["pairs"][0]["base"]["share"], 6 / 40)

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
        self.live["screens"][0]["over_50"] = 0
        with self.assertRaisesRegex(ValueError, "zero baseline"):
            self.compare()
