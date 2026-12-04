"""Which build `just phone-frames` measures and how it serves it (tool/phone_frames/app_server.py),
and how a page says which build it ran (page_probe.build_of), without a browser or Flutter.

Plain `just phone-frames` is the default as the deploy makes it: its flags read from
frontend/tool/vercel_build.sh, each path's headers from frontend/vercel.json.
PHONE_FRAMES_FLAGS / PHONE_FRAMES_HEADERS replace them when set; set empty, there are none.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import asyncio
import base64
import contextlib
import io
import json
import sys
import tempfile
import threading
import unittest
import urllib.request
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
FRONT = ROOT / "frontend"
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
import app_server  # noqa: E402
import checks  # noqa: E402
import moments  # noqa: E402
import page_probe  # noqa: E402
import report  # noqa: E402

COOP = "Cross-Origin-Opener-Policy"
COEP = "Cross-Origin-Embedder-Policy"


def written(tmp, name, text):
    path = Path(tmp) / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    return path


def a_frontend(tmp, build_line, vercel):
    written(tmp, "tool/vercel_build.sh", f"set -e\n{build_line}\necho done\n")
    written(tmp, "vercel.json", json.dumps(vercel))
    return Path(tmp)


ISOLATED = {
    "headers": [
        {
            "source": "/((?!assets/|canvaskit/).*)",
            "headers": [{"key": "Cache-Control", "value": "no-cache"}],
        },
        {
            "source": "/((?!classic/|classic$|\\.well-known/|app$).*)",
            "headers": [
                {"key": COOP, "value": "same-origin"},
                {"key": COEP, "value": "credentialless"},
            ],
        },
    ]
}


class DeployedFlags(unittest.TestCase):
    def test_the_default_takes_the_deploys_own_build_line(self):
        with tempfile.TemporaryDirectory() as tmp:
            front = a_frontend(
                tmp,
                'flutter build web --wasm --release --no-web-resources-cdn "${defines[@]}"',
                ISOLATED,
            )
            flags, _, _ = app_server.plan(front, {})
        self.assertEqual(flags, "--wasm --no-web-resources-cdn")

    def test_a_deploy_of_javascript_only_has_no_flags(self):
        with tempfile.TemporaryDirectory() as tmp:
            front = a_frontend(tmp, 'flutter build web --release "${defines[@]}"', {})
            flags, rules, _ = app_server.plan(front, {})
        self.assertEqual(flags, "")
        self.assertEqual(app_server.headers_for(rules, "/"), [])

    def test_the_real_deploy_line_is_read(self):
        flags = app_server.deployed_flags(FRONT / "tool" / "vercel_build.sh")
        self.assertNotIn("$", flags)
        self.assertNotIn("--release", flags.split())

    def test_a_line_it_cannot_read_cleanly_stops_with_the_reason(self):
        for line, why in (
            ("echo no build here", "no line"),
            (
                'flutter build web --release "${defines[@]}"\n'
                'flutter build web --wasm "${defines[@]}"',
                "2 lines",
            ),
            ('flutter build web --release $EXTRA "${defines[@]}"', "$EXTRA"),
            ('flutter build web --release "${defines[@]}" \\', "continues"),
        ):
            with self.subTest(line=line), tempfile.TemporaryDirectory() as tmp:
                path = written(tmp, "vercel_build.sh", line + "\n")
                with self.assertRaises(ValueError) as e:
                    app_server.deployed_flags(path)
                self.assertIn(why, str(e.exception))


class DeployedHeaders(unittest.TestCase):
    def rules(self):
        return app_server.deployed_headers(FRONT / "vercel.json")

    def test_each_path_gets_what_vercel_json_gives_it(self):
        rules = app_server.vercel_rules(ISOLATED)
        page = dict(app_server.headers_for(rules, "/"))
        self.assertEqual(page[COOP], "same-origin")
        self.assertEqual(page[COEP], "credentialless")
        self.assertEqual(page["Cache-Control"], "no-cache")
        art = dict(app_server.headers_for(rules, "/assets/a/b.png"))
        self.assertNotIn("Cache-Control", art)
        self.assertEqual(art[COEP], "credentialless")
        self.assertEqual(
            app_server.headers_for(rules, "/classic/main.dart.js"),
            [("Cache-Control", "no-cache")],
        )
        self.assertNotIn(COOP, dict(app_server.headers_for(rules, "/classic")))

    def test_the_real_vercel_json_is_read_for_the_page_and_its_drawing_files(self):
        rules = self.rules()
        for path in ("/", "/index.html", "/main.dart.wasm", "/canvaskit/skwasm.wasm"):
            with self.subTest(path=path):
                said = dict(app_server.headers_for(rules, path))
                self.assertEqual(said.get(COOP), "same-origin")
                self.assertEqual(said.get(COEP), "credentialless")

    def test_a_later_rule_wins_for_the_same_header(self):
        rules = app_server.vercel_rules(
            {
                "headers": [
                    {"source": "/(.*)", "headers": [{"key": "X-A", "value": "1"}]},
                    {"source": "/a", "headers": [{"key": "x-a", "value": "2"}]},
                ]
            }
        )
        self.assertEqual(app_server.headers_for(rules, "/a"), [("x-a", "2")])
        self.assertEqual(app_server.headers_for(rules, "/b"), [("X-A", "1")])

    def test_an_optional_group_and_a_literal_dot(self):
        rules = app_server.vercel_rules(
            {
                "headers": [
                    {"source": "/x.json", "headers": [{"key": "A", "value": "1"}]},
                    {"source": "/c{/(.*)}?", "headers": [{"key": "B", "value": "2"}]},
                ]
            }
        )
        self.assertEqual(app_server.headers_for(rules, "/x.json"), [("A", "1")])
        self.assertEqual(app_server.headers_for(rules, "/xxjson"), [])
        for path in ("/c", "/c/", "/c/d/e"):
            self.assertEqual(app_server.headers_for(rules, path), [("B", "2")], path)
        self.assertEqual(app_server.headers_for(rules, "/cd"), [])

    def test_path_syntax_it_does_not_know_stops_with_the_reason(self):
        for source in ("/:name", "/a*", "/(unclosed"):
            with self.subTest(source=source), self.assertRaises(ValueError) as e:
                app_server.vercel_rules(
                    {"headers": [{"source": source, "headers": []}]}
                )
            self.assertIn(source, str(e.exception))


class Plan(unittest.TestCase):
    def front(self, tmp):
        return a_frontend(
            tmp,
            'flutter build web --wasm --release --no-web-resources-cdn "${defines[@]}"',
            ISOLATED,
        )

    def test_plain_follows_the_checkouts_own_files_whatever_they_say(self):
        own = {
            "headers": [
                {"source": "/(.*)", "headers": [{"key": "X-Own", "value": "1"}]}
            ]
        }
        with tempfile.TemporaryDirectory() as tmp:
            front = a_frontend(tmp, "flutter build web --source-maps --release", own)
            flags, rules, said = app_server.plan(front, {})
            self.assertEqual(flags, "--source-maps")
            self.assertEqual(app_server.headers_for(rules, "/"), [("X-Own", "1")])
            self.assertIn("as deployed", said)

    def test_flags_and_headers_set_replace_the_deploys_own(self):
        with tempfile.TemporaryDirectory() as tmp:
            front = self.front(tmp)
            env = {"PHONE_FRAMES_FLAGS": " --wasm  ", "PHONE_FRAMES_HEADERS": "X-C: 3"}
            flags, rules, said = app_server.plan(front, env)
            self.assertEqual(flags, "--wasm")
            self.assertEqual(app_server.headers_for(rules, "/assets/x"), [("X-C", "3")])
            self.assertIn("PHONE_FRAMES_FLAGS", said)
            self.assertIn("PHONE_FRAMES_HEADERS", said)

    def test_set_empty_means_none_never_the_deploys_own(self):
        with tempfile.TemporaryDirectory() as tmp:
            front = self.front(tmp)
            env = {"PHONE_FRAMES_FLAGS": "", "PHONE_FRAMES_HEADERS": ""}
            flags, rules, said = app_server.plan(front, env)
            self.assertEqual(flags, "")
            for path in ("/", "/index.html", "/canvaskit/canvaskit.wasm"):
                self.assertEqual(app_server.headers_for(rules, path), [], path)
            self.assertTrue(said.endswith(": flutter build web --release"), said)
            flags, rules, _ = app_server.plan(front, {"PHONE_FRAMES_HEADERS": ""})
            self.assertEqual(flags, "--wasm --no-web-resources-cdn")
            self.assertEqual(app_server.headers_for(rules, "/"), [])

    def test_bad_override_headers_stop_before_any_build(self):
        with tempfile.TemporaryDirectory() as tmp:
            front = self.front(tmp)
            out = Path(tmp) / "rules.json"
            env = {"PHONE_FRAMES_HEADERS": "Bad"}
            with contextlib.redirect_stdout(io.StringIO()) as said:
                self.assertEqual(
                    app_server.main(["plan", str(front), str(out)], env), 2
                )
            self.assertIn("no ':'", said.getvalue())
            self.assertFalse(out.exists())

    def test_plan_writes_the_rules_and_prints_the_flags_then_what_it_is(self):
        with tempfile.TemporaryDirectory() as tmp:
            front = self.front(tmp)
            out = Path(tmp) / "rules.json"
            with contextlib.redirect_stdout(io.StringIO()) as said:
                self.assertEqual(app_server.main(["plan", str(front), str(out)], {}), 0)
            first, second = said.getvalue().splitlines()
            self.assertEqual(first, "--wasm --no-web-resources-cdn")
            self.assertIn("vercel_build.sh", second)
            self.assertIn("vercel.json", second)
            rules = app_server.load_rules(out)
            self.assertEqual(
                dict(app_server.headers_for(rules, "/"))[COOP], "same-origin"
            )


class Serving(unittest.TestCase):
    def test_the_server_sends_each_paths_headers_and_a_missing_path_is_the_page(self):
        with tempfile.TemporaryDirectory() as web:
            written(web, "index.html", "<p>page</p>")
            written(web, "assets/a.txt", "art")
            server = app_server.server(web, 0, app_server.vercel_rules(ISOLATED))
            port = server.server_address[1]
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                with urllib.request.urlopen(f"http://127.0.0.1:{port}/play/x") as r:
                    self.assertEqual(r.read(), b"<p>page</p>")
                    self.assertEqual(r.headers[COEP], "credentialless")
                    self.assertEqual(r.headers["Cache-Control"], "no-cache")
                with urllib.request.urlopen(
                    f"http://127.0.0.1:{port}/assets/a.txt"
                ) as r:
                    self.assertEqual(r.headers[COOP], "same-origin")
                    self.assertIsNone(r.headers["Cache-Control"])
            finally:
                server.shutdown()
                server.server_close()


class BuildOf(unittest.TestCase):
    """page_probe.build_of: the app's code and drawing library, from the files fetched."""

    def test_the_wasm_build_is_named_by_its_files(self):
        got = page_probe.build_of(
            [
                ["http://x/flutter_bootstrap.js", 50],
                ["http://x/main.dart.mjs", 300],
                ["http://x/main.dart.wasm", 900],
                ["http://x/canvaskit/skwasm.js", 400],
                ["http://x/canvaskit/skwasm.wasm", 1200],
            ],
            True,
        )
        self.assertEqual(got["code"], "main.dart.wasm")
        self.assertEqual(got["code_ms"], 900)
        self.assertEqual(got["drawing"], "skwasm")
        self.assertEqual(got["drawing_ms"], 1200)
        said = page_probe.build_said(got)
        self.assertIn("main.dart.wasm", said)
        self.assertIn("skwasm", said)
        self.assertIn("cross-origin isolated", said)
        self.assertNotIn("not cross-origin", said)

    def test_the_javascript_build_with_canvaskit_from_the_cdn(self):
        got = page_probe.build_of(
            [
                ["http://x/main.dart.js", 700],
                [
                    "https://www.gstatic.com/flutter-canvaskit/abc/chromium/canvaskit.wasm",
                    1500,
                ],
            ],
            False,
        )
        self.assertEqual((got["code"], got["drawing"]), ("main.dart.js", "CanvasKit"))
        self.assertIn("not cross-origin isolated", page_probe.build_said(got))

    def test_files_not_fetched_are_said_never_a_time(self):
        got = page_probe.build_of([["http://x/assets/a.png", 5]], False)
        self.assertIsNone(got["code"])
        self.assertIsNone(got["code_ms"])
        self.assertIsNone(got["drawing_ms"])
        said = page_probe.build_said(got)
        self.assertIn("no app code", said)
        self.assertIn("no drawing library", said)

    def test_the_heavy_skwasm_is_its_own_name(self):
        got = page_probe.build_of([["http://x/canvaskit/skwasm_heavy.wasm", 9]], True)
        self.assertEqual(got["drawing"], "skwasm_heavy")


class Opened(unittest.TestCase):
    """report.opened: the run says what the app opened as, from its first screens."""

    def note(self, code, drawing, isolated):
        files = [[f"http://x/{code}", 1], [f"http://x/canvaskit/{drawing}", 2]]
        return {"first_frame": 9, **page_probe.build_of(files, isolated)}

    def test_each_way_it_opened_is_said_once_and_skwasm_says_where_its_time_is(self):
        note = self.note("main.dart.wasm", "skwasm.wasm", True)
        rows = [{"name": "a", "note": note}, {"name": "b"}, {"name": "c", "note": note}]
        lines = report.opened(rows)
        self.assertEqual(sum("opened as" in line for line in lines), 1)
        self.assertIn(
            "main.dart.wasm, drawing with skwasm, cross-origin isolated", lines[0]
        )
        self.assertTrue(any("causes.py" in line for line in lines))

    def test_canvaskit_has_no_drawing_thread_line(self):
        note = self.note("main.dart.js", "canvaskit.wasm", False)
        lines = report.opened([{"name": "a", "note": note}])
        self.assertEqual(len(lines), 1)
        self.assertIn("CanvasKit", lines[0])

    def test_a_run_without_a_first_screen_says_it_did_not_see(self):
        self.assertIn("not seen", report.opened([{"name": "a"}])[0])


class ColdPage:
    """A first load whose words are in semantics before its own thread draws them:
    the page is `blank` until semantics show "Join", then each crop is the next of
    `crops` (the last one stays)."""

    measuring = False
    inflight = 0
    sent = ()
    width = page_probe.WIDTH

    def __init__(self, crops):
        self.crops, self.there = list(crops), False
        fake = self

        class Inner:
            async def goto(self, url, **_k):
                return None

            async def wait_for_function(self, js, **_k):
                return None

            async def wait_for_selector(self, sel, **_k):
                fake.there = True

            async def evaluate(self, js, arg=None):
                if js == page_probe.FIND_ANY:
                    box = {"x": 20, "y": 760, "w": 360, "h": 50, "label": "Join"}
                    return {**box, "role": "button"} if fake.there else None
                if "window.__pf.seen" in js:
                    return {"Join": 1.0}
                return 1e9

            async def screenshot(self, clip=None, **_k):
                if not clip:
                    return b"blank"
                crop = fake.crops[0]
                if len(fake.crops) > 1:
                    fake.crops.pop(0)
                return crop.encode()

        self.page = Inner()

    async def want(self, markers):
        return None

    async def touch(self, x, y):
        return None

    async def seen(self, *_a):
        return "Join"


class ColdAnswer(unittest.TestCase):
    def test_a_first_screen_is_kept_once_drawn_not_when_its_words_arrive(self):
        page = ColdPage(["blank", "blank", "Join", "Join"])

        class Args:
            app, dump = "http://x", False

        r = moments.Run(Args(), page, None, {}, False)

        async def no_wait(*_a):
            return None

        with (
            mock.patch.object(moments.asyncio, "sleep", no_wait),
            mock.patch.object(checks, "png", lambda b: b.decode()),
            mock.patch.object(checks, "cut", lambda img, box, k=1.0: img),
            mock.patch.object(checks, "differs", lambda a, b: 0.0 if a == b else 0.9),
        ):
            asyncio.run(r.cold("first screen", "/join/ABC", ["Join"]))
        answer = r.expect["first screen"]["answer"]
        self.assertEqual(base64.b64decode(answer["png"]).decode(), "Join")


if __name__ == "__main__":
    unittest.main()
