"""How a game's feel is scored for `just hill` (tool/phone_frames/hill_score.py): what
counts as moving, a gap told apart, the worst moment, and every step of the two tables
in one of the score's moments; its page script in Node. No browser.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import hill as runner  # noqa: E402
import hill_page  # noqa: E402
import hill_score as hill  # noqa: E402
import script  # noqa: E402
from waits import BOUND  # noqa: E402

BEAT = hill.BEAT


def moving(start, drawn, work=5):
    """A page that moves from `start`: (asks, frames, posts, drawn). Each frame asks
    for the next as it runs, and its picture is drawn at the time given."""
    asks, frames, posts = [start], [], []
    at = start + 1
    for i, d in enumerate(drawn):
        frames.append([at, work, work])
        posts.append(at + work)
        if i < len(drawn) - 1:
            asks.append(at + 1)
            at = max(d - work - 2, at + work + 1)
    return asks, frames, posts, list(drawn)


def page(*parts):
    """One game's page from `moving` parts."""
    asks, frames, posts, drawn = ([x for p in parts for x in p[i]] for i in range(4))
    return {
        "frames": frames,
        "lt": [],
        "hill": {"asks": asks, "posts": posts, "drawn": drawn, "decodes": []},
    }


def moment(name, t0, t1, kind="transition", **more):
    return {"name": name, "t0": t0, "t1": t1, "kind": kind, **more}


class EveryStepHasItsMoment(unittest.TestCase):
    def test_each_step_of_both_tables_is_in_one_moment_or_beside(self):
        for table in ("five", "ten"):
            found = script.names(1, table, played={"host"})
            for m in found:
                with self.subTest(table=table, step=m["name"]):
                    places = [
                        n for n, _, has in hill.MOMENTS if hill.names(has, m["name"])
                    ]
                    beside = hill.names(hill.BESIDE, m["name"])
                    self.assertEqual(len(places) + beside, 1, places)

    def test_every_moment_of_the_score_is_played_and_touched_or_said_untouched(self):
        found = script.names(1, "five", played={"host"})
        self.assertEqual(
            {hill.place(m["name"]) for m in found} - {None},
            set(hill.wanted("", "five")),
        )

    def test_the_two_tables_seat_five_and_ten(self):
        self.assertEqual([script.TABLES[t].seats for t in ("five", "ten")], [5, 10])


class WhatMoves(unittest.TestCase):
    def test_a_clock_tick_is_not_motion(self):
        tick = moving(1000, [1030])
        self.assertEqual(hill.stretches(page(tick)), [])

    def test_a_motion_runs_from_the_first_ask_to_its_last_picture(self):
        self.assertEqual(
            hill.stretches(page(moving(1000, [1050, 1067, 1084]))), [(1000, 1084)]
        )

    def test_two_motions_apart_are_two(self):
        one, two = moving(1000, [1020, 1037, 1054]), moving(3000, [3020, 3037, 3054])
        self.assertEqual(len(hill.stretches(page(one, two))), 2)

    def test_standing_still_between_two_motions_is_no_gap(self):
        one, two = moving(1000, [1016, 1033, 1050]), moving(3000, [3016, 3033, 3050])
        got = hill.moment_of(page(one, two), [moment("08 talk", 900, 3100)])
        self.assertLess(got["gap_ms"], 20)
        self.assertEqual(got["on_time"], 100)


class OnTime(unittest.TestCase):
    def test_a_beat_with_no_picture_is_missed(self):
        # 4 beats, one of them without its picture.
        drawn = [1000 + BEAT, 1000 + 2 * BEAT, 1000 + 4 * BEAT]
        got = hill.moment_of(
            page(moving(1000, drawn, work=2)), [moment("08 talk", 990, 1100)]
        )
        self.assertEqual((got["shown"], got["missed"]), (3, 1))
        self.assertEqual(got["on_time"], 75)
        self.assertAlmostEqual(got["gap_ms"], 2 * BEAT, delta=0.1)

    def test_a_moment_with_nothing_moving_has_no_share(self):
        got = hill.moment_of(page(), [moment("08 talk", 0, 1000)])
        self.assertIsNone(got["on_time"])
        self.assertIsNone(got["gap_ms"])


class AGapToldApart(unittest.TestCase):
    def test_our_work_then_the_drawing_then_the_wait(self):
        # From 100 to 200: the page works 110 to 150, asks at 150, drawn at 200.
        got = hill.split(100, 200, posted=150, busy=[(110, 150)])
        self.assertEqual(got, {"work": 40, "drawing": 50, "waiting": 10})

    def test_a_picture_asked_for_before_the_last_was_drawn_is_all_drawing(self):
        got = hill.split(100, 200, posted=90, busy=[(80, 90), (100, 180)])
        self.assertEqual(got, {"work": 0, "drawing": 100, "waiting": 0})


class Work(unittest.TestCase):
    def test_a_task_and_the_frame_inside_it_count_once(self):
        got = page()
        got["frames"], got["lt"] = [[110, 30, 40]], [[100, 60]]
        one = hill.moment_of(got, [moment("08 talk", 0, 1000)])
        self.assertEqual((one["work_ms"], one["longest_ms"]), (60, 60))


class Touch(unittest.TestCase):
    def test_a_moments_touch_is_its_slowest_tap(self):
        taps = [
            moment("a", 0, 10, "tap", tap={"first_ms": 90, "first_anywhere_ms": 80}),
            moment(
                "b", 20, 30, "tap", tap={"first_ms": None, "first_anywhere_ms": 120}
            ),
        ]
        got = hill.moment_of(page(), taps)
        self.assertEqual((got["touch_ms"], got["touch_at"]), (120, "b"))


class TheScore(unittest.TestCase):
    def test_a_figure_is_the_median_with_its_range(self):
        self.assertEqual(
            hill.spread([5, 1, 9]), {"median": 5, "low": 1, "high": 9, "n": 3}
        )
        self.assertEqual(hill.spread([None, None]), None)

    def test_worst_is_the_longest_gap_then_the_touch_then_on_time(self):
        def m(gap, touch, share):
            say = lambda v: v and {"median": v}  # noqa: E731
            return {"gap_ms": say(gap), "touch_ms": say(touch), "on_time": say(share)}

        table = {
            "a": m(90, 50, 80),
            "b": m(200, 10, 99),
            "c": m(90, 60, 90),
            "d": m(90, 60, 70),
            "e": m(None, None, None),
        }
        self.assertEqual(hill.worst_first(table), ["b", "d", "c", "a", "e"])

    def test_two_sides_differ_only_when_their_ranges_do_not_touch(self):
        self.assertTrue(hill.apart({"low": 1, "high": 4}, {"low": 5, "high": 9}))
        self.assertFalse(hill.apart({"low": 1, "high": 5}, {"low": 5, "high": 9}))

    def test_a_game_that_was_not_isolated_gives_no_number(self):
        ran = {"build": "wasm", "own_thread": True, "isolated": False}
        with self.assertRaises(hill.NoNumber):
            hill.proved({"ran": ran, "lost": None})


class TheGamesPlayed(unittest.TestCase):
    """`codes`: how each game ends (0 played); more games than codes all play."""

    def played(self, *codes):
        names = []

        def play(out, table, name, *more, **_):
            (out / f"{table}-{name}.log").write_text("its last words")
            names.append(name)
            nth = int(name[1:]) if name[1:].isdigit() else 0
            return codes[nth - 1] if 0 < nth <= len(codes) else 0

        args = runner.options(["--games", "3"])
        with (
            tempfile.TemporaryDirectory() as out,
            mock.patch.object(runner, "play", play),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            runner.play_table(Path(out), "five", args)
        return names

    def test_the_map_the_games_and_a_counting_game(self):
        self.assertEqual(self.played(), ["map", "g1", "g2", "g3", "count"])

    def test_one_lost_game_is_played_once_more_and_a_second_is_not(self):
        self.assertEqual(self.played(0, 3, 3)[1:-1], ["g1", "g2", "g3", "g4"])

    def test_two_lost_at_the_start_stop_the_table(self):
        self.assertEqual(self.played(3, 3), ["map", "g1", "g2"])


class AWholeGame(unittest.TestCase):
    def game(self, steps):
        ran = {"build": "wasm", "own_thread": True, "isolated": True}
        rec = page(moving(1000, [1050, 1067, 1084]))
        return {
            "ran": ran,
            "lost": None,
            "table": "five",
            "runs": [{"rec": rec, "moments": steps}],
        }

    def steps(self):
        found = script.names(1, "five", played={"host"})
        kinds = [m for m in found if m["kind"] in ("event", "tap", "screen")]
        return [moment(m["name"], 100 * i, 100 * i + 99) for i, m in enumerate(kinds)]

    def test_its_file_becomes_every_moments_figures(self):
        got = hill.game_of(self.game(self.steps()))
        names = {*hill.wanted("", "five")} | {"friends sit down"}
        self.assertEqual(set(got), names)
        self.assertEqual(sum(m["repaints"] for m in got.values()), 3)
        table = hill.table_of([got, got])
        self.assertIn("THE SCORE, five:", hill.text("five", table, 2))

    def test_a_game_that_missed_a_moment_gives_no_number(self):
        steps = [s for s in self.steps() if "end board reveal" not in s["name"]]
        with self.assertRaisesRegex(hill.NoNumber, "reveal"):
            hill.game_of(self.game(steps))


@unittest.skipUnless(shutil.which("node"), "Node runs the page's script")
class ThePage(unittest.TestCase):
    def node(self, script_, *steps):
        done = subprocess.run(
            ["node", "-e", "\n".join([script_, *steps])],
            capture_output=True,
            text=True,
            timeout=BOUND,
        )
        self.assertEqual(done.returncode, 0, done.stderr)
        return json.loads(done.stdout)

    def test_it_notes_asks_posts_and_pictures(self):
        got = self.node(
            """
let clock = 0; const performance = {now: () => clock};
const window = {requestAnimationFrame: (f) => { window.f = f; }};
class Worker { constructor() { this.l = []; } addEventListener(k, f) { this.l.push(f); }
  postMessage() {} }
""",
            hill_page.NOTES,
            """
const w = new Worker();
clock = 5; window.requestAnimationFrame(() => {});
clock = 9; w.postMessage({a: 'renderPictures'}); w.postMessage({a: 'other'});
clock = 20; for (const f of w.l) f({data: {a: 'onRenderComplete'}});
console.log(JSON.stringify(window.__hill));
""",
        )
        self.assertEqual((got["asks"], got["posts"], got["drawn"]), ([5], [9], [20]))

    def test_a_frame_holds_what_its_kept_pictures_hold(self):
        # A picture drawn inside another is counted each time the frame shows it.
        got = self.node(
            "const performance = {now: () => 7}; const window = {};"
            "const real = {n: 0}; WebAssembly.instantiate = async (m, i) => { real.i = i; };",
            hill_page.COUNTS,
            """
const memory = new WebAssembly.Memory({initial: 1, maximum: 1, shared: true});
let next = 100; const made = () => ++next;
const skwasm = {paint_create: made, pictureRecorder_create: made,
  pictureRecorder_beginRecording: made, pictureRecorder_endRecording: made,
  canvas_drawPath() {}, canvas_clipPath() {}, canvas_saveLayer() {},
  canvas_drawImageRect() {}, canvas_drawPicture() {}, surface_renderPictures() {}};
WebAssembly.instantiate({}, {skwasm, ffi: {memory}});
const s = real.i.skwasm;
const line = s.paint_create(1, 0, 0, 1), fill = s.paint_create(1, 0, 0, 0);
const r1 = s.pictureRecorder_create(), c1 = s.pictureRecorder_beginRecording(r1, 0);
s.canvas_drawPath(c1, 0, line); s.canvas_drawPath(c1, 0, fill); s.canvas_clipPath(c1, 0, 1);
const kept = s.pictureRecorder_endRecording(r1);
const r2 = s.pictureRecorder_create(), c2 = s.pictureRecorder_beginRecording(r2, 0);
s.canvas_saveLayer(c2, 0, 0, 0); s.canvas_drawPicture(c2, kept); s.canvas_drawPicture(c2, kept);
s.canvas_drawImageRect(c2, 0, 0, 0, 0, 0);
new Uint32Array(memory.buffer)[2] = s.pictureRecorder_endRecording(r2);
s.surface_renderPictures(1, 8, 1, 10, 10);
console.log(JSON.stringify(window.__hillDrawn));
""",
        )
        self.assertEqual(
            got,
            [[7, {"layers": 1, "strokes": 2, "clips": 2, "pictures": 1, "draws": 5}]],
        )

    def test_an_upload_is_its_size_and_an_empty_texture_is_none(self):
        got = self.node(
            """
const performance = {timeOrigin: 100, now: () => 5}; globalThis.self = globalThis;
class WebGL2RenderingContext { texImage2D() {} texSubImage2D() {} }
""",
            f"({hill_page.UPLOADS})();",
            """
const g = new WebGL2RenderingContext(), bytes = new Uint8Array(9);
g.texImage2D(0, 0, 0, 10, 10, 0, 0x1908, 0x1401, null);
g.texImage2D(0, 0, 0, 0x1908, 0x1401, {width: 10, height: 20});
g.texSubImage2D(0, 0, 3, 3, 8, 4, 0x1903, 0x1401, bytes, 0);
console.log(JSON.stringify(self.__hillUploads));
""",
        )
        self.assertEqual(got, [[105, 800], [105, 32]])


if __name__ == "__main__":
    unittest.main()
