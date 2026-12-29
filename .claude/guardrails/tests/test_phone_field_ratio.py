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
        self.live: dict[str, Any] = {
            "filter": {"commit": BASE, "renderer": "skwasm"},
            "commits": {BASE: 5},
            "devices": {DEVICE: 5},
            "screens": [{"device": DEVICE, "screen": "vote", **frames(10, 100)}],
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
            "bar": {"checks": {"vote_ms": {"measured": 1, "missing": {}}}},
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
