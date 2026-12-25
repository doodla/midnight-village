"""`just play-through`'s film and strips, without a browser.

The film (tool/phone_frames/film.py) on seeded pictures: near-identical frames collapse
into one with a count, every kept frame has its line in film.jsonl, numbered for the
whole game; the strip's layout (strip.py): pages within what a model reads whole,
phones wide enough to read, a second film laid beside; the phone's width written once
(a run at 411 was lost at "Done -> 02" because answers were read at 412); the recipe
takes one slot of the heavy queue; every table the tool makes is seeded, on a fresh
database of the film's own (seeded.py, run.sh).

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import ast
import asyncio
import importlib.util
import inspect
import io
import json
import random
import re
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
FRAMES = ROOT / "tool" / "phone_frames"
sys.path.insert(0, str(FRAMES))
sys.path.insert(0, str(ROOT / "tool"))
import checks  # noqa: E402
import film  # noqa: E402
import lined_up  # noqa: E402
import page_probe  # noqa: E402
import play_through  # noqa: E402
import strip  # noqa: E402
from repo_files import checkout_files  # noqa: E402
from seeded import Seeded, seeds  # noqa: E402

PILLOW = importlib.util.find_spec("PIL") is not None
SIZE = (page_probe.FILM_WIDTH, page_probe.HEIGHT)


def screen(seed, caret=False, size=SIZE):
    """A seeded screen as JPEG bytes: coloured blocks, a caret when asked."""
    from PIL import Image, ImageDraw

    rng = random.Random(seed)
    im = Image.new("RGB", size, (rng.randrange(256), 40, 60))
    d = ImageDraw.Draw(im)
    for _ in range(12):
        x, y = rng.randrange(size[0] - 60), rng.randrange(size[1] - 60)
        d.rectangle(
            (x, y, x + 60, y + 60), fill=tuple(rng.randrange(256) for _ in "rgb")
        )
    if caret:
        d.rectangle((100, 300, 101, 322), fill=(255, 255, 255))
    out = io.BytesIO()
    im.save(out, "JPEG", quality=60)
    return out.getvalue()


class Clock:
    def __init__(self):
        self.now = 1000.0

    def __call__(self):
        return self.now


def lines(folder):
    return [
        json.loads(x) for x in (Path(folder) / "film.jsonl").read_text().splitlines()
    ]


@unittest.skipUnless(PILLOW, "Pillow is not installed")
class TheFilm(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.clock = Clock()
        self.film = film.Film(self.dir, clock=self.clock)

    def test_a_blinking_caret_collapses_into_one_frame_with_its_count(self):
        self.film.begin("01 first screen", "motion")
        for i in range(6):
            self.clock.now += 0.5
            self.film.frame(screen(7, caret=i % 2 == 1), 100 + i * 500, "motion")
        self.film.close()
        got = lines(self.dir)
        self.assertEqual(len(got), 1)
        self.assertEqual(got[0]["count"], 6)
        self.assertEqual(len(list((Path(self.dir) / "frames").iterdir())), 1)

    def test_frames_are_numbered_for_the_whole_game_across_moments(self):
        self.film.begin("02 Bea joins (socket)", "motion")
        self.film.frame(screen(1), 10, "motion")
        self.clock.now += 0.25
        self.film.frame(screen(2), 260, "motion")
        self.film.begin("02 table, four seated", "still")
        self.clock.now += 0.1
        # The same picture as the moment before: a new moment keeps it.
        self.film.frame(screen(2), 900, "still")
        self.film.begin("g1 Drunk: 09 -> end board reveal", "motion", slowed=True)
        self.film.frame(screen(3), 1500, "motion")
        self.film.close()
        got = lines(self.dir)
        self.assertEqual([x["n"] for x in got], [1, 2, 3, 4])
        self.assertEqual(got[1]["ms"], 250)
        self.assertEqual(
            [(x["moment"], x["kind"], x["slowed"]) for x in got],
            [
                ("02 Bea joins (socket)", "motion", False),
                ("02 Bea joins (socket)", "motion", False),
                ("02 table, four seated", "still", False),
                ("g1 Drunk: 09 -> end board reveal", "motion", True),
            ],
        )

    def test_each_line_says_number_page_time_moment_and_kind(self):
        self.film.begin("Start a table -> 02", "motion")
        self.film.frame(screen(4), 1234.4, "motion")
        self.film.close()
        (line,) = lines(self.dir)
        self.assertEqual(
            set(line), {"n", "file", "t", "ms", "moment", "kind", "slowed", "count"}
        )
        self.assertEqual(line["t"], 1234)
        self.assertTrue((Path(self.dir) / line["file"]).is_file())

    def test_the_index_lists_every_moment_its_frames_pages_and_the_lost_one(self):
        self.film.begin("03 set-up", "still")
        self.film.frame(screen(5), 0, "still")
        self.film.begin("Done -> 02", "motion")
        self.film.frame(screen(6), 50, "motion")
        self.film.close()
        lost = {
            "at": "Done -> 02",
            "why": "its answer is not where the map pass saw it",
        }
        index = self.film.index(lost, {"03 set-up": ["strip-001.png"]})
        saved = json.loads((Path(self.dir) / "moments.json").read_text())
        self.assertEqual(saved, index)
        self.assertEqual(saved["lost"]["at"], "Done -> 02")
        self.assertEqual(
            [(m["name"], m["frames"], m["pages"]) for m in saved["moments"]],
            [("03 set-up", [1], ["strip-001.png"]), ("Done -> 02", [2], [])],
        )


@unittest.skipUnless(PILLOW, "Pillow is not installed")
class AnOpeningsSteps(unittest.TestCase):
    """A scanned link's own page is up in the camera's first picture, and only fades
    after it: no step was seen, and the opening was said to have shown nothing."""

    def shots(self, first):
        from PIL import Image, ImageDraw

        shots = []
        for at, words in ((10.2, first), (10.6, True)):
            img = Image.new("RGB", (411, 915), "#14172F")
            if words:
                ImageDraw.Draw(img).rectangle((24, 240, 387, 360), fill="#E9E2D0")
            held = io.BytesIO()
            img.save(held, "JPEG")
            shots.append((at, held.getvalue()))
        return shots

    def test_a_page_drawn_in_the_first_picture_is_its_first_step(self):
        self.assertEqual(
            [t for t, _ in page_probe.changes(self.shots(True), 10)], [0.2]
        )

    def test_an_empty_first_picture_is_none(self):
        self.assertEqual(
            [t for t, _ in page_probe.changes(self.shots(False), 10)], [0.6]
        )


class TheStripLayout(unittest.TestCase):
    def test_a_page_fits_what_a_model_reads_and_each_phone_is_legible(self):
        for two in (False, True):
            w, h = strip.page_size(SIZE, two)
            self.assertLessEqual(max(w, h), strip.LONG)
        self.assertGreaterEqual(strip.PHONE, 390)
        self.assertGreaterEqual(strip.COLUMNS, 2)

    def test_a_long_burst_goes_on_over_pages_one_film_takes_every_column(self):
        pages = strip.rows(9)
        self.assertEqual([len(p) for p in pages], [4, 4, 1])
        self.assertEqual([c for _, _, c in pages[1]], [0, 1, 2, 3])
        self.assertEqual(pages[2], [(0, 8, 0)])

    def test_mains_film_lies_beside_on_the_right_half(self):
        pages = strip.rows(5, 2)
        self.assertEqual(len(pages), 3)
        self.assertEqual(pages[0], [(0, 0, 0), (0, 1, 1), (1, 0, 2), (1, 1, 3)])
        self.assertEqual(pages[2], [(0, 4, 0)])
        self.assertGreater(
            strip.x_of(2, True) - strip.x_of(1, True), strip.PHONE + strip.GAP
        )
        w, _ = strip.page_size(SIZE, True)
        self.assertLessEqual(strip.x_of(3, True) + strip.PHONE, w)

    def test_a_moment_without_frames_still_has_its_row(self):
        self.assertEqual(strip.rows(0), [[]])

    def test_a_frame_too_tall_to_read_is_refused_not_shrunk(self):
        with self.assertRaises(ValueError):
            strip.page_size((411, 2000), False)

    def test_moments_only_main_has_follow_in_their_own_rows(self):
        mine = [("a", [1]), ("b", [2])]
        theirs = [("b", [3]), ("c", [4])]
        got = strip.moments(mine, theirs)
        self.assertEqual(got, [("a", [1], []), ("b", [2], [3]), ("c", [], [4])])


@unittest.skipUnless(PILLOW, "Pillow is not installed")
class TheStripPages(unittest.TestCase):
    def test_a_slowed_burst_is_marked_on_every_frame_and_pages_are_in_bounds(self):
        from PIL import Image

        d = tempfile.mkdtemp()
        clock = Clock()
        f = film.Film(d, clock=clock)
        f.begin("01 first screen", "still")
        f.frame(screen(10), 0, "still")
        f.begin("g1 Drunk: Start the game -> deal -> 04", "motion", slowed=True)
        for i in range(5):
            clock.now += 0.2
            f.frame(screen(20 + i), 100 * i, "motion")
        f.close()
        pages = strip.draw(d)
        self.assertEqual(pages["01 first screen"], ["strip-001.png"])
        self.assertEqual(len(pages["g1 Drunk: Start the game -> deal -> 04"]), 2)
        for name in ("strip-001.png", "strip-002.png", "strip-003.png"):
            with Image.open(Path(d) / name) as im:
                self.assertLessEqual(max(im.size), strip.LONG)
                corner = im.convert("RGB").getpixel((1, strip.HEAD + 1))
                slowed = name != "strip-001.png"
                self.assertEqual(corner == (255, 90, 90), slowed, name)
        self.assertEqual(strip.label(lines(d)[2]), "#3  +400 ms  SLOWED")


class TheWidth(unittest.TestCase):
    def test_the_speed_width_is_written_once_its_default(self):
        found = []
        for path in checkout_files(FRAMES, suffixes=(".py", ".sh")):
            for text in path.read_text().splitlines():
                # 412, or half of it (the middle of the screen, for a touch).
                if re.search(r"(?<![\d.])(412|206)(?![\d])", text):
                    found.append(f"{path.name}: {text.strip()}")
        self.assertEqual(found, ["page_probe.py: WIDTH = 412"], "\n".join(found))

    def test_an_answer_is_read_at_the_runs_width_never_a_default(self):
        self.assertIs(
            inspect.signature(checks.shows).parameters["width"].default, inspect._empty
        )

    def test_a_film_is_made_at_the_owners_width_and_speed_numbers_keep_theirs(self):
        self.assertEqual(page_probe.phone_width(None, ""), page_probe.WIDTH)
        self.assertEqual(page_probe.phone_width(None, "frontend/build/x"), 411)
        self.assertEqual(page_probe.phone_width(360, "frontend/build/x"), 360)


class TheCommand(unittest.TestCase):
    def test_an_unknown_table_fails_before_anything_is_built_naming_the_tables(self):
        err = io.StringIO()
        old, sys.stderr = sys.stderr, err
        try:
            code = play_through.main(["--table", "nine"])
        finally:
            sys.stderr = old
        self.assertEqual(code, 2)
        self.assertIn("four", err.getvalue())

    def test_it_films_through_phone_frames_and_keeps_its_numbers_beside(self):
        args = play_through.options().parse_args(
            ["--moments", "end board", "--slow-at", "deal"]
        )
        cmd = play_through.command(args, Path("/out"))
        self.assertEqual(cmd[0], str(FRAMES / "run.sh"))
        joined = " ".join(cmd)
        for part in (
            "--film /out",
            "--out /out/pf.json",
            "--moments end board",
            "--slow-at deal",
            "--games 1",
        ):
            self.assertIn(part, joined)

    def test_the_recipe_takes_one_slot_of_the_heavy_queue(self):
        text = (ROOT / "justfile").read_text()
        body = text.split("\nplay-through *args:\n", 1)[1].splitlines()[0]
        self.assertIn("tool/heavy.py", body)
        self.assertNotIn("--alone", body)

    def test_the_script_brings_every_package_its_own_files_import(self):
        """play-through-2 filmed both games, then lost at beside.py's `from PIL import
        Image`: its header declared nothing and Pillow is imported inside a function."""
        header = (FRAMES / "play_through.py").read_text().split("# ///", 2)[1]
        declared = header.split("dependencies =", 1)[1].splitlines()[0].lower()
        seen, todo, needs = set(), ["play_through"], {}
        while todo:
            name = todo.pop()
            if name in seen:
                continue
            seen.add(name)
            path = next(
                (
                    d / f"{name}.py"
                    for d in (FRAMES, ROOT / "tool")
                    if (d / f"{name}.py").exists()
                ),
                None,
            )
            if path is None:
                continue
            for node in ast.walk(ast.parse(path.read_text())):
                if isinstance(node, ast.Import):
                    names = [a.name.split(".")[0] for a in node.names]
                elif (
                    isinstance(node, ast.ImportFrom) and node.module and not node.level
                ):
                    names = [node.module.split(".")[0]]
                else:
                    continue
                for n in names:
                    todo.append(n)
                    if n == "PIL":
                        needs.setdefault("pillow", path.name)
        for package, where in needs.items():
            with self.subTest(package=package):
                self.assertIn(
                    package,
                    declared,
                    f"tool/phone_frames/play_through.py:4: {where} imports {package}"
                    " but the script's header does not bring it. Fix: add it, pinned"
                    " as run.sh pins it.",
                )


class Route:
    """A request Playwright holds: its method, address and body, and what went on."""

    def __init__(self, method, url, body):
        self.request = type(
            "Request", (), {"method": method, "url": url, "post_data": body}
        )()
        self.sent = "never sent on"

    async def continue_(self, post_data=None):
        self.sent = post_data


class TheSeededTables(unittest.TestCase):
    """Two plays of one commit make the same tables: every one the tool makes, by a
    phone or a bot, carries the seed (a new random code was a new QR and new badges on
    6 of 11 stills of main played against main)."""

    API = "http://127.0.0.1:40123/api"

    def routed(self, seeded, method, url, body):
        route = Route(method, url, json.dumps(body))
        asyncio.run(seeded.route(route))
        return "untouched" if route.sent is None else json.loads(route.sent)

    def test_a_table_made_by_a_phone_carries_the_seed_and_keeps_its_own_words(self):
        body = {"game_type": "onuw", "defaults": "v2"}
        sent = self.routed(Seeded(7), "POST", self.API + "/lobbies/", body)
        self.assertEqual(sent, {**body, "debug": {"seed": 7}})

    def test_a_deal_carries_the_seed_and_the_scripts_forced_roles(self):
        seeded = Seeded(7)
        url = self.API + "/onuw/lobbies/ABC234/start/"
        self.assertEqual(seeded.body(url, {}), {"debug": {"seed": 7}})
        seeded.forced.update({"player_roles": {"1": "Drunk"}, "center": ["Seer"]})
        self.assertEqual(
            self.routed(seeded, "POST", url, {})["debug"],
            {"seed": 7, "forced_assignment": seeded.forced},
        )

    def test_every_other_request_goes_on_as_it_was(self):
        seeded = Seeded(7)
        for method, path in (
            ("GET", "/lobbies/"),
            ("POST", "/lobbies/ABC234/join/"),
            ("POST", "/onuw/games/1/vote/"),
            ("POST", "/auth/guest/"),
        ):
            self.assertEqual(
                self.routed(seeded, method, self.API + path, {"a": 1}),
                "untouched" if method == "GET" else {"a": 1},
            )
        self.assertFalse(seeds(self.API + "/lobbies/ABC234/join/"))
        self.assertTrue(seeds(self.API + "/lobbies/"))

    def test_every_phone_and_every_bot_seeds_what_it_makes(self):
        tree = ast.parse((FRAMES / "phone_frames.py").read_text())
        found = {
            node.name: ast.unparse(node)
            for node in ast.walk(tree)
            if isinstance(node, ast.AsyncFunctionDef)
        }
        self.assertIn(".seeded.watch(page)", found["phone"])
        self.assertIn("self.seeded.body(", found["call"])
        tables = [
            node
            for node in ast.walk(tree)
            if isinstance(node, ast.Call) and ast.unparse(node.func) == "Table"
        ]
        self.assertEqual(len(tables), 3, "the join, host and guest legs' tables")
        for node in tables:
            self.assertEqual(ast.unparse(node.args[5]), "args.seeded.forced")

    def test_a_bots_deal_keeps_its_own_debug_and_gains_the_seed_and_the_roles(self):
        seeded = Seeded(7)
        seeded.forced.update({"player_roles": {"9": "Seer"}, "center": ["Drunk"]})
        url = self.API + "/onuw/lobbies/ABC234/start/"
        sent = seeded.body(url, {"debug": {"note": "guest leg"}})
        self.assertEqual(
            sent["debug"],
            {"note": "guest leg", "seed": 7, "forced_assignment": seeded.forced},
        )

    def test_each_film_gets_a_fresh_database_of_its_own_dropped_after(self):
        text = (FRAMES / "run.sh").read_text()
        self.assertIn("db=midnight_village_harness_pf_$api_port", text)
        self.assertIn("HARNESS_DB_NAME=$db exec just harness-serve", text)
        self.assertIn("dropdb --if-exists", text)
        serve = (ROOT / "backend" / "justfile").read_text()
        recipe = serve.split("\nharness-serve:\n", 1)[1].split("\n\n", 1)[0]
        self.assertIn("^midnight_village_harness_[A-Za-z0-9_]+$", recipe)
        self.assertIn('dropdb --if-exists "${pg[@]}" "$db"', recipe)


@unittest.skipUnless(PILLOW, "Pillow is not installed")
class WhereTwoStillsDiffer(unittest.TestCase):
    def stills(self):
        from PIL import Image, ImageDraw

        rng = random.Random(236)
        a = Image.new("RGB", SIZE, (24, 22, 30))
        draw = ImageDraw.Draw(a)
        for _ in range(40):
            x, y = rng.randrange(SIZE[0] - 20), rng.randrange(SIZE[1] - 20)
            draw.rectangle([x, y, x + 12, y + 12], fill=(200, 190, 170))
        b = a.copy()
        ImageDraw.Draw(b).rectangle([180, 600, 200, 612], fill=(250, 250, 250))
        return a, b

    def test_the_box_holds_what_differs_and_a_margin_and_leaves_the_clock_out(self):
        a, b = self.stills()
        from PIL import ImageDraw

        ImageDraw.Draw(b).rectangle([300, 20, 340, 40], fill=(255, 0, 0))
        clock = {"x": 300, "y": 20, "w": 40, "h": 20}
        box = strip.differing_box(a, b, [clock])
        self.assertEqual(box, (170, 590, 211, 623))
        self.assertIsNone(strip.differing_box(a, a.copy()))

    def test_a_small_part_is_drawn_four_times_the_phones_size_on_both_sides(self):
        a, b = self.stills()
        tall = strip.phone_height(SIZE)
        columns, times = strip.still_parts(a, b, [], tall)
        self.assertEqual([c.size for c in columns], [(strip.PHONE, tall)] * 2)
        self.assertEqual(times, strip.ZOOM)
        self.assertIsNone(strip.still_parts(a, a.copy(), [], tall))

    def boards(self):
        """Main's board of four names, each with its plate a gap under it; the
        change's the same board 8 px lower, Cal's plate up over the foot of his name."""
        from PIL import Image, ImageDraw

        rng = random.Random(258)
        main = Image.new("RGB", SIZE, (24, 22, 30))
        draw = ImageDraw.Draw(main)
        for _ in range(60):
            x, y = rng.randrange(SIZE[0] - 30), rng.randrange(40, SIZE[1] - 30)
            draw.rectangle([x, y, x + 20, y + 20], fill=(90, 90, 140))
        names = [(60, 200), (260, 200), (60, 420), (160, 560)]
        change = Image.new("RGB", SIZE, (24, 22, 30))
        change.paste(main.crop((0, 0, SIZE[0], SIZE[1] - 8)), (0, 8))
        for side, dy in ((main, 0), (change, 8)):
            d = ImageDraw.Draw(side)
            for i, (x, y) in enumerate(names):
                d.rectangle([x, y + dy, x + 50, y + 16 + dy], fill=(40, 40, 90))
                for k in range(4):
                    d.rectangle(
                        [x + 6 + 11 * k, y + 3 + dy, x + 12 + 11 * k, y + 13 + dy],
                        fill=(250, 250, 250),
                    )
                lift = 12 if side is change and i == 3 else 0
                d.rectangle(
                    [x + 10, y + 24 + dy - lift, x + 40, y + 44 + dy - lift],
                    fill=(240, 230, 200),
                )
        return change, main

    def test_a_board_moved_a_few_px_is_lined_up_and_the_plate_on_a_name_enlarged(self):
        change, main = self.boards()
        tall = strip.phone_height(SIZE)
        box = strip.differing_box(change, main)
        whole = strip.enlarged(change, main, [(box, box)], tall)
        columns, times = strip.still_parts(change, main, [], tall)
        found = lined_up.parts(change, main)
        self.assertEqual(len(found), 1)
        (mine, theirs), name = found[0], (160, 568, 210, 584)
        self.assertTrue(mine[0] <= name[0] and mine[1] <= name[1])
        self.assertTrue(mine[2] >= name[2] and mine[3] >= name[3])
        self.assertEqual((theirs[0] - mine[0], theirs[1] - mine[1]), (0, -8))
        self.assertGreaterEqual(times, 3)
        self.assertGreaterEqual(times / (whole[1] if whole else 1.2), 2.5)
        self.assertEqual(columns[0].size, columns[1].size)

    def test_the_time_into_its_moment_is_under_every_frame_of_both_films(self):
        said = []
        real = strip.label

        def label(line):
            said.append(real(line))
            return said[-1]

        change, main = tempfile.mkdtemp(), tempfile.mkdtemp()
        for folder in (change, main):
            clock = Clock()
            f = film.Film(folder, clock=clock)
            f.begin("g1 Drunk: 09 -> end board reveal", "motion")
            for i in range(3):
                clock.now += 0.4
                f.frame(screen(258 + i), 0, "motion")
            f.close()
        with mock.patch.object(strip, "label", label):
            strip.draw(change, beside=main, out=tempfile.mkdtemp())
        self.assertEqual(len(said), 6)
        for text in said:
            self.assertRegex(text, r"^#\d+  \+\d+ ms")

    def test_a_changed_burst_draws_only_what_differs_and_its_nearest_once(self):
        import beside

        reveal, before = "g1 Drunk: 09 -> end board reveal", "g1 Drunk: 09 vote"
        change, main, out = tempfile.mkdtemp(), tempfile.mkdtemp(), tempfile.mkdtemp()
        for folder, odd in ((change, 900), (main, 901)):
            clock = Clock()
            f = film.Film(folder, clock=clock)
            f.begin(before, "motion")
            for i in range(4):
                clock.now += 0.4
                f.frame(screen(100 + i), 0, "motion")
            f.begin(reveal, "motion")
            for i in range(8):
                clock.now += 0.4
                f.frame(screen(odd if i == 6 else 300 + i), 0, "motion")
            f.close()
        facts = {"ref": "seeded", "table": "four", "moments": "", "games": 1}
        data = beside.write(out, change, main, facts)
        moment = {m["moment"]: m for m in data["moments"]}
        self.assertEqual(len(moment[before]["pages"]), 2)
        self.assertEqual(len(moment[reveal]["pages"]), 1)
        self.assertEqual(data["open"], moment[reveal]["pages"])
        text = (Path(out) / "READ-ME-FIRST.md").read_text()
        for page in moment[before]["pages"]:
            self.assertNotIn(page, text)


if __name__ == "__main__":
    unittest.main()
