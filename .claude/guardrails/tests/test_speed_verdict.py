"""`just speed-verdict` and phone-frames' step checks, without a browser.

The verdict rule (tool/phone_frames/verdict.py) on fixed numbers, among them the rows
that fooled people: the noisy set-up row (about ±300 ms) and the pairs of press-1's
pull request (#207); the owner's sentence; the moments named by the script itself
(script.py); and the measured pass's checks (checks.py, moments.py), driven through a
fake page: a hold that showed nothing, a tap the page never got, a step that sent
nothing or ended elsewhere are lost (loud), never numbers.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import asyncio
import base64
import contextlib
import importlib.util
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
FRAMES = ROOT / "tool" / "phone_frames"
sys.path.insert(0, str(FRAMES))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import app_server  # noqa: E402
import checks  # noqa: E402
import moments  # noqa: E402
import page_probe  # noqa: E402
import script  # noqa: E402
import speed_verdict  # noqa: E402
import verdict  # noqa: E402
from waits import BOUND, until  # noqa: E402

PILLOW = importlib.util.find_spec("PIL") is not None


class TheRule(unittest.TestCase):
    def test_the_noisy_setup_row_interleaved_is_level(self):
        # "Edit -> 03 set-up" in the four lab runs (3009 to 3383 ms for the same code).
        got = verdict.judge([3383, 3009], [3335, 3021])
        self.assertEqual(got["verdict"], "level")

    def test_a_drift_between_sessions_is_not_a_difference_once_interleaved(self):
        # The same four numbers, run as two sessions (A A, then B B), look separated;
        # interleaved (A B A B) they overlap. The tool interleaves; the rule sees that.
        self.assertEqual(
            verdict.judge([3009, 3021, 3383], [3335, 3050, 3020])["verdict"], "level"
        )

    def test_press_1_card_hold_is_better(self):
        got = verdict.judge([1315, 1187], [701, 668])
        self.assertEqual(got["verdict"], "better")
        self.assertEqual(got["gap_ms"], -566)
        self.assertEqual(
            got["base"],
            {"median": 1251, "min": 1187, "max": 1315, "runs": [1315, 1187]},
        )

    def test_press_1_night_pick_is_level_inside_its_own_spread(self):
        # Reported in #207 as "slightly worse, cause not proven".
        got = verdict.judge([830, 837], [872, 953])
        self.assertEqual(got["verdict"], "level")
        self.assertIn("inside the runs' own spread", got["why"])

    def test_one_slow_run_does_not_make_a_verdict(self):
        # "g3 Villager: 08 hold My night": one run of four was 260 ms off.
        got = verdict.judge([880, 905, 624], [600, 610, 590])
        self.assertEqual(got["verdict"], "level")

    def test_a_gap_under_the_floor_is_level_however_steady(self):
        got = verdict.judge([500, 502, 501], [520, 521, 522])
        self.assertEqual(got["verdict"], "level")
        self.assertIn("under the floor", got["why"])

    def test_a_clear_slowdown_is_worse(self):
        got = verdict.judge([500, 510, 505], [640, 650, 655])
        self.assertEqual(got["verdict"], "worse")
        self.assertEqual(got["gap_ms"], 145)

    def test_overlapping_runs_are_level(self):
        self.assertEqual(
            verdict.judge([500, 700, 600], [550, 650, 800])["verdict"], "level"
        )

    def test_one_run_a_side_is_no_verdict(self):
        with self.assertRaises(ValueError):
            verdict.judge([500], [400])


def run(values, lost=None, failed=None):
    return {"values": values, "lost": lost, "failed": failed}


HOLD = "g1 Drunk: 04 hold the card"
READY = "g1 Drunk: 04 Ready"
MOMENTS = [
    {"name": HOLD, "kind": "tap", "plain": "holding your card"},
    {"name": READY, "kind": "tap", "plain": "Ready on your card"},
]


class Comparing(unittest.TestCase):
    def test_a_lost_run_makes_its_moments_not_measured_with_the_reason(self):
        base = [run({HOLD: 1300, READY: 700}), run({HOLD: 1200, READY: 720})]
        lost = {"at": HOLD, "why": "nothing showed while it was held (1.6 s)"}
        head = [run({HOLD: 700, READY: 450}), run({}, lost=lost)]
        rows = verdict.compare(MOMENTS, base, head, 2)
        self.assertEqual([r["verdict"] for r in rows], ["not measured", "not measured"])
        self.assertIn("head: 1 of 2 runs measured it", rows[0]["why"])
        self.assertIn(
            "lost at 'g1 Drunk: 04 hold the card': nothing showed", rows[1]["why"]
        )

    def test_the_sentence_says_what_changed_and_that_the_rest_is_level(self):
        base = [run({HOLD: 1300, READY: 700}), run({HOLD: 1200, READY: 720})]
        head = [run({HOLD: 700, READY: 710}), run({HOLD: 690, READY: 705})]
        rows = verdict.compare(MOMENTS, base, head, 2)
        self.assertEqual(
            verdict.sentence(rows),
            "Holding your card answers about 0.6 s sooner; everything else is level.",
        )

    def test_the_sentence_when_nothing_moved(self):
        base = [run({HOLD: 1300, READY: 700}), run({HOLD: 1200, READY: 720})]
        rows = verdict.compare(MOMENTS, base, base, 2)
        self.assertEqual(
            verdict.sentence(rows),
            "No measurable difference: everything measured is level.",
        )

    def test_the_table_shows_median_and_range_per_side_and_the_rule_is_printed(self):
        base = [run({HOLD: 1300, READY: 700}), run({HOLD: 1200, READY: 720})]
        head = [run({HOLD: 700, READY: 710}), run({HOLD: 690, READY: 705})]
        text = verdict.table(verdict.compare(MOMENTS, base, head, 2), "main", "branch")
        self.assertIn("1250 (1200-1300)", text)
        self.assertIn("better", text)
        self.assertIn("by more than either side's own spread", verdict.RULE)


# Flutter 3.50 against main, 4 runs a side: head's median higher on every moment.
PAIRS = [
    (678, 888),
    (1770, 2189),
    (9940, 10774),
    (500, 597),
    (1000, 1100),
    (2000, 2200),
    (800, 870),
    (1200, 1300),
    (3000, 3150),
    (700, 780),
    (900, 1000),
    (1500, 1600),
    (4000, 4300),
    (600, 650),
    (1100, 1220),
    (2500, 2750),
]
ROLE = 3


def wide(ms):
    return [round(ms * 0.8), ms - 30, ms + 30, round(ms * 1.3)]


def across_runs(pairs, unmeasured=False):
    moments, base, head = [], [], []
    for i, (b, h) in enumerate(pairs):
        plain = "adding a role" if i == ROLE else f"moment {i}"
        moments.append({"name": f"m{i}", "kind": "tap", "plain": plain})
        tight = i == ROLE and b < h
        base.append([490, 495, 505, 510] if tight else wide(b))
        head.append([590, 594, 600, 605] if tight else wide(h))
    if unmeasured:
        moments.append({"name": "lost", "kind": "tap", "plain": "lost"})
    runs = [
        (
            run({m["name"]: base[i][k] for i, m in enumerate(moments[: len(pairs)])}),
            run({m["name"]: head[i][k] for i, m in enumerate(moments[: len(pairs)])}),
        )
        for k in range(4)
    ]
    for k, (b, _) in enumerate(runs):
        if unmeasured:
            b["values"]["lost"] = 700 + k
    return verdict.compare(moments, [b for b, _ in runs], [h for _, h in runs], 4)


class AcrossMoments(unittest.TestCase):
    def test_a_small_shift_on_every_moment_is_named_not_called_level(self):
        rows = across_runs(PAIRS, unmeasured=True)
        self.assertEqual(
            [r["verdict"] for r in rows].count("level"), 15, [r["why"] for r in rows]
        )
        got = verdict.across(rows)
        self.assertEqual((got["slower"], got["faster"], got["equal"]), (16, 0, 0))
        self.assertEqual(
            got["line"],
            "Across moments: head is slower on 16 of 16 (typically 10% slower)."
            " If the two builds were equal, that many the same way would happen by"
            " chance about 1 time in 33,000; moments share runs, so read the odds as"
            " rough.",
        )
        self.assertEqual(
            verdict.sentence(rows),
            "Every measured moment is slower, typically 10%; adding a role answers"
            " about 0.1 s later, beyond the noise (1 moment could not be measured).",
        )
        self.assertEqual(speed_verdict.exit_code(rows), 1)

    def test_the_other_way_says_faster(self):
        rows = across_runs([(h, b) for b, h in PAIRS])
        line = verdict.across(rows)["line"]
        self.assertTrue(
            line.startswith(
                "Across moments: head is faster on 16 of 16 (typically 9% faster)."
            ),
            line,
        )
        self.assertTrue(
            verdict.sentence(rows).startswith("Every measured moment is faster")
        )

    def test_no_consistent_direction_is_said_plainly_and_the_rest_stays_level(self):
        pairs = PAIRS[:9] + [(h, b) for b, h in PAIRS[9:]]
        rows = across_runs(pairs)
        self.assertEqual(
            verdict.across(rows)["line"],
            "Across moments: no consistent direction: slower on 9 of 16, faster on 7.",
        )
        self.assertEqual(
            verdict.sentence(rows),
            "Adding a role answers about 0.1 s later; everything else is level.",
        )

    def test_under_six_moments_gives_the_counts_without_odds(self):
        got = verdict.across(across_runs(PAIRS[:5]))
        self.assertEqual(
            got["line"],
            "Across moments: head is slower on 5 of 5 (typically 19% slower);"
            " too few moments for odds.",
        )
        self.assertIsNone(got["chance"])

    def test_the_sign_test_is_exact_and_drops_ties(self):
        self.assertEqual(verdict.sign_test(16, 0), 2 / 2**16)
        self.assertEqual(verdict.sign_test(0, 0), 1.0)
        self.assertAlmostEqual(verdict.sign_test(9, 7), 2 * 26333 / 2**16)


class TheScriptNamesItsMoments(unittest.TestCase):
    def test_the_list_comes_from_the_script_and_holds_every_timed_moment(self):
        names = [m["name"] for m in script.names(1) if m["kind"] in script.TIMED]
        self.assertIn(HOLD, names)
        self.assertIn(f"g1 Drunk: {script.AWAY}", names)
        self.assertEqual(sum(1 for m in script.names(1) if m["kind"] == "tap"), 16)

    def test_a_part_of_a_name_picks_its_moments_and_the_games_they_need(self):
        chosen, games = script.pick("hold the card", 1)
        self.assertEqual([m["name"] for m in chosen], [HOLD])
        self.assertEqual(games, 1)
        chosen, games = script.pick("g3 Villager: 04 Ready", 1)
        self.assertEqual(games, 3)

    def test_a_word_that_names_nothing_fails_and_lists_the_names(self):
        with self.assertRaises(LookupError) as caught:
            script.pick("hold the crad", 1)
        self.assertIn("no moment is named 'hold the crad'", str(caught.exception))
        self.assertIn(HOLD, str(caught.exception))

    def test_the_untimeable_night_ends_are_not_moments(self):
        # The phone acts last there: the talk comes with its own Swap.
        names = [m["name"] for m in script.names(3) if m["kind"] in script.TIMED]
        self.assertNotIn("g1 Drunk: night -> talk (window closes)", names)
        self.assertIn("g3 Villager: night -> talk (window closes)", names)

    def test_every_moment_has_plain_words_for_the_owner(self):
        for m in script.names(3):
            if m["kind"] in script.TIMED:
                self.assertNotEqual(script.plain(m["name"]), m["name"], m["name"])


class StepChecks(unittest.TestCase):
    def test_an_action_is_a_template_without_ids(self):
        url = "http://127.0.0.1:5/api/onuw/games/4ceb53ae-3813-4b34-b6b0-489d0e5183d3/ready/"
        self.assertEqual(checks.action("POST", url), "POST /onuw/games/{id}/ready/")
        self.assertEqual(
            checks.action("PATCH", "http://h/api/lobbies/76JFNC/"),
            "PATCH /lobbies/{code}/",
        )
        self.assertIsNone(checks.action("GET", url))

    def test_a_step_that_sent_nothing_is_lost_and_says_what_it_missed(self):
        why = checks.lost_actions("Ready", ["POST /onuw/games/{id}/ready/"], [])
        self.assertIn("it sent no POST /onuw/games/{id}/ready/", why)
        self.assertIn("Fix:", why)
        self.assertIsNone(checks.lost_actions("Ready", ["POST /x/"], ["POST /x/"]))

    def test_a_hold_must_show_something_while_held(self):
        self.assertFalse(checks.held_showed([(0.2, 0.01)], 3.5))
        self.assertFalse(checks.held_showed([(3.9, 0.4)], 3.5))  # only after letting go
        self.assertTrue(checks.held_showed([(1.2, 0.3)], 3.5))

    @unittest.skipUnless(PILLOW, "Pillow draws the pictures")
    def test_an_answer_elsewhere_is_lost_and_the_same_answer_is_not(self):
        from PIL import Image, ImageDraw

        def picture(word):
            img = Image.new("L", (120, 40), 230)
            ImageDraw.Draw(img).rectangle((10, 8, 10 + 9 * len(word), 30), fill=20)
            return img

        self.assertLessEqual(checks.differs(picture("Ready"), picture("Ready")), 0.01)
        share = checks.differs(picture("Ready"), picture("Look first"))
        self.assertGreater(share, checks.ANSWER_DIFF)
        self.assertIn(
            "is not where the map pass saw it", checks.lost_answer("Ready", share)
        )


class FakePage:
    """Enough of page_probe.Page for one measured tap."""

    width = page_probe.WIDTH
    film = None

    def __init__(self, downs):
        self.shots, self.requests, self.sent, self.inflight = [], [], [], 0
        self.downs = downs
        page = self

        class Inner:
            async def evaluate(self, js, arg=None):
                if "touches" in js:
                    return page.downs
                if "performance.now() - l[0]" in js:
                    return 1e9  # no frame for ages: quiet
                return None

            async def screenshot(self, **_k):
                raise AssertionError("no answer to picture")

        self.page = Inner()

    async def screencast(self, on):
        return None

    async def base(self):
        return "screencast"

    async def now(self):
        return 1000.0

    async def origin(self):
        return 0.0

    async def touch(self, *a):
        return None

    async def changed(self, *a):
        return True


class Args:
    dump = False
    perf = ""
    slow_at = ""


def measured_tap(downs, hold, expect):
    boxes = {HOLD: {"x": 10, "y": 10, "w": 50, "h": 50, "label": "Your card, hidden"}}
    boxes["_expect"] = {HOLD: expect}
    r = moments.Run(Args(), FakePage(downs), None, boxes, True)

    async def go():
        await r.tap(HOLD, "^Your card", ["Ready"], hold=hold)

    async def no_wait(_s):
        return None

    with mock.patch.object(moments.asyncio, "sleep", no_wait):
        asyncio.run(go())
    return r


class MeasuredSteps(unittest.TestCase):
    def test_a_hold_that_showed_nothing_while_held_is_lost_not_a_number(self):
        # The case that fooled us: a card hold that lost its race under CPU throttling.
        with self.assertRaises(moments.Lost) as caught:
            measured_tap(
                [["pointerdown", 1000.0]], 1.6, {"actions": [], "answer": None}
            )
        self.assertIn("the hold did not register", caught.exception.why)

    def test_a_tap_the_page_never_got_is_lost(self):
        with self.assertRaises(moments.Lost) as caught:
            measured_tap([], 0.07, {"actions": [], "answer": None})
        self.assertIn("never got the finger", caught.exception.why)

    def test_a_step_without_its_action_is_lost(self):
        expect = {"actions": ["POST /onuw/games/{id}/ready/"], "answer": None}
        with mock.patch.object(checks, "ACT_WAIT", 0):
            with self.assertRaises(moments.Lost) as caught:
                measured_tap([["pointerdown", 1000.0]], 0.07, expect)
        self.assertIn("it sent no POST", caught.exception.why)


FOOTER = {"x": 146, "y": 847, "w": 258, "h": 50, "label": "Play again"}
# The shares `checks.differs` measured on the lost run's pictures: the vote's footer at
# "1 of 4 locked" against "4 of 4 locked" differs by 0.0146, under ANSWER_DIFF.
SHARES = {frozenset({"1 of 4 locked", "4 of 4 locked"}): 0.0146}


def share(a, b):
    return 0.0 if a == b else SHARES.get(frozenset({a, b}), 0.9)


class MapPage:
    """A page whose screen is drawn after its semantics: each crop shows the next
    screen (a picture here is the words it shows); `there`: the words in semantics;
    `ys`: where they are, one per crop (the last one stays); `owed`: the drawing
    thread owes the page a frame until this many crops are taken."""

    measuring = False
    inflight = 0
    sent = ()

    def __init__(self, screens, there, ys, owed=0):
        self.screens, self.there, self.ys = list(screens), there, list(ys)
        self.owed, self.crops = owed, 0
        page = self

        class Inner:
            async def evaluate(self, js, arg=None):
                if js == page_probe.FIND_ANY:
                    if not page.there:
                        return None
                    return {**FOOTER, "y": page.ys[0], "role": "button"}
                if "window.__pf.seen" in js:
                    return {"Play again": 1.0}
                if js == page_probe.OWED:
                    return int(page.crops < page.owed)
                return 1e9

            async def screenshot(self, clip=None, **_k):
                words = page.screens[0]
                page.crops += bool(clip)
                if clip and len(page.screens) > 1:
                    page.screens.pop(0)
                if clip and len(page.ys) > 1:
                    page.ys.pop(0)
                return words.encode()

        self.page = Inner()

    async def want(self, markers):
        return None

    async def seen(self, *_a):
        return "Play again"


def mapped(screens, there=False, how="event", ys=(FOOTER["y"],), owed=0):
    """The answer the map pass keeps: (the words its picture shows, its box's y)."""
    page = MapPage(screens, there, ys, owed)
    r = moments.Run(Args(), page, None, {}, False)

    async def trigger():
        page.there = True

    async def no_wait(_s):
        return None

    with (
        mock.patch.object(moments.asyncio, "sleep", no_wait),
        mock.patch.object(checks, "png", bytes.decode),
        mock.patch.object(checks, "cut", lambda img, box, k=1.0: img),
        mock.patch.object(checks, "differs", share),
    ):
        asyncio.run(getattr(r, how)("end board", trigger, ["Play again"]))
    answer = r.expect["end board"]["answer"]
    return answer and (base64.b64decode(answer["png"]).decode(), answer["box"]["y"])


class MapAnswers(unittest.TestCase):
    def test_an_answer_in_semantics_before_it_is_drawn_is_kept_once_drawn(self):
        # g1 Drunk's end board: semantics said "Play again" while the vote still showed.
        after = ["4 of 4 locked", "4 of 4 locked", "Play again", "Play again"]
        self.assertEqual(mapped(["1 of 4 locked", *after])[0], "Play again")

    def test_an_answer_that_never_changes_is_not_kept(self):
        with mock.patch.object(checks, "ANSWER_DRAWN_MOST", 0.2):
            self.assertIsNone(mapped(["1 of 4 locked", "4 of 4 locked"]))

    def test_an_answer_already_on_the_screen_before_the_step_is_kept(self):
        # g1 Drunk's "night -> talk": a wait that checks the talk its last tap brought.
        got = mapped(["Play again"], there=True, how="wait")
        self.assertEqual(got[0], "Play again")

    def test_an_answer_still_moving_is_kept_only_once_it_has_settled(self):
        frames = ["1 of 4 locked", "Play again, moving", "Play again", "Play again"]
        self.assertEqual(mapped(frames)[0], "Play again")

    def test_an_answer_whose_box_still_moves_is_kept_where_it_stops(self):
        frames = ["1 of 4 locked", "Play again"]
        self.assertEqual(mapped(frames, ys=[900, 870, 860, 847])[1], 847)

    def test_an_answer_with_nothing_before_it_is_kept_only_once_it_holds_still(self):
        # g1 Drunk's "04 hold the card" (phone-frames-71): its Ready pictured dim, mid-change.
        got = mapped(
            ["Play again, dim", "Play again", "Play again"], there=True, how="wait"
        )
        self.assertEqual(got[0], "Play again")

    def test_an_answer_is_not_kept_while_the_drawing_thread_owes_a_frame(self):
        # "Start a table -> 02" (phone-frames-72): the same half-drawn button in two crops
        # in a row, its last frame still on the drawing thread.
        half = "Play again, half drawn"
        frames = ["1 of 4 locked", "1 of 4 locked", half, half, half, "Play again"]
        self.assertEqual(mapped(frames, owed=5)[0], "Play again")

    def test_an_answer_that_never_holds_still_is_unchecked_and_says_so(self):
        restless = ["Play again, a", "Play again, b"] * 100_000
        said = io.StringIO()
        with (
            mock.patch.object(checks, "ANSWER_DRAWN_MOST", 0.2),
            contextlib.redirect_stdout(said),
        ):
            self.assertIsNone(mapped(restless, there=True, how="wait"))
        self.assertIn("never held still", said.getvalue())


class AppServer(unittest.TestCase):
    """app_server.py: the one check of PHONE_FRAMES_HEADERS, and a link's settings."""

    def test_headers_as_a_try_it_link_writes_them(self):
        said = "Cross-Origin-Opener-Policy: same-origin; Cross-Origin-Embedder-Policy: credentialless"
        self.assertEqual(
            app_server.headers(said),
            [
                ("Cross-Origin-Opener-Policy", "same-origin"),
                ("Cross-Origin-Embedder-Policy", "credentialless"),
            ],
        )
        self.assertEqual(app_server.headers(" ; "), [])

    def test_bad_headers_are_refused_before_anything_is_sent(self):
        for said, why in (
            ("A: b\nX-Bad: c", "line break"),
            ("A: b\n; Bad", "line break"),
            ("A: b\r", "line break"),
            ("CSP: default-src 'self'; connect-src http://x", "no header name"),
            (": v", "no header name"),
            ("A:  ", "no value"),
            ("Bad", "no ':'"),
        ):
            with self.subTest(said=said), self.assertRaises(ValueError) as e:
                app_server.headers(said)
            self.assertIn(why, str(e.exception))
        with mock.patch("sys.stdout"):
            self.assertEqual(app_server.main(["check", "Bad"]), 2)

    def test_a_links_flags_and_headers_come_from_the_deploys_own_list(self):
        script = ROOT / "frontend" / "tool" / "try_it_build.sh"
        flags, headers = app_server.link(script, "next")
        self.assertEqual(flags, "--wasm")
        self.assertIn(
            ("Cross-Origin-Opener-Policy", "same-origin"), app_server.headers(headers)
        )
        self.assertEqual(
            app_server.link(script, "next-msaa"),
            ("--dart-define=flutter.canvaskit.msaa=true", ""),
        )
        with self.assertRaises(ValueError):
            app_server.link(script, "nope")


class TheCommand(unittest.TestCase):
    def test_list_prints_the_scripts_moments_without_a_browser(self):
        done = subprocess.run(
            [sys.executable, str(FRAMES / "speed_verdict.py"), "--list"],
            capture_output=True,
            text=True,
            timeout=BOUND,
        )
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertIn(HOLD, done.stdout)

    def test_an_unknown_moment_fails_before_anything_is_built(self):
        done = subprocess.run(
            [
                sys.executable,
                str(FRAMES / "speed_verdict.py"),
                "HEAD",
                "--moments",
                "nope",
            ],
            capture_output=True,
            text=True,
            timeout=BOUND,
        )
        self.assertEqual(done.returncode, 2)
        self.assertIn("no moment is named 'nope'", done.stderr)

    def test_the_verdict_is_written_as_json_beside_the_table(self):
        rows = verdict.compare(
            MOMENTS,
            [run({HOLD: 1300, READY: 700}), run({HOLD: 1200, READY: 720})],
            [run({HOLD: 700, READY: 710}), run({HOLD: 690, READY: 705})],
            2,
        )
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "verdict.json"
            speed_verdict.write(
                path, {"rows": rows, "sentence": verdict.sentence(rows)}
            )
            got = json.loads(path.read_text())
        self.assertEqual(got["rows"][0]["verdict"], "better")
        self.assertTrue(got["sentence"].startswith("Holding your card"))

    def test_a_verdict_holds_every_slot_of_the_heavy_queue(self):
        """Nothing heavy may run beside a measurement: it waits until every slot is free."""
        with tempfile.TemporaryDirectory() as tmp:
            env = {k: v for k, v in os.environ.items() if k not in ("CI", "HEAVY_SLOT")}
            env.update(
                HEAVY_DIR=str(Path(tmp) / "q"), HEAVY_SLOTS="2", HEAVY_REPORT="0.2"
            )
            go, held = Path(tmp) / "go", Path(tmp) / "held"
            code = (
                f"import pathlib,time; pathlib.Path({str(held)!r}).write_text('x')\n"
                f"while not pathlib.Path({str(go)!r}).exists(): time.sleep(0.02)"
            )
            heavy = str(ROOT / "tool" / "heavy.py")
            other = subprocess.Popen(
                [
                    sys.executable,
                    heavy,
                    "--name",
                    "tests",
                    "--",
                    sys.executable,
                    "-c",
                    code,
                ],
                env=env,
            )
            until(
                held.exists, "the other job holds a slot", lambda: other.poll() is None
            )
            # A ref that does not exist: given every slot, it could only stop at once.
            verdict_run = subprocess.Popen(
                [
                    sys.executable,
                    str(FRAMES / "speed_verdict.py"),
                    "no-such-ref-for-a-test",
                ],
                env=env,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.PIPE,
                text=True,
            )
            try:
                said = {"status": ""}

                def waits_for_all():
                    said["status"] = subprocess.run(
                        [sys.executable, heavy, "--status"],
                        env=env,
                        capture_output=True,
                        text=True,
                    ).stdout
                    return "2 of 2 slots busy, 1 waiting" in said["status"]

                until(
                    waits_for_all,
                    "the verdict holds one slot and waits for the other",
                    lambda: verdict_run.poll() is None,
                )
                status = said["status"]
                # One slot of two was free: it holds that one and still waits, for all.
                self.assertIn("2 of 2 slots busy, 1 waiting", status)
                self.assertRegex(
                    status, r"waiting 1: `speed-verdict`.*alone: every slot"
                )
            finally:
                verdict_run.kill()
                verdict_run.wait()
                go.write_text("x")
                other.wait(timeout=BOUND)

    def test_one_checkout_two_builds_each_side_gets_only_its_own_settings(self):
        env = speed_verdict.env_of(["PHONE_FRAMES_FLAGS=--wasm", "X=a=b"])
        self.assertEqual(env, {"PHONE_FRAMES_FLAGS": "--wasm", "X": "a=b"})
        with self.assertRaises(SystemExit):
            speed_verdict.env_of(["--wasm"])
        base = speed_verdict.Side("main", "HEAD", "abc", ROOT)
        head = speed_verdict.Side(
            "main", "HEAD", "abc", ROOT, {"PHONE_FRAMES_FLAGS": "--wasm"}
        )
        self.assertFalse(base.same_build(head))
        self.assertTrue(base.same_build(speed_verdict.Side("x", "HEAD", "abc", ROOT)))
        self.assertIn("PHONE_FRAMES_FLAGS=--wasm", head.label)
        seen = {}

        def run(cmd, env, **_k):
            seen.setdefault("envs", []).append(env)
            return subprocess.CompletedProcess(cmd, 0)

        clean = {k: v for k, v in os.environ.items() if k != "PHONE_FRAMES_FLAGS"}
        with (
            tempfile.TemporaryDirectory() as tmp,
            mock.patch.object(speed_verdict.subprocess, "run", run),
            mock.patch.dict(os.environ, clean, clear=True),
        ):
            for side in (base, head):
                speed_verdict.phone_frames(side, Path(tmp), "x", [])
        self.assertNotIn("PHONE_FRAMES_FLAGS", seen["envs"][0])
        self.assertEqual(seen["envs"][1]["PHONE_FRAMES_FLAGS"], "--wasm")

    def test_the_exit_code_is_the_measurements_not_the_verdicts(self):
        better = [{"verdict": "better"}, {"verdict": "worse"}, {"verdict": "level"}]
        self.assertEqual(speed_verdict.exit_code(better), 0)
        self.assertEqual(
            speed_verdict.exit_code([*better, {"verdict": "not measured"}]), 1
        )


if __name__ == "__main__":
    unittest.main()
