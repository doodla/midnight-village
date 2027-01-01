"""`just play-through <branch>`: main's film made once, the change merged with main,
the two compared (tool/phone_frames/base_film.py, beside.py), without a browser.

Main's film is kept per main commit and what was played (table, moments, the tool that
plays), and asking again plays nothing; two branches share it. A still or a burst
differs from main's only when a frame of it is near no frame of main's by film.py's
threshold, so a burst caught at other instants does not; the read-me lists the biggest
difference first. A change that reaches nothing a player sees, or that does not merge
with main, plays nothing and says so.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import argparse
import contextlib
import fcntl
import importlib.util
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import unittest.mock
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
FRAMES = ROOT / "tool" / "phone_frames"
sys.path.insert(0, str(FRAMES))
import base_film  # noqa: E402
import beside  # noqa: E402

SAME = beside.SAME


def args(**over):
    a = {"table": "four", "moments": "", "slow_at": "", "games": 1, "always": False}
    return argparse.Namespace(**{**a, **over})


def frames(*pictures, kind="motion", start=1):
    """Film lines whose `file` is the picture itself (a distance reads it), 100 ms
    apart."""
    return [
        {"n": start + i, "file": p, "kind": kind, "ms": 100 * i}
        for i, p in enumerate(pictures)
    ]


def by_letters(a, b):
    """A seeded distance: pictures are words; each letter that differs is 1% of the
    screen."""
    a, b = a["file"], b["file"]
    return (
        sum(x != y for x, y in zip(a, b, strict=False)) / 100
        + abs(len(a) - len(b)) / 100
    )


class TheTool(unittest.TestCase):
    def test_a_film_of_another_build_is_another_film(self):
        said = set()
        for env in (
            {},
            {"PHONE_FRAMES_BUILD": "js"},
            {"PHONE_FRAMES_FLAGS": "--no-strip-wasm"},
            {"PHONE_FRAMES_HEADERS": ""},
            {"PHONE_FRAMES_DEFINES": "A=b"},
        ):
            clean = {k: v for k, v in os.environ.items() if "PHONE_FRAMES" not in k}
            with unittest.mock.patch.dict(os.environ, {**clean, **env}, clear=True):
                said.add(base_film.instrument())
        self.assertEqual(len(said), 5)

    def test_a_change_to_any_of_its_shell_scripts_is_another_tool(self):
        here = Path(tempfile.mkdtemp()) / "phone_frames"
        self.addCleanup(shutil.rmtree, here.parent)
        # Other tests import these files meanwhile: Python renames its caches under a copy.
        no_caches = shutil.ignore_patterns("__pycache__")
        shutil.copytree(base_film.HERE, here, ignore=no_caches)
        with unittest.mock.patch.object(base_film, "HERE", here):
            said = {base_film.instrument()}
            for name in ("run.sh", "build_kind.sh"):
                with open(here / name, "a") as f:
                    f.write("# another\n")
                said.add(base_film.instrument())
        self.assertEqual(len(said), 3)


class MainsFilmIsMadeOnce(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.env = unittest.mock.patch.dict(os.environ, {"PLAY_THROUGH_DIR": self.dir})
        self.env.start()
        self.played = []

        def play(place, out, a, command):
            out.mkdir(parents=True, exist_ok=True)
            self.played.append(out)
            return 0

        self.patches = [
            unittest.mock.patch.object(base_film, "play", play),
            unittest.mock.patch.object(base_film, "checkout", lambda p, s: p),
            unittest.mock.patch.object(base_film, "instrument", lambda: "tool-1"),
        ]
        for p in self.patches:
            p.start()

    def tearDown(self):
        for p in self.patches:
            p.stop()
        self.env.stop()

    def film(self, a, main="a" * 40):
        said = []
        folder, reused, _code = base_film.main_film(a, main, None, say=said.append)
        return folder, reused, said

    def test_asking_again_for_the_same_commit_plays_nothing_and_says_reused(self):
        first, reused_first, _ = self.film(args())
        second, reused_second, said = self.film(args())
        self.assertEqual(first, second)
        self.assertEqual((reused_first, reused_second), (False, True))
        self.assertEqual(len(self.played), 1)
        self.assertIn("main's film reused", said[0])
        self.assertTrue(first.name.startswith("main-" + "a" * 12))

    def test_two_branches_on_one_main_share_it_and_a_new_main_plays_again(self):
        for branch in ("talk-deck", "clock-candle"):
            base_film.main_film(args(ref=branch), "a" * 40, None, say=lambda _: None)
        self.assertEqual(len(self.played), 1)
        self.film(args(), main="b" * 40)
        self.assertEqual(len(self.played), 2)

    def test_another_table_moment_list_or_tool_is_another_film(self):
        k = base_film.key(args(), "a" * 40, "tool-1")
        names = {base_film.film_name(k)}
        for other in (
            base_film.key(args(table="six"), "a" * 40, "tool-1"),
            base_film.key(args(moments="end board"), "a" * 40, "tool-1"),
            base_film.key(args(slow_at="deal"), "a" * 40, "tool-1"),
            base_film.key(args(games=3), "a" * 40, "tool-1"),
            base_film.key(args(), "a" * 40, "tool-2"),
        ):
            names.add(base_film.film_name(other))
        self.assertEqual(len(names), 6)
        self.assertEqual(base_film.film_name(k), base_film.film_name(dict(k)))

    def test_a_film_that_lost_a_moment_or_was_cut_short_is_played_again(self):
        k = base_film.key(args(), "a" * 40, "tool-1")
        folder = Path(self.dir) / "f"
        folder.mkdir()
        self.assertFalse(base_film.kept(folder, k))
        (folder / "made.json").write_text(json.dumps({"key": k, "code": 3}))
        self.assertFalse(base_film.kept(folder, k))
        (folder / "made.json").write_text(json.dumps({"key": k, "code": 0}))
        self.assertTrue(base_film.kept(folder, k))

    def test_the_tool_that_plays_is_named_by_what_phone_frames_imports(self):
        names = {p.name for p in base_film.local_imports(FRAMES / "phone_frames.py")}
        self.assertTrue({"phone_frames.py", "moments.py", "film.py"} <= names)
        self.assertNotIn("base_film.py", names)
        self.assertNotIn("beside.py", names)


class TheCacheIsKeptSmall(unittest.TestCase):
    def test_the_branches_and_films_played_least_lately_go_a_busy_one_stays(self):
        root = Path(tempfile.mkdtemp())
        films = root / "main" / "frontend" / "build" / "play-through"
        films.mkdir(parents=True)
        for i in range(4):
            lock = root / f"change-b{i}.lock"
            lock.write_text("")
            (root / f"change-b{i}").mkdir()
            os.utime(lock, (1000 + i, 1000 + i))
            film = films / f"main-{i:012d}-key"
            film.mkdir()
            os.utime(film, (1000 + i, 1000 + i))
        with (
            open(root / "change-b0.lock") as busy,
            unittest.mock.patch.dict(os.environ, {"PLAY_THROUGH_DIR": str(root)}),
        ):
            fcntl.flock(busy, fcntl.LOCK_EX)
            base_film.tidy(keep=2)
        self.assertEqual(
            sorted(p.name for p in root.glob("change-*") if p.is_dir()),
            ["change-b0", "change-b2", "change-b3"],
        )
        self.assertEqual(
            sorted(p.name for p in films.iterdir()),
            ["main-000000000002-key", "main-000000000003-key"],
        )


class WhatDiffersFromMain(unittest.TestCase):
    def test_the_same_still_does_not_differ_and_one_just_over_the_threshold_does(self):
        same = beside.judge(
            "02 table", "still", frames("abc"), frames("abc"), by_letters
        )
        self.assertFalse(same["differs"])

        def share(n):
            return lambda a, b: n

        under = beside.judge("x", "still", frames("a"), frames("b"), share(SAME / 2))
        at = beside.judge("x", "still", frames("a"), frames("b"), share(SAME))
        self.assertEqual((under["differs"], at["differs"]), (False, True))

    def test_a_burst_caught_at_other_instants_differs_only_in_its_count(self):
        main = frames("dusk", "board", "board", start=400)
        mine = frames("dusk", "board", start=410)
        got = beside.judge("09 -> end board reveal", "motion", mine, main, by_letters)
        self.assertEqual((got["new"], got["missing"]), ([], []))
        self.assertFalse(got["differs"])
        self.assertTrue(got["count_differs"])

    def test_a_frame_drawn_nowhere_in_mains_burst_differs_with_both_numbers(self):
        main = frames("board", "board", start=400)
        mine = frames("sky..", "board", start=410)
        got = beside.judge("09 -> end board reveal", "motion", mine, main, by_letters)
        self.assertTrue(got["differs"])
        self.assertEqual(got["new"], [[410, 400, 0.05]])
        self.assertFalse(got["count_differs"])

    def test_a_moment_only_one_film_has_is_the_biggest_difference(self):
        got = beside.judge("g1 Drunk: 08 talk", "still", [], frames("talk"), by_letters)
        self.assertEqual(
            (got["only"], got["share"], got["differs"]), ("main", 1.0, True)
        )


@unittest.skipUnless(
    importlib.util.find_spec("PIL") is not None, "Pillow is not installed here"
)
class TheClockAtRest(unittest.TestCase):
    """A still of a timed screen caught a second later reads another number: its
    clock's box (where the app labels its reading in the map pass) is left out."""

    CLOCK = {"x": 300.0, "y": 20.0, "w": 80.0, "h": 30.0}

    def still(self, folder, name, digit_ink, elsewhere_ink=None):
        from PIL import Image, ImageDraw

        picture = Image.new("L", (411, 915), 40)
        draw = ImageDraw.Draw(picture)
        draw.rectangle([340, 25, 375, 45], fill=digit_ink)
        if elsewhere_ink is not None:
            draw.rectangle([20, 400, 120, 460], fill=elsewhere_ink)
        picture.save(os.path.join(folder, name), "JPEG", quality=90)
        return {"n": 1, "file": name, "kind": "still", "clock": self.CLOCK}

    def test_two_stills_that_differ_only_in_the_clocks_number_are_the_same(self):
        with tempfile.TemporaryDirectory() as d:
            pictures = beside.Pictures(d, d)
            a, b = self.still(d, "a.jpg", 250), self.still(d, "b.jpg", 90)
            self.assertEqual(pictures.distance(a, b), 0)
            without = [{**x, "clock": None} for x in (a, b)]
            self.assertGreater(pictures.distance(*without), 0)

    def test_a_difference_outside_the_clock_still_counts(self):
        with tempfile.TemporaryDirectory() as d:
            pictures = beside.Pictures(d, d)
            a = self.still(d, "a.jpg", 250)
            b = self.still(d, "b.jpg", 90, elsewhere_ink=250)
            self.assertGreaterEqual(pictures.distance(a, b), SAME)

    def test_the_read_me_states_the_rule(self):
        self.assertIn("clock's number out", beside.CLOCK)
        self.assertIn("semantics", beside.CLOCK)


class Words:
    """Pictures that are words: a strip of the screen is one that starts "torn"."""

    distance = staticmethod(by_letters)

    def size(self, line):
        return (411, 83) if line["file"].startswith("torn") else (411, 915)


def film_of(*moments):
    d = Path(tempfile.mkdtemp())
    rows, n = [], 0
    for name, kind, pictures in moments:
        for p in pictures:
            n += 1
            rows.append({"n": n, "file": p, "moment": name, "kind": kind})
    (d / "film.jsonl").write_text("".join(json.dumps(r) + "\n" for r in rows))
    return d


class TwoFilms(unittest.TestCase):
    def test_a_strip_of_the_screen_the_camera_sent_is_named_not_compared(self):
        change = film_of(
            ("09 -> end board reveal", "motion", ["torn", "vote", "board"])
        )
        main = film_of(("09 -> end board reveal", "motion", ["vote", "board"]))
        (got,) = beside.compare(change, main, Words())
        self.assertEqual(got["torn"], [1])
        self.assertFalse(got["differs"])
        self.assertIn("left out: #1", beside.what({**got, "differs": True}))

    def test_moments_are_judged_in_the_order_played_and_a_lost_one_shows(self):
        change = film_of(("01", "still", ["a"]), ("02", "still", ["b"]))
        main = film_of(
            ("01", "still", ["a"]), ("02", "still", ["b"]), ("04", "still", ["c"])
        )
        got = beside.compare(change, main, Words())
        self.assertEqual([f["moment"] for f in got], ["01", "02", "04"])
        self.assertEqual([f["differs"] for f in got], [False, False, True])
        self.assertEqual(got[2]["only"], "main")


class TheReadMe(unittest.TestCase):
    def judged(self):
        return [
            beside.judge(
                "01 first screen", "still", frames("aaa"), frames("aab"), by_letters
            ),
            beside.judge("02 table", "still", frames("abc"), frames("abc"), by_letters),
            beside.judge(
                "g1 Drunk: 09 -> end board reveal",
                "motion",
                frames("sky......", "board"),
                frames("board", "board", "board"),
                by_letters,
            ),
            beside.judge(
                "g1 Drunk: 04 Ready",
                "motion",
                frames("a", "a"),
                frames("a"),
                by_letters,
            ),
        ]

    def write(self):
        out = tempfile.mkdtemp()
        pages = {
            "01 first screen": ["strip-001.png"],
            "02 table": ["strip-002.png"],
            "g1 Drunk: 09 -> end board reveal": ["strip-003.png", "strip-004.png"],
            "g1 Drunk: 04 Ready": ["strip-005.png"],
        }
        facts = {
            "ref": "end-board-bare",
            "sha": "c" * 40,
            "main": "a" * 40,
            "merged": "d" * 40,
            "main_film": "/cache/main/main-aaaa",
            "main_reused": True,
            "table": "four",
            "moments": "g1 Drunk: Play again",
            "games": 1,
            "reached": ["frontend/lib/x.dart"],
        }
        data = beside.record(out, facts, self.judged(), pages)
        return Path(out), data

    def test_it_names_the_table_both_commits_and_lists_stills_before_noisy_bursts(self):
        out, data = self.write()
        text = (out / "READ-ME-FIRST.md").read_text()
        first = text.split("## Open these, once each\n\n", 1)[1].splitlines()
        self.assertIn("no other page is read", first[0])
        self.assertIn("01 first screen", first[2])
        self.assertIn("Bursts within the noise of two plays (22.0% or less)", first[4])
        self.assertIn("g1 Drunk: 09 -> end board reveal", first[6])
        self.assertIn("strip-003.png, strip-004.png", first[6])
        for said in (
            "table four",
            "c" * 12,
            "a" * 12,
            "d" * 12,
            "kept from an earlier play",
        ):
            self.assertIn(said, text)
        self.assertEqual(
            data["open"], ["strip-001.png", "strip-003.png", "strip-004.png"]
        )
        self.assertNotIn("strip-005.png", text.split("## The report", 1)[0])

    def test_changed_json_holds_the_same_facts_for_a_program(self):
        out, _ = self.write()
        data = json.loads((out / "changed.json").read_text())
        self.assertEqual(data["stills_differ"], ["01 first screen"])
        self.assertEqual(data["bursts_differ"], ["g1 Drunk: 09 -> end board reveal"])
        self.assertEqual(
            data["bursts_count_differs"],
            ["g1 Drunk: 09 -> end board reveal", "g1 Drunk: 04 Ready"],
        )
        self.assertEqual(
            [m["moment"] for m in data["moments"]],
            [
                "01 first screen",
                "02 table",
                "g1 Drunk: 09 -> end board reveal",
                "g1 Drunk: 04 Ready",
            ],
        )
        self.assertEqual(data["same"], SAME)
        self.assertEqual(data["moments_asked"], "g1 Drunk: Play again")
        reveal = data["moments"][2]
        self.assertEqual((reveal["ms"], reveal["main_ms"]), ([0, 100], [0, 100, 200]))

    def test_every_moment_is_listed_in_the_order_played(self):
        out, _ = self.write()
        text = (out / "READ-ME-FIRST.md").read_text()
        table = text.split("## Every moment, in the order played", 1)[1]
        at = [
            table.index(m)
            for m in ("01 first screen", "02 table", "09 -> end", "04 Ready")
        ]
        self.assertEqual(at, sorted(at))


def repo():
    """A seeded repository: main with a screen and a doc, origin/main pointing at it."""
    d = Path(tempfile.mkdtemp())

    def g(*a):
        subprocess.run(
            ["git", *a],
            cwd=d,
            check=True,
            capture_output=True,
            env={**os.environ, **base_film.FIXED},
        )

    g("init", "-q", "-b", "main")
    (d / "frontend" / "lib").mkdir(parents=True)
    (d / "frontend" / "lib" / "end_board.dart").write_text("art\n")
    (d / "docs").mkdir()
    (d / "docs" / "notes.md").write_text("notes\n")
    g("add", "-A")
    g("commit", "-q", "-m", "main")
    g("update-ref", "refs/remotes/origin/main", "HEAD")
    return d, g


class NothingIsPlayed(unittest.TestCase):
    def setUp(self):
        self.dir, self.g = repo()
        self.root = unittest.mock.patch.object(base_film, "ROOT", self.dir)
        self.root.start()

    def tearDown(self):
        self.root.stop()

    def branch(self, name, path, text, base="main"):
        self.g("checkout", "-q", "-b", name, base)
        (self.dir / path).write_text(text)
        self.g("commit", "-q", "-am", name)
        self.g("checkout", "-q", "main")

    def test_a_change_to_words_only_says_nothing_a_player_sees_changed(self):
        self.branch("words", "docs/notes.md", "more notes\n")
        with self.assertRaises(base_film.Stop) as stop:
            base_film.prepare("words", fetch=False)
        self.assertEqual(stop.exception.code, 0)
        self.assertIn("nothing a player sees changed", stop.exception.line)

    def test_another_commit_can_be_played_as_main_to_play_a_change_against_itself(self):
        self.branch("seeded", "frontend/lib/end_board.dart", "seeded art\n")
        with unittest.mock.patch.dict(os.environ, {"PLAY_THROUGH_MAIN": "seeded"}):
            facts = base_film.prepare("seeded", always=True, fetch=False)
        self.assertEqual(facts["main"], base_film.commit("seeded"))
        self.assertEqual(facts["reached"], [])

    def test_a_change_that_does_not_merge_with_main_says_so_and_names_the_file(self):
        self.branch("bare-sky", "frontend/lib/end_board.dart", "no art\n")
        self.g("checkout", "-q", "main")
        (self.dir / "frontend/lib/end_board.dart").write_text("new art\n")
        self.g("commit", "-q", "-am", "main moves on")
        self.g("update-ref", "refs/remotes/origin/main", "HEAD")
        with self.assertRaises(base_film.Stop) as stop:
            base_film.prepare("bare-sky", fetch=False)
        self.assertEqual(stop.exception.code, 2)
        self.assertIn("conflicts in frontend/lib/end_board.dart", stop.exception.line)

    def test_a_change_a_player_sees_is_played_as_one_merged_commit_every_time(self):
        self.branch("bare-sky", "frontend/lib/end_board.dart", "no art\n")
        first = base_film.prepare("bare-sky", fetch=False)
        again = base_film.prepare("bare-sky", fetch=False)
        self.assertEqual(first["reached"], ["frontend/lib/end_board.dart"])
        self.assertEqual(first["merged"], again["merged"])

    def test_the_stop_is_written_in_the_folder_a_reader_is_given(self):
        self.branch("words", "docs/notes.md", "more notes\n")
        with (
            unittest.mock.patch.object(subprocess, "run", wraps=subprocess.run),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            code = base_film.run(args(ref="words"), None)
        self.assertEqual(code, 0)
        out = self.dir / "frontend" / "build" / "play-through" / "words"
        self.assertIn("Nothing was played", (out / "READ-ME-FIRST.md").read_text())
        self.assertFalse(json.loads((out / "changed.json").read_text())["played"])

    def test_what_reaches_a_player_is_read_from_what_run_sh_builds(self):
        inputs = base_film.built_from()
        self.assertIn("frontend/lib/", inputs)
        self.assertIn("frontend/pubspec.yaml", inputs)
        files = [
            "docs/x.md",
            "tool/phone_frames/strip.py",
            "frontend/test/x_test.dart",
            "backend/tests/test_x.py",
            "backend/README.md",
            "frontend/lib/x.dart",
            "backend/apps/onuw/views.py",
        ]
        self.assertEqual(
            base_film.reaches(files, inputs),
            ["frontend/lib/x.dart", "backend/apps/onuw/views.py"],
        )


if __name__ == "__main__":
    unittest.main()
