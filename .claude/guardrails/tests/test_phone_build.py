"""Which build `just phone-frames` measures (tool/phone_frames/build_kind.sh): the one
players get unless asked, with the live build's own flags and headers.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import json
import os
import re
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
FRAMES = ROOT / "tool" / "phone_frames"
sys.path.insert(0, str(FRAMES))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import app_server  # noqa: E402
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


if __name__ == "__main__":
    unittest.main()
