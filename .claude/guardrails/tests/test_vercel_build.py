"""The deploy's build (frontend/tool/vercel_build.sh), run as Vercel runs it: one Flutter
build, WebAssembly with the JavaScript build beside it, both carrying the server and the
commit, and commit.txt written. The /debug toolbar in either build, or a build that
fails, fails the deploy.

Here (GitHub's backend job, no Flutter) `flutter` is a stand-in that records what it is
asked and writes a build from frontend/web/ as Flutter's templating does. With
VERCEL_BUILD_REAL_FLUTTER=1 the real Flutter builds in frontend/ itself, and build/web is
left for the web smoke (`just web-smoke`, the "Web page smoke" job, runs it so).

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
FRONTEND = ROOT / "frontend"
REAL = os.environ.get("VERCEL_BUILD_REAL_FLUTTER") == "1"
API = "http://127.0.0.1:9"
COMMIT = "a" * 40
DEFINES = [
    "--dart-define=ENV=prod",
    f"--dart-define=API_ORIGIN={API}",
    f"--dart-define=BUILD_COMMIT={COMMIT}",
]
TODAY = ["build", "web", "--wasm", "--release", "--no-web-resources-cdn", *DEFINES]
TOOLBAR = "lib/features/debug/presentation/debug_toolbar_screen.dart"

COPIED = (
    "pubspec.yaml",
    "tool/flutter_pin.sh",
    "tool/vercel_build.sh",
    "tool/check_release_has_no_debug.sh",
    TOOLBAR,
    "web",
    "web_worker",
)

STAND_IN = r"""
import json, os, re, sys
from pathlib import Path
args = sys.argv[1:]
with open(os.environ["FLUTTER_ASKED"], "a") as log:
    log.write(json.dumps(args) + "\n")
if args[:2] != ["build", "web"]:
    sys.exit(0)
out = Path("build/web")
said = " ".join(args)
asked = os.environ.get("STAND_IN", "")
if asked == "fails":
    (out / "canvaskit").mkdir(parents=True, exist_ok=True)
    (out / "index.html").write_text("half")
    sys.exit("Target dart2wasm failed: stand-in")
toolbar = Path("lib/features/debug/presentation/debug_toolbar_screen.dart").read_text()
marker = re.search(r"debugToolbarShipMarker = '(.*)'", toolbar).group(1)
bootstrap = Path("web/flutter_bootstrap.js").read_text()
for key, value in {
    "{{flutter_js}}": "/* flutter.js */",
    "{{flutter_build_config}}": "_flutter.buildConfig = {};",
    "{{flutter_service_worker_version}}": '"1234"',
}.items():
    bootstrap = bootstrap.replace(key, value)
page = Path("web/index.html").read_text().replace("$FLUTTER_BASE_HREF", "/")
page = page.replace("{{flutter_bootstrap_js}}", bootstrap)
for source in Path("web").rglob("*"):
    if source.is_file() and source.name != "index.html":
        target = out / source.relative_to("web")
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(source.read_bytes())
files = {
    "index.html": page,
    "flutter_bootstrap.js": bootstrap,
    "main.dart.js": said + (marker if asked == "toolbar" else ""),
    "flutter_service_worker.js": "const RESOURCES = {};",
    "canvaskit/canvaskit.wasm": "canvaskit",
}
if "--wasm" in args:
    wasm = said + (marker if asked in ("toolbar", "wasm toolbar") else "")
    files |= {"main.dart.wasm": wasm, "main.dart.mjs": "mjs", "canvaskit/skwasm.wasm": "skwasm"}
for name, text in files.items():
    (out / name).parent.mkdir(parents=True, exist_ok=True)
    (out / name).write_text(text)
"""


def build(
    home: Path, frontend: Path, scratch: Path, stand_in: str
) -> tuple[list[list[str]], subprocess.CompletedProcess]:
    """Runs vercel_build.sh in `frontend` as Vercel does; (what Flutter was asked, in
    order, the run). `stand_in`: "fails", "toolbar" or "wasm toolbar": the stand-in
    fails half-way, or puts the /debug toolbar in both builds or in the WebAssembly one."""
    asked = scratch / "asked.jsonl"
    env = dict(
        os.environ,
        HOME=str(home),
        API_ORIGIN=API,
        VERCEL_GIT_COMMIT_SHA=COMMIT,
        FLUTTER_ASKED=str(asked),
        STAND_IN=stand_in,
    )
    env.setdefault("PUB_CACHE", str(Path.home() / ".pub-cache"))
    if (Path.home() / ".gitconfig").is_file():
        env.setdefault("GIT_CONFIG_GLOBAL", str(Path.home() / ".gitconfig"))
    done = subprocess.run(
        ["bash", "tool/vercel_build.sh"],
        cwd=frontend,
        env=env,
        capture_output=True,
        text=True,
    )
    flutter = (
        [json.loads(line) for line in asked.read_text().splitlines()]
        if asked.exists()
        else []
    )
    return flutter, done


def stand_in_home(home: Path, scratch: Path) -> None:
    program = scratch / "flutter_stand_in.py"
    program.write_text(STAND_IN)
    flutter = home / "flutter" / "bin" / "flutter"
    flutter.parent.mkdir(parents=True)
    flutter.write_text(
        f'#!/usr/bin/env bash\nexec "{sys.executable}" "{program}" "$@"\n'
    )
    flutter.chmod(0o755)


def real_home(home: Path) -> None:
    done = subprocess.run(
        [str(ROOT / "tool" / "flutter_root.sh")], capture_output=True, text=True
    )
    if done.returncode != 0:
        raise RuntimeError("VERCEL_BUILD_REAL_FLUTTER=1 needs flutter on PATH")
    (home / "flutter").symlink_to(Path(done.stdout.strip()))


class Built(unittest.TestCase):
    """vercel_build.sh run once for the class's tests, the stand-in told `stand_in`."""

    stand_in = ""

    @classmethod
    def setUpClass(cls):
        cls.scratch = Path(tempfile.mkdtemp())
        home = cls.scratch / "home"
        home.mkdir()
        if REAL:
            real_home(home)
            cls.frontend = FRONTEND
            shutil.rmtree(FRONTEND / "build" / "web", ignore_errors=True)
        else:
            stand_in_home(home, cls.scratch)
            cls.frontend = cls.scratch / "frontend"
            for name in COPIED:
                source, target = FRONTEND / name, cls.frontend / name
                target.parent.mkdir(parents=True, exist_ok=True)
                if source.is_dir():
                    shutil.copytree(source, target)
                else:
                    shutil.copy2(source, target)
        cls.flutter, cls.done = build(home, cls.frontend, cls.scratch, cls.stand_in)
        cls.web = cls.frontend / "build" / "web"
        cls.said = cls.done.stdout[-2000:] + cls.done.stderr[-3000:]

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.scratch, ignore_errors=True)


class TheDefaultBuild(Built):
    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        if cls.done.returncode != 0:
            raise AssertionError(
                f"vercel_build.sh failed (exit {cls.done.returncode}):\n{cls.said}"
            )

    @unittest.skipIf(REAL, "what the stand-in was asked")
    def test_flutter_is_asked_for_one_webassembly_build_with_the_javascript_beside_it(
        self,
    ):
        builds = [a for a in self.flutter if a[:2] == ["build", "web"]]
        self.assertEqual(builds, [TODAY])

    def test_both_builds_carry_the_server_and_the_commit(self):
        for name in ("main.dart.js", "main.dart.wasm"):
            data = (self.web / name).read_bytes()
            self.assertIn(API.encode(), data, name)
            self.assertIn(COMMIT.encode(), data, name)
        self.assertTrue((self.web / "main.dart.mjs").is_file())
        self.assertEqual((self.web / "commit.txt").read_text(), COMMIT + "\n")

    def test_our_service_worker_is_filled_with_both_builds(self):
        worker = (self.web / "flutter_service_worker.js").read_text()
        self.assertNotIn("$$", worker, "a placeholder of web_worker/ is left")
        self.assertNotIn("unregister", worker, "Flutter's stub worker, not ours")
        for name in ("main.dart.js", "main.dart.wasm", "main.dart.mjs", "index.html"):
            self.assertIn(f'"{name}": "', worker, name)

    @unittest.skipUnless(REAL, "the real Flutter's output")
    def test_the_toolbar_check_finds_the_toolbar_in_a_debug_webassembly_build(self):
        out = self.scratch / "dev"
        dev = [*TODAY[: TODAY.index(DEFINES[0])], "--dart-define=ENV=dev"]
        made = subprocess.run(
            ["flutter", *dev, "--output", str(out)],
            cwd=self.frontend,
            capture_output=True,
            text=True,
        )
        self.assertEqual(made.returncode, 0, made.stderr[-3000:])
        found = re.search(
            r"debugToolbarShipMarker = '(.*)'", (FRONTEND / TOOLBAR).read_text()
        )
        assert found, TOOLBAR
        marker = found.group(1).encode()
        for name in ("main.dart.wasm", "main.dart.js"):
            self.assertIn(marker, (out / name).read_bytes(), name)
        (out / "main.dart.js").write_bytes(b"")
        checked = subprocess.run(
            ["bash", "tool/check_release_has_no_debug.sh", str(out)],
            cwd=self.frontend,
            capture_output=True,
            text=True,
        )
        self.assertNotEqual(checked.returncode, 0, checked.stdout)
        self.assertIn("contains the debug toolbar", checked.stderr)


@unittest.skipIf(REAL, "the stand-in ships the toolbar on purpose")
class TheDebugToolbarStopsTheDeploy(Built):
    stand_in = "toolbar"

    def test_vercel_build_fails(self):
        self.assertNotEqual(self.done.returncode, 0, self.said)
        self.assertIn("contains the debug toolbar", self.said)


@unittest.skipIf(REAL, "the stand-in ships the toolbar on purpose")
class TheDebugToolbarInTheWebAssemblyAloneStopsTheDeploy(Built):
    stand_in = "wasm toolbar"

    def test_vercel_build_fails(self):
        self.assertNotEqual(self.done.returncode, 0, self.said)
        self.assertIn("contains the debug toolbar", self.said)


@unittest.skipIf(REAL, "the stand-in fails a build on purpose")
class ABuildThatFailsStopsTheDeploy(Built):
    stand_in = "fails"

    def test_vercel_build_fails_and_names_no_commit(self):
        self.assertNotEqual(self.done.returncode, 0, self.said)
        self.assertFalse(
            (self.web / "commit.txt").exists(),
            "commit.txt written after the build failed: the half build would deploy",
        )


if __name__ == "__main__":
    unittest.main()
