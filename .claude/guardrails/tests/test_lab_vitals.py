"""Local Chrome measurements are per page and must leave unknowns open."""

import asyncio
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import AsyncMock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
import bar  # noqa: E402
import lab_vitals  # noqa: E402
import report  # noqa: E402


def readings(**overrides):
    return lab_vitals.sanitized(
        {
            "hides": 1,
            "eligible": True,
            "restored": False,
            "inp_ms": 200,
            "lcp_ms": 2500,
            "cls": 0.1,
            "target": "launch",
            **overrides,
        }
    )


class BrowserSample(unittest.TestCase):
    def test_local_only_and_no_arbitrary_js(self):
        with tempfile.TemporaryDirectory() as tmp:
            src = Path(tmp) / "x.js"
            src.write_text("let code = 0;")
            opts = SimpleNamespace(
                vitals_js=str(src),
                app="http://localhost:8123",
                api="http://127.0.0.1:8200",
                analyse="",
            )
            for k in ["app", "api"]:
                remote = SimpleNamespace(**{**vars(opts), k: "https://example.org"})
                with self.assertRaisesRegex(LookupError, "local"):
                    lab_vitals.prepare(remote)
            with self.assertRaisesRegex(LookupError, "Expected official"):
                lab_vitals.prepare(opts)
            src.unlink()
            with self.assertRaisesRegex(LookupError, "Cannot read"):
                lab_vitals.prepare(opts)
            opts.analyse = "saved.json"
            lab_vitals.prepare(opts)
            self.assertFalse(hasattr(opts, "vitals_source"))

    def test_map_pass_and_default_runs_are_untouched(self):
        page = SimpleNamespace(add_init_script=AsyncMock())
        args = SimpleNamespace()
        asyncio.run(lab_vitals.install(page, args, True))
        args.vitals_source = "loaded"
        asyncio.run(lab_vitals.install(page, args, False))
        page.add_init_script.assert_not_awaited()
        asyncio.run(lab_vitals.install(page, args, True))
        page.add_init_script.assert_awaited_once_with("loaded")

    def test_rejects_hidden_duplicate_or_restored_visits_and_bad_values(self):
        for bad in (
            {"hides": 0},
            {"hides": 2},
            {"hides": True},
            {"restored": True},
            {"eligible": False},
            {"cls": -0.1},
            {"inp_ms": True},
            {"lcp_ms": "0"},
            {"cls": float("nan")},
            {"lcp_ms": float("inf")},
        ):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                readings(**bad)

    def test_saves_only_three_values_and_known_sources(self):
        values = readings(entry="discard", target="discard", cls=0, inp_ms=None)
        self.assertEqual(
            values,
            {"version": lab_vitals.VERSION, "lcp_ms": 2500, "cls": 0, "inp_ms": None},
        )
        self.assertNotIn("target", readings(lcp_ms=None))
        self.assertEqual(readings()["target"], "launch")

    def test_no_interaction_does_not_require_inp(self):
        quiet = {"rec": {"lab_vitals": readings(inp_ms=None)}, "moments": [{}]}
        game = {
            "rec": {"lab_vitals": readings()},
            "moments": [{"tap": {"first_ms": 47}}],
        }
        pages = lab_vitals.pages([quiet, game])
        scored = list(lab_vitals.readings({"pages": 2, "lab_vitals_by_page": pages}))
        self.assertEqual(
            [row for row in scored if row[0] == "inp_ms"], [("inp_ms", "page 2", 200)]
        )
        self.assertEqual(len(scored), 5)
        self.assertIn("unmeasured", lab_vitals.describe(pages)[1])

    def test_bar_rechecks_each_navigation_and_records_missing_samples(self):
        drag = {
            "name": "drag",
            "kind": "drag",
            "t0": 0,
            "t1": 200,
            "note": {"lift": 150},
        }
        profile = {"deck_scroll": True, "asked": ["drag"], "lab_vitals": True}
        rec = {
            "frames": [[1, 3, 6]],
            "lt": [],
            "loaf": [],
            "lab_vitals": readings(),
            "owed": {"jobs": [[i * 18, i * 18 + 10] for i in range(10)]},
        }
        saved = report.results(
            {
                "profile": profile,
                "gpu": "test",
                "ran": {"build": "wasm"},
                "runs": [{"moments": [drag], "rec": rec}],
            },
            profile,
        )
        self.assertEqual(saved["bar"]["status"], "pass")
        self.assertIn("LCP 2500 ms (launch)", report.overview(saved))
        page = saved["summary"]["lab_vitals_by_page"][0]
        for key, v in (("cls", 0.1001), ("inp_ms", 201), ("lcp_ms", 2500.1)):
            page["metrics"] = readings(**{key: v})
            rated = bar.evaluate(saved)
            self.assertEqual(rated["status"], "miss")
            self.assertEqual(rated["checks"][key]["misses"], {"page 1": v})
        page["metrics"] = None
        self.assertEqual(bar.evaluate(saved)["status"], "partial")
        saved["summary"]["lab_vitals_by_page"] = []
        self.assertEqual(bar.evaluate(saved)["status"], "partial")
