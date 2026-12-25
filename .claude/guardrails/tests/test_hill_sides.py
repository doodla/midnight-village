"""Two builds beside each other for `just hill --sides` (tool/phone_frames/hill_sides.py):
the turns, what decides and what is only told, and a game that ends at its last moment.
No browser.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import asyncio
import contextlib
import io
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
import urllib.request
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
import hill as runner  # noqa: E402
import hill_scene as scene  # noqa: E402
import hill_score as hill  # noqa: E402
import hill_sides as sides  # noqa: E402

STEADY = dict.fromkeys(("work_ms", "longest_ms", "decoded", "handed_ms", "gap_ms", "touch_ms", "on_time"), 100) | {"repaints": 10}  # fmt: skip


def side(games=5, wobble=1, **changed):
    """A side's figures: `games` alike but for `wobble`, two moments each."""
    many = [
        {m: {k: v + i * wobble for k, v in (STEADY | (changed if m == "card" else {})).items()}
         for m in ("card", "night pick")}
        for i in range(games)
    ]  # fmt: skip
    counted = {"layers": 1, "strokes": 2, "clips": 3, "pictures": 4, "draws": 5,
               "uploaded_mb": changed.get("uploaded_mb", 1.0)}  # fmt: skip
    return sides.figures(many, [{"card": counted, "night pick": counted}] * 2)


def said(b, a=None, games=(5, 5), named="work_ms"):
    return sides.verdict(sides.compared(a or side(), b), named, games)


class InTurns(unittest.TestCase):
    def test_a_drift_falls_on_both_sides_alike(self):
        self.assertEqual("".join(sides.order(4)), "ABBAABBA")


class TheRule(unittest.TestCase):
    def test_ranges_that_touch_are_no_difference(self):
        self.assertEqual(said(side(work_ms=97))["card"], "no difference")

    def test_ranges_that_do_not_touch_are_better_or_worse(self):
        self.assertEqual(said(side(work_ms=50))["card"], "better")
        self.assertIn("own work", said(side(work_ms=150))["card"])

    def test_a_gain_that_costs_another_judged_figure_is_worse_there(self):
        got = said(side(work_ms=50, uploaded_mb=9))
        self.assertEqual(got["card"][:5], "worse")
        self.assertIn("textures", got["card"])

    def test_a_gain_in_one_moment_that_costs_another_moment_is_no_step(self):
        a = side(work_ms=150)
        a["night pick"]["work_ms"] = hill.spread([10, 11])
        self.assertIn("no step", said(side(), a)["card"])

    def test_the_labs_drawing_is_told_and_never_decides(self):
        b = side(gap_ms=900, touch_ms=900, on_time=5, repaints=90)
        self.assertEqual(said(b)["card"], "no difference")
        rows = sides.compared(side(), b)
        words = sides.text("ten", rows, "work_ms", (5, 5))
        self.assertIn("told: worse", words)

    def test_more_on_time_is_better(self):
        self.assertEqual(
            sides.reading("on_time", hill.spread([5, 6]), hill.spread([8, 9])), "better"
        )

    def test_more_pictures_are_neither_better_nor_worse(self):
        few, many = hill.spread([5, 6]), hill.spread([8, 9])
        self.assertEqual(sides.reading("repaints", few, many), "more")
        self.assertEqual(sides.reading("repaints", many, few), "fewer")

    def test_too_few_games_are_not_judged(self):
        self.assertIn("not judged", said(side(3, work_ms=50), games=(5, 3))["card"])

    def test_what_never_changes_is_one_line_a_moment(self):
        words = sides.text("ten", sides.compared(side(), side()), "work_ms", (5, 5))
        self.assertIn(
            "the same on both, card: layers, heaviest frame 1, strokes", words
        )
        self.assertNotIn("| layers", words)
        self.assertIn("card, B against A: no difference", words)

    def test_every_figure_says_whether_a_phone_has_it_too(self):
        self.assertEqual(
            {c for _, c in sides.WORDS.values()}, {"yes", "no", sides.SHARE}
        )


class OnlySomeMoments(unittest.TestCase):
    def test_a_word_that_names_no_moment_is_refused(self):
        self.assertEqual(
            hill.wanted("night pick, card", "five"), ["card", "night pick"]
        )
        self.assertEqual(len(hill.wanted("", "eight")), len(hill.MOMENTS))
        with self.assertRaisesRegex(LookupError, "moonlight"):
            hill.wanted("moonlight", "five")

    def game_module(self):
        """hill_game.py without a browser."""
        missing = {n: mock.MagicMock() for n in ("websockets", "playwright", "httpx",
                                                 "playwright.async_api")}  # fmt: skip
        with mock.patch.dict(sys.modules, missing):
            import hill_game
        return hill_game

    def test_the_last_step_is_known_before_the_game_begins(self):
        # Asked for inside the game it cannot be told: the script is walked by a loop
        # of its own.
        hill_game, ends = self.game_module(), []

        async def play(_args, _measuring, _boxes, last):
            ends.append(last)

        argv = ["hill_game.py", "--map-only", "--table", "ten", "--moments", "card"]
        with (
            mock.patch.object(hill_game, "play", play),
            mock.patch.object(hill_game, "save"),
            mock.patch.object(sys, "argv", argv),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            self.assertEqual(hill_game.main(), 0)
        self.assertEqual(ends, ["g1 Troublemaker: 04 Ready"])

    def test_a_game_ends_after_the_last_step_of_its_last_moment(self):
        hill_game = self.game_module()

        def last(moments):
            return hill_game.last_step(
                SimpleNamespace(moments=moments, table="ten", twice=False)
            )

        self.assertEqual(last("card,night pick"), "g1 Troublemaker: night Swap")
        self.assertIsNone(last(""))
        self.assertIsNone(last("end"))


class TheGamesOfTwoSides(unittest.TestCase):
    def played(self, lose=()):
        """What is played, as "A g1"; `lose`: those that are lost."""
        names = []

        def play(out, table, name, *more, place=None):
            (out / f"{table}-{name}.log").write_text("its last words")
            names.append(f"{out.name} {name}")
            self.assertEqual(place, f"/{out.name}")
            return 3 if names[-1] in lose else 0

        args = runner.options(["--games", "2"])
        args.sides = ["/A", "/B"]
        with (
            tempfile.TemporaryDirectory() as out,
            mock.patch.object(runner, "play", play),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            runner.play_sides(Path(out), "ten", args)
        return names

    def test_maps_then_games_in_turns_then_counting_games_in_turns(self):
        self.assertEqual(
            self.played(),
            ["A map", "B map", "A g1", "B g1", "B g2", "A g2",
             "A count", "B count", "B count2", "A count2"],
        )  # fmt: skip

    def test_a_lost_game_is_played_again_at_once(self):
        self.assertEqual(self.played({"B g1"})[2:6], ["A g1", "B g1", "B g2", "B g3"])

    def test_a_side_that_cannot_be_mapped_stops_both(self):
        self.assertEqual(self.played({"A map"}), ["A map", "B map"])


class ACountingGame(unittest.TestCase):
    def test_its_heaviest_frame_and_the_textures_of_its_moves(self):
        rec = {"frames": [], "lt": [], "hill": {"asks": [], "posts": [], "drawn": []}}
        raw = {
            "lost": None,
            "moments": "card",
            "drawn": [[5, {"draws": 3}], [6, {"draws": 9}]],
            "uploads": [[5, 1000]],
            "runs": [{"rec": rec, "moments": [{"name": "g1 X: 04 your card", "t0": 0, "t1": 9}]}],
        }  # fmt: skip
        with tempfile.TemporaryDirectory() as folder:
            file = Path(folder) / "ten-count.json"
            file.write_text(json.dumps(raw))
            self.assertEqual(
                runner.counted(file), {"card": {"draws": 9, "uploaded_mb": 0.0}}
            )


MARKS = [("run:start", 100), ("light:start", 110), ("light:end", 300), ("run:end", 700)]


class TheBoardsOwnPage(unittest.TestCase):
    """`just hill --scene` (hill_scene.py)."""

    def runs(self, n=10, **changed):
        figures = {"work_ms": 600, "longest_ms": 80, "draws": 50, "repaints": 90}
        return [
            {k: v + i for k, v in (figures | changed).items()} | {"parts": {}}
            for i in range(n)
        ]

    def said(self, n=10, js=False, **board):
        runs = {"A": self.runs(n), "B": self.runs(n, **board)}
        got = scene.judged(runs)
        return scene.stops(got, runs, js), scene.text(got, runs, js)

    def test_a_second_play_reads_its_own_marks(self):
        again = [(n, t + 1000) for n, t in MARKS]
        self.assertEqual(
            scene.steps(MARKS + again, 1000)[0],
            {"name": "light", "t0": 1110, "t1": 1300},
        )

    def test_a_play_without_its_end_is_no_run(self):
        with self.assertRaisesRegex(scene.NoRun, "run:end"):
            scene.steps(MARKS[:3])

    def test_a_run_keeps_where_its_longest_stretch_begins(self):
        def at(start):
            page = {"frames": [[start, 90, 90]], "lt": [],
                    "hill": {"asks": [], "posts": [], "drawn": [], "decodes": []}}  # fmt: skip
            got = scene.run_of(page, MARKS, 0)
            self.assertEqual(got["longest_ms"], 90)
            return got["longest_at"]

        self.assertEqual(at(150), ["light", 40])
        self.assertEqual(at(400), ["run", 300])

    def test_a_pressed_run_that_is_lost_is_counted_and_named(self):
        why = "no mark run:end within 90 s"
        run = {"first_picture_after_touch_ms": 40}
        got = {
            "touch": {"A": [run] * 3, "B": [run] * 5},
            "not_counted": [["today, touch", why]] * 2,
        }
        today, board = scene.presses(got)
        self.assertIn("today, pressed: 3 of 5 runs counted", today)
        self.assertIn("board, pressed: 5 of 5 runs counted", board)
        self.assertEqual(scene.left_out(got), [f"Not counted, today, touch: {why} (2)"])
        got["touch"]["A"] = []
        self.assertIn("0 of 2", scene.presses(got)[0])

    def test_own_work_beyond_the_ranges_stops_the_board(self):
        stop, words = self.said(work_ms=900)
        self.assertEqual(stop, [scene.JUDGE["work_ms"]])
        self.assertIn("STOP", words)

    def test_counts_stand_beside_and_never_stop_it(self):
        stop, words = self.said(draws=500, repaints=900)
        self.assertEqual(stop, [])
        self.assertIn("Go on", words)
        self.assertIn("| worse |", words)

    def test_one_run_a_side_judges_nothing(self):
        stop, words = self.said(1, work_ms=900)
        self.assertEqual(stop, [])
        self.assertIn("Not judged", words)

    @unittest.skipUnless(shutil.which("node"), "Node runs the page's script")
    def test_what_the_drawing_thread_asks_of_the_graphics_side(self):
        steps = """
          globalThis.self = globalThis;
          class WebGL2RenderingContext {}
          for (const n of ['drawElements', 'drawArrays', 'drawElementsInstanced',
              'drawArraysInstanced', 'drawRangeElements', 'bindFramebuffer', 'texImage2D',
              'texSubImage2D', 'bufferData', 'bufferSubData', 'generateMipmap'])
            WebGL2RenderingContext.prototype[n] = () => n;
          globalThis.WebGL2RenderingContext = WebGL2RenderingContext;
          DRAWN(); DRAWN();
          const gl = new WebGL2RenderingContext();
          gl.drawElements(4, 6, 5123, 0); gl.drawArrays(4, 0, 3);
          gl.bindFramebuffer(36160, {}); gl.bindFramebuffer(36160, null);
          gl.texImage2D(3553, 0, 32856, 10, 10, 0, 6408, 5121, null);
          gl.texSubImage2D(3553, 0, 0, 0, 10, 10, 6408, 5121, new Uint8Array(9), 0);
          gl.texSubImage2D(3553, 0, 0, 0, 10, 10, 6403, 5121, new Uint8Array(9), 0);
          gl.generateMipmap(3553);
          gl.bufferData(34962, 5000, 35044);
          gl.bufferData(34962, new Uint8Array(64), 35044, 4, 20);
          gl.bufferSubData(34962, 0, new Float32Array(3));
          const {log, each} = self.__drawn;
          console.log(JSON.stringify({asked: log.at(-1).slice(1), each: each.map((e) => e.slice(1)),
            now: Math.abs(log.at(-1)[0] - Date.now()) < 5000}));
        """
        ran = subprocess.run(
            ["node", "-e", steps.replace("DRAWN()", f"({scene.DRAWN})()")],
            capture_output=True, text=True, timeout=30, check=False,
        )  # fmt: skip
        self.assertEqual(ran.stderr, "")
        self.assertEqual(
            json.loads(ran.stdout),
            {
                "asked": [2, 1, 500 + 20 + 12, 500],
                "each": [[10, 10, 400], [10, 10, 100], [0, 0, 0]],
                "now": True,
            },
        )

    def test_a_gain_with_fewer_pictures_is_called_no_win(self):
        self.assertIn("no win", self.said(work_ms=300, repaints=40)[1])
        self.assertNotIn("no win", self.said(work_ms=300)[1])

    def test_the_javascript_build_is_told_and_never_judged(self):
        stop, words = self.said(js=True, work_ms=900)
        self.assertEqual(stop, [])
        self.assertIn("Told, not judged", words)
        self.assertNotIn("decides", words)


class TheJavaScriptBuild(unittest.TestCase):
    """`just hill --scene <folder> --js`."""

    def first_file(self, page, js):
        with tempfile.TemporaryDirectory() as folder:
            (Path(folder) / "index.html").write_text(page)
            server = scene.serve(folder, js)
            try:
                at = f"http://127.0.0.1:{server.server_address[1]}/?scene=board"
                direct = urllib.request.build_opener(urllib.request.ProxyHandler({}))
                with direct.open(at, timeout=10) as got:
                    return got.read().decode(), got.headers
            finally:
                server.shutdown()
                server.server_close()

    def test_the_app_still_picks_its_build_in_these_words(self):
        script = (ROOT / "frontend/web/flutter_bootstrap.js").read_text()
        self.assertEqual(script.count(scene.PICKS), 1)
        self.assertIn("var MV_JS = {", script)

    def test_only_js_changes_which_build_the_page_picks(self):
        page = f"<script>{scene.PICKS}</script>"
        self.assertEqual(self.first_file(page, js=False)[0], page)
        body, headers = self.first_file(page, js=True)
        self.assertEqual(body, f"<script>{scene.PICKS_JS}</script>")
        for name, value in scene.HEADERS.items():
            self.assertEqual(headers[name], value)

    def test_a_page_that_picks_otherwise_stops_before_the_first_run(self):
        with self.assertRaisesRegex(SystemExit, "does not pick"):
            self.first_file("<script></script>", js=True)


class WhatARunAskedOfTheGraphicsSide(unittest.TestCase):
    """The drawing thread's log is by the clock; the marks are the page's own time."""

    ZERO = 5000

    def counted(self, log, each=()):
        def answers(what):
            async def evaluate(script):
                return self.ZERO if "timeOrigin" in script else what

            return evaluate

        def timed(rows):
            return [[self.ZERO + t, *more] for t, *more in rows]

        drawing = {"log": timed(log), "each": timed(each)}
        phone = scene.Phone(None, None, "")
        phone.page = SimpleNamespace(
            evaluate=answers(None),
            workers=[SimpleNamespace(evaluate=answers(drawing))],
        )
        return asyncio.run(phone.counts(MARKS, 100))

    def test_what_comes_before_and_after_the_run_is_not_counted(self):
        got = self.counted(
            [[50, 5, 1, 1000, 900], [200, 8, 2, 1500, 1300], [690, 9, 2, 1600, 1300],
             [710, 60, 9, 90000, 80000]],
            [[50, 30, 30, 900], [200, 10, 10, 400], [500, 5, 5, 0], [710, 99, 99, 78700]],
        )  # fmt: skip
        self.assertEqual(
            got,
            {"draws": 4, "surfaces": 1, "sent": 600, "pictures": 400,
             "each": [["light", 100, 10, 10, 400], ["between", 400, 5, 5, 0]]},
        )  # fmt: skip

    def test_a_run_that_asked_for_nothing_counts_nothing(self):
        got = self.counted([[50, 5, 1, 1000, 900], [710, 9, 9, 9000, 9000]])
        self.assertEqual([got[k] for k in ("draws", "sent", "pictures")], [0, 0, 0])

    def test_a_thread_that_kept_no_log_gives_no_count_rather_than_nought(self):
        self.assertEqual(self.counted([]), {"each": []})


class APress(unittest.TestCase):
    def test_it_comes_after_the_light_and_asks_then_where_the_card_is(self):
        order = []

        class Page:
            workers = ()

            async def evaluate(self, script):
                if "mvPlay" in script:
                    order.append("play")
                    return 100
                if "mvCard" in script:
                    order.append("where")
                    return [200, 600]
                if script == scene.MARKS:
                    return MARKS
                if "timeOrigin" in script:
                    return 0
                if script == scene.build_ran.RAN:
                    return {"build": "wasm", "isolated": True, "own_thread": True}
                if "__pf" in script:
                    return {
                        "touches": [[0, 50], [0, 400]],
                        "hill": {"drawn": [420, 390]},
                    }
                return None

        async def send(what, *more):
            if what == "Performance.getMetrics":
                return {"metrics": [{"name": "TaskDuration", "value": 1}]}
            order.extend((m["type"], m["touchPoints"]) for m in more)

        async def until(what, why):
            order.extend(p for p in ("light", "run") if f"'{p}:end'" in what)

        phone = scene.Phone(None, SimpleNamespace(js=False, press=None), "")
        phone.page, phone.cdp, phone.until = Page(), SimpleNamespace(send=send), until
        figures = {"work_ms": 60, "repaints": 0, "parts": {}}
        with (
            mock.patch.object(scene, "run_of", lambda *_: dict(figures)),
            mock.patch.object(scene.asyncio, "sleep", mock.AsyncMock()),
        ):
            got = asyncio.run(phone.play(phone.press))
        self.assertEqual(
            order,
            ["play", "light", "where", ("touchStart", [{"x": 200, "y": 600}]),
             ("touchEnd", []), "run"],
        )  # fmt: skip
        self.assertEqual(got["first_picture_after_touch_ms"], 20)
        self.assertIsNone(got["work_each_ms"])


if __name__ == "__main__":
    unittest.main()
