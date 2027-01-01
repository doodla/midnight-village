"""Which build `just phone-frames` measures (tool/phone_frames/build_kind.sh): the one
players get unless asked, with the live build's own flags and headers; that run.sh builds
that one, again whenever what it is built from changed; and that a phone which ran
another ends the run (build_ran.py).

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import asyncio
import http.client
import json
import os
import re
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from pathlib import Path
from typing import ClassVar
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
FRAMES = ROOT / "tool" / "phone_frames"
sys.path.insert(0, str(FRAMES))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import app_server  # noqa: E402
import build_ran  # noqa: E402
from waits import BOUND  # noqa: E402

SAID = (
    f'set -euo pipefail; . "{FRAMES}/build_kind.sh";'
    ' printf "%s\\n" "${flags[*]}" "$headers" "$folder"'
)


def ask(**env):
    clean = {k: v for k, v in os.environ.items() if not k.startswith("PHONE_FRAMES_")}
    return subprocess.run(
        ["bash", "-c", SAID],
        env={**clean, **env},
        capture_output=True,
        text=True,
        timeout=BOUND,
    )


def build(**env):
    """(flags, headers, folder)"""
    done = ask(**env)
    if done.returncode:
        raise AssertionError(done.stderr)
    return tuple(done.stdout.split("\n")[:3])


def live_flags():
    """The live build's flags, but --release (run.sh gives it) and its defines."""
    script = (ROOT / "frontend" / "tool" / "vercel_build.sh").read_text()
    (line,) = re.findall(r"^flutter build web (.*)$", script, re.M)
    return [w for w in line.split() if w.startswith("--") and w != "--release"]


def live_headers():
    """The headers the live app sends with its page that change how it runs."""
    rules = json.loads((ROOT / "frontend" / "vercel.json").read_text())["headers"]
    return [
        (h["key"], h["value"])
        for rule in rules
        for h in rule["headers"]
        if h["key"].startswith("Cross-Origin-")
    ]


class TheBuild(unittest.TestCase):
    def test_plain_is_the_build_players_get_served_as_they_get_it(self):
        flags, headers, folder = build()
        self.assertEqual(flags.split(), live_flags())
        self.assertIn("--wasm", flags)
        self.assertEqual(app_server.headers(headers), live_headers())
        self.assertEqual(folder, "phone_frames")

    def test_the_javascript_build_is_one_word_and_has_a_folder_of_its_own(self):
        flags, headers, folder = build(PHONE_FRAMES_BUILD="js")
        self.assertEqual(flags.split(), [f for f in live_flags() if f != "--wasm"])
        self.assertEqual(app_server.headers(headers), live_headers())
        self.assertRegex(folder, r"^phone_frames_[0-9a-f]{8}$")

    def test_flags_are_added_each_once(self):
        flags, _, folder = build(PHONE_FRAMES_FLAGS="--wasm --no-strip-wasm")
        self.assertEqual(flags.split(), [*live_flags(), "--no-strip-wasm"])
        self.assertNotEqual(folder, "phone_frames")
        same = build(PHONE_FRAMES_FLAGS="--wasm --no-web-resources-cdn")
        self.assertEqual(same, build())

    def test_defines_name_the_folder_too(self):
        one = build(PHONE_FRAMES_DEFINES="FIELD_QUIET=true")[2]
        two = build(PHONE_FRAMES_DEFINES="FIELD_QUIET=false")[2]
        self.assertEqual(len({one, two, "phone_frames"}), 3)

    def test_headers_asked_for_replace_the_default_and_empty_sends_none(self):
        self.assertEqual(build(PHONE_FRAMES_HEADERS="A: b")[1], "A: b")
        self.assertEqual(build(PHONE_FRAMES_HEADERS="")[1], "")

    def test_a_build_it_does_not_know_is_refused(self):
        done = ask(PHONE_FRAMES_BUILD="dart2js")
        self.assertEqual(done.returncode, 2)
        self.assertIn("wasm (the build players get) or js", done.stderr)


# run.sh's own commands, pretended: each says what it was asked in $SAID.
PRETEND = {
    "uv": """case "$*" in
  *"import socket"*) echo 4322 ;;
  *"app_server.py serve"*) exec sleep 60 ;;
  */openings.py*) ;;
  */phone_frames.py*) until grep -q "app_server.py serve" "$SAID"; do sleep 0.02; done ;;
esac""",
    "flutter": """while [ $# -gt 1 ]; do [ "$1" = --output ] && mkdir -p "$2"; shift; done""",
    "node": ":",
    "just": ":",
    "curl": ":",
    "dropdb": ":",
}


class RunSh(unittest.TestCase):
    """run.sh itself, on a pretend app, with nothing built, served or played."""

    def setUp(self):
        self.dir = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.dir)
        tools = self.dir / "bin"
        tools.mkdir()
        for name, does in PRETEND.items():
            says = f'#!/usr/bin/env bash\necho "{name} $*" >> "$SAID"\n{does}\n'
            (tools / name).write_text(says)
            (tools / name).chmod(0o755)
        self.app = self.dir / "frontend"
        (self.dir / "backend").mkdir()
        for path in (
            "lib/a.dart",
            "web/index.html",
            "assets/a",
            "pubspec.lock",
            "vercel.json",
            "web_worker/fill.cjs",
        ):
            (self.app / path).parent.mkdir(parents=True, exist_ok=True)
            (self.app / path).write_text("one\n")
        (self.app / "pubspec.yaml").write_text("name: app\n")
        (self.dir / ".gitignore").write_text("/frontend/build/\n/said\n")
        self.git("init", "-q")
        self.git("add", "-A")
        self.git("commit", "-qm", "app")

    def git(self, *args):
        me = ["-c", "user.name=t", "-c", "user.email=t@t", "-c", "core.hooksPath="]
        subprocess.run(["git", *me, *args], cwd=self.dir, check=True, timeout=BOUND)

    def run_it(self, *args, **env):
        """What run.sh asked of flutter (its build, or "") and of phone_frames.py."""
        said = self.dir / "said"
        said.write_text("")
        clean = {
            k: v
            for k, v in os.environ.items()
            if not k.startswith(("PHONE_FRAMES_", "GIT_"))
        }
        asked = {
            "PATH": f"{self.dir / 'bin'}:{os.environ['PATH']}",
            "SAID": str(said),
            "PHONE_FRAMES_FRONTEND": str(self.app),
            "PHONE_FRAMES_BACKEND": str(self.dir),
            "PHONE_FRAMES_PORT": "4321",
        }
        done = subprocess.run(
            [str(FRAMES / "run.sh"), *args],
            env={**clean, **asked, **env},
            capture_output=True,
            text=True,
            timeout=BOUND,
        )
        self.printed = done.stdout + done.stderr
        if done.returncode:
            raise AssertionError(self.printed)
        self.lines = lines = said.read_text().splitlines()
        (played,) = [x for x in lines if re.search("/(phone_frames|openings).py", x)]
        return " ".join(x for x in lines if x.startswith("flutter ")), played

    def test_the_app_is_built_with_the_builds_flags(self):
        built, _ = self.run_it()
        self.assertIn(" ".join(live_flags()), built)
        built, _ = self.run_it(PHONE_FRAMES_BUILD="js")
        self.assertIn("--no-web-resources-cdn", built)
        self.assertNotIn("--wasm", built)

    def test_the_phone_is_told_which_build_it_must_run(self):
        self.assertIn("--build wasm ", self.run_it()[1])
        self.assertIn("--build js ", self.run_it(PHONE_FRAMES_BUILD="js")[1])

    def served(self):
        """The headers the app's file server was started with."""
        (line,) = [x for x in self.lines if "app_server.py serve" in x]
        return app_server.headers(line.split(" serve ")[1].split(" ", 2)[2])

    def test_the_app_is_served_with_the_live_headers(self):
        played = self.run_it()[1]
        self.assertEqual(self.served(), live_headers())
        self.assertIn("--thread own ", played)

    def test_changed_headers_are_served_and_may_draw_on_the_pages_thread(self):
        for said, sent in (("A: b", [("A", "b")]), ("", [])):
            with self.subTest(said=said):
                played = self.run_it(PHONE_FRAMES_HEADERS=said)[1]
                self.assertEqual(self.served(), sent)
                self.assertIn("--thread any ", played)

    def test_the_same_app_is_built_once(self):
        self.assertTrue(self.run_it()[0])
        self.assertEqual(self.run_it()[0], "")

    def test_a_build_gets_the_apps_worker_and_is_packed_once(self):
        web = str(self.app / "build" / "phone_frames" / "web")
        self.run_it()
        node = [x for x in self.lines if x.startswith("node ")]
        self.assertEqual(len(node), 2, node)
        self.assertIn(f"/web_worker/fill.cjs {web}", node[0])
        self.assertIn(f"/pack.cjs {web} {self.app / 'vercel.json'} ", node[1])
        packed = node[1].split(" ")[-1]
        self.assertFalse(packed.startswith(web), "the worker lists every file in there")
        self.assertIn(
            f" serve {packed} 4322 ", " ".join(x for x in self.lines if " serve " in x)
        )
        self.run_it()
        self.assertEqual([x for x in self.lines if x.startswith("node ")], [])

    def test_an_app_from_before_its_own_worker_is_still_packed(self):
        shutil.rmtree(self.app / "web_worker")
        self.git("add", "-A")
        self.git("commit", "-qm", "before")
        self.run_it()
        (node,) = [x for x in self.lines if x.startswith("node ")]
        self.assertIn("/pack.cjs ", node)

    def test_openings_are_measured_instead_of_a_game_and_serve_themselves(self):
        _, played = self.run_it("--openings", "--runs", "3")
        self.assertIn("/openings.py --build wasm --thread own --packed ", played)
        self.assertTrue(played.endswith(" --openings --runs 3"), played)
        self.assertEqual([x for x in self.lines if "app_server.py serve" in x], [])

    def test_the_stamp_says_which_build_it_is(self):
        stamps = set()
        for name in ("wasm", "js"):
            self.run_it(PHONE_FRAMES_BUILD=name)
        for stamp in (self.app / "build").glob("*/web/.phone_frames"):
            stamps.add(stamp.read_text().strip().split("-flags:")[1])
        self.assertEqual(
            stamps, {"--wasm --no-web-resources-cdn|", "--no-web-resources-cdn|"}
        )

    def test_every_edit_is_another_build(self):
        # `git status` names files: a second edit of one file kept the first one's build.
        self.run_it()
        for path, words in (
            ("lib/a.dart", "two\n"),
            ("lib/a.dart", "three\n"),
            ("lib/new.dart", "one\n"),
            ("lib/new.dart", "two\n"),
            ("web_worker/fill.cjs", "two\n"),
            ("vercel.json", "two\n"),
        ):
            with self.subTest(path=path, words=words):
                (self.app / path).write_text(words)
                self.assertTrue(self.run_it()[0])
                self.assertEqual(self.run_it()[0], "")

    def test_a_new_entry_that_cannot_be_read_is_built_every_time(self):
        def dangling(at):
            at.symlink_to("nowhere")

        def nested(at):
            at.mkdir()
            self.git("init", "-q", str(at))
            (at / "b.dart").write_text("one\n")

        for make in (dangling, nested):
            with self.subTest(make=make.__name__):
                at = self.app / "lib" / make.__name__
                make(at)
                self.assertTrue(self.run_it()[0])
                self.assertTrue(self.run_it()[0])
                self.assertIn("cannot be read", self.printed)
                at.unlink() if at.is_symlink() else shutil.rmtree(at)
        self.run_it()
        self.assertEqual(self.run_it()[0], "")


VERCEL = json.loads((ROOT / "frontend" / "vercel.json").read_text())


@unittest.skipUnless(shutil.which("node"), "Node packs the build")
class AsTheLiveHost(unittest.TestCase):
    """pack.cjs and app_server.py: a file is answered as the live address answers it
    (its own headers, read 24 Dec 2026)."""

    WORDS = b"let words = 'a table of friends';\n" * 200
    FILES: ClassVar[dict[str, bytes]] = {
        "index.html": b"<html>" + b" " * 2000,
        "main.dart.wasm": WORDS,
        "small.json": b"{}",
        "canvaskit/skwasm.js": WORDS,
        "assets/art.webp": WORDS,
        "assets/font.ttf": WORDS,
    }

    def setUp(self):
        self.dir = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.dir)
        web, self.packed = self.dir / "web", self.dir / "packed"
        for name, body in self.FILES.items():
            (web / name).parent.mkdir(parents=True, exist_ok=True)
            (web / name).write_bytes(body)
        config = self.dir / "vercel.json"
        config.write_text(json.dumps(VERCEL))
        node = ["node", str(FRAMES / "pack.cjs"), str(web), str(config)]
        subprocess.run([*node, str(self.packed)], check=True, timeout=BOUND)
        self.log = self.dir / "log"

    def serve(self, net=None):
        served = app_server.server(
            app_server.Packed(self.packed), 0, live_headers(), net, str(self.log)
        )
        # closing waits for the last line of the log, and at most BOUND for an open connection
        served.daemon_threads = False
        served.RequestHandlerClass.timeout = BOUND
        threading.Thread(target=served.serve_forever, daemon=True).start()
        self.addCleanup(served.server_close)
        self.addCleanup(served.shutdown)
        return served.server_address[1]

    def ask(self, port, path, **headers):
        wire = http.client.HTTPConnection("127.0.0.1", port, timeout=BOUND)
        self.addCleanup(wire.close)
        sent = {k.replace("_", "-"): v for k, v in headers.items()}
        wire.request("GET", path, headers={"Accept-Encoding": "gzip, br", **sent})
        got = wire.getresponse()
        return got.status, got.headers, got.read()

    def test_what_is_compressed_and_what_is_not(self):
        port = self.serve()
        for path, kind, small in (
            ("/main.dart.wasm", "application/wasm", True),
            ("/canvaskit/skwasm.js", "application/javascript; charset=utf-8", True),
            ("/assets/font.ttf", "font/ttf", True),
            ("/assets/art.webp", "image/webp", False),
            ("/small.json", "application/json; charset=utf-8", False),
        ):
            with self.subTest(path=path):
                status, said, body = self.ask(port, path)
                self.assertEqual((status, said["Content-Type"]), (200, kind))
                self.assertEqual(said["Content-Encoding"], "br" if small else None)
                self.assertEqual(said["ETag"].startswith("W/"), small)
                whole = self.FILES[path[1:]]
                if small:
                    self.assertLess(len(body), len(whole) / 2)
                else:
                    self.assertEqual(body, whole)
        _, said, body = self.ask(port, "/main.dart.wasm", Accept_Encoding="gzip")
        self.assertEqual((said["Content-Encoding"], body), (None, self.WORDS))

    def test_what_a_browser_may_keep(self):
        port = self.serve()
        hosts_own = "public, max-age=0, must-revalidate"
        for path, cache in (
            ("/", "no-cache"),
            ("/join/ABCD", "no-cache"),
            ("/main.dart.wasm", "no-cache"),
            ("/assets/art.webp", hosts_own),
            ("/canvaskit/skwasm.js", hosts_own),
        ):
            with self.subTest(path=path):
                status, said, _ = self.ask(port, path)
                self.assertEqual((status, said["Cache-Control"]), (200, cache))
                for name, value in live_headers():
                    self.assertEqual(said[name], value)

    def test_a_file_the_phone_holds_is_not_sent_again(self):
        port = self.serve()
        tag = self.ask(port, "/main.dart.wasm")[1]["ETag"]
        status, said, body = self.ask(port, "/main.dart.wasm", If_None_Match=tag)
        self.assertEqual((status, body, said["ETag"]), (304, b"", tag[2:]))
        self.assertEqual(self.ask(port, "/", If_None_Match=tag)[0], 200)

    def test_a_page_is_the_app_and_a_missing_file_is_missing(self):
        port = self.serve()
        page = self.ask(port, "/join/ABCD")
        self.assertEqual(page[2], self.ask(port, "/")[2])
        for path in ("/none.js", "/assets/none"):
            self.assertEqual(self.ask(port, path)[0], 404)

    def test_the_phones_line_is_one_line_and_every_answer_is_written_down(self):
        rate = 40_000
        port = self.serve(net={"latency": 50, "down": rate})
        began = time.monotonic()
        asked = [
            threading.Thread(target=self.ask, args=(port, "/assets/art.webp"))
            for _ in range(2)
        ]
        for one in asked:
            one.start()
        for one in asked:
            one.join(BOUND)
        took = time.monotonic() - began
        lines = self.logged(2)
        self.assertEqual([x[2:4] for x in lines], [["/assets/art.webp", 200]] * 2)
        sent = sum(x[4] for x in lines)
        self.assertGreater(sent, 2 * len(self.WORDS))
        self.assertGreaterEqual(took, 0.05 + sent / rate - 0.02)

    def logged(self, count):
        """The log's lines once there are `count`: a line comes after its answer."""
        end = time.monotonic() + BOUND
        while time.monotonic() < end:
            lines = self.log.read_text().splitlines() if self.log.exists() else []
            if len(lines) >= count:
                return [json.loads(x) for x in lines]
            time.sleep(0.01)
        self.fail(f"no {count} lines in the log")

    def test_the_workers_own_requests_are_marked(self):
        port = self.serve()
        here = f"http://127.0.0.1:{port}"
        page, worker = f"{here}/", f"{here}/small.json"
        asks = [
            ("/main.dart.wasm", {"Referer": page}),
            ("/small.json", {"Referer": page, "Service_Worker": "script"}),
            ("/main.dart.wasm", {"Referer": worker}),
            ("/assets/art.webp", {"Referer": page}),
        ]
        for count, (path, headers) in enumerate(asks, 1):
            self.ask(port, path, **headers)
            lines = self.logged(count)  # written after the answer, on its own thread
        self.assertEqual([x[5] for x in lines], [False, True, True, False])

    def test_an_answer_the_browser_drops_is_written_down_as_dropped(self):
        port = self.serve(net={"latency": 0, "down": 40_000})
        wire = socket.create_connection(("127.0.0.1", port), BOUND)
        wire.sendall(b"GET /assets/font.ttf HTTP/1.1\r\nHost: a\r\n\r\n")
        wire.recv(10)
        wire.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
        wire.close()
        ((*_, path, status, sent, _, whole),) = self.logged(1)
        self.assertEqual((path, status, whole), ("/assets/font.ttf", 200, False))
        self.assertLess(sent, len(self.WORDS))
        self.ask(port, "/small.json")
        self.assertTrue(self.logged(2)[1][6])


@unittest.skipUnless(shutil.which("node"), "Node runs the page's script")
class TheBuildThatRan(unittest.TestCase):
    CANVASKIT = "window.flutterCanvasKit = {};"
    SKWASM = "window._flutter_skwasmInstance = {}; window.__pfOwed.asked = 3;"
    ONE_THREAD = "window._flutter_skwasmInstance = {};"

    def ran(self, page, *files):
        entries = [
            {
                "name": f"http://a/{f}?v=1",
                "responseEnd": 10.4,
                "encodedBodySize": 5,
                "decodedBodySize": 9,
            }
            for f in files
        ]
        script = (
            f"const performance = {{getEntriesByType: () => {json.dumps(entries)}}};"
            f"const window = {{__pfOwed: {{asked: 0}}}}; {page}"
            f"console.log(JSON.stringify(({build_ran.RAN})()));"
        )
        done = subprocess.run(
            ["node", "-e", script], capture_output=True, text=True, timeout=BOUND
        )
        self.assertEqual(done.returncode, 0, done.stderr)
        return json.loads(done.stdout)

    def test_the_webassembly_build_names_its_own_files(self):
        ran = self.ran(self.SKWASM, "main.dart.wasm", "canvaskit/skwasm.wasm", "a.png")
        self.assertEqual((ran["build"], ran["own_thread"]), ("wasm", True))
        self.assertEqual(set(ran["files"]), {"main.dart.wasm", "skwasm.wasm"})
        self.assertEqual(
            ran["files"]["skwasm.wasm"], {"in_ms": 10, "sent": 5, "unpacked": 9}
        )
        self.assertIsNone(build_ran.other(ran, "wasm"))
        self.assertIn("WebAssembly build ran, drawing on a thread", build_ran.said(ran))

    def of(self, *answers, thread="own"):
        class Phone:
            left = list(answers)

            async def evaluate(self, js):
                return self.left.pop(0) if len(self.left) > 1 else self.left[0]

        with (
            mock.patch.object(build_ran, "FIRST_PICTURE", 0.25),
            mock.patch.object(build_ran.asyncio, "sleep", mock.AsyncMock()),
        ):
            return asyncio.run(build_ran.of(Phone(), thread))

    def test_the_first_picture_asked_for_a_little_late_is_waited_for(self):
        early = {"build": "wasm", "own_thread": False, "isolated": True}
        heard = {**early, "own_thread": True}
        self.assertEqual(self.of(early, early, heard), heard)
        self.assertEqual(self.of(early), early, "never asked for: it ends")

    def test_what_will_never_draw_on_its_own_thread_is_told_at_once(self):
        never = {"own_thread": False, "isolated": True, "build": "wasm"}
        told_later = {**never, "own_thread": True}
        for first, thread in (
            ({**never, "build": "js"}, "own"),
            ({**never, "isolated": False}, "own"),
            (never, "any"),
        ):
            with self.subTest(first=first, thread=thread):
                self.assertEqual(self.of(first, told_later, thread=thread), first)

    def test_a_fall_back_to_javascript_is_not_the_build_asked_for(self):
        for page in (self.CANVASKIT, self.SKWASM + self.CANVASKIT):
            with self.subTest(page=page):
                ran = self.ran(page, "main.dart.wasm", "main.dart.js", "canvaskit.wasm")
                self.assertEqual(ran["build"], "js")
                why = build_ran.other(ran, "wasm")
                self.assertIn("measure the WebAssembly build, but the JavaScript", why)
                self.assertIsNone(build_ran.other(ran, "js"))
                self.assertIsNone(build_ran.other(ran, ""))

    def test_webassembly_on_the_pages_thread_is_not_what_players_get(self):
        for isolated, reason in (
            ("", "headers"),
            ("window.crossOriginIsolated = true;", "OWING"),
        ):
            with self.subTest(isolated=isolated):
                ran = self.ran(isolated + self.ONE_THREAD, "main.dart.wasm")
                why = build_ran.other(ran, "wasm", "own")
                self.assertIn("drawing on the page's thread", why)
                self.assertIn(reason, why)
                self.assertIsNone(build_ran.other(ran, "wasm", "any"))
                self.assertIsNone(build_ran.other(ran, "", "own"))
        js = self.ran(self.CANVASKIT, "main.dart.js")
        self.assertIsNone(build_ran.other(js, "js", "own"))

    def test_a_page_with_no_drawing_library_is_no_build(self):
        self.assertIn("an unknown build ran", build_ran.other(self.ran(""), "wasm"))


if __name__ == "__main__":
    unittest.main()
