"""Which build `just phone-frames` measures (tool/phone_frames/build_kind.sh): the one
players get unless asked, with the live build's own flags and headers; that run.sh builds
that one, again whenever what it is built from changed; and that a phone which ran
another ends the run (build_ran.py).

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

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
  */phone_frames.py*) until grep -q "app_server.py serve" "$SAID"; do sleep 0.02; done ;;
esac""",
    "flutter": """while [ $# -gt 1 ]; do [ "$1" = --output ] && mkdir -p "$2"; shift; done""",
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
        for path in ("lib/a.dart", "web/index.html", "assets/a", "pubspec.lock"):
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

    def run_it(self, **env):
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
            [str(FRAMES / "run.sh")],
            env={**clean, **asked, **env},
            capture_output=True,
            text=True,
            timeout=BOUND,
        )
        self.printed = done.stdout + done.stderr
        if done.returncode:
            raise AssertionError(self.printed)
        self.lines = lines = said.read_text().splitlines()
        (played,) = [x for x in lines if "/phone_frames.py" in x]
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
