"""Phone-frame run summaries and replay of a saved game, without a browser."""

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
import report  # noqa: E402

with mock.patch.dict(
    sys.modules,
    {k: mock.MagicMock() for k in ("httpx", "playwright", "playwright.async_api")},
):
    import phone_frames


def page(*moments, **samples):
    rec = {"frames": [], "lt": [], "loaf": [], **samples}
    return {"rec": rec, "moments": list(moments)}


def tap(name, start=0, first=25, final=90, held=70):
    return {
        "name": name,
        "kind": "tap",
        "t0": start,
        "t1": start + 200,
        "tap": {"first_ms": first, "final_ms": final, "held_ms": held},
    }


def recording(*runs, **more):
    return {"gpu": "test", "profile": {}, "runs": runs, **more}


class TapDuration(unittest.TestCase):
    def test_only_whole_milliseconds_below_the_hold_boundary(self):
        parser = phone_frames.options()
        self.assertEqual(parser.parse_args([]).tap_ms, 70)
        for ms in (0, 17, 299):
            self.assertEqual(parser.parse_args(["--tap-ms", str(ms)]).tap_ms, ms)
        for invalid in ("-1", "300", "1.5", "nan"):
            with (
                self.subTest(invalid=invalid),
                contextlib.redirect_stderr(io.StringIO()),
                self.assertRaises(SystemExit) as raised,
            ):
                parser.parse_args(["--tap-ms", invalid])
            self.assertEqual(raised.exception.code, 2)

    def test_only_unspecified_taps_in_the_measured_pass_change(self):
        box = {"x": 10, "y": 20, "w": 100, "h": 40, "label": "vote"}
        for measuring, options, held, expected in (
            (True, {}, {}, 70),  # callers with no tap_ms option
            (True, {"tap_ms": 0}, {}, 0),
            (True, {"tap_ms": 17}, {}, 17),
            (False, {"tap_ms": 0}, {}, 70),
            (True, {"tap_ms": 0}, {"hold": 1.5}, 1500),
            (False, {"tap_ms": 17}, {"hold": 3.5}, 3500),
        ):
            with self.subTest(measuring=measuring, options=options, held=held):
                phone = mock.AsyncMock(
                    film=None,
                    width=390,
                    requests=[],
                    shots=[],
                    sent=[],
                    socket_actions=None,
                )
                phone.find.return_value = box
                phone.now.return_value = 1000
                phone.origin.return_value = 0
                phone.page.evaluate.return_value = [["pointerdown", 1000]]
                boxes = {"vote": box, "_expect": {"vote": {}}}
                run = phone_frames.Run(
                    SimpleNamespace(**options), phone, None, boxes, measuring
                )
                run.quiet = mock.AsyncMock()
                run.record = mock.AsyncMock()
                run._steps = mock.Mock(return_value=[(0.01, 0.1)])
                with mock.patch.object(asyncio, "sleep", mock.AsyncMock()):
                    asyncio.run(run.tap("vote", "vote", [], **held))
                phone.touch.assert_awaited_once_with(60, 40, expected / 1000)
                if measuring:
                    self.assertEqual(run.moments[0]["tap"]["held_ms"], expected)


class Summary(unittest.TestCase):
    def test_event_timing_stays_per_page_and_old_recordings_have_no_reading(self):
        sample = {"observed": 3, "slowest_ms": 240, "over_200_ms": 1}
        empty = {"observed": 0, "slowest_ms": None, "over_200_ms": 0}
        data = recording(
            page(tap("join"), event_timing=sample),
            page(tap("host"), event_timing=empty),
            page(tap("guest")),
        )
        result = report.results(data, {})
        self.assertEqual(
            result["summary"]["event_timing_by_page"], [sample, empty, None]
        )
        text = report.overview(result)
        self.assertIn("below 16 ms", text)
        self.assertIn("3 observed, slowest 240 ms, 1 over 200 ms", text)
        self.assertIn("1 unassigned", text)
        self.assertIn("Page 2 — no qualifying interactions observed", text)
        self.assertIn("Page 3 — unavailable", text)

    def test_slow_events_match_unique_windows_on_their_own_page_only(self):
        timing = {
            "observed": 10,
            "slowest_ms": 304,
            "over_200_ms": 6,
            "slow_events": [
                {"duration_ms": 304, "start_ms": 100},
                {"duration_ms": 240, "start_ms": 300},
                {"duration_ms": 224, "start_ms": 99.99},
                {"duration_ms": 216, "start_ms": 475},
                {"duration_ms": 208, "start_ms": 650},
            ],
        }
        # [100,300) and [300,500) touch. A third window overlaps the second.
        host = page(
            tap("vote", 100), tap("again", 300), tap("third", 450), event_timing=timing
        )
        result = report.results(recording(page(tap("join")), host), {})
        pages = result["summary"]["event_timing_by_page"]
        self.assertEqual(
            pages[1]["slow_events"],
            [
                {"moment": "vote", "offset_ms": 0, "duration_ms": 304},
                {"moment": "again", "offset_ms": 0, "duration_ms": 240},
            ],
        )
        # Before a measurement, ambiguous, at end, and omitted by the observer.
        self.assertEqual(pages[1]["unassigned_over_200"], 4)
        self.assertIn("4 unassigned", report.overview(result))
        self.assertEqual(timing["slow_events"][0]["start_ms"], 100)

    def test_closed_draws_pool_by_sample_and_never_bridge_moments_or_pages(self):
        opening = {
            "name": "cold",
            "t0": 0,
            "t1": 1000,
            "kind": "transition",
            "note": {"first_frame": 300},
            "content_ms": 950,
        }
        host = page(
            opening,
            tap("turn", 1000),
            tap("vote", 1600),
            owed={
                "jobs": [
                    [1, 800],
                    [999, 1001],
                    [1000, 1110],
                    [1100, 1200],
                    [1700, 1801],
                ]
            },
            frames=[[1, 99, 99], [1000, 16, 2], [1001, 9, 23], [1300, 120, 12]],
            compositor_ms=[0, 900, 1000, 1020, 1650, 1660],
            mem=[[20, 100, 0], [1300, 120, 300]],
            after_gc={"heap": {"usedSize": 50, "totalSize": 9000}},
        )
        guest = page(
            tap("guest vote"),
            owed={"jobs": [[i, 2 * i] for i in range(1, 20)]},
            frames=[[1, 50, 1], [2, 2, 51]],
            compositor_ms=[5, 35],
            mem=[[5, 90, 400]],
            after_gc={"heap": {"usedSize": 80}},
        )
        result = report.results(recording(host, guest), {})
        s = result["summary"]
        self.assertEqual(s["opening_content_ms"], [950])
        self.assertEqual(s["drawing_jobs"], 20)
        self.assertEqual((s["drawing_ms_p50"], s["drawing_ms_p95"]), (10, 19))
        self.assertEqual((s["callbacks"], s["over16"], s["over50"]), (4, 3, 1))
        self.assertEqual((s["capture_gaps"], s["capture_gap_ms_p95"]), (3, 30))
        self.assertEqual(s["memory_samples"], 3)
        self.assertEqual(s["js_heap_peak_bytes"], 120)
        self.assertEqual(s["drawing_heap_peak_bytes"], 400)
        self.assertEqual((s["after_gc_pages"], s["js_heap_after_gc_bytes"]), (2, 80))
        self.assertEqual(result["rows"][0]["drawing_ms_p50"], 799)

    def test_feedback_includes_holds_but_last_visual_change_excludes_them(self):
        run = page(
            tap("hold", first=12, final=3000, held=300),
            tap("ready", 300, first=0, final=55),
            tap("vote", 600, first=None, final=90),
        )
        run["moments"][0]["tap"]["answer_ms"] = 3020
        run["moments"][2]["tap"]["answer_ms"] = 124
        result = report.results(recording(run), {})
        s = result["summary"]
        self.assertEqual((s["tap_first_ms_p50"], s["tap_first_ms_p95"]), (0, 12))
        self.assertEqual(
            (s["tap_last_visual_change_ms_p50"], s["tap_last_visual_change_ms_p95"]),
            (55, 90),
        )
        self.assertIn(
            "First visual feedback on the control 0 / 12 ms (2/3)",
            report.overview(result),
        )
        self.assertIn(
            "Mapped answer excluding holds 124 / 124 ms (1/2)",
            report.overview(result),
        )
        self.assertIn(
            "Last substantial visual change excluding holds 55 / 90 ms (2/2)",
            report.overview(result),
        )

    def test_missing_samples_are_null_and_measured_zero_is_zero(self):
        run = page(tap("missing", first=None, final=None), mem=[[0, 0, 0]])
        s = report.results(recording(run), {})["summary"]
        for key in (
            "callbacks",
            "over16",
            "over50",
            "drawing_jobs",
            "drawing_ms_p95",
            "js_heap_after_gc_bytes",
            "drawing_heap_peak_bytes",
            "js_heap_peak_bytes",
            "tap_first_ms_p50",
            "tap_answer_samples",
            "tap_answer_ms_p95",
            "tap_last_visual_change_ms_p95",
            "capture_gap_ms_p95",
        ):
            self.assertIsNone(s[key], key)
        run["rec"]["frames"] = [[0, 1, 1]]
        s = report.results(recording(run), {})["summary"]
        self.assertEqual((s["callbacks"], s["over16"], s["over50"]), (1, 0, 0))

    def test_holds_skip_only_the_last_visual_budget(self):
        run = page(
            tap("hold", first=101, final=1500, held=300),
            tap("press", 300, final=1001),
            frames=[[n, 105, 105] for n in range(10)],
        )
        over = report.results(recording(run), {})["over"]
        self.assertEqual(len(over), 4)
        self.assertIn("hold: worst callback", over[0])
        self.assertIn("10 of 10 callbacks", over[1])
        self.assertIn("hold: first visual feedback", over[2])
        self.assertIn("press: last substantial visual change", over[3])

    def test_table_labels_show_separate_visual_and_reply_times(self):
        vote = tap("vote", final=212)
        vote["tap"].update(answer_ms=143, server_ms=47, action_2xx_ms=124)
        rows = report.results(recording(page(vote)), {})["rows"]
        for text in (report.table(rows), report.markdown(rows)):
            for name in ("callbacks", "answer", "last visual", "reply", "action 2xx"):
                self.assertIn(name, text.splitlines()[0])
            self.assertRegex(text.splitlines()[-1], r"143\D+212\D+47\D+124")
        self.assertEqual(
            len({line.count("|") for line in report.markdown(rows).splitlines()}), 1
        )

    def test_short_window_lists_its_draw_and_caption_before_settling(self):
        transition = {
            "name": "new screen",
            "t0": 0,
            "t1": 900,
            "kind": "transition",
            "answer_ms": 322,
            "content_ms": 858,
        }
        run = page(transition, owed={"jobs": [[25, 260]]})
        rows = report.results(recording(run), {})["rows"]
        for text in (report.table(rows), report.markdown(rows)):
            self.assertIn("draws", text.splitlines()[0])
            self.assertRegex(text.splitlines()[-1], r"1\D+235(?:\.0)?\D+858\D+322")

    def test_diagnostic_rows_survive_but_no_comparison_is_offered(self):
        run = page(tap("a"))
        for data, profile in (
            (recording(run, lost={"at": "b"}), {}),
            (recording(run, gave_up=[{"name": "b"}]), {}),
            (recording(page({**tap("a"), "gave_up": [True]})), {}),
            (recording(run, page()), {}),
            (recording(run), {"asked": ["a", "b"]}),
            (recording(run), {"trace": True}),
            (recording(run), {"slow_at": "a"}),
        ):
            with self.subTest(data=data, profile=profile):
                result = report.results(data, profile)
                self.assertIsNone(result["summary"])
                self.assertIn("diagnostic only", report.overview(result))
                self.assertEqual(result["rows"][0]["name"], "a")


class Replay(unittest.TestCase):
    def test_console_markdown_and_json_survive_replay_with_the_original_profile(self):
        name = "g1 Drunk: 09 Vote for"
        slow = {
            "duration_ms": 208,
            "input_wait_ms": 3,
            "processing_ms": 35,
            "presentation_ms": 170,
        }
        timing = {
            "observed": 2,
            "slowest_ms": 208,
            "over_200_ms": 1,
            "slow_events": [{"start_ms": 71, **slow}],
        }
        run = SimpleNamespace(
            **page(
                tap(name, held=0),
                owed={"jobs": [[20, 33]]},
                event_timing=timing,
                runtime_events={"pageerror": 0, "crash": 0, "console_error": 0},
            ),
            gave_up=[],
            checked={name: 0.01},
            ran=None,
        )
        play = mock.AsyncMock(return_value=([run], "test", None))
        with (
            tempfile.TemporaryDirectory() as folder,
            mock.patch.object(phone_frames, "play", play),
        ):

            def render(name, *args):
                out = Path(folder) / f"{name}.json"
                stdout = io.StringIO()
                with (
                    mock.patch.object(
                        sys, "argv", ["phone_frames", "--out", str(out), *args]
                    ),
                    contextlib.redirect_stdout(stdout),
                    self.assertRaises(SystemExit) as exit_code,
                ):
                    phone_frames.main()
                self.assertEqual(exit_code.exception.code, 0)
                result = json.loads(out.read_text())
                timing_page = result["summary"]["event_timing_by_page"][0]
                self.assertEqual(timing_page["unassigned_over_200"], 0)
                self.assertEqual(
                    timing_page["slow_events"],
                    [{"moment": "g1 Drunk: 09 Vote for", "offset_ms": 71, **slow}],
                )
                for text in (stdout.getvalue(), out.with_suffix(".md").read_text()):
                    self.assertIn("Requested tap duration 0 ms", text)
                    self.assertIn("skwasm round trips 13 / 13 ms (1)", text)
                    self.assertIn("2 observed, slowest 208 ms, 1 over 200 ms", text)
                    self.assertIn(
                        "09 Vote for — 208 ms, longest event started +71 ms", text
                    )
                    self.assertIn(
                        "input wait 3 ms, processing 35 ms, estimated presentation delay 170 ms",
                        text,
                    )
                return result

            fresh = render(
                "live",
                "--api",
                "api",
                "--app",
                "app",
                "--cpu",
                "2",
                "--dpr",
                "1",
                "--tap-ms",
                "0",
                "--moments",
                name,
            )
            again = render("replay", "--analyse", str(Path(folder) / "live.raw.json"))
            self.assertEqual(fresh, again)
            self.assertEqual(again["tap_ms"], 0)
            self.assertEqual((again["cpu"], again["dpr"]), (2, 1))
            self.assertEqual(play.await_count, 2)


if __name__ == "__main__":
    unittest.main()
