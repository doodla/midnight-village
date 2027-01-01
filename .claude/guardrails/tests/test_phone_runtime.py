"""Count only browser runtime events and keep older recordings usable."""

import asyncio
import contextlib
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
import api_link  # noqa: E402
import bar  # noqa: E402
import field_ratio  # noqa: E402
import page_probe  # noqa: E402
import report  # noqa: E402

with mock.patch.dict(
    sys.modules,
    {k: mock.MagicMock() for k in ("httpx", "playwright", "playwright.async_api")},
):
    import phone_frames


def counts(**events):
    return {"pageerror": 0, "crash": 0, "console_error": 0, **events}


def game(*pages):
    runs = []
    for i, events in enumerate(pages):
        rec = {
            "frames": [[n, 3, 5] for n in range(0, 100, 10)],
            "lt": [],
            "loaf": [],
            "owed": {"jobs": [[n, n + 5] for n in range(0, 100, 10)]},
        }
        if events is not None:
            rec["runtime_events"] = events
        moment = {
            "name": f"step {i}",
            "kind": "transition",
            "t0": 0,
            "t1": 250,
            "content_ms": 145,
        }
        runs.append({"moments": [moment], "rec": rec})
    return {
        "gpu": "test",
        "profile": {
            "cpu": 4,
            "dpr": 1.5,
            "width": 390,
            "net": {},
            "expected": [f"step {i}" for i in range(len(pages))],
        },
        "ran": {"build": "wasm", "own_thread": True, "isolated": True},
        "runs": runs,
    }


class Runtime(unittest.TestCase):
    def test_hidden_or_closing_page_still_counts_without_reading_text(self):
        handlers = {}
        page = mock.Mock()
        page.on.side_effect = lambda name, call: handlers.setdefault(name, call)
        probe = page_probe.Page(page, mock.Mock())
        run = SimpleNamespace(
            measuring=True,
            rec={},
            P=probe,
            moments=[],
            args=SimpleNamespace(),
            collect=mock.AsyncMock(),
        )

        class Event:
            type = "error"

            def __str__(self):
                raise AssertionError("Do not stringify an exception")

            @property
            def text(self):
                raise AssertionError("Do not inspect message contents")

        def close():
            handlers["pageerror"](Event())
            handlers["pageerror"](Event())
            handlers["crash"](page)
            handlers["console"](Event())
            handlers["console"](SimpleNamespace(type="warning"))

        ctx = SimpleNamespace(close=mock.AsyncMock(side_effect=close))
        asyncio.run(phone_frames.leg(run, ctx, asyncio.sleep(0)))
        self.assertEqual(
            run.rec, {"runtime_events": counts(pageerror=2, crash=1, console_error=1)}
        )
        handlers["pageerror"](Event())
        self.assertEqual(probe.runtime["pageerror"], 3)
        self.assertEqual(run.rec["runtime_events"]["pageerror"], 2)

    def test_map_rejects_uncaught_without_disclosing_exception(self):
        run = SimpleNamespace(
            measuring=False,
            rec={},
            P=SimpleNamespace(runtime=counts(pageerror=1)),
            moments=[],
            args=SimpleNamespace(),
            collect=mock.AsyncMock(),
        )
        ctx = SimpleNamespace(close=mock.AsyncMock())
        with self.assertRaisesRegex(RuntimeError, "1 uncaught"):
            asyncio.run(phone_frames.leg(run, ctx, asyncio.sleep(0)))

    def test_old_runs_do_not_claim_zero_and_console_errors_are_diagnostic(self):
        old = game(None)
        before = report.results(old, old["profile"])
        self.assertEqual(before["bar"]["status"], "pass")
        self.assertNotIn("runtime_by_page", before)
        self.assertIn("unobserved", report.overview(before))
        fresh = game(counts(), counts(console_error=3))
        after = report.results(fresh, fresh["profile"])
        self.assertEqual(after["bar"]["status"], "pass")
        self.assertIn("3 console errors", report.overview(after))
        self.assertEqual(after["runtime_by_page"], [counts(), counts(console_error=3)])

    def test_runtime_failure_invalidates_even_a_complete_or_lost_run(self):
        for bad in (counts(pageerror=1), counts(crash=1)):
            raw = game(counts(), bad)
            raw["profile"].update(field_samples=True, games=1)
            for lost in (False, True):
                if lost:
                    raw["lost"] = {"at": "step 1"}
                result = report.results(raw, raw["profile"])
                self.assertIsNone(result["summary"])
                self.assertEqual(result["bar"]["status"], "invalid")
                self.assertIn("uncaught", result["summary_unavailable"])
                with self.assertRaisesRegex(ValueError, "uncaught"):
                    field_ratio.lab(raw, "vote", 50, "skwasm", "abc", True)

    def test_incomplete_or_invalid_new_counts_are_never_treated_as_zero(self):
        for bad in (
            None,
            {},
            counts(pageerror=False),
            counts(crash=-1),
            counts(console_error=1.2),
            counts(text="sensitive"),
        ):
            raw = game(counts(), bad)
            after = report.results(raw, raw["profile"])
            self.assertEqual(after["bar"]["status"], "invalid")
            self.assertIsNone(after["summary"])
            self.assertNotIn("sensitive", json.dumps(after))
            after.update(rows=[], runtime_by_page=[bad])
            self.assertEqual(bar.evaluate(after)["status"], "invalid")
        good = game(counts(), counts())
        result = report.results(good, good["profile"])
        result["runtime_by_page"].pop()
        self.assertEqual(bar.evaluate(result)["status"], "invalid")
        result["runtime_by_page"].append(counts(pageerror=1))
        self.assertEqual(bar.evaluate(result)["status"], "invalid")

    def test_removing_every_counter_cannot_turn_a_new_recording_into_an_old_one(self):
        for linked in (False, True):
            raw = game(counts())
            if linked:
                raw["profile"].update(api_link=api_link.MODE, net=api_link.LIMITS)
                raw["link_counters"] = {
                    "app": 1,
                    "api": 1,
                    "blocked": 0,
                    "faults": 0,
                    "up": {"bytes": 10, "min_us": 75000},
                    "down": {"bytes": 10, "min_us": 75000},
                }
            else:
                raw["profile"]["runtime_counts"] = True
            result = report.results(raw, raw["profile"])
            self.assertEqual(result["bar"]["status"], "pass")
            del result["runtime_by_page"]
            self.assertEqual(bar.evaluate(result)["status"], "invalid")
            del raw["runs"][0]["rec"]["runtime_events"]
            replay = report.results(raw, raw["profile"])
            self.assertIsNone(replay["summary"])
            self.assertEqual(replay["bar"]["status"], "invalid")
            self.assertIn("incomplete", replay["bar"]["runtime"])

    def test_offline_analysis_keeps_the_diagnostics_but_fails(self):
        raw = game(counts(pageerror=1))
        with tempfile.TemporaryDirectory() as folder:
            source, out = Path(folder) / "raw.json", Path(folder) / "result.json"
            source.write_text(json.dumps(raw))
            args = ["phone_frames", "--analyse", str(source), "--out", str(out)]
            with (
                mock.patch.object(sys, "argv", args),
                contextlib.redirect_stdout(io.StringIO()),
                self.assertRaises(SystemExit) as raised,
            ):
                phone_frames.main()
            self.assertEqual(raised.exception.code, 2)
            self.assertIn("1 uncaught", out.with_suffix(".md").read_text())
            self.assertEqual(json.loads(out.read_text())["bar"]["status"], "invalid")
