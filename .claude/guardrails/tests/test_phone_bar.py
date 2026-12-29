"""Absolute lab targets from saved phone-frames readings, without a browser."""

import contextlib
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
import api_link  # noqa: E402
import bar  # noqa: E402
import report  # noqa: E402

VOTE = "guest Troublemaker: 09 Vote for"


def vote(**changes):
    return {
        "name": VOTE,
        "kind": "tap",
        "frames": 10,
        "over16": 1,
        "worst_ms": 100,
        "drawing_jobs": 10,
        "drawing_ms_max": 25,
        "drawing_ms_p95": 1000 / 60,
        "tap": {
            "held_ms": 70,
            "first_ms": 100,
            "final_ms": 1000,
            "answer_ms": 1000,
            "count_checked": True,
            "stored_checked": True,
            "completed_draw_start_ms": 115,
            "actions": [
                {
                    "kind": "vote",
                    "lock": True,
                    "status": 200,
                    "sent_ms": 12,
                    "reply_ms": 42,
                }
            ],
            **changes,
        },
    }


def result(*rows, **changes):
    return {
        "rows": list(rows),
        "checked": {VOTE: 0.0},
        "expected": [row["name"] for row in rows],
        "profile_recorded": True,
        "ran": {"build": "wasm", "own_thread": True},
        "summary": {"moments": len(rows)},
        **changes,
    }


class AbsoluteTargets(unittest.TestCase):
    def test_pending_draft_needs_separate_proof(self):
        draft: dict = {**vote(stored_checked=False), "name": "guest: 09 pick Bea"}
        data = result(draft, checked={draft["name"]: 0.0})
        self.assertIn("draft vote", bar.evaluate(data)["reason"])
        draft["tap"]["stored_checked"] = True
        self.assertEqual(bar.evaluate(data)["status"], "pass")

    def test_a_correct_looking_count_alone_cannot_identify_a_stored_vote(self):
        for value in (False, None, 1):
            row = vote(stored_checked=value)
            if value is None:
                del row["tap"]["stored_checked"]
            score = bar.evaluate(result(row))
            self.assertEqual(score["status"], "partial")
            checks = score["checks"]
            self.assertEqual(checks["tap_answer_ms"]["measured"], 1)
            self.assertEqual(checks["vote_ms"]["measured"], 0)
            self.assertIn("stored", checks["vote_ms"]["missing"][VOTE])

    def test_limits_are_inclusive_and_zero_is_evidence(self):
        rated = bar.evaluate(result(vote()))
        self.assertEqual(rated["status"], "pass")
        for key in ("tap_first_ms", "vote_ms", "drawing_ms_p95", "over16_share"):
            c = rated["checks"][key]
            self.assertEqual(c["worst"], c["limit"])
            self.assertEqual((c["measured"], c["eligible"]), (1, 1))
        zero = bar.evaluate(result(vote(first_ms=0)))
        self.assertEqual(zero["checks"]["tap_first_ms"]["worst"], 0)

    def test_a_single_miss_is_not_hidden_in_pooled_samples(self):
        slow = {**vote(first_ms=101), "name": "g2 Seer: 09 Vote for"}
        rated = bar.evaluate(result(vote(), slow, checked={VOTE: 0, slow["name"]: 0}))
        self.assertEqual(rated["status"], "miss")
        self.assertEqual(rated["checks"]["tap_first_ms"]["misses"], {slow["name"]: 101})
        self.assertIn(slow["name"], bar.render(rated))

    def test_vote_requires_a_successful_vote_and_a_new_checked_answer(self):
        for change, checked in (
            ({"answer_ms": None}, {VOTE: 0}),
            ({}, {}),
            ({}, {VOTE: 0.1}),
            ({"actions": []}, {VOTE: 0}),
            (
                {
                    "actions": [
                        {"kind": "ready", "status": 200, "sent_ms": 2, "reply_ms": 8}
                    ]
                },
                {VOTE: 0},
            ),
            (
                {
                    "actions": [
                        {"kind": "vote", "status": 503, "sent_ms": 2, "reply_ms": 8}
                    ]
                },
                {VOTE: 0},
            ),
        ):
            with self.subTest(change=change, checked=checked):
                row = vote(action_2xx_ms=7, server_ms=6, **change)
                rated = bar.evaluate(result(row, checked=checked))
                self.assertEqual(rated["status"], "partial")
                c = rated["checks"]["vote_ms"]
                self.assertEqual((c["measured"], c["eligible"]), (0, 1))
                self.assertIn(VOTE, c["missing"])
                self.assertIn(VOTE, bar.render(rated))

    def test_confirmation_waits_for_the_later_of_success_and_the_picture(self):
        row = vote(answer_ms=250)
        actions = row["tap"]["actions"]
        actions[0]["status"] = 503
        actions.append(
            {
                "kind": "vote",
                "lock": True,
                "transport": "http",
                "status": 204,
                "sent_ms": 61,
                "reply_ms": 1001,
            }
        )
        rated = bar.evaluate(result(row))
        self.assertEqual(rated["checks"]["vote_ms"]["misses"], {VOTE: 1001})
        actions[-1]["reply_ms"] = 140
        rated = bar.evaluate(result(row))
        self.assertEqual(rated["checks"]["vote_ms"]["worst"], 250)
        self.assertEqual(rated["status"], "pass")

    def test_a_pick_or_unmarked_vote_cannot_satisfy_the_lock(self):
        for flag in ({}, {"lock": False}, {"lock": None}, {"lock": 1}):
            with self.subTest(flag=flag):
                row = vote()
                action = row["tap"]["actions"][0]
                del action["lock"]
                action.update(flag)
                rated = bar.evaluate(result(row))
                self.assertIn(VOTE, rated["checks"]["vote_ms"]["missing"])

    def test_rejected_send_cannot_explain_a_count_before_the_retry(self):
        for kind, name in (("vote", VOTE), ("ready", "g1 Seer: 04 Ready")):
            for status in (True, None, "200", 102, 301, 400, 403, 409, 429):
                with self.subTest(kind=kind, status=status):
                    row = vote(answer_ms=100, completed_draw_start_ms=50)
                    row["name"] = name
                    tap = row["tap"]
                    first = tap["actions"][0]
                    first.update(kind=kind, status=status)
                    tap["actions"].append(
                        dict(first, sent_ms=210, reply_ms=260, status=200)
                    )
                    data = result(row, checked={name: 0})
                    key = f"{kind}_ms"
                    check = bar.evaluate(data)["checks"][key]
                    self.assertEqual(check["measured"], 0)
                    self.assertIn("before send", check["missing"][name])
                    # A later picture can still come from an earlier draw.
                    tap["answer_ms"] = 250
                    check = bar.evaluate(data)["checks"][key]
                    self.assertIn("no completed draw", check["missing"][name])
                    tap["completed_draw_start_ms"] = 211
                    self.assertEqual(bar.evaluate(data)["checks"][key]["worst"], 260)

    def test_lost_reply_can_explain_a_push_before_successful_replay(self):
        for status in (None, 503):
            with self.subTest(status=status):
                row = vote(answer_ms=100, completed_draw_start_ms=50)
                actions = row["tap"]["actions"]
                actions[0].update(status=status, reply_ms=42 if status else None)
                # Still need a successful reply, even with a matching count.
                check = bar.evaluate(result(row))["checks"]["vote_ms"]
                self.assertEqual(check["measured"], 0)
                actions.append(dict(actions[0], sent_ms=210, reply_ms=260, status=200))
                check = bar.evaluate(result(row))["checks"]["vote_ms"]
                self.assertEqual(check["worst"], 260)

    def test_a_linked_push_cannot_beat_propagation_even_if_it_beats_the_reply(self):
        for kind, name in (("vote", VOTE), ("ready", "g1 Seer: 04 Ready")):
            row = vote(answer_ms=114, completed_draw_start_ms=50)
            row["name"] = name
            tap = row["tap"]
            first = tap["actions"][0]
            first.update(
                kind=kind,
                transport="websocket",
                sent_ms=40,
                reply_ms=200,
                round_trip_ms=160,
            )
            data = result(
                row,
                checked={name: 0},
                api_link=api_link.MODE,
                net=api_link.LIMITS,
                link_counters={
                    "app": 1,
                    "api": 1,
                    "blocked": 0,
                    "faults": 0,
                    "up": {"bytes": 10, "min_us": 75000},
                    "down": {"bytes": 10, "min_us": 75000},
                },
                runtime_by_page=[{"pageerror": 0, "crash": 0, "console_error": 0}],
                summary={"pages": 1, "moments": 1},
            )
            key = f"{kind}_ms"
            early = bar.evaluate(data)
            self.assertEqual(early["status"], "partial")
            self.assertIn("controlled link", early["checks"][key]["missing"][name])
            tap["answer_ms"] = 195
            self.assertIn(
                "no completed draw", bar.evaluate(data)["checks"][key]["missing"][name]
            )
            tap["completed_draw_start_ms"] = 189
            self.assertEqual(bar.evaluate(data)["status"], "pass")
            tap["actions"].append(
                dict(first, transport="http", sent_ms=240, reply_ms=400)
            )
            first.update(status=None, reply_ms=None, round_trip_ms=None)
            self.assertEqual(bar.evaluate(data)["checks"][key]["worst"], 400)

    def test_a_draw_begun_before_send_or_after_the_match_cannot_confirm_a_count(self):
        for start in (None, 11, 220):
            row = vote(answer_ms=200, completed_draw_start_ms=start)
            rated = bar.evaluate(result(row))
            self.assertIn(VOTE, rated["checks"]["vote_ms"]["missing"])
        plain = result(vote(answer_ms=200, completed_draw_start_ms=None))
        plain["ran"] = {"build": "js", "own_thread": False}
        self.assertEqual(bar.evaluate(plain)["checks"]["vote_ms"]["worst"], 200)
        plain["rows"][0]["tap"]["answer_ms"] = 8
        self.assertIn(VOTE, bar.evaluate(plain)["checks"]["vote_ms"]["missing"])

    def test_both_ready_buttons_need_the_count_and_a_successful_ready(self):
        for suffix in ("04 Ready", "08 Ready to vote"):
            name = "g1 Seer: " + suffix
            row = vote(answer_ms=310)
            row["name"] = name
            data = result(row, checked={name: 0})
            self.assertIn(name, bar.evaluate(data)["checks"]["ready_ms"]["missing"])
            row["tap"]["actions"][0].update(kind="ready", reply_ms=360)
            self.assertEqual(bar.evaluate(data)["checks"]["ready_ms"]["worst"], 360)
            row["tap"]["stored_checked"] = False
            self.assertIn(name, bar.evaluate(data)["checks"]["ready_ms"]["missing"])
            row["tap"]["stored_checked"] = True
            del row["tap"]["count_checked"]
            checks = bar.evaluate(data)["checks"]
            self.assertIn(name, checks["ready_ms"]["missing"])
            self.assertIn(name, checks["tap_answer_ms"]["missing"])

    def test_holds_disappearances_and_missing_answer_pictures(self):
        hold = {**vote(held_ms=300, final_ms=4000), "name": "04 hold the card"}
        remove = {**vote(answer_ms=None), "name": "03 take it out"}
        action = {**vote(answer_ms=None), "name": "Edit -> 03 set-up"}
        rated = bar.evaluate(result(hold, remove, action))
        checks = rated["checks"]
        self.assertEqual(checks["tap_first_ms"]["measured"], 3)
        self.assertEqual(checks["tap_final_ms"]["measured"], 2)
        self.assertEqual(checks["tap_answer_ms"]["eligible"], 1)
        self.assertIn(action["name"], checks["tap_answer_ms"]["missing"])
        self.assertEqual(rated["status"], "partial")

    def test_screen_change_alone_cannot_prove_a_required_caption_arrived(self):
        name = "guest: the host plays again -> 02"
        row = {
            **vote(),
            "name": name,
            "kind": "transition",
            "content_ms": 350,
            "answer_expected": True,
        }
        for checked in ({}, {name: 0.1}):
            rated = bar.evaluate(result(row, checked=checked))
            self.assertEqual(rated["status"], "partial")
            self.assertIn(name, rated["checks"]["content_ms"]["missing"])
        data = result(row, checked={name: 0.001})
        missing = bar.evaluate(data)
        self.assertIn(name, missing["checks"]["transition_answer_ms"]["missing"])
        row["answer_ms"] = 185
        matched = bar.evaluate(data)
        self.assertEqual(matched["checks"]["transition_answer_ms"]["worst"], 185)
        self.assertEqual(matched["checks"]["content_ms"]["worst"], 350)
        self.assertEqual(matched["status"], "pass")

    def test_opening_is_identified_by_evidence_not_by_name(self):
        transition = {
            **vote(),
            "name": "first change",
            "kind": "transition",
            "content_ms": 1501,
        }
        cold = {
            **transition,
            "name": "cold",
            "note": {"first_frame": 42},
            "content_ms": 4000,
        }
        rest = {
            "name": "idle",
            "kind": "screen",
            "frames": 0,
            "seconds": 2,
            "longtask_ms": 201,
        }
        rated = bar.evaluate(result(transition, cold, rest))
        checks = rated["checks"]
        self.assertEqual(checks["content_ms"]["misses"], {"first change": 1501})
        self.assertEqual(checks["first_content_ms"]["worst"], 4000)
        self.assertEqual(checks["rest_longtask_ms_per_s"]["misses"], {"idle": 100.5})
        self.assertEqual(checks["drawing_ms_p95"]["eligible"], 1)
        self.assertEqual(checks["worst_frame_ms"]["eligible"], 2)

    def test_a_still_scene_is_free_but_a_single_draw_can_stall(self):
        rest = {
            "name": "night",
            "kind": "screen",
            "frames": 0,
            "seconds": 3,
            "longtask_ms": 0,
        }
        rated = bar.evaluate(result(vote(), rest))
        self.assertEqual(rated["status"], "pass")
        self.assertEqual(rated["checks"]["drawing_ms_max"]["eligible"], 1)
        for jobs in (1, 9, 12):
            rest.update(drawing_jobs=jobs, drawing_ms_max=100)
            self.assertEqual(bar.evaluate(result(vote(), rest))["status"], "pass")
            rest["drawing_ms_max"] = 100.004
            rated = bar.evaluate(result(vote(), rest))
            self.assertIn("100.004 ms", bar.render(rated))
            self.assertEqual(rated["status"], "miss")
            self.assertEqual(
                rated["checks"]["drawing_ms_max"]["misses"], {"night": 100.004}
            )
            self.assertEqual(rated["checks"]["drawing_ms_p95"]["eligible"], 1)

    def test_a_fast_p95_cannot_hide_a_single_slow_draw(self):
        row = vote()
        jobs = [[i * 16, i * 16 + 12] for i in range(20)] + [[330, 430.004]]
        row.update(report.drawing({"owed": {"jobs": jobs}}, 0, 450))
        saved = json.loads(json.dumps(result(row)))
        checks = bar.evaluate(saved)["checks"]
        self.assertEqual(checks["drawing_ms_p95"]["worst"], 12)
        self.assertGreater(checks["drawing_ms_max"]["misses"][VOTE], 100)
        for invalid in (None, -1, float("nan"), float("inf"), False):
            row["drawing_ms_max"] = invalid
            self.assertEqual(bar.evaluate(result(row))["status"], "partial")

    def test_check_sparse_taps_but_exclude_opening(self):
        row = {**vote(), "drawing_jobs": 1, "drawing_ms_max": 500}
        checks = bar.evaluate(result(row))["checks"]
        self.assertEqual(checks["drawing_ms_max"]["misses"], {VOTE: 500})
        row.update(
            kind="transition", name="open", note={"first_frame": 10}, content_ms=500
        )
        self.assertEqual(bar.evaluate(result(vote(), row))["status"], "pass")

    def test_short_taps_do_not_disqualify_a_run_but_sparse_drags_do(self):
        short = {
            **vote(),
            "name": "short",
            "kind": "transition",
            "content_ms": 95,
            "drawing_jobs": 2,
        }
        rated = bar.evaluate(result(vote(), short))
        draws = rated["checks"]["drawing_ms_p95"]
        self.assertEqual(draws["sparse"], {"short": 2})
        self.assertEqual((draws["measured"], draws["eligible"]), (1, 1))
        self.assertEqual(rated["status"], "pass")
        drag = {**short, "kind": "drag"}
        rated = bar.evaluate(result(drag, deck_scroll=True, asked=["short"]))
        self.assertEqual(rated["status"], "partial")
        self.assertIn("only 2 completed draws", bar.render(rated))
        drag.update(drawing_jobs=10, drawing_ms_p95=16.67)
        self.assertEqual(bar.evaluate(result(drag, deck_scroll=True))["status"], "miss")

    def test_lost_incomplete_unknown_and_diagnostic_runs_cannot_pass(self):
        self.assertEqual(bar.evaluate(result())["status"], "no_data")
        self.assertEqual(
            bar.evaluate(result(vote(), asked=[VOTE]))["status"], "partial"
        )
        for override in (
            {"lost": {"at": "deal"}},
            {"gave_up": [{"name": VOTE}]},
            {"expected": [VOTE, "missing"]},
            {"expected": [VOTE, VOTE]},
            {"summary": {"moments": 2}},
            {"summary": None},
            {"profile_recorded": False},
            {"ran": None},
            {"trace": True},
            {"slow_at": "vote"},
        ):
            with self.subTest(override=override):
                self.assertEqual(
                    bar.evaluate(result(vote(), **override))["status"], "invalid"
                )

    def test_no_callbacks_on_a_tap_and_no_evidence_at_all(self):
        missing = {**vote(), "frames": 0, "worst_ms": 0}
        good = {**vote(), "name": "g2 Seer: 09 Vote for"}
        rated = bar.evaluate(result(missing, good, checked={VOTE: 0, good["name"]: 0}))
        self.assertEqual(rated["status"], "partial")
        self.assertIn(VOTE, rated["checks"]["worst_frame_ms"]["missing"])
        empty = bar.evaluate(result({"kind": "tap", "name": VOTE}))
        self.assertEqual(empty["status"], "no_data")
        self.assertIn("no sustained answer match", bar.render(empty))


class ReportAndReplay(unittest.TestCase):
    def test_only_finished_draws_can_put_a_changed_count_on_screen(self):
        row = vote(answer_ms=200)
        # The action was sent at +12. The second job has started, but
        # its bitmap cannot be on screen at +200.
        row["tap"].pop("completed_draw_start_ms")
        row["tap"]["draw_before_answer_ms"] = 100
        self.assertIn(VOTE, bar.evaluate(result(row))["checks"]["vote_ms"]["missing"])
        moment = {**row, "t0": 100, "t1": 500}
        jobs = [[111, 140], [160, 301]]
        rec = {"frames": [], "lt": [], "loaf": [], "owed": {"jobs": jobs}}

        def check():
            [measured] = report.measure(rec, [moment])
            return bar.evaluate(result(measured))["checks"]["vote_ms"]

        self.assertIn(VOTE, check()["missing"])
        jobs.insert(1, [112, 155])
        self.assertEqual(check()["worst"], 200)
        jobs[1] = [112, 300]
        self.assertEqual(check()["worst"], 200)
        jobs[1][1] += 1
        self.assertIn(VOTE, check()["missing"])

    def test_measurement_and_offline_review_use_the_same_unrounded_drawing_gate(self):
        # Both crossing jobs stay out, the draw after release counts.
        jobs = [
            [-5.0, 300.0],
            *[[n * 20.0, n * 20.0 + 16.66] for n in range(10)],
            [190.0, 200.0],
        ]
        rec = {"frames": [[1, 3, 6]], "lt": [], "loaf": [], "owed": {"jobs": jobs}}
        drag = {
            "name": "drag",
            "kind": "drag",
            "t0": 0,
            "t1": 200,
            "note": {"lift": 150},
        }
        profile = {"deck_scroll": True, "asked": ["drag"]}
        data = {
            "profile": profile,
            "gpu": "test",
            "ran": {"build": "wasm"},
            "runs": [{"moments": [drag], "rec": rec}],
        }
        saved = report.results(data, profile)
        self.assertEqual(next(iter(saved)), "bar")
        self.assertEqual(saved["bar"]["status"], "pass")
        self.assertTrue(report.overview(saved).startswith(bar.render(saved["bar"])))
        jobs[-2][1] += 0.01
        saved = report.results(data, profile)
        self.assertEqual(saved["bar"]["status"], "miss")
        self.assertEqual(saved["bar"], bar.evaluate(json.loads(json.dumps(saved))))
        self.assertEqual(len(saved["over"]), 1)

    def test_cli_recomputes_scores_and_rejects_partial_or_wrong_files(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "report.json"
            for data, code in (
                (result(vote()), 0),
                (result(vote(first_ms=101), bar={"status": "pass"}, budgets={}), 1),
                (result(vote(answer_ms=None)), 1),
                (result(vote(), trace=True), 2),
                ({"runs": []}, 2),
            ):
                path.write_text(json.dumps(data))
                output = io.StringIO()
                with contextlib.redirect_stdout(output):
                    self.assertEqual(bar.main([str(path)]), code)
                self.assertIn("Chrome lab targets", output.getvalue())


if __name__ == "__main__":
    unittest.main()
