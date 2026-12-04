# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""The try-it links' builds (frontend/tool/try_it_build.sh, run by vercel_build.sh) leave
the default web app byte for byte as it was: frontend/tool/vercel_build.sh is run as Vercel
runs it, its build/web listed with every file's hash just before the try-it step and just
after, and at the end; everything outside the links' folders (build/web/next/, ...) must be
the same files with the same hashes. The default build's command must be today's; each
link's the same defines with its own flags, its page must register no service worker.

Here (GitHub's backend job, no Flutter) `flutter` is a stand-in that records what it is
asked and writes a build from frontend/web/ as Flutter's templating does. With
TRY_IT_REAL_FLUTTER=1 the real Flutter builds in frontend/ itself, and build/web is left
for the web smoke ("Web page smoke": `just try-it-check`).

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
STEP = 'bash tool/try_it_build.sh "${defines[@]}"'
REAL = os.environ.get("TRY_IT_REAL_FLUTTER") == "1"
API = "http://127.0.0.1:9"
COMMIT = "a" * 40
DEFINES = [
    "--dart-define=ENV=prod",
    f"--dart-define=API_ORIGIN={API}",
    f"--dart-define=BUILD_COMMIT={COMMIT}",
]
TODAY = ["build", "web", "--release", *DEFINES]
TRY_IT = ["build", "web", "--release", "--no-web-resources-cdn", "--base-href"]


def links() -> list[tuple[str, list[str]]]:
    """(name, its own flutter flags) of each line of the one list in try_it_build.sh."""
    text = (FRONTEND / "tool" / "try_it_build.sh").read_text()
    body = re.search(r"^links=\(\n(.*?)^\)", text, re.M | re.S)
    if not body:
        raise AssertionError("frontend/tool/try_it_build.sh has no links=( ... ) list")
    found = []
    for line in body.group(1).splitlines():
        if line.strip():
            name, flags, _ = (f.strip() for f in json.loads(line.strip()).split("|"))
            found.append((name, flags.split()))
    return found


LINKS = links()


COPIED = (
    "tool/vercel_build.sh",
    "tool/try_it_build.sh",
    "tool/check_release_has_no_debug.sh",
    "lib/features/debug/presentation/debug_toolbar_screen.dart",
    "web",
)

STAND_IN = r"""
import json, os, sys
from pathlib import Path
args = sys.argv[1:]
with open(os.environ["FLUTTER_ASKED"], "a") as log:
    log.write(json.dumps(args) + "\n")
if args[:2] != ["build", "web"]:
    sys.exit(0)
out = Path(args[args.index("--output") + 1]) if "--output" in args else Path("build/web")
base = args[args.index("--base-href") + 1] if "--base-href" in args else "/"
said = " ".join(args)
bootstrap = Path("web/flutter_bootstrap.js").read_text()
for key, value in {
    "{{flutter_js}}": "/* flutter.js */ navigator.serviceWorker.register;",
    "{{flutter_build_config}}": "_flutter.buildConfig = {};",
    "{{flutter_service_worker_version}}": '"1234"',
}.items():
    bootstrap = bootstrap.replace(key, value)
page = Path("web/index.html").read_text().replace("$FLUTTER_BASE_HREF", base)
page = page.replace("{{flutter_bootstrap_js}}", bootstrap)
for source in Path("web").rglob("*"):
    if source.is_file() and source.name != "index.html":
        target = out / source.relative_to("web")
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(source.read_bytes())
files = {
    "index.html": page,
    "flutter_bootstrap.js": bootstrap,
    "main.dart.js": said,
    "flutter_service_worker.js": "const RESOURCES = {};",
    "version.json": "{}",
    "canvaskit/canvaskit.wasm": "canvaskit",
    "assets/AssetManifest.bin.json": "[]",
}
if "--wasm" in args:
    files |= {"main.dart.wasm": said, "main.dart.mjs": "mjs", "canvaskit/skwasm.wasm": "skwasm"}
for name, text in files.items():
    (out / name).parent.mkdir(parents=True, exist_ok=True)
    (out / name).write_text(text)
"""

SNAPSHOT = r"""
import hashlib, json, sys
from pathlib import Path
web = Path("build/web")
seen = {}
if web.is_dir():
    for f in sorted(web.rglob("*")):
        if f.is_file():
            seen[f.relative_to(web).as_posix()] = hashlib.sha256(f.read_bytes()).hexdigest()
with open(sys.argv[1], "a") as out:
    out.write(json.dumps({"at": sys.argv[2], "files": seen}) + "\n")
"""


def watched(script: str, snapshot: str) -> str:
    """vercel_build.sh with build/web listed before and after its try-it step and at its
    end; it fails when that step is not one line of it."""
    lines = script.splitlines()
    at = [i for i, line in enumerate(lines) if line.strip() == STEP]
    if len(at) != 1:
        raise AssertionError(
            f"frontend/tool/vercel_build.sh has {len(at)} lines `{STEP}`, not one:"
            " the try-it step must be one line, so what it changes can be seen"
        )
    i = at[0]
    look = f'"{sys.executable}" "{snapshot}" "$WEB_LISTED"'
    return "\n".join(
        [
            *lines[:i],
            f"{look} before",
            lines[i],
            f"{look} after",
            *lines[i + 1 :],
            f"{look} end",
            "",
        ]
    )


def build(
    home: Path, frontend: Path, scratch: Path
) -> tuple[list[dict], list[list[str]]]:
    """Runs vercel_build.sh in `frontend` as Vercel does; (the listings, what Flutter was
    asked, in order)."""
    snapshot = scratch / "snapshot.py"
    snapshot.write_text(SNAPSHOT)
    script = scratch / "vercel_build.sh"
    script.write_text(
        watched((frontend / "tool/vercel_build.sh").read_text(), str(snapshot))
    )
    listed, asked = scratch / "listed.jsonl", scratch / "asked.jsonl"
    env = dict(
        os.environ,
        HOME=str(home),
        API_ORIGIN=API,
        VERCEL_GIT_COMMIT_SHA=COMMIT,
        WEB_LISTED=str(listed),
        FLUTTER_ASKED=str(asked),
    )
    env.setdefault("PUB_CACHE", str(Path.home() / ".pub-cache"))
    if (Path.home() / ".gitconfig").is_file():
        env.setdefault("GIT_CONFIG_GLOBAL", str(Path.home() / ".gitconfig"))
    done = subprocess.run(
        ["bash", str(script)], cwd=frontend, env=env, capture_output=True, text=True
    )
    if done.returncode != 0:
        raise AssertionError(
            f"vercel_build.sh failed (exit {done.returncode}):\n"
            + done.stdout[-2000:]
            + done.stderr[-3000:]
        )
    lists = [json.loads(line) for line in listed.read_text().splitlines()]
    flutter = (
        [json.loads(line) for line in asked.read_text().splitlines()]
        if asked.exists()
        else []
    )
    return lists, flutter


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
    found = shutil.which("flutter")
    if not found:
        raise RuntimeError("TRY_IT_REAL_FLUTTER=1 needs flutter on PATH")
    (home / "flutter").symlink_to(Path(found).resolve().parents[1])


def outside_links(files: dict) -> dict:
    return {
        k: v
        for k, v in files.items()
        if not any(k.startswith(f"{name}/") for name, _ in LINKS)
    }


class TheDefaultBuildIsAsItWas(unittest.TestCase):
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
        cls.lists, cls.flutter = build(home, cls.frontend, cls.scratch)
        cls.at = {entry["at"]: entry["files"] for entry in cls.lists}
        cls.web = cls.frontend / "build" / "web"

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.scratch, ignore_errors=True)

    def test_outside_the_links_every_file_and_hash_is_what_the_default_build_made(self):
        before, after, end = self.at["before"], self.at["after"], self.at["end"]
        self.assertIn("index.html", before)
        self.assertIn("main.dart.js", before)
        self.assertEqual(outside_links(before), before)
        changed = sorted(
            k
            for k in set(before) | set(outside_links(after))
            if before.get(k) != after.get(k)
        )
        self.assertEqual(
            changed,
            [],
            "the try-it step changed the default app's files (build/web outside the"
            f" links' folders): {changed[:10]}. Fix: frontend/tool/try_it_build.sh writes"
            " build/web/<link>/ only",
        )
        self.assertEqual(
            outside_links(end), before, "the end of vercel_build.sh changed build/web"
        )
        self.assertEqual(end, after)

    def test_each_link_is_there_and_registers_no_service_worker(self):
        files = self.at["end"]
        self.assertIn(
            "var workers = navigator.serviceWorker;",
            (self.web / "index.html").read_text(),
        )
        for name, flags in LINKS:
            with self.subTest(name):
                self.assertIn(f"{name}/index.html", files)
                self.assertIn(f"{name}/main.dart.js", files)
                if "--wasm" in flags:
                    self.assertIn(f"{name}/main.dart.wasm", files)
                self.assertNotIn(f"{name}/flutter_service_worker.js", files)
                page = (self.web / name / "index.html").read_text()
                self.assertIn("var workers = null;", page)
                self.assertNotIn("var workers = navigator.serviceWorker;", page)
                self.assertIn(f'<base href="/{name}/">', page)

    def test_every_build_carries_the_same_server_and_commit(self):
        names = ["main.dart.js"] + [
            f"{name}/main.dart.{'wasm' if '--wasm' in flags else 'js'}"
            for name, flags in LINKS
            if not (REAL and "--wasm" in flags)
        ]
        for name in names:
            data = (self.web / name).read_bytes()
            self.assertIn(API.encode(), data, name)
            self.assertIn(COMMIT.encode(), data, name)
        self.assertEqual((self.web / "commit.txt").read_text(), COMMIT + "\n")

    @unittest.skipIf(REAL, "what the stand-in was asked")
    def test_flutter_is_asked_for_todays_default_build_then_each_link(self):
        builds = [a for a in self.flutter if a[:2] == ["build", "web"]]
        self.assertEqual(len(builds), 1 + len(LINKS), builds)
        self.assertEqual(builds[0], TODAY)
        for (name, flags), asked in zip(LINKS, builds[1:], strict=True):
            want = [*TRY_IT, f"/{name}/", *flags, *DEFINES, "--output"]
            self.assertEqual(asked[: len(want)], want)


if __name__ == "__main__":
    unittest.main()
